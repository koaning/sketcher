import SwiftUI

/// The little glass capsule that floats above a selection.
struct SelectionBar: View {
    enum Action {
        case convert, edit, revert, copyLatex, delete
    }

    var canConvert: Bool
    var canEdit: Bool
    var canRevert: Bool
    var canCopyLatex: Bool
    var isDark: Bool
    var perform: (Action) -> Void

    private var ink: Color { isDark ? Color(white: 0.95) : Color(white: 0.12) }

    var body: some View {
        HStack(spacing: 2) {
            if canConvert {
                button("Convert to LaTeX (⌘L)", action: .convert) {
                    HStack(spacing: 4) {
                        Image(systemName: "function")
                        Text("LaTeX").font(.system(size: 11, weight: .semibold))
                    }
                }
            }
            if canEdit {
                button("Edit LaTeX (Return)", action: .edit) { Image(systemName: "pencil") }
            }
            if canRevert {
                button("Revert to Ink", action: .revert) { Image(systemName: "scribble") }
            }
            if canCopyLatex {
                button("Copy LaTeX", action: .copyLatex) { Image(systemName: "doc.on.doc") }
            }
            button("Delete (⌫)", action: .delete) { Image(systemName: "trash") }
        }
        .font(.system(size: 12, weight: .medium))
        .foregroundStyle(ink)
        .padding(.horizontal, 5)
        .padding(.vertical, 3)
        .fixedSize()
        .glassEffect(.regular, in: .capsule)
        .environment(\.colorScheme, isDark ? .dark : .light)
    }

    private func button(_ help: String, action: Action, @ViewBuilder label: () -> some View) -> some View {
        Button { perform(action) } label: {
            label()
                .padding(.horizontal, 6)
                .frame(minWidth: 26, minHeight: 24)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
    }
}
