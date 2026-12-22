import SketcherCore
import SwiftUI

/// The floating, glassy tool strip on the left edge of the window.
/// A single thin column: everything is one control wide.
struct ToolPalette: View {
    @ObservedObject var document: SketchDocument
    let theme: Theme
    @Environment(\.undoManager) private var undoManager
    @AppStorage(AppearanceSetting.storageKey) private var appearance = AppearanceSetting.system
    private let tools = ToolState.shared

    /// Explicit foreground for icons; glass vibrancy can wash out `.primary`.
    private var ink: Color { theme.isDark ? Color(white: 0.95) : Color(white: 0.12) }

    /// Width of every control in the strip.
    private let cell: CGFloat = 26

    var body: some View {
        VStack(spacing: 5) {
            VStack(spacing: 2) {
                ForEach(Tool.allCases) { tool in
                    let isSelected = tools.effectiveTool == tool
                    PaletteButton(
                        symbol: tool.symbol, help: tool.label, ink: ink,
                        isSelected: isSelected, width: cell, height: 24,
                        glyph: tool == .marker ? AnyView(
                            HighlighterGlyph(ink: isSelected ? .accentColor : ink)
                                .frame(width: 19, height: 19)
                        ) : nil
                    ) {
                        tools.tool = tool
                    }
                }
            }

            divider

            VStack(spacing: 0) {
                ForEach(0..<ToolState.penWidths.count, id: \.self) { index in
                    Button {
                        tools.widthIndex = index
                    } label: {
                        Circle()
                            .fill(ink)
                            .frame(width: 3 + CGFloat(index) * 2.5, height: 3 + CGFloat(index) * 2.5)
                            .frame(width: cell - 6, height: 16)
                            .background(
                                RoundedRectangle(cornerRadius: 5)
                                    .fill(tools.widthIndex == index ? ink.opacity(0.14) : .clear)
                            )
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help((tools.tool == .text ? ["Small", "Medium", "Large"] : ["Thin", "Medium", "Thick"])[index]
                          + " ([ / ])")
                }
                if tools.tool == .text {
                    fontMenu
                }
            }

            divider

            VStack(spacing: 0) {
                ForEach(Array(theme.palette.prefix(ToolState.swatchCount).enumerated()), id: \.offset) { index, swatch in
                    SwatchButton(color: swatch, ink: ink, isSelected: tools.swatch == index) {
                        tools.selectSwatch(index)
                    }
                    .help("Color \(index + 1)")
                }
            }

            divider

            VStack(spacing: 0) {
                widgetMenu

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
                        .frame(width: cell, height: 20)
                        .contentShape(Rectangle())
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("Background")

                PaletteButton(
                    symbol: theme.isDark ? "sun.max" : "moon",
                    help: theme.isDark ? "Light board" : "Dark board",
                    ink: ink, isSelected: false, width: cell, height: 20
                ) {
                    appearance = theme.isDark ? .light : .dark
                }
                PaletteButton(symbol: "arrow.uturn.backward", help: "Undo (⌘Z)", ink: ink,
                              isSelected: false, width: cell, height: 20) {
                    undoManager?.undo()
                }
                PaletteButton(symbol: "arrow.uturn.forward", help: "Redo (⇧⌘Z)", ink: ink,
                              isSelected: false, width: cell, height: 20) {
                    undoManager?.redo()
                }
            }
        }
        .padding(.vertical, 7)
        .padding(.horizontal, 4)
        .fixedSize()
        .glassEffect(.regular, in: .capsule)
    }

    /// Font for text: "Ag" in the current font, with a menu of the built-in styles.
    private var fontMenu: some View {
        Menu {
            Picker("Font", selection: Binding(get: { tools.textStyle }, set: { tools.selectTextStyle($0) })) {
                ForEach(TextStyle.allCases, id: \.self) { style in
                    Text(style.title).tag(style)
                }
            }
            .pickerStyle(.inline)
        } label: {
            Text("Ag")
                .font(tools.textStyle.previewFont(size: 12))
                .foregroundStyle(ink)
                .frame(width: cell, height: 20)
                .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Font: \(tools.textStyle.title)")
    }

    /// Inserts a widget (chart axes) under the pointer or in the middle of the board.
    private var widgetMenu: some View {
        Menu {
            Button("Chart Axes (⇧⌘A)", systemImage: "chart.xyaxis.line") {
                NSApp.sendAction(#selector(CanvasNSView.insertChartAxes(_:)), to: nil, from: nil)
            }
            Button("Four-Quadrant Axes (⌥⇧⌘A)", systemImage: "plus") {
                NSApp.sendAction(#selector(CanvasNSView.insertChartQuadrants(_:)), to: nil, from: nil)
            }
        } label: {
            Image(systemName: "chart.xyaxis.line")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(ink)
                .frame(width: cell, height: 20)
                .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Insert chart axes")
    }

    private var divider: some View {
        Divider().frame(width: cell - 8)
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
    let width: CGFloat
    let height: CGFloat
    /// Custom artwork used instead of the SF Symbol.
    var glyph: AnyView?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Group {
                if let glyph {
                    glyph
                } else {
                    Image(systemName: symbol)
                        .font(.system(size: max(11, height * 0.5), weight: .medium))
                        .foregroundStyle(isSelected ? Color.accentColor : ink)
                }
            }
                .frame(width: width, height: height)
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

/// A chisel-tip highlighter, drawn on a 24×24 grid.
/// (SF Symbols' "highlighter" reads more like a pencil at this size.)
struct HighlighterGlyph: View {
    let ink: Color

    var body: some View {
        Canvas { ctx, size in
            let s = min(size.width, size.height) / 24
            ctx.scaleBy(x: s, y: s)

            // The marker, tilted with its tip down-left.
            var pen = ctx
            // Pivot chosen so the tilted marker sits centered in the 24×24 grid.
            pen.translateBy(x: 12.5, y: 12.5)
            pen.rotate(by: .degrees(40))
            pen.translateBy(x: -12, y: -9)

            // Barrel.
            pen.stroke(Path(roundedRect: CGRect(x: 8.25, y: 1.5, width: 7.5, height: 9), cornerRadius: 2),
                       with: .color(ink), lineWidth: 1.6)
            // Collar.
            pen.fill(Path(CGRect(x: 8.25, y: 10.5, width: 7.5, height: 2.2)), with: .color(ink))
            // Chisel tip: flat cut, slanted face.
            var tip = Path()
            tip.move(to: CGPoint(x: 9.5, y: 12.5))
            tip.addLine(to: CGPoint(x: 14.5, y: 12.5))
            tip.addLine(to: CGPoint(x: 14.5, y: 15.2))
            tip.addLine(to: CGPoint(x: 9.5, y: 18))
            tip.closeSubpath()
            pen.fill(tip, with: .color(ink))
        }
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
