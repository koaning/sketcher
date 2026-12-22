import AppKit
import Observation
import SketcherCore
import SwiftUI

enum Tool: String, CaseIterable, Identifiable {
    case pen, marker, text, eraser, select

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .pen: "pencil.tip"
        case .marker: "highlighter"
        case .text: "textformat"
        case .eraser: "eraser"
        case .select: "lasso"
        }
    }

    var label: String {
        switch self {
        case .pen: "Pen (P)"
        case .marker: "Marker (M)"
        case .text: "Text (T)"
        case .eraser: "Eraser (E)"
        case .select: "Select (S)"
        }
    }
}

extension TextStyle {
    var title: String {
        switch self {
        case .sans: "Sans"
        case .serif: "Serif"
        case .rounded: "Rounded"
        case .mono: "Mono"
        }
    }

    /// A SwiftUI font for previews in the palette and menus.
    func previewFont(size: CGFloat) -> Font {
        Font(TextRenderer.font(size: Double(size), style: self) as CTFont)
    }
}

/// App-wide drawing tool settings, shared by all windows (like a real pencil case).
@MainActor
@Observable
final class ToolState {
    static let shared = ToolState()

    /// Palette slots offered in the tool strip and on keys 1–4. Older drawings may still use the
    /// slots after these (green, yellow); they keep rendering through the theme palette.
    static let swatchCount = 4

    /// On-screen widths (points) for the small / medium / large presets.
    static let penWidths: [CGFloat] = [1.5, 2.5, 6]
    static let markerWidths: [CGFloat] = [10, 20, 36]
    /// On-screen font sizes (points) for new text, picked with the same small / medium / large presets.
    static let textSizes: [CGFloat] = [16, 24, 40]
    /// On-screen eraser radius.
    static let eraserRadius: CGFloat = 10

    var tool: Tool = .pen
    /// Selected palette slot (see `Theme.lightPalette` / `Theme.darkPalette`).
    var swatch = 0
    var widthIndex = 1
    /// True while a tablet pen is held with its eraser end down.
    var tabletEraserActive = false

    /// Layer visibility (View menu). Hidden layers are skipped by drawing, selection and the eraser.
    var showsInk = true
    var showsMath = true
    var showsText = true
    /// Font for new text (and for the text being typed or selected when it changes).
    var textStyle = TextStyle.sans

    var effectiveTool: Tool { tabletEraserActive ? .eraser : tool }

    func screenWidth(for tool: Tool) -> CGFloat {
        switch tool {
        case .pen, .select: Self.penWidths[widthIndex]
        case .marker: Self.markerWidths[widthIndex]
        case .text: Self.textSizes[widthIndex]
        case .eraser: Self.eraserRadius * 2
        }
    }

    func color(in theme: Theme) -> RGBA {
        theme.palette[swatch]
    }

    func selectSwatch(_ index: Int) {
        guard (0..<Self.swatchCount).contains(index) else { return }
        swatch = index
        if tool == .eraser || tool == .select { tool = .pen }
    }

    /// Picks a font and applies it to the text being typed or selected in the active window.
    func selectTextStyle(_ style: TextStyle) {
        textStyle = style
        NSApp.sendAction(#selector(CanvasNSView.applyTextStyle(_:)), to: nil, from: nil)
    }

    func adjustWidth(by delta: Int) {
        widthIndex = max(0, min(Self.penWidths.count - 1, widthIndex + delta))
    }

    private var proximityMonitor: Any?

    /// Watches tablet proximity so flipping the pen to its eraser end switches to the eraser.
    func installTabletMonitor() {
        guard proximityMonitor == nil else { return }
        proximityMonitor = NSEvent.addLocalMonitorForEvents(matching: [.tabletProximity]) { event in
            let erasing = event.isEnteringProximity && event.pointingDeviceType == .eraser
            MainActor.assumeIsolated {
                ToolState.shared.tabletEraserActive = erasing
            }
            return event
        }
    }
}
