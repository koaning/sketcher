import SketcherCore
import SwiftUI

/// The floating, glassy tool bar along the bottom edge of the window.
/// Horizontal on purpose: wide-but-short screens have room to spare sideways, not vertically.
struct ToolPalette: View {
    @ObservedObject var document: SketchDocument
    let theme: Theme
    @Environment(\.undoManager) private var undoManager
    private let tools = ToolState.shared

    /// Explicit foreground for icons; glass vibrancy can wash out `.primary`.
    private var ink: Color { theme.isDark ? Color(white: 0.95) : Color(white: 0.12) }

    var body: some View {
        HStack(spacing: 6) {
            ForEach(Tool.allCases) { tool in
                PaletteButton(symbol: tool.symbol, help: tool.label, ink: ink, isSelected: tools.effectiveTool == tool) {
                    tools.tool = tool
                }
            }

            Divider().frame(height: 22)

            ForEach(0..<ToolState.penWidths.count, id: \.self) { index in
                Button {
                    tools.widthIndex = index
                } label: {
                    Circle()
                        .fill(ink)
                        .frame(width: 4 + CGFloat(index) * 4, height: 4 + CGFloat(index) * 4)
                        .frame(width: 24, height: 28)
                        .background(
                            RoundedRectangle(cornerRadius: 7)
                                .fill(tools.widthIndex == index ? ink.opacity(0.14) : .clear)
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(["Thin", "Medium", "Thick"][index] + " ([ / ])")
            }

            Divider().frame(height: 22)

            ForEach(Array(ToolState.swatches.enumerated()), id: \.offset) { index, swatch in
                SwatchButton(color: theme.display(swatch), ink: ink, isSelected: tools.color == swatch) {
                    tools.selectSwatch(index)
                }
                .help("Color \(index + 1)")
            }
            CustomColorButton(ink: ink, isSelected: !ToolState.swatches.contains(tools.color)) {
                ColorPanelController.shared.show()
            }
            .help("Custom color")

            Divider().frame(height: 22)

            Menu {
                Picker("Background", selection: background) {
                    Label("Plain", systemImage: "square").tag(CanvasBackground.plain)
                    Label("Dots", systemImage: "circle.grid.3x3").tag(CanvasBackground.dots)
                    Label("Grid", systemImage: "grid").tag(CanvasBackground.grid)
                }
                .pickerStyle(.inline)
            } label: {
                Image(systemName: backgroundSymbol)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(ink)
                    .frame(width: 28, height: 26)
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Background")

            PaletteButton(symbol: "arrow.uturn.backward", help: "Undo (⌘Z)", ink: ink, isSelected: false) {
                undoManager?.undo()
            }
            PaletteButton(symbol: "arrow.uturn.forward", help: "Redo (⇧⌘Z)", ink: ink, isSelected: false) {
                undoManager?.redo()
            }
        }
        .padding(.vertical, 6)
        .padding(.horizontal, 12)
        .fixedSize()
        .glassEffect(.regular, in: .capsule)
    }

    private var backgroundSymbol: String {
        switch document.drawing.background {
        case .plain: "square"
        case .dots: "circle.grid.3x3"
        case .grid: "grid"
        }
    }

    private var background: Binding<CanvasBackground> {
        Binding {
            document.drawing.background
        } set: { newValue in
            var updated = document.drawing
            updated.background = newValue
            document.apply(updated, actionName: "Change Background", undoManager: undoManager)
        }
    }
}

private struct PaletteButton: View {
    let symbol: String
    let help: String
    let ink: Color
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(isSelected ? Color.accentColor : ink)
                .frame(width: 32, height: 30)
                .background(
                    RoundedRectangle(cornerRadius: 9)
                        .fill(isSelected ? Color.accentColor.opacity(0.15) : .clear)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
    }
}

private struct SwatchButton: View {
    let color: RGBA
    let ink: Color
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Circle()
                .fill(Color(cgColor: color.cgColor))
                .frame(width: 20, height: 20)
                .overlay(Circle().strokeBorder(ink.opacity(0.15), lineWidth: 1))
                .padding(3)
                .overlay(Circle().strokeBorder(isSelected ? ink.opacity(0.7) : .clear, lineWidth: 2))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
    }
}

private struct CustomColorButton: View {
    let ink: Color
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Circle()
                .fill(AngularGradient(colors: [.red, .yellow, .green, .cyan, .blue, .purple, .red], center: .center))
                .frame(width: 20, height: 20)
                .overlay(Image(systemName: "plus").font(.system(size: 9, weight: .bold)).foregroundStyle(.white))
                .padding(3)
                .overlay(Circle().strokeBorder(isSelected ? ink.opacity(0.7) : .clear, lineWidth: 2))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
    }
}

/// Bridges the shared NSColorPanel to the current tool color.
@MainActor
final class ColorPanelController: NSObject {
    static let shared = ColorPanelController()

    func show() {
        let panel = NSColorPanel.shared
        panel.showsAlpha = false
        panel.color = NSColor(cgColor: ToolState.shared.color.cgColor) ?? .black
        panel.setTarget(self)
        panel.setAction(#selector(colorChanged(_:)))
        panel.orderFront(nil)
    }

    @objc private func colorChanged(_ sender: NSColorPanel) {
        guard let c = sender.color.usingColorSpace(.sRGB) else { return }
        let tools = ToolState.shared
        tools.color = RGBA(c.redComponent, c.greenComponent, c.blueComponent)
        if tools.tool == .eraser { tools.tool = .pen }
    }
}
