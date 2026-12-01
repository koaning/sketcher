import SwiftUI

/// The little glass capsule that floats above a selection.
struct SelectionBar: View {
    enum Action {
        case convert, edit, revert, copyLatex, crop, rotate, delete
        case resetCrop, cancelCrop, commitCrop
    }

    var canConvert: Bool
    var canEdit: Bool
    /// The edit button opens the text editor rather than the LaTeX one.
    var editsText = false
    var canRevert: Bool
    var canCopyLatex: Bool
    var canCrop = false
    var canRotate = false
    /// Cropping an image: the bar only offers Reset, Cancel and Done.
    var isCropping = false
    var isDark: Bool
    var perform: (Action) -> Void

    private var ink: Color { isDark ? Color(white: 0.95) : Color(white: 0.12) }

    var body: some View {
        HStack(spacing: 2) {
            if isCropping {
                button("Reset Crop", action: .resetCrop) { Image(systemName: "arrow.counterclockwise") }
                button("Cancel (Esc)", action: .cancelCrop) { Image(systemName: "xmark") }
                button("Done (Return)", action: .commitCrop) {
                    HStack(spacing: 4) {
                        Image(systemName: "checkmark")
                        Text("Done").font(.system(size: 11, weight: .semibold))
                    }
                }
            } else {
                actions
            }
        }
        .font(.system(size: 12, weight: .medium))
        .foregroundStyle(ink)
        .padding(.horizontal, 5)
        .padding(.vertical, 3)
        .fixedSize()
        .glassEffect(.regular, in: .capsule)
        .environment(\.colorScheme, isDark ? .dark : .light)
    }

    @ViewBuilder private var actions: some View {
        if canConvert {
            button("Convert to LaTeX (⌘L)", action: .convert) {
                HStack(spacing: 4) {
                    Image(systemName: "function")
                    Text("LaTeX").font(.system(size: 11, weight: .semibold))
                }
            }
        }
        if canEdit {
            button(editsText ? "Edit Text (Return)" : "Edit LaTeX (Return)", action: .edit) { Image(systemName: "pencil") }
        }
        if canRevert {
            button("Revert to Ink", action: .revert) { Image(systemName: "scribble") }
        }
        if canCopyLatex {
            button("Copy LaTeX", action: .copyLatex) { Image(systemName: "doc.on.doc") }
        }
        if canCrop {
            button("Crop (Return)", action: .crop) { Image(systemName: "crop") }
        }
        if canRotate {
            button("Rotate Right (⌘])", action: .rotate) { Image(systemName: "rotate.right") }
        }
        button("Delete (⌫)", action: .delete) { Image(systemName: "trash") }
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
