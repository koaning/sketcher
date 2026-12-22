import CoreGraphics
import Foundation

/// What the user is looking at, written to `state.json` so a coding agent can follow along.
///
/// It holds references only (the board's path and item IDs), never the board itself or pictures,
/// so it stays a few hundred bytes however big the board gets. `sketcher-render` turns those
/// references into a PNG when an agent actually wants to look.
public struct LiveState: Codable, Equatable, Sendable {
    public static let currentVersion = 1

    /// `~/Library/Application Support/Sketcher/live`, where the app writes `state.json`.
    public static var defaultDirectory: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appending(path: "Library/Application Support/Sketcher/live", directoryHint: .isDirectory)
    }

    public static var defaultFile: URL { defaultDirectory.appending(path: "state.json") }

    public var version: Int
    /// The board's file name without extension, as shown in the title bar.
    public var name: String
    /// The `.sketcher` file holding the board: the saved file, or the autosave copy of an untitled board.
    public var board: String?
    /// True when `board` has every edit the user has made.
    public var saved: Bool
    /// The part of the board on screen, in canvas coordinates.
    public var visibleRect: LiveRect
    public var zoom: Double
    /// IDs of the selected items. They match the `id` fields in the board file.
    public var selection: [UUID]
    public var selectionBounds: LiveRect?
    /// The `sketcher-render` executable, when Sketcher runs from its app bundle.
    public var renderer: String?
    public var updatedAt: Date

    public init(
        name: String, board: String?, saved: Bool, visibleRect: CGRect, zoom: Double,
        selection: Set<UUID>, selectionBounds: CGRect?, renderer: String?, updatedAt: Date = Date()
    ) {
        version = Self.currentVersion
        self.name = name
        self.board = board
        self.saved = saved
        self.visibleRect = LiveRect(visibleRect)
        self.zoom = zoom
        // Sorted, so an unchanged selection always encodes the same way.
        self.selection = selection.sorted { $0.uuidString < $1.uuidString }
        self.selectionBounds = selectionBounds.flatMap { $0.isNull ? nil : LiveRect($0) }
        self.renderer = renderer
        self.updatedAt = updatedAt
    }

    /// Equal apart from `updatedAt`: nothing worth rewriting the file for.
    public func sameContent(as other: LiveState) -> Bool {
        var copy = other
        copy.updatedAt = updatedAt
        return copy == self
    }

    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(self)
    }

    public static func decode(_ data: Data) throws -> LiveState {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(LiveState.self, from: data)
    }
}

/// A rectangle as plain `x`, `y`, `width`, `height` (`CGRect`'s own encoding is nested arrays).
public struct LiveRect: Codable, Equatable, Sendable {
    public var x, y, width, height: Double

    public init(_ rect: CGRect) {
        // Whole canvas units are plenty, and keep the file from changing on sub-pixel scrolls.
        x = rect.minX.rounded()
        y = rect.minY.rounded()
        width = rect.width.rounded()
        height = rect.height.rounded()
    }

    public var cgRect: CGRect { CGRect(x: x, y: y, width: width, height: height) }
}

/// When to write the live state: `delay` after the last change, but never later than `maxWait`
/// after the first unwritten one, so steady panning still produces updates.
public struct LiveStateThrottle: Equatable, Sendable {
    public var delay: TimeInterval
    public var maxWait: TimeInterval

    public init(delayMilliseconds: Int) {
        delay = Double(max(0, delayMilliseconds)) / 1000
        maxWait = max(2, delay * 4)
    }

    /// The moment to write, given when the first pending change and the latest one happened.
    public func fireDate(firstChange: Date, lastChange: Date) -> Date {
        min(lastChange.addingTimeInterval(delay), firstChange.addingTimeInterval(maxWait))
    }
}

extension Drawing {
    /// Only the items with these IDs (all of them when `ids` is nil), cut down to those touching `rect`.
    public func subset(ids: Set<UUID>?, touching rect: CGRect? = nil) -> Drawing {
        var copy = ids.map { fragment($0).drawing } ?? self
        copy.background = background
        guard let rect else { return copy }
        copy.strokes.removeAll { !$0.bounds.intersects(rect) }
        copy.math.removeAll { !$0.bounds.intersects(rect) }
        copy.texts.removeAll { !$0.bounds.intersects(rect) }
        copy.images.removeAll { !$0.bounds.intersects(rect) }
        copy.widgets.removeAll { !$0.bounds.intersects(rect) }
        return copy
    }
}
