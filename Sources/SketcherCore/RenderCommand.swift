import CoreGraphics
import Foundation

/// `sketcher-render`: turns a board, some of its items, or a region of it into a PNG.
///
/// Lives here rather than in the executable so it can be tested; `SketcherRender/main.swift`
/// only parses the arguments and writes the file.
public struct RenderCommand: Equatable, Sendable {
    public enum Source: Equatable, Sendable {
        /// A `.sketcher` file.
        case board(String)
        /// The board in a live `state.json`, with its selection (`selection`) or visible area (`view`).
        case live(state: String, part: LivePart)
    }

    public enum LivePart: Equatable, Sendable { case selection, view }

    public var source: Source
    public var ids: Set<UUID>?
    public var rect: CGRect?
    /// With `ids`: draw everything around the items too, not only the items themselves.
    public var context = false
    public var dark = false
    public var scale: CGFloat = 2
    public var padding: CGFloat = 24
    public var output: String

    public static let usage = """
    Usage:
      sketcher-render <board.sketcher> [--ids ID,ID,…] [--rect X,Y,W,H] -o out.png
      sketcher-render --selection [--state state.json] -o out.png
      sketcher-render --view [--state state.json] -o out.png

    Renders a Sketcher board, some of its items, or a region of it, to a PNG.

      --ids ID,…        only these items (IDs from the board file or state.json)
      --rect X,Y,W,H    only this region, in canvas coordinates
      --selection       what is selected in Sketcher right now (reads the live state.json)
      --view            what is on screen in Sketcher right now
      --state PATH      the live state file (default: \(LiveState.defaultFile.path))
      --context         with --ids or --selection: draw what's around the items too
      --dark            render on the dark (slate) board instead of paper
      --scale N         pixels per canvas unit (default 2)
      --padding N       margin around items, in canvas units (default 24)
      -o, --output PATH where to write the PNG ("-" for stdout)
    """

    public struct Failure: Error, CustomStringConvertible, Equatable {
        public let description: String
        public init(_ description: String) { self.description = description }
    }

    public init(source: Source, output: String) {
        self.source = source
        self.output = output
    }

    public static func parse(_ arguments: [String]) throws -> RenderCommand {
        var board: String?
        var live: LivePart?
        var state = LiveState.defaultFile.path
        var ids: Set<UUID>?
        var rect: CGRect?
        var context = false, dark = false
        var scale: CGFloat = 2, padding: CGFloat = 24
        var output: String?

        var rest = arguments[...]
        func value(_ flag: String) throws -> String {
            guard let next = rest.popFirst() else { throw Failure("\(flag) needs a value") }
            return next
        }
        func number(_ flag: String) throws -> CGFloat {
            let text = try value(flag)
            guard let n = Double(text), n > 0 else { throw Failure("\(flag) needs a positive number, got \(text)") }
            return CGFloat(n)
        }

        while let arg = rest.popFirst() {
            switch arg {
            case "--ids":
                var parsed = Set<UUID>()
                for part in try value(arg).split(separator: ",") {
                    let text = part.trimmingCharacters(in: .whitespaces)
                    guard let id = UUID(uuidString: text) else { throw Failure("Not an item ID: \(text)") }
                    parsed.insert(id)
                }
                ids = parsed
            case "--rect":
                let parts = try value(arg).split(separator: ",").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
                guard parts.count == 4, parts[2] > 0, parts[3] > 0 else { throw Failure("--rect needs X,Y,W,H") }
                rect = CGRect(x: parts[0], y: parts[1], width: parts[2], height: parts[3])
            case "--selection": live = .selection
            case "--view": live = .view
            case "--state": state = try value(arg)
            case "--context": context = true
            case "--dark": dark = true
            case "--scale": scale = try number(arg)
            case "--padding":
                let text = try value(arg)
                guard let n = Double(text), n >= 0 else { throw Failure("--padding needs a number, got \(text)") }
                padding = CGFloat(n)
            case "-o", "--output": output = try value(arg)
            case "-h", "--help": throw Failure(usage)
            default:
                guard !arg.hasPrefix("-"), board == nil else { throw Failure("Unknown argument: \(arg)\n\n\(usage)") }
                board = arg
            }
        }

        guard let output else { throw Failure("Say where to write the PNG with -o.\n\n\(usage)") }
        let source: Source
        switch (board, live) {
        case let (board?, nil): source = .board(board)
        case let (nil, part?): source = .live(state: state, part: part)
        case (nil, nil): throw Failure("Give a board file, --selection or --view.\n\n\(usage)")
        case (_?, _?): throw Failure("Give either a board file or --selection/--view, not both.")
        }

        var command = RenderCommand(source: source, output: output)
        command.ids = ids
        command.rect = rect
        command.context = context
        command.dark = dark
        command.scale = scale
        command.padding = padding
        return command
    }

    /// Reads the board (and live state, if asked) and renders the PNG.
    public func render() throws -> Data {
        var ids = self.ids
        var rect = self.rect
        let boardPath: String
        switch source {
        case let .board(path):
            boardPath = path
        case let .live(statePath, part):
            guard let data = FileManager.default.contents(atPath: statePath) else {
                throw Failure("""
                No live state at \(statePath). Is Sketcher open, with "Share view with coding agents" on \
                in Sketcher ▸ Settings?
                """)
            }
            let state = try LiveState.decode(data)
            guard let board = state.board else {
                throw Failure("The board \"\(state.name)\" hasn't been saved anywhere yet.")
            }
            boardPath = board
            switch part {
            case .selection:
                guard !state.selection.isEmpty else { throw Failure("Nothing is selected in Sketcher.") }
                ids = Set(state.selection)
            case .view:
                rect = rect ?? state.visibleRect.cgRect
            }
        }

        guard let data = FileManager.default.contents(atPath: boardPath) else {
            throw Failure("Can't read \(boardPath)")
        }
        var resolved = self
        resolved.ids = ids
        resolved.rect = rect
        return try resolved.render(Drawing.decode(data))
    }

    /// Renders an already loaded board.
    public func render(_ drawing: Drawing) throws -> Data {
        let theme: Theme = dark ? .dark : .light
        if let ids {
            let picked = drawing.subset(ids: ids)
            guard !picked.isEmpty else {
                throw Failure("None of those IDs are on the board. If you just drew them, the file may not be saved yet.")
            }
            var area = picked.contentBounds.insetBy(dx: -padding, dy: -padding)
            if let rect { area = area.intersection(rect) }
            let scene = context ? drawing : picked
            guard let png = Renderer.pngData(for: scene, in: area, theme: theme, scale: scale) else {
                throw Failure("Couldn't render the selection.")
            }
            return png
        }
        if let rect {
            guard let png = Renderer.pngData(for: drawing.subset(ids: nil, touching: rect), in: rect, theme: theme, scale: scale)
            else { throw Failure("Couldn't render that region.") }
            return png
        }
        guard let png = Renderer.pngData(for: drawing, theme: theme, scale: scale, padding: padding) else {
            throw Failure("The board is empty.")
        }
        return png
    }
}
