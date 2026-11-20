import AppKit
import Observation
import SketcherCore
import SwiftUI

enum Tool: String, CaseIterable, Identifiable {
    case pen, marker, eraser, select

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .pen: "pencil.tip"
        case .marker: "highlighter"
        case .eraser: "eraser"
        case .select: "lasso"
        }
    }

    var label: String {
        switch self {
        case .pen: "Pen (P)"
        case .marker: "Marker (M)"
        case .eraser: "Eraser (E)"
        case .select: "Select (S)"
        }
    }
}

/// App-wide drawing tool settings, shared by all windows (like a real pencil case).
@MainActor
@Observable
final class ToolState {
    static let shared = ToolState()

    static let swatchCount = Theme.lightPalette.count

    /// On-screen widths (points) for the small / medium / large presets.
    static let penWidths: [CGFloat] = [1.5, 2.5, 6]
    static let markerWidths: [CGFloat] = [10, 20, 36]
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

    var effectiveTool: Tool { tabletEraserActive ? .eraser : tool }

    func screenWidth(for tool: Tool) -> CGFloat {
        switch tool {
        case .pen, .select: Self.penWidths[widthIndex]
        case .marker: Self.markerWidths[widthIndex]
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
