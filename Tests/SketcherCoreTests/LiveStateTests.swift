import CoreGraphics
import Foundation
import ImageIO
import Testing
@testable import SketcherCore

@Suite struct LiveStateTests {
    @Test func throttleWaitsForQuietButCapsTheWait() {
        let throttle = LiveStateThrottle(delayMilliseconds: 500)
        #expect(throttle.delay == 0.5)
        #expect(throttle.maxWait == 2)
        let start = Date(timeIntervalSinceReferenceDate: 0)
        // A lone change: write half a second later.
        #expect(throttle.fireDate(firstChange: start, lastChange: start) == start.addingTimeInterval(0.5))
        // Changes keep coming: still write within two seconds of the first one.
        let later = start.addingTimeInterval(1.9)
        #expect(throttle.fireDate(firstChange: start, lastChange: later) == start.addingTimeInterval(2))
        // A long delay stretches the cap with it; zero writes immediately.
        #expect(LiveStateThrottle(delayMilliseconds: 3000).maxWait == 12)
        #expect(LiveStateThrottle(delayMilliseconds: 0).fireDate(firstChange: start, lastChange: start) == start)
        #expect(LiveStateThrottle(delayMilliseconds: -5).delay == 0)
    }

    @Test func encodesReferencesOnly() throws {
        let a = UUID(), b = UUID()
        let state = LiveState(
            name: "ideas", board: "/tmp/ideas.sketcher", saved: true,
            visibleRect: CGRect(x: -10.4, y: 20.6, width: 1440.2, height: 900), zoom: 1.5,
            selection: [b, a], selectionBounds: CGRect(x: 1, y: 2, width: 3, height: 4), renderer: nil
        )
        let json = try #require(String(data: state.encoded(), encoding: .utf8))
        #expect(json.contains(#""board" : "/tmp/ideas.sketcher""#))
        #expect(json.contains(#""x" : -10"#) && json.contains(#""y" : 21"#))
        #expect(state.selection == [a, b].sorted { $0.uuidString < $1.uuidString })

        let decoded = try LiveState.decode(state.encoded())
        #expect(decoded.selection == state.selection)
        #expect(decoded.visibleRect.cgRect == CGRect(x: -10, y: 21, width: 1440, height: 900))

        var later = state
        later.updatedAt = state.updatedAt.addingTimeInterval(5)
        #expect(later.sameContent(as: state))
        later.selection = []
        #expect(!later.sameContent(as: state))
    }

    @Test func noSelectionHasNoBounds() {
        let state = LiveState(
            name: "x", board: nil, saved: false, visibleRect: .zero, zoom: 1, selection: [],
            selectionBounds: .null, renderer: nil
        )
        #expect(state.selectionBounds == nil)
    }
}

@Suite struct RenderCommandTests {
    static func line(_ from: CGPoint, _ to: CGPoint) -> Stroke {
        Stroke(tool: .pen, color: RGBA(0, 0, 0), width: 4, points: (0...10).map {
            let t = CGFloat($0) / 10
            return CGPoint(x: from.x + (to.x - from.x) * t, y: from.y + (to.y - from.y) * t)
        })
    }

    static let left = line(CGPoint(x: 0, y: 0), CGPoint(x: 100, y: 50))
    static let right = line(CGPoint(x: 500, y: 0), CGPoint(x: 600, y: 50))
    static let board = Drawing(strokes: [left, right])

    static func size(_ png: Data) throws -> CGSize {
        let source = try #require(CGImageSourceCreateWithData(png as CFData, nil))
        let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        return CGSize(width: image.width, height: image.height)
    }

    @Test func parsesFlags() throws {
        let id = UUID()
        let command = try RenderCommand.parse([
            "board.sketcher", "--ids", "\(id.uuidString), \(id.uuidString)", "--rect", "1,2,3,4",
            "--dark", "--context", "--scale", "1", "--padding", "0", "-o", "out.png",
        ])
        #expect(command.source == .board("board.sketcher"))
        #expect(command.ids == [id])
        #expect(command.rect == CGRect(x: 1, y: 2, width: 3, height: 4))
        #expect(command.dark && command.context)
        #expect(command.scale == 1 && command.padding == 0)
        #expect(command.output == "out.png")

        let live = try RenderCommand.parse(["--view", "--state", "/tmp/s.json", "-o", "-"])
        #expect(live.source == .live(state: "/tmp/s.json", part: .view))
        #expect(try RenderCommand.parse(["--selection", "-o", "x.png"]).source
            == .live(state: LiveState.defaultFile.path, part: .selection))
    }

    @Test func rejectsBadArguments() {
        #expect(throws: RenderCommand.Failure.self) { try RenderCommand.parse(["board.sketcher"]) }
        #expect(throws: RenderCommand.Failure.self) { try RenderCommand.parse(["-o", "x.png"]) }
        #expect(throws: RenderCommand.Failure.self) { try RenderCommand.parse(["b", "--selection", "-o", "x"]) }
        #expect(throws: RenderCommand.Failure.self) { try RenderCommand.parse(["b", "--ids", "nope", "-o", "x"]) }
        #expect(throws: RenderCommand.Failure.self) { try RenderCommand.parse(["b", "--rect", "1,2", "-o", "x"]) }
        #expect(throws: RenderCommand.Failure.self) { try RenderCommand.parse(["b", "--bogus", "-o", "x"]) }
    }

    @Test func rendersOnlyThePickedItems() throws {
        var command = RenderCommand(source: .board("unused"), output: "-")
        command.ids = [Self.left.id]
        command.scale = 1
        command.padding = 10
        let size = try Self.size(command.render(Self.board))
        // The left line plus padding, not the whole 600-wide board.
        #expect(size.width > 100 && size.width < 140)

        command.ids = [UUID()]
        #expect(throws: RenderCommand.Failure.self) { try command.render(Self.board) }
    }

    @Test func rendersARegion() throws {
        var command = RenderCommand(source: .board("unused"), output: "-")
        command.rect = CGRect(x: 450, y: -10, width: 200, height: 100)
        command.scale = 2
        #expect(try Self.size(command.render(Self.board)) == CGSize(width: 400, height: 200))
        #expect(Self.board.subset(ids: nil, touching: command.rect).strokes.map(\.id) == [Self.right.id])
    }

    @Test func readsTheSelectionFromLiveState() throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: "sketcher-live-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let boardURL = dir.appending(path: "board.sketcher")
        try Self.board.encoded().write(to: boardURL)
        let stateURL = dir.appending(path: "state.json")
        let state = LiveState(
            name: "board", board: boardURL.path, saved: true, visibleRect: CGRect(x: 0, y: 0, width: 800, height: 400),
            zoom: 1, selection: [Self.right.id], selectionBounds: Self.right.bounds, renderer: nil
        )
        try state.encoded().write(to: stateURL)

        var selection = try RenderCommand.parse(["--selection", "--state", stateURL.path, "--scale", "1", "-o", "-"])
        let picked = try Self.size(selection.render())
        #expect(picked.width < 160)
        selection.context = true
        // The same area, with whatever's around the items drawn too.
        #expect(try Self.size(selection.render()) == picked)

        let view = try RenderCommand.parse(["--view", "--state", stateURL.path, "--scale", "1", "-o", "-"])
        let viewSize = try Self.size(view.render())
        #expect(viewSize == CGSize(width: 800, height: 400))

        var empty = state
        empty.selection = []
        try empty.encoded().write(to: stateURL)
        #expect(throws: RenderCommand.Failure.self) { try selection.render() }

        let missing = try RenderCommand.parse(["--selection", "--state", dir.appending(path: "nope.json").path, "-o", "-"])
        #expect(throws: RenderCommand.Failure.self) { try missing.render() }
    }
}
