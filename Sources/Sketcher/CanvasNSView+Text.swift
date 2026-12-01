import AppKit
import SketcherCore

/// The inline text editor: a real `NSTextView` sitting on the canvas at the item's place and zoom,
/// so typing, dictation (Globe key, or Edit ▸ Start Dictation), spell checking and input methods
/// all work as anywhere else on the Mac.
final class CanvasTextView: NSTextView {
    /// Called for Esc and ⌘Return: done typing.
    var onFinish: (() -> Void)?

    override func keyDown(with event: NSEvent) {
        let flags = event.modifierFlags.intersection([.command, .control, .option, .shift])
        let isReturn = event.keyCode == 36 || event.keyCode == 76
        // Esc normally offers word completions in a text view; here it finishes, like ⌘Return.
        // While an input method is composing, Esc and Return belong to it.
        if !hasMarkedText(), event.keyCode == 53 || (isReturn && flags == .command) {
            onFinish?()
            return
        }
        super.keyDown(with: event)
    }
}

/// An open text editor: the item as it will be saved, and whether it is new.
@MainActor
struct TextSession {
    var item: TextItem
    let isNew: Bool
    let view: CanvasTextView
    /// Typing undo stays inside the text view; the board gets one undo step when editing ends.
    let undoManager = UndoManager()
}

extension CanvasNSView: NSTextViewDelegate {
    /// The open inline editor, if any.
    var textEditor: NSTextView? { textSession?.view }

    var selectedTextItems: [TextItem] {
        drawing.texts.filter { selection.contains($0.id) }
    }

    /// The selection if it is exactly one text item.
    var singleSelectedText: TextItem? {
        guard selection.count == 1, let id = selection.first else { return nil }
        return drawing.texts.first { $0.id == id }
    }

    // MARK: Starting

    /// A click with the text tool: edit the text under the pointer, or start a new one there.
    func textMouseDown(at p: CGPoint) {
        if let id = HitTest.textItem(at: p, in: visibleTexts, slack: 4 / viewport.scale),
           let item = drawing.texts.first(where: { $0.id == id }) {
            beginTextEditing(item, isNew: false, caretAt: p)
            return
        }
        let fontSize = Double(screenWidth / viewport.scale)
        let line = TextRenderer.layoutSize(text: "", fontSize: fontSize, style: textStyle).height
        // Center the first line on the click, so the caret appears where you clicked.
        let origin = CGPoint(x: p.x, y: p.y - line / 2)
        let item = TextItem(text: "", origin: origin, fontSize: fontSize, color: color, swatch: swatch, style: textStyle)
        beginTextEditing(item, isNew: true, caretAt: nil)
    }

    /// Edits the one selected text item (Return, double-click, or Edit ▸ Edit Text).
    @objc func editText(_ sender: Any?) {
        guard let item = singleSelectedText, showsText else { return NSSound.beep() }
        beginTextEditing(item, isNew: false, caretAt: nil)
    }

    /// Opens the inline editor for `item`. The caret goes to `caretAt` (canvas coordinates), or the end.
    func beginTextEditing(_ item: TextItem, isNew: Bool, caretAt point: CGPoint?) {
        commitTextEditing()
        cancelSelectionGesture()
        selection = []

        let view = CanvasTextView(frame: .zero)
        view.isRichText = false
        view.importsGraphics = false
        view.allowsUndo = true
        view.drawsBackground = false
        view.focusRingType = .none
        view.textContainerInset = .zero
        view.isHorizontallyResizable = false
        view.isVerticallyResizable = false
        if let container = view.textContainer {
            container.lineFragmentPadding = 0
            container.widthTracksTextView = false
            container.heightTracksTextView = false
            container.containerSize = CGSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        }
        view.string = item.text
        view.delegate = self
        view.onFinish = { [weak self] in self?.commitTextEditing() }
        textSession = TextSession(item: item, isNew: isNew, view: view)
        layoutTextEditor()
        addSubview(view)
        // The selection bar floats above everything else.
        if let bar = selectionBar { addSubview(bar, positioned: .above, relativeTo: view) }

        window?.makeFirstResponder(view)
        var caret = (item.text as NSString).length
        if let point {
            caret = view.characterIndexForInsertion(at: convert(viewport.toView(point), to: view))
        }
        view.setSelectedRange(NSRange(location: caret, length: 0))
        invalidate(canvasRect: item.bounds)
    }

    // MARK: Keeping the editor in place

    /// Sizes and styles the text view for the item at the current zoom and theme.
    ///
    /// The text is laid out at the item's own (canvas) font size and the view is zoomed through its
    /// bounds, exactly like the canvas draws it. Laying out at the zoomed size instead would shift
    /// the glyphs a little, since the system font's spacing depends on its point size.
    func layoutTextEditor() {
        guard let session = textSession else { return }
        let view = session.view
        let fontSize = session.item.fontSize
        let style = session.item.style
        let font = TextRenderer.font(size: fontSize, style: style)
        let color = NSColor(cgColor: theme.color(for: session.item).cgColor) ?? .textColor
        if view.font != font { view.font = font }
        view.textColor = color
        view.insertionPointColor = color
        view.typingAttributes = [.font: font, .foregroundColor: color]
        let size = TextRenderer.layoutSize(text: view.string, fontSize: fontSize, style: style)
        // Room for the caret (and the next character) past the end of the longest line.
        let canvasSize = CGSize(width: size.width + CGFloat(fontSize), height: size.height)
        let scale = viewport.scale
        view.frame = CGRect(origin: viewport.toView(session.item.origin),
                            size: CGSize(width: canvasSize.width * scale, height: canvasSize.height * scale))
        view.bounds = CGRect(origin: .zero, size: canvasSize)
        view.needsDisplay = true
    }

    func textDidChange(_ notification: Notification) {
        guard let session = textSession, notification.object as? NSTextView === session.view else { return }
        textSession?.item.text = session.view.string
        layoutTextEditor()
    }

    /// Clicking elsewhere (or anything else taking focus) finishes the text.
    func textDidEndEditing(_ notification: Notification) {
        guard let session = textSession, notification.object as? NSTextView === session.view else { return }
        commitTextEditing()
    }

    func undoManager(for view: NSTextView) -> UndoManager? {
        textSession?.view === view ? textSession?.undoManager : nil
    }

    func textView(_ textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        // Esc reaches us as cancelOperation: or complete:, depending on the key bindings.
        if selector == #selector(cancelOperation(_:)) || selector == #selector(NSTextView.complete(_:)) {
            commitTextEditing()
            return true
        }
        return false
    }

    /// Picking a swatch in the palette while typing recolors the text.
    func textSwatchChanged() {
        guard textSession != nil else { return }
        textSession?.item.color = color
        textSession?.item.swatch = swatch
        layoutTextEditor()
    }

    /// Picking a size in the palette while typing resizes the text.
    func textSizeChanged() {
        guard tool == .text, textSession != nil else { return }
        textSession?.item.fontSize = Double(screenWidth / viewport.scale)
        layoutTextEditor()
    }

    /// Applies the font picked in the strip (with the text tool) or Tools ▸ Font (`ToolState.textStyle`)
    /// to the text being typed, or else to the selected text. New text uses it either way.
    @objc func applyTextStyle(_ sender: Any?) {
        let style = ToolState.shared.textStyle
        if textSession != nil {
            textSession?.item.style = style
            layoutTextEditor()
            return
        }
        let ids = Set(selectedTextItems.map(\.id))
        guard !ids.isEmpty else { return }
        let updated = drawing.settingTextStyle(ids, to: style)
        guard updated != drawing else { return }
        drawing = updated
        onChange?(updated, "Change Font")
        updateSelectionBar()
    }

    /// The board changed under the editor (undo, another window): drop an editor whose item is gone.
    func textDrawingChanged() {
        guard let session = textSession, !session.isNew,
              !drawing.texts.contains(where: { $0.id == session.item.id })
        else { return }
        endTextEditing(commit: false)
    }

    // MARK: Finishing

    /// Saves the text being edited (one undo step) and closes the editor. Empty text removes the item.
    func commitTextEditing() {
        endTextEditing(commit: true)
    }

    private func endTextEditing(commit: Bool) {
        guard let session = textSession else { return }
        textSession = nil
        let view = session.view
        if window?.firstResponder === view { window?.makeFirstResponder(self) }
        view.removeFromSuperview()
        needsDisplay = true
        guard commit else { return }

        var item = session.item
        let text = view.string.trimmingCharacters(in: .whitespacesAndNewlines)
        let original = drawing.texts.first { $0.id == item.id }
        let updated: Drawing
        let actionName: String
        if text.isEmpty {
            guard original != nil else { return }
            updated = drawing.removing([item.id])
            actionName = "Delete Text"
        } else {
            item.text = text
            item.size = TextRenderer.layoutSize(text: text, fontSize: item.fontSize, style: item.style)
            if let original {
                guard original != item else { return reselect(item.id) }
                updated = drawing.replacingText(item)
                actionName = "Edit Text"
            } else {
                guard session.isNew else { return }
                updated = drawing.addingText(item)
                actionName = "Add Text"
            }
        }
        drawing = updated
        onChange?(updated, actionName)
        reselect(item.id)
    }

    /// After editing with the select tool, the item stays selected.
    private func reselect(_ id: UUID) {
        guard tool == .select, drawing.texts.contains(where: { $0.id == id }) else { return }
        selection = [id]
    }
}
