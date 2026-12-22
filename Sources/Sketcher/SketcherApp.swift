import AppKit
import SketcherCore
import SwiftUI

@main
struct SketcherApp: App {
    init() {
        // Deliver every tablet/mouse sample instead of merging them; gives smoother lines.
        NSEvent.isMouseCoalescingEnabled = false
        // Open straight into a blank board instead of the iCloud open panel.
        UserDefaults.standard.register(defaults: ["NSShowAppCentricOpenPanelInsteadOfUntitledFile": false])
        ToolState.shared.installTabletMonitor()
        AgentSharing.registerDefaults()
    }

    var body: some Scene {
        DocumentGroup(newDocument: { SketchDocument() }) { file in
            ContentView(document: file.document, fileURL: file.fileURL)
        }
        .defaultSize(width: 1200, height: 760)
        // Compact title bar: vertical space is the scarce resource on wide screens.
        .windowToolbarStyle(.unifiedCompact(showsTitle: true))
        .commands { SketcherCommands() }

        Settings {
            TabView {
                LatexSettingsView()
                    .tabItem { Label("LaTeX", systemImage: "function") }
                SettingsView()
                    .tabItem { Label("Agents", systemImage: "eye") }
            }
        }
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
            Button("Convert to LaTeX") { send(#selector(CanvasNSView.convertToLatex(_:))) }
                .keyboardShortcut("l", modifiers: .command)
            Button("Edit LaTeX…") { send(#selector(CanvasNSView.editLatex(_:))) }
            Button("Revert to Ink") { send(#selector(CanvasNSView.revertToInk(_:))) }
            Button("Copy LaTeX") { send(#selector(CanvasNSView.copyLatex(_:))) }
                .keyboardShortcut("c", modifiers: [.command, .option])
            Button("Edit Text") { send(#selector(CanvasNSView.editText(_:))) }
            Divider()
            Button("Crop Image") { send(#selector(CanvasNSView.cropImage(_:))) }
            Button("Reset Crop") { send(#selector(CanvasNSView.resetCrop(_:))) }
            Button("Rotate Left") { send(#selector(CanvasNSView.rotateImageLeft(_:))) }
                .keyboardShortcut("[", modifiers: .command)
            Button("Rotate Right") { send(#selector(CanvasNSView.rotateImageRight(_:))) }
                .keyboardShortcut("]", modifiers: .command)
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
            Toggle("Show Math Layer", isOn: layerBinding(\.showsMath))
            Toggle("Show Text Layer", isOn: layerBinding(\.showsText))
            Toggle("Show Ink Layer", isOn: layerBinding(\.showsInk))
            Divider()
            Picker("Appearance", selection: $appearance) {
                ForEach(AppearanceSetting.allCases) { Text($0.title).tag($0) }
            }
            Divider()
        }

        CommandMenu("Insert") {
            Button(WidgetKind.chartAxes.title) { send(#selector(CanvasNSView.insertChartAxes(_:))) }
                .keyboardShortcut("a", modifiers: [.command, .shift])
            Button(WidgetKind.chartQuadrants.title) { send(#selector(CanvasNSView.insertChartQuadrants(_:))) }
                .keyboardShortcut("a", modifiers: [.command, .shift, .option])
        }

        CommandMenu("Tools") {
            Button("Pen") { ToolState.shared.tool = .pen }
            Button("Marker") { ToolState.shared.tool = .marker }
            Button("Text") { ToolState.shared.tool = .text }
            Picker("Font", selection: Binding(
                get: { ToolState.shared.textStyle },
                set: { ToolState.shared.selectTextStyle($0) }
            )) {
                ForEach(TextStyle.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            Button("Eraser") { ToolState.shared.tool = .eraser }
            Button("Select") { ToolState.shared.tool = .select }
            Divider()
            Button("Thinner") { ToolState.shared.adjustWidth(by: -1) }
            Button("Thicker") { ToolState.shared.adjustWidth(by: 1) }
        }
    }

    private func layerBinding(_ keyPath: ReferenceWritableKeyPath<ToolState, Bool>) -> Binding<Bool> {
        Binding(
            get: { ToolState.shared[keyPath: keyPath] },
            set: { ToolState.shared[keyPath: keyPath] = $0 }
        )
    }

    private func send(_ action: Selector) {
        NSApp.sendAction(action, to: nil, from: nil)
    }
}
