import AppKit
import SwiftUI
import Testing
@testable import Sketcher
@testable import SketcherCore

private struct FakeRecognizer: LatexRecognizer {
    var result: Result<String, RecognizerError>
    var delay: Duration = .milliseconds(30)

    func latex(forPNG png: Data) async throws -> String {
        #expect(png.starts(with: [0x89, 0x50, 0x4E, 0x47]))
        try await Task.sleep(for: delay)
        return try result.get()
    }
}

/// Lasso, move, clipboard and Convert to LaTeX, driven through the real canvas.
@MainActor
@Suite(.serialized) struct SelectionTests {
    typealias Harness = CanvasInteractionTests.Harness

    static func lasso(around r: CGRect) -> [CGPoint] {
        CanvasInteractionTests.box(r.insetBy(dx: -20, dy: -20))
    }

    private func key(_ h: Harness, _ chars: String, keyCode: UInt16) {
        let event = NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: h.window.windowNumber,
            context: nil, characters: chars, charactersIgnoringModifiers: chars, isARepeat: false, keyCode: keyCode)!
        h.canvas.keyDown(with: event)
        h.settle()
    }

    private func waitUntil(_ condition: () -> Bool) async throws {
        for _ in 0..<200 where !condition() {
            try await Task.sleep(for: .milliseconds(10))
        }
    }

    /// Two scribbles: one on the left (to act on) and one on the right (to leave alone).
    private func setUp() -> (Harness, left: Stroke, right: Stroke) {
        let tools = ToolState.shared
        tools.tool = .pen; tools.selectSwatch(0); tools.showsInk = true; tools.showsMath = true
        let h = Harness()
        h.stroke(CanvasInteractionTests.line(CGPoint(x: 200, y: 200), CGPoint(x: 320, y: 230)))
        h.stroke(CanvasInteractionTests.line(CGPoint(x: 800, y: 400), CGPoint(x: 900, y: 420)))
        let strokes = h.document.drawing.strokes
        tools.tool = .select
        h.settle()
        return (h, strokes[0], strokes[1])
    }

    @Test func lassoMoveAndDelete() throws {
        let (h, left, right) = setUp()
        #expect(h.canvas.tool == .select)

        h.stroke(Self.lasso(around: CGRect(x: 200, y: 190, width: 120, height: 50)))
        #expect(h.canvas.selection == [left.id])
        #expect(h.document.drawing.strokes.count == 2) // the lasso is not ink
        #expect(h.canvas.selectionBar?.isHidden == false)

        // Drag from inside the selection.
        h.stroke(CanvasInteractionTests.line(CGPoint(x: 260, y: 215), CGPoint(x: 310, y: 245), n: 8, wobble: 0))
        let moved = try #require(h.document.drawing.strokes.first { $0.id == left.id })
        #expect(abs(moved.points[0].x - (left.points[0].x + 50)) < 0.001)
        #expect(abs(moved.points[0].y - (left.points[0].y + 30)) < 0.001)
        #expect(h.document.drawing.strokes.first { $0.id == right.id } == right)
        #expect(h.canvas.selection == [left.id])

        key(h, "\u{7f}", keyCode: 51) // Delete
        #expect(h.document.drawing.strokes.map(\.id) == [right.id])
        #expect(h.canvas.selection.isEmpty)
        ToolState.shared.tool = .pen
    }

    @Test func clickingEmptySpaceClearsSelection() {
        let (h, left, _) = setUp()
        h.stroke(Self.lasso(around: CGRect(x: 200, y: 190, width: 120, height: 50)))
        #expect(h.canvas.selection == [left.id])
        h.stroke([CGPoint(x: 600, y: 600)])
        #expect(h.canvas.selection.isEmpty)
        // Switching to a drawing tool drops the selection too.
        h.stroke(Self.lasso(around: CGRect(x: 200, y: 190, width: 120, height: 50)))
        ToolState.shared.tool = .pen
        h.settle()
        #expect(h.canvas.selection.isEmpty)
    }

    @Test func copyAndPasteMakesFreshCopies() {
        let (h, left, _) = setUp()
        h.stroke(Self.lasso(around: CGRect(x: 200, y: 190, width: 120, height: 50)))
        h.canvas.copy(nil)
        h.canvas.paste(nil)
        h.settle()
        let strokes = h.document.drawing.strokes
        #expect(strokes.count == 3)
        #expect(h.canvas.selection.count == 1 && !h.canvas.selection.contains(left.id))
        h.canvas.cut(nil)
        h.settle()
        #expect(h.document.drawing.strokes.count == 2)
        ToolState.shared.tool = .pen
    }

    @Test func hiddenInkCannotBeSelected() {
        let (h, _, _) = setUp()
        ToolState.shared.showsInk = false
        h.settle()
        h.stroke(Self.lasso(around: CGRect(x: 200, y: 190, width: 120, height: 50)))
        #expect(h.canvas.selection.isEmpty)
        ToolState.shared.showsInk = true
        ToolState.shared.tool = .pen
        h.settle()
    }

    @Test func convertToLatexAndBack() async throws {
        let (h, left, right) = setUp()
        h.canvas.recognizer = FakeRecognizer(result: .success(#"\frac{a}{b} + x^2"#))
        h.stroke(Self.lasso(around: CGRect(x: 200, y: 190, width: 120, height: 50)))
        h.canvas.convertToLatex(nil)
        #expect(h.canvas.pendingConversions.count == 1)
        #expect(h.canvas.selection.isEmpty)

        try await waitUntil { !h.document.drawing.math.isEmpty }
        h.settle()
        let drawing = h.document.drawing
        let item = try #require(drawing.math.first)
        #expect(item.latex == #"\frac{a}{b} + x^2"#)
        #expect(item.ink.map(\.id) == [left.id])
        #expect(drawing.strokes.map(\.id) == [right.id])
        #expect(h.canvas.selection == [item.id])
        #expect(h.canvas.pendingConversions.isEmpty)
        // Typeset roughly where the handwriting was.
        #expect(item.bounds.intersects(left.bounds))

        if let path = ProcessInfo.processInfo.environment["SKETCHER_SNAPSHOT"] {
            try h.snapshot(to: path.replacingOccurrences(of: ".png", with: "-math.png"))
        }

        // Revert to Ink brings the handwriting back, selected.
        h.canvas.perform(.revert)
        h.settle()
        #expect(h.document.drawing.math.isEmpty)
        #expect(Set(h.document.drawing.strokes.map(\.id)) == [left.id, right.id])
        #expect(h.canvas.selection == [left.id])
        ToolState.shared.tool = .pen
    }

    @Test func mathItemsCanBeGrabbedAndErased() async throws {
        let (h, _, _) = setUp()
        h.canvas.recognizer = FakeRecognizer(result: .success("y = mx + b"))
        h.stroke(Self.lasso(around: CGRect(x: 200, y: 190, width: 120, height: 50)))
        h.canvas.convertToLatex(nil)
        try await waitUntil { !h.document.drawing.math.isEmpty }
        h.settle()
        let item = try #require(h.document.drawing.math.first)

        // Click away, then drag the item directly.
        h.stroke([CGPoint(x: 600, y: 650)])
        #expect(h.canvas.selection.isEmpty)
        let grab = h.canvas.viewport.toView(CGPoint(x: item.bounds.midX, y: item.bounds.midY))
        h.stroke(CanvasInteractionTests.line(grab, CGPoint(x: grab.x + 40, y: grab.y), n: 6, wobble: 0))
        let moved = try #require(h.document.drawing.math.first)
        #expect(abs(moved.origin.x - (item.origin.x + 40)) < 0.001)
        #expect(abs(moved.ink[0].points[0].x - (item.ink[0].points[0].x + 40)) < 0.001)

        // The eraser takes math items too.
        ToolState.shared.tool = .eraser
        h.settle()
        let c = h.canvas.viewport.toView(CGPoint(x: moved.bounds.midX, y: moved.bounds.midY))
        h.stroke(CanvasInteractionTests.line(CGPoint(x: c.x, y: c.y - 60), CGPoint(x: c.x, y: c.y + 60), wobble: 0))
        #expect(h.document.drawing.math.isEmpty)
        ToolState.shared.tool = .pen
    }

    @Test func resizeHandleScalesMath() async throws {
        let (h, _, _) = setUp()
        h.canvas.recognizer = FakeRecognizer(result: .success(#"\frac{a}{b}"#))
        h.stroke(Self.lasso(around: CGRect(x: 200, y: 190, width: 120, height: 50)))
        h.canvas.convertToLatex(nil)
        try await waitUntil { !h.document.drawing.math.isEmpty }
        h.settle()
        let item = try #require(h.document.drawing.math.first)
        #expect(h.canvas.selection == [item.id])

        // Drag the corner handle out so the box doubles in size.
        let handle = try #require(h.canvas.resizeHandleCenter)
        let target = CGPoint(x: handle.x + item.bounds.width * h.canvas.viewport.scale,
                             y: handle.y + item.bounds.height * h.canvas.viewport.scale)
        h.stroke(CanvasInteractionTests.line(handle, target, n: 8, wobble: 0))
        let scaled = try #require(h.document.drawing.math.first)
        #expect(scaled.fontSize > item.fontSize * 1.8 && scaled.fontSize < item.fontSize * 2.2)
        #expect(scaled.origin == item.origin) // the top-left corner stays put
        #expect(abs(scaled.size.width / item.size.width - scaled.fontSize / item.fontSize) < 0.001)
        #expect(h.canvas.selection == [item.id])
        if let path = ProcessInfo.processInfo.environment["SKETCHER_SNAPSHOT"] {
            try h.snapshot(to: path.replacingOccurrences(of: ".png", with: "-scaled.png"))
        }
        ToolState.shared.tool = .pen
    }

    @Test func failedRecognitionLeavesInkAlone() async throws {
        let (h, _, _) = setUp()
        h.canvas.recognizer = FakeRecognizer(result: .failure(.notLoggedIn(.claudeCode)))
        h.stroke(Self.lasso(around: CGRect(x: 200, y: 190, width: 120, height: 50)))
        let before = h.document.drawing
        h.canvas.convertToLatex(nil)
        try await waitUntil { h.canvas.pendingConversions.isEmpty }
        h.settle()
        #expect(h.document.drawing == before)
        if let sheet = h.window.attachedSheet { h.window.endSheet(sheet) }
        ToolState.shared.tool = .pen
    }

    @Test func strokesErasedWhileRecognizingAreNotConverted() async throws {
        let (h, left, _) = setUp()
        h.canvas.recognizer = FakeRecognizer(result: .success("x"), delay: .milliseconds(200))
        h.stroke(Self.lasso(around: CGRect(x: 200, y: 190, width: 120, height: 50)))
        h.canvas.convertToLatex(nil)
        // Remove the source stroke before the answer arrives.
        h.document.drawing = h.document.drawing.removing([left.id])
        h.settle()
        try await waitUntil { h.canvas.pendingConversions.isEmpty }
        #expect(h.document.drawing.math.isEmpty)
        ToolState.shared.tool = .pen
    }
}

@Suite struct ClaudeOutputParsingTests {
    @Test func readsStructuredOutputFromStreamJSON() throws {
        let output = """
            {"type":"system","subtype":"init"}
            {"type":"assistant","message":{}}
            {"type":"result","subtype":"success","is_error":false,"result":"{\\"latex\\":\\"x^2\\"}","structured_output":{"latex":"\\\\int_0^1 x^2 \\\\, dx"}}
            {"type":"system","subtype":"session_state_changed","state":"idle"}
            """
        #expect(try ClaudeCLIRecognizer.parseOutput(Data(output.utf8)) == #"\int_0^1 x^2 \, dx"#)
    }

    @Test func fallsBackToTheTextResult() throws {
        let json = #"{"type":"result","is_error":false,"result":"{\"latex\":\"a+b\"}"}"#
        #expect(try ClaudeCLIRecognizer.parseOutput(Data(json.utf8)) == "a+b")
        let plain = #"{"type":"result","is_error":false,"result":"$$\\sqrt{2}$$"}"#
        #expect(try ClaudeCLIRecognizer.parseOutput(Data(plain.utf8)) == #"\sqrt{2}"#)
    }

    @Test func reportsErrors() {
        let error = #"{"type":"result","is_error":true,"result":"Not logged in · Please run /login"}"#
        #expect(throws: RecognizerError.self) { try ClaudeCLIRecognizer.parseOutput(Data(error.utf8)) }
        #expect(ClaudeCLIRecognizer.explain(.failed("Not logged in · Please run /login"), stderr: Data(), status: 1)
            == .notLoggedIn(.claudeCode))
        #expect(ClaudeCLIRecognizer.explain(.failed(""), stderr: Data("boom".utf8), status: 2) == .failed("boom"))
        let empty = #"{"type":"result","is_error":false,"structured_output":{"latex":"  "}}"#
        #expect(throws: RecognizerError.empty(.claudeCode)) { try ClaudeCLIRecognizer.parseOutput(Data(empty.utf8)) }
        #expect(throws: RecognizerError.self) { try ClaudeCLIRecognizer.parseOutput(Data("garbage".utf8)) }
    }

    @Test func cleansDelimiters() {
        #expect(LatexPrompt.clean("```latex\nx^2\n```") == "x^2")
        #expect(LatexPrompt.clean(#"\[ a = b \]"#) == "a = b")
        #expect(LatexPrompt.clean(#"$x$"#) == "x")
        #expect(LatexPrompt.clean(#"\begin{equation}E=mc^2\end{equation}"#) == "E=mc^2")
        #expect(LatexPrompt.clean(#"a^{2}"#) == "a^{2}")
    }
}

/// Calls the real `claude` CLI. Opt in with SKETCHER_LIVE_CLAUDE=1 (uses your Claude login).
@Suite struct LiveClaudeTests {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["SKETCHER_LIVE_CLAUDE"] != nil))
    func recognizesSyntheticHandwriting() async throws {
        let png = try #require(SampleHandwriting.png)
        let start = Date()
        let latex = try await RetryingRecognizer(backend: ClaudeCLIRecognizer()).latex(forPNG: png)
        print("Live recognition: \(latex) in \(String(format: "%.1f", Date().timeIntervalSince(start)))s")
        #expect(SampleHandwriting.matches(latex))
        #expect(MathRenderer.isValid(latex))
    }
}
