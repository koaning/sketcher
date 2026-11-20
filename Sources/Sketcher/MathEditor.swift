import SketcherCore
import SwiftUI

/// Popover for fixing up recognized LaTeX, with a live preview.
struct MathEditor: View {
    @State var latex: String
    let fontSize: Double
    let color: RGBA
    let theme: Theme
    let onCommit: (String) -> Void
    let onCancel: () -> Void

    init(latex: String, fontSize: Double, color: RGBA, theme: Theme,
         onCommit: @escaping (String) -> Void, onCancel: @escaping () -> Void) {
        _latex = State(initialValue: latex)
        self.fontSize = fontSize
        self.color = color
        self.theme = theme
        self.onCommit = onCommit
        self.onCancel = onCancel
    }

    private var preview: CGImage? {
        let size = MathRenderer.size(latex: latex, fontSize: 28)
        guard let size else { return nil }
        let item = MathItem(latex: latex, origin: .zero, fontSize: 28, size: size, color: color, swatch: nil)
        return Renderer.image(for: Drawing(math: [item]), theme: theme, scale: 2, padding: 10)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Group {
                if let preview {
                    Image(decorative: preview, scale: 2)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: 380, maxHeight: 140)
                } else {
                    Label("Can't typeset this yet", systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 56)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color(cgColor: theme.paper.cgColor)))

            TextEditor(text: $latex)
                .font(.system(.body, design: .monospaced))
                .frame(width: 380, height: 84)
                .scrollContentBackground(.hidden)
                .padding(4)
                .background(RoundedRectangle(cornerRadius: 6).fill(.background.secondary))

            HStack {
                Button("Cancel", role: .cancel) { onCancel() }
                    .keyboardShortcut(.cancelAction)
                Spacer()
                Button("Done") { onCommit(latex) }
                    .keyboardShortcut(.return, modifiers: .command)
                    .buttonStyle(.borderedProminent)
            }
        }
        .padding(14)
    }
}
