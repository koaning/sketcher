import SketcherCore
import SwiftUI

struct CanvasView: NSViewRepresentable {
    var drawing: Drawing
    var tool: Tool
    var color: RGBA
    var swatch: Int
    var textStyle = TextStyle.sans
    var screenWidth: CGFloat
    var documentName: String
    var theme: Theme
    var showsInk = true
    var showsMath = true
    var showsText = true
    var onChange: (Drawing, String) -> Void

    func makeNSView(context: Context) -> CanvasNSView {
        let view = CanvasNSView(frame: .zero)
        update(view)
        return view
    }

    func updateNSView(_ view: CanvasNSView, context: Context) {
        update(view)
    }

    private func update(_ view: CanvasNSView) {
        if view.drawing != drawing { view.drawing = drawing }
        view.tool = tool
        view.color = color
        view.swatch = swatch
        view.textStyle = textStyle
        view.screenWidth = screenWidth
        view.documentName = documentName
        view.theme = theme
        view.showsInk = showsInk
        view.showsMath = showsMath
        view.showsText = showsText
        view.onChange = onChange
    }
}

struct ContentView: View {
    @ObservedObject var document: SketchDocument
    var fileURL: URL?
    @Environment(\.undoManager) private var undoManager
    @Environment(\.colorScheme) private var systemScheme
    @AppStorage(AppearanceSetting.storageKey) private var appearance = AppearanceSetting.system
    private let tools = ToolState.shared

    private var theme: Theme {
        Theme(isDark: (appearance.colorScheme ?? systemScheme) == .dark)
    }

    var body: some View {
        CanvasView(
            drawing: document.drawing,
            tool: tools.effectiveTool,
            color: tools.color(in: theme),
            swatch: tools.swatch,
            textStyle: tools.textStyle,
            screenWidth: tools.screenWidth(for: tools.effectiveTool),
            documentName: fileURL?.deletingPathExtension().lastPathComponent ?? "Sketch",
            theme: theme,
            showsInk: tools.showsInk,
            showsMath: tools.showsMath,
            showsText: tools.showsText,
            onChange: { newDrawing, actionName in
                document.apply(newDrawing, actionName: actionName, undoManager: undoManager)
            }
        )
        .ignoresSafeArea()
        .overlay(alignment: .leading) {
            ToolPalette(document: document, theme: theme)
                .padding(.leading, 10)
        }
        .frame(minWidth: 480, minHeight: 340)
        .preferredColorScheme(appearance.colorScheme)
    }
}
