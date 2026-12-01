import AppKit
import SwiftUI
import Testing
@testable import Sketcher
@testable import SketcherCore

/// Typing text with the T tool and editing it afterwards, driven through the real canvas.
@MainActor
@Suite(.serialized) struct TextEditingTests {
    typealias Harness = CanvasInteractionTests.Harness

    private func setUp() -> Harness {
        let tools = ToolState.shared
        tools.tool = .text; tools.selectSwatch(2); tools.widthIndex = 1; tools.textStyle = .sans
        tools.showsInk = true; tools.showsMath = true; tools.showsText = true
        let h = Harness()
        h.settle()
        return h
    }

    private func tearDown() {
        let tools = ToolState.shared
        tools.tool = .pen; tools.selectSwatch(0); tools.showsText = true; tools.textStyle = .sans
    }

    private func click(_ h: Harness, at p: CGPoint, count: Int = 1) {
        let windowPoint = h.canvas.convert(p, to: nil)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let event = NSEvent.mouseEvent(
                with: type, location: windowPoint, modifierFlags: [], timestamp: 0,
                windowNumber: h.window.windowNumber, context: nil, eventNumber: 0, clickCount: count, pressure: 1)!
            if type == .leftMouseDown { h.canvas.mouseDown(with: event) } else { h.canvas.mouseUp(with: event) }
        }
        h.settle()
    }

    private func press(_ view: NSView, _ chars: String, keyCode: UInt16, flags: NSEvent.ModifierFlags = []) {
        let event = NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: view.window!.windowNumber,
            context: nil, characters: chars, charactersIgnoringModifiers: chars, isARepeat: false, keyCode: keyCode)!
        view.keyDown(with: event)
    }

    /// Types `text` into a new text box at `p` and presses Esc.
    @discardableResult
    private func type(_ text: String, in h: Harness, at p: CGPoint) throws -> TextItem {
        click(h, at: p)
        let editor = try #require(h.canvas.textEditor)
        editor.insertText(text, replacementRange: editor.selectedRange())
        press(editor, "\u{1b}", keyCode: 53)
        h.settle()
        #expect(h.canvas.textEditor == nil)
        return try #require(h.document.drawing.texts.last)
    }

    @Test func clickingWithTheTextToolTypesText() throws {
        let h = setUp()
        defer { tearDown() }
        let p = CGPoint(x: 300, y: 200)
        click(h, at: p)
        let editor = try #require(h.canvas.textEditor)
        #expect(h.window.firstResponder === editor)
        // Typing undo lives in the editor, not the document.
        #expect(editor.undoManager !== h.window.undoManager)

        editor.insertText("Hello", replacementRange: editor.selectedRange())
        editor.insertText("\n", replacementRange: editor.selectedRange())
        editor.insertText("world", replacementRange: editor.selectedRange())
        // Nothing is saved until editing ends.
        #expect(h.document.drawing.texts.isEmpty)
        press(editor, "\r", keyCode: 36, flags: .command)
        h.settle()

        let item = try #require(h.document.drawing.texts.first)
        #expect(h.document.drawing.texts.count == 1)
        #expect(item.text == "Hello\nworld")
        #expect(item.swatch == 2 && item.color == Theme.lightPalette[2])
        #expect(abs(item.fontSize - Double(ToolState.textSizes[1] / h.canvas.viewport.scale)) < 0.001)
        // The first line is centered on the click.
        let canvasPoint = h.canvas.viewport.toCanvas(p)
        #expect(abs(item.origin.x - canvasPoint.x) < 0.001)
        #expect(item.bounds.minY < canvasPoint.y && canvasPoint.y < item.bounds.minY + item.bounds.height / 2)
        #expect(item.size == TextRenderer.layoutSize(text: item.text, fontSize: item.fontSize))
        #expect(h.window.firstResponder === h.canvas)
        if let path = ProcessInfo.processInfo.environment["SKETCHER_SNAPSHOT"] {
            try h.snapshot(to: path.replacingOccurrences(of: ".png", with: "-text.png"))
        }
    }

    @Test func emptyTextAddsNothing() throws {
        let h = setUp()
        defer { tearDown() }
        click(h, at: CGPoint(x: 300, y: 200))
        #expect(h.canvas.textEditor != nil)
        // Clicking elsewhere finishes the (empty) text and doesn't start another one.
        click(h, at: CGPoint(x: 600, y: 400))
        #expect(h.canvas.textEditor == nil)
        #expect(h.document.drawing.texts.isEmpty)
    }

    @Test func clickingExistingTextEditsIt() throws {
        let h = setUp()
        defer { tearDown() }
        let item = try type("Hello", in: h, at: CGPoint(x: 300, y: 200))

        // With the text tool, clicking on the text reopens it with the caret where you clicked.
        let end = h.canvas.viewport.toView(CGPoint(x: item.bounds.maxX - 1, y: item.bounds.midY))
        click(h, at: end)
        let editor = try #require(h.canvas.textEditor)
        #expect(editor.string == "Hello")
        #expect(editor.selectedRange().location == 5)
        editor.insertText(" there", replacementRange: editor.selectedRange())
        press(editor, "\u{1b}", keyCode: 53)
        h.settle()

        let edited = try #require(h.document.drawing.texts.first)
        #expect(h.document.drawing.texts.count == 1)
        #expect(edited.id == item.id && edited.origin == item.origin)
        #expect(edited.text == "Hello there" && edited.size.width > item.size.width)
    }

    @Test func doubleClickWithSelectEditsAndDeletingAllTextRemovesIt() throws {
        let h = setUp()
        defer { tearDown() }
        let item = try type("Remove me", in: h, at: CGPoint(x: 300, y: 200))
        ToolState.shared.tool = .select
        h.settle()

        let center = h.canvas.viewport.toView(CGPoint(x: item.bounds.midX, y: item.bounds.midY))
        click(h, at: center)
        #expect(h.canvas.selection == [item.id])
        click(h, at: center, count: 2)
        let editor = try #require(h.canvas.textEditor)
        editor.selectAll(nil)
        editor.insertText("Kept", replacementRange: editor.selectedRange())
        press(editor, "\u{1b}", keyCode: 53)
        h.settle()
        #expect(h.document.drawing.texts.first?.text == "Kept")
        // The item stays selected after editing with the select tool.
        #expect(h.canvas.selection == [item.id])

        h.canvas.editText(nil)
        let again = try #require(h.canvas.textEditor)
        again.selectAll(nil)
        again.delete(nil)
        press(again, "\u{1b}", keyCode: 53)
        h.settle()
        #expect(h.document.drawing.texts.isEmpty)
    }

    @Test func resizeHandleScalesText() throws {
        let h = setUp()
        defer { tearDown() }
        let item = try type("Big", in: h, at: CGPoint(x: 300, y: 200))
        ToolState.shared.tool = .select
        h.settle()
        h.stroke(SelectionTests.lasso(around: h.canvas.viewport.toView(item.bounds)))
        #expect(h.canvas.selection == [item.id])

        let handle = try #require(h.canvas.resizeHandleCenter)
        let target = CGPoint(x: handle.x + item.bounds.width * h.canvas.viewport.scale,
                             y: handle.y + item.bounds.height * h.canvas.viewport.scale)
        h.stroke(CanvasInteractionTests.line(handle, target, n: 8, wobble: 0))
        let scaled = try #require(h.document.drawing.texts.first)
        #expect(scaled.fontSize > item.fontSize * 1.8 && scaled.fontSize < item.fontSize * 2.2)
        #expect(scaled.origin == item.origin)
    }

    @Test func eraserAndHiddenLayer() throws {
        let h = setUp()
        defer { tearDown() }
        let item = try type("Hidden", in: h, at: CGPoint(x: 300, y: 200))
        ToolState.shared.tool = .select
        h.settle()
        h.canvas.selectAll(nil)
        #expect(h.canvas.selection == [item.id])

        // A hidden text layer can't stay selected or be erased.
        ToolState.shared.showsText = false
        h.settle()
        #expect(h.canvas.selection.isEmpty)
        ToolState.shared.tool = .eraser
        h.settle()
        let c = h.canvas.viewport.toView(CGPoint(x: item.bounds.midX, y: item.bounds.midY))
        h.stroke(CanvasInteractionTests.line(CGPoint(x: c.x, y: c.y - 60), CGPoint(x: c.x, y: c.y + 60), wobble: 0))
        #expect(h.document.drawing.texts.count == 1)

        ToolState.shared.showsText = true
        h.settle()
        h.stroke(CanvasInteractionTests.line(CGPoint(x: c.x, y: c.y - 60), CGPoint(x: c.x, y: c.y + 60), wobble: 0))
        #expect(h.document.drawing.texts.isEmpty)
    }

    @Test func pickingASwatchWhileTypingRecolorsTheText() throws {
        let h = setUp()
        defer { tearDown() }
        click(h, at: CGPoint(x: 300, y: 200))
        let editor = try #require(h.canvas.textEditor)
        editor.insertText("Red", replacementRange: editor.selectedRange())
        ToolState.shared.selectSwatch(3)
        h.settle()
        #expect(h.canvas.textEditor === editor) // still typing
        press(editor, "\u{1b}", keyCode: 53)
        h.settle()
        #expect(h.document.drawing.texts.first?.swatch == 3)
    }

    @Test func pickingAFontChangesTypedSelectedAndNewText() throws {
        let h = setUp()
        defer { tearDown() }
        let tools = ToolState.shared

        // New text uses the current font.
        tools.textStyle = .serif
        h.settle()
        let serif = try type("Serif", in: h, at: CGPoint(x: 300, y: 200))
        #expect(serif.style == .serif)
        #expect(serif.size == TextRenderer.layoutSize(text: "Serif", fontSize: serif.fontSize, style: .serif))

        // While typing, the pick reaches the canvas through the editor's responder chain.
        click(h, at: CGPoint(x: 300, y: 400))
        let editor = try #require(h.canvas.textEditor)
        editor.insertText("Code", replacementRange: editor.selectedRange())
        tools.textStyle = .mono
        #expect(editor.tryToPerform(#selector(CanvasNSView.applyTextStyle(_:)), with: nil))
        #expect(editor.font == TextRenderer.font(size: Double(ToolState.textSizes[1] / h.canvas.viewport.scale), style: .mono))
        press(editor, "\u{1b}", keyCode: 53)
        h.settle()
        #expect(h.document.drawing.texts.last?.style == .mono)

        // With the select tool (Tools ▸ Font), it changes the selected text.
        tools.tool = .select
        h.settle()
        h.canvas.selection = [serif.id]
        tools.textStyle = .rounded
        h.canvas.applyTextStyle(nil)
        h.settle()
        let rounded = try #require(h.document.drawing.texts.first { $0.id == serif.id })
        #expect(rounded.style == .rounded && rounded.origin == serif.origin)
        #expect(h.document.drawing.texts.last?.style == .mono) // unselected text keeps its font
        if let path = ProcessInfo.processInfo.environment["SKETCHER_SNAPSHOT"] {
            h.canvas.selection = []
            tools.tool = .text
            h.settle()
            try h.snapshot(to: path.replacingOccurrences(of: ".png", with: "-fonts.png"))
        }
    }
}
