import AppKit
import SketcherCore
import SwiftUI

/// Settings for sharing the view with coding agents.
enum AgentSharing {
    static let enabledKey = "ShareViewWithAgents"
    static let delayKey = "ShareViewDelayMilliseconds"
    static let defaultDelay = 500
    static let delayRange = 0...10_000

    static func registerDefaults() {
        UserDefaults.standard.register(defaults: [enabledKey: true, delayKey: defaultDelay])
    }
}

/// Writes what the frontmost board shows and has selected to `state.json`, so a coding agent
/// (with the Sketcher skill) can see what the user is looking at.
///
/// The file holds references only: the board's path, the visible rect and the selected IDs.
/// Writes are throttled (see `LiveStateThrottle`) and skipped when nothing changed. Leaving
/// Sketcher, which is what you do to talk to an agent, writes immediately, saving the board first
/// if it has unsaved edits, so the agent always finds the file and the IDs in sync.
@MainActor
final class AgentLink {
    static let shared = AgentLink(
        directory: LiveState.defaultDirectory,
        // Only the real app shares; test runs and previews leave the user's file alone.
        isActive: Bundle.main.bundleIdentifier == "com.koaning.sketcher"
    )

    let directory: URL
    var stateFile: URL { directory.appending(path: "state.json") }
    private let isActive: Bool
    private let defaults: UserDefaults

    /// Every open canvas. The shared one is whichever sits in the frontmost window (see `current`).
    private let canvases = NSHashTable<CanvasNSView>.weakObjects()
    private var timer: Timer?
    private var firstChange: Date?
    private var lastWritten: LiveState?
    private var observers: [NSObjectProtocol] = []

    /// Writes still pending, for tests.
    var hasPendingWrite: Bool { timer != nil }

    init(directory: URL, isActive: Bool, defaults: UserDefaults = .standard) {
        self.directory = directory
        self.isActive = isActive
        self.defaults = defaults
        guard isActive else { return }
        let center = NotificationCenter.default
        observers = [
            // Switching to the terminal or editor to ask the agent something: write right away.
            center.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.flush() }
            },
            center.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.clear() }
            },
            center.addObserver(forName: UserDefaults.didChangeNotification, object: defaults, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.settingsChanged() }
            },
        ]
    }

    var isEnabled: Bool { isActive && defaults.bool(forKey: AgentSharing.enabledKey) }

    private var throttle: LiveStateThrottle {
        LiveStateThrottle(delayMilliseconds: defaults.integer(forKey: AgentSharing.delayKey))
    }

    // MARK: Events from canvases

    /// The board the user is looking at: the canvas in the frontmost window. Going by window order
    /// rather than the key window also works while Sketcher isn't the active app (no key window then).
    var current: CanvasNSView? {
        let open = canvases.allObjects.filter { $0.window != nil }
        for window in NSApp?.orderedWindows ?? [] {
            if let canvas = open.first(where: { $0.window === window }) { return canvas }
        }
        // Windows that aren't on screen (tests) have no order: take the most recent.
        return open.last
    }

    /// The canvas's selection, viewport, size or board changed.
    func canvasChanged(_ canvas: CanvasNSView) {
        canvases.add(canvas)
        guard isEnabled, canvas === current else { return }
        schedule()
    }

    /// The canvas's window came to the front: it's now the board the user is looking at.
    func canvasBecameKey(_ canvas: CanvasNSView) {
        canvases.add(canvas)
        guard isEnabled else { return }
        schedule()
    }

    /// The canvas's window closed: share the next board, or none.
    func canvasClosed(_ canvas: CanvasNSView) {
        canvases.remove(canvas)
        guard isEnabled else { return }
        if canvases.allObjects.contains(where: { $0.window != nil && $0.window !== canvas.window }) {
            schedule()
        } else {
            timer?.invalidate()
            timer = nil
            firstChange = nil
            clear()
        }
    }

    // MARK: Writing

    private func schedule() {
        let now = Date()
        let first = firstChange ?? now
        firstChange = first
        timer?.invalidate()
        let fire = throttle.fireDate(firstChange: first, lastChange: now)
        timer = Timer.scheduledTimer(withTimeInterval: max(0, fire.timeIntervalSince(now)), repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.write(saving: false) }
        }
    }

    /// Writes now, saving the board first if it has unsaved edits.
    func flush() {
        guard isEnabled, current != nil else { return }
        write(saving: true)
    }

    private func write(saving: Bool) {
        timer?.invalidate()
        timer = nil
        firstChange = nil
        guard isEnabled, let canvas = current else { return }

        let document = canvas.window.flatMap { NSDocumentController.shared.document(for: $0) }
        // A new selection may point at items drawn since the last save; save so the file has them.
        let selectionChanged = !canvas.selection.isEmpty
            && Set(lastWritten?.selection ?? []) != canvas.selection
        if saving || selectionChanged, let document, document.hasUnautosavedChanges {
            document.autosave(withImplicitCancellability: false) { [weak self, weak canvas] _ in
                MainActor.assumeIsolated {
                    guard let self, let canvas else { return }
                    self.store(Self.state(of: canvas, document: document))
                }
            }
            return
        }
        store(Self.state(of: canvas, document: document))
    }

    private func store(_ state: LiveState) {
        guard isEnabled else { return }
        if let lastWritten, lastWritten.sameContent(as: state) { return }
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try state.encoded().write(to: stateFile, options: .atomic)
            lastWritten = state
        } catch {
            NSLog("Sketcher: couldn't write \(stateFile.path): \(error)")
        }
    }

    /// Removes the state file, so a stale one never outlives the board it describes.
    func clear() {
        lastWritten = nil
        try? FileManager.default.removeItem(at: stateFile)
    }

    private func settingsChanged() {
        if isEnabled {
            if lastWritten == nil, current != nil { write(saving: true) }
        } else if lastWritten != nil || FileManager.default.fileExists(atPath: stateFile.path) {
            timer?.invalidate()
            timer = nil
            firstChange = nil
            clear()
        }
    }

    static func state(of canvas: CanvasNSView, document: NSDocument?) -> LiveState {
        let board = document?.fileURL ?? document?.autosavedContentsFileURL
        let selection = canvas.selection
        return LiveState(
            name: canvas.documentName,
            board: board?.path,
            saved: board != nil && !(document?.hasUnautosavedChanges ?? true),
            visibleRect: canvas.viewport.toCanvas(canvas.bounds),
            zoom: Double(canvas.viewport.scale),
            selection: selection,
            selectionBounds: selection.isEmpty ? nil : canvas.drawing.bounds(of: selection),
            renderer: Bundle.main.url(forAuxiliaryExecutable: "sketcher-render")?.path
        )
    }
}

/// Sketcher ▸ Settings.
struct SettingsView: View {
    @AppStorage(AgentSharing.enabledKey) private var enabled = true
    @AppStorage(AgentSharing.delayKey) private var delay = AgentSharing.defaultDelay
    @State private var skillStatus: String?

    var body: some View {
        Form {
            Section {
                Toggle("Share view with coding agents", isOn: $enabled)
                LabeledContent("Update delay") {
                    HStack(spacing: 4) {
                        TextField("Update delay", value: $delay, format: .number.grouping(.never))
                            .labelsHidden()
                            .multilineTextAlignment(.trailing)
                            .frame(width: 64)
                        Text("ms").foregroundStyle(.secondary)
                    }
                }
                .disabled(!enabled)
                .onChange(of: delay) { _, value in
                    let clamped = min(max(value, AgentSharing.delayRange.lowerBound), AgentSharing.delayRange.upperBound)
                    if clamped != value { delay = clamped }
                }
            } footer: {
                VStack(alignment: .leading, spacing: 6) {
                    Text("""
                    Writes the open board's path, the visible area and the IDs of the selected items to \
                    state.json, so a coding agent with the Sketcher skill can see what you're looking at. \
                    The delay is how long to wait after a change before writing; switching away from \
                    Sketcher always writes immediately.
                    """)
                    HStack {
                        Button("Show in Finder") {
                            let url = AgentLink.shared.stateFile
                            if FileManager.default.fileExists(atPath: url.path) {
                                NSWorkspace.shared.activateFileViewerSelecting([url])
                            } else {
                                try? FileManager.default.createDirectory(at: AgentLink.shared.directory, withIntermediateDirectories: true)
                                NSWorkspace.shared.open(AgentLink.shared.directory)
                            }
                        }
                        .disabled(!enabled)
                        Button("Install Claude Code Skill") { skillStatus = SkillInstaller.install() }
                            .disabled(SkillInstaller.bundled == nil)
                            .help("Copies the Sketcher skill to \(SkillInstaller.destination.path)")
                    }
                    if let skillStatus { Text(skillStatus) }
                }
                .font(.callout)
                .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 460)
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// Copies the bundled Claude Code skill (`skills/sketcher/SKILL.md`) into `~/.claude/skills`.
enum SkillInstaller {
    static var bundled: URL? {
        Bundle.main.url(forResource: "SKILL", withExtension: "md", subdirectory: "skills/sketcher")
    }

    static var destination: URL {
        FileManager.default.homeDirectoryForCurrentUser.appending(path: ".claude/skills/sketcher/SKILL.md")
    }

    /// Returns a line to show under the button.
    static func install() -> String {
        guard let bundled else { return "This build doesn't include the skill." }
        do {
            let manager = FileManager.default
            try manager.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
            if manager.fileExists(atPath: destination.path) { try manager.removeItem(at: destination) }
            try manager.copyItem(at: bundled, to: destination)
            return "Installed to \(destination.path). Claude Code picks it up in new sessions."
        } catch {
            return "Couldn't install the skill: \(error.localizedDescription)"
        }
    }
}
