import AppKit
import SwiftUI

@main
struct SketcherApp: App {
    init() {
        // Deliver every tablet/mouse sample instead of merging them; gives smoother lines.
        NSEvent.isMouseCoalescingEnabled = false
        // Open straight into a blank board instead of the iCloud open panel.
        UserDefaults.standard.register(defaults: ["NSShowAppCentricOpenPanelInsteadOfUntitledFile": false])
        ToolState.shared.installTabletMonitor()
    }

    var body: some Scene {
        DocumentGroup(newDocument: { SketchDocument() }) { file in
            ContentView(document: file.document, fileURL: file.fileURL)
        }
        .defaultSize(width: 1200, height: 760)
        // Compact title bar: vertical space is the scarce resource on wide screens.
        .windowToolbarStyle(.unifiedCompact(showsTitle: true))
        .commands { SketcherCommands() }
    }
}

struct SketcherCommands: Commands {
    @AppStorage(AppearanceSetting.storageKey) private var appearance = AppearanceSetting.system

    var body: some Commands {
        CommandGroup(after: .importExport) {
            Button("Export as PNG…") { send(#selector(CanvasNSView.exportPNG(_:))) }
                .keyboardShortcut("e", modifiers: [.command, .shift])
            Button("Copy as Image") { send(#selector(CanvasNSView.copyAsImage(_:))) }
                .keyboardShortcut("c", modifiers: [.command, .shift])
        }

        CommandGroup(after: .pasteboard) {
            Divider()
            Button("Clear Canvas") { send(#selector(CanvasNSView.clearCanvas(_:))) }
                .keyboardShortcut(.delete, modifiers: [.command, .shift])
        }

        CommandGroup(before: .toolbar) {
            Button("Zoom In") { send(#selector(CanvasNSView.zoomIn(_:))) }
                .keyboardShortcut("=", modifiers: .command)
            Button("Zoom Out") { send(#selector(CanvasNSView.zoomOut(_:))) }
                .keyboardShortcut("-", modifiers: .command)
            Button("Actual Size") { send(#selector(CanvasNSView.zoomToActualSize(_:))) }
                .keyboardShortcut("1", modifiers: .command)
            Button("Zoom to Fit") { send(#selector(CanvasNSView.zoomToFit(_:))) }
                .keyboardShortcut("0", modifiers: .command)
            Divider()
            Picker("Appearance", selection: $appearance) {
                ForEach(AppearanceSetting.allCases) { Text($0.title).tag($0) }
            }
            Divider()
        }

        CommandMenu("Tools") {
            Button("Pen") { ToolState.shared.tool = .pen }
            Button("Marker") { ToolState.shared.tool = .marker }
            Button("Eraser") { ToolState.shared.tool = .eraser }
            Divider()
            Button("Thinner") { ToolState.shared.adjustWidth(by: -1) }
            Button("Thicker") { ToolState.shared.adjustWidth(by: 1) }
        }
    }

    private func send(_ action: Selector) {
        NSApp.sendAction(action, to: nil, from: nil)
    }
}
