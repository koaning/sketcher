import SketcherCore
import SwiftUI

/// The floating, glassy tool strip on the left edge of the window.
/// Compact on purpose: colors sit in two columns so the strip stays short on wide-but-short screens.
struct ToolPalette: View {
    @ObservedObject var document: SketchDocument
    let theme: Theme
    @Environment(\.undoManager) private var undoManager
    private let tools = ToolState.shared

    /// Explicit foreground for icons; glass vibrancy can wash out `.primary`.
    private var ink: Color { theme.isDark ? Color(white: 0.95) : Color(white: 0.12) }

    private let columns = [GridItem(.fixed(20), spacing: 2), GridItem(.fixed(20), spacing: 2)]

    var body: some View {
        VStack(spacing: 6) {
            ForEach(Tool.allCases) { tool in
                PaletteButton(symbol: tool.symbol, help: tool.label, ink: ink, isSelected: tools.effectiveTool == tool) {
                    tools.tool = tool
                }
            }

            Divider().frame(width: 30)

            HStack(spacing: 0) {
                ForEach(0..<ToolState.penWidths.count, id: \.self) { index in
                    Button {
                        tools.widthIndex = index
                    } label: {
                        Circle()
                            .fill(ink)
                            .frame(width: 3 + CGFloat(index) * 2.5, height: 3 + CGFloat(index) * 2.5)
                            .frame(width: 14, height: 18)
                            .background(
                                RoundedRectangle(cornerRadius: 5)
                                    .fill(tools.widthIndex == index ? ink.opacity(0.14) : .clear)
                            )
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(["Thin", "Medium", "Thick"][index] + " ([ / ])")
                }
            }

            Divider().frame(width: 30)

            LazyVGrid(columns: columns, spacing: 2) {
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

                Menu {
                    Picker("Background", selection: background) {
                        Label("Plain", systemImage: "square").tag(CanvasBackground.plain)
                        Label("Dots", systemImage: "circle.grid.3x3").tag(CanvasBackground.dots)
                        Label("Grid", systemImage: "grid").tag(CanvasBackground.grid)
                    }
                    .pickerStyle(.inline)
                } label: {
                    Image(systemName: backgroundSymbol)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(ink)
                        .frame(width: 20, height: 20)
                        .contentShape(Rectangle())
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("Background")
            }

            Divider().frame(width: 30)

            HStack(spacing: 0) {
                PaletteButton(symbol: "arrow.uturn.backward", help: "Undo (⌘Z)", ink: ink, isSelected: false, size: 21) {
                    undoManager?.undo()
                }
                PaletteButton(symbol: "arrow.uturn.forward", help: "Redo (⇧⌘Z)", ink: ink, isSelected: false, size: 21) {
                    undoManager?.redo()
                }
            }
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 5)
        .fixedSize()
        .glassEffect(.regular, in: .rect(cornerRadius: 16))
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
    var size: CGFloat = 32
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: max(11, size * 0.42), weight: .medium))
                .foregroundStyle(isSelected ? Color.accentColor : ink)
                .frame(width: size, height: size * 0.85)
                .background(
                    RoundedRectangle(cornerRadius: 7)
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
                .frame(width: 14, height: 14)
                .overlay(Circle().strokeBorder(ink.opacity(0.15), lineWidth: 1))
                .padding(3)
                .overlay(Circle().strokeBorder(isSelected ? ink.opacity(0.7) : .clear, lineWidth: 1.5))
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
                .frame(width: 14, height: 14)
                .overlay(Image(systemName: "plus").font(.system(size: 7, weight: .bold)).foregroundStyle(.white))
                .padding(3)
                .overlay(Circle().strokeBorder(isSelected ? ink.opacity(0.7) : .clear, lineWidth: 1.5))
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
