import CoreGraphics
import Foundation

/// A piece of a drawing, used for copy/paste.
public struct DrawingFragment: Codable, Equatable, Sendable {
    public var strokes: [Stroke]
    public var math: [MathItem]
    public var images: [ImageItem]
    public var texts: [TextItem]
    public var widgets: [WidgetItem]

    public init(
        strokes: [Stroke] = [], math: [MathItem] = [], images: [ImageItem] = [], texts: [TextItem] = [],
        widgets: [WidgetItem] = []
    ) {
        self.strokes = strokes
        self.math = math
        self.images = images
        self.texts = texts
        self.widgets = widgets
    }

    private enum CodingKeys: String, CodingKey {
        case strokes, math, images, texts, widgets
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        strokes = try c.decodeIfPresent([Stroke].self, forKey: .strokes) ?? []
        math = try c.decodeIfPresent([MathItem].self, forKey: .math) ?? []
        images = try c.decodeIfPresent([ImageItem].self, forKey: .images) ?? []
        texts = try c.decodeIfPresent([TextItem].self, forKey: .texts) ?? []
        widgets = try c.decodeIfPresent([LossyWidget].self, forKey: .widgets)?.compactMap(\.item) ?? []
    }

    public var isEmpty: Bool {
        strokes.isEmpty && math.isEmpty && images.isEmpty && texts.isEmpty && widgets.isEmpty
    }

    public var bounds: CGRect {
        drawing.contentBounds
    }

    /// The fragment as a board of its own (for rendering it).
    public var drawing: Drawing {
        Drawing(strokes: strokes, math: math, images: images, texts: texts, widgets: widgets)
    }

    public static let pasteboardType = "com.koaning.sketcher.fragment"
}

extension Stroke {
    public func translated(by d: CGVector) -> Stroke {
        var s = self
        s.points = points.map { CGPoint(x: $0.x + d.dx, y: $0.y + d.dy) }
        return s
    }
}

extension Stroke {
    /// Scales points and line width about `anchor`.
    public func scaled(by f: CGFloat, around anchor: CGPoint) -> Stroke {
        var s = self
        s.points = points.map { CGPoint(x: anchor.x + ($0.x - anchor.x) * f, y: anchor.y + ($0.y - anchor.y) * f) }
        s.width = width * Double(f)
        return s
    }
}

extension MathItem {
    /// Scales position, size and font size about `anchor` (and the hidden ink with it).
    public func scaled(by f: CGFloat, around anchor: CGPoint) -> MathItem {
        var m = self
        m.origin = CGPoint(x: anchor.x + (origin.x - anchor.x) * f, y: anchor.y + (origin.y - anchor.y) * f)
        m.size = CGSize(width: size.width * f, height: size.height * f)
        m.fontSize = fontSize * Double(f)
        m.ink = ink.map { $0.scaled(by: f, around: anchor) }
        return m
    }

    public func translated(by d: CGVector) -> MathItem {
        var m = self
        m.origin = CGPoint(x: origin.x + d.dx, y: origin.y + d.dy)
        m.ink = ink.map { $0.translated(by: d) }
        return m
    }
}

extension TextItem {
    /// Scales position, size and font size about `anchor`.
    public func scaled(by f: CGFloat, around anchor: CGPoint) -> TextItem {
        var t = self
        t.origin = CGPoint(x: anchor.x + (origin.x - anchor.x) * f, y: anchor.y + (origin.y - anchor.y) * f)
        t.size = CGSize(width: size.width * f, height: size.height * f)
        t.fontSize = fontSize * Double(f)
        return t
    }

    public func translated(by d: CGVector) -> TextItem {
        var t = self
        t.origin = CGPoint(x: origin.x + d.dx, y: origin.y + d.dy)
        return t
    }
}

/// Editing operations on a drawing. Strokes, math items, text items, images and widgets share one ID space.
extension Drawing {
    /// IDs of every stroke, math item, text item, image and widget.
    public var allIDs: Set<UUID> {
        Set(strokes.map(\.id)).union(math.map(\.id)).union(texts.map(\.id)).union(images.map(\.id))
            .union(widgets.map(\.id))
    }

    /// Union of the bounds of the items with these IDs.
    public func bounds(of ids: Set<UUID>) -> CGRect {
        let ink = strokes.filter { ids.contains($0.id) }.reduce(CGRect.null) { $0.union($1.bounds) }
        let withMath = math.filter { ids.contains($0.id) }.reduce(ink) { $0.union($1.bounds) }
        let withText = texts.filter { ids.contains($0.id) }.reduce(withMath) { $0.union($1.bounds) }
        let withImages = images.filter { ids.contains($0.id) }.reduce(withText) { $0.union($1.bounds) }
        return widgets.filter { ids.contains($0.id) }.reduce(withImages) { $0.union($1.bounds) }
    }

    public func translating(_ ids: Set<UUID>, by d: CGVector) -> Drawing {
        var copy = self
        copy.strokes = strokes.map { ids.contains($0.id) ? $0.translated(by: d) : $0 }
        copy.math = math.map { ids.contains($0.id) ? $0.translated(by: d) : $0 }
        copy.texts = texts.map { ids.contains($0.id) ? $0.translated(by: d) : $0 }
        copy.images = images.map { ids.contains($0.id) ? $0.translated(by: d) : $0 }
        copy.widgets = widgets.map { ids.contains($0.id) ? $0.translated(by: d) : $0 }
        return copy
    }

    /// Uniformly scales the items with these IDs about `anchor`.
    public func scaling(_ ids: Set<UUID>, by f: CGFloat, around anchor: CGPoint) -> Drawing {
        var copy = self
        copy.strokes = strokes.map { ids.contains($0.id) ? $0.scaled(by: f, around: anchor) : $0 }
        copy.math = math.map { ids.contains($0.id) ? $0.scaled(by: f, around: anchor) : $0 }
        copy.texts = texts.map { ids.contains($0.id) ? $0.scaled(by: f, around: anchor) : $0 }
        copy.images = images.map { ids.contains($0.id) ? $0.scaled(by: f, around: anchor) : $0 }
        copy.widgets = widgets.map { ids.contains($0.id) ? $0.scaled(by: f, around: anchor) : $0 }
        return copy
    }

    /// Turns the images with these IDs about their own centers.
    public func rotatingImages(_ ids: Set<UUID>, by angle: Double) -> Drawing {
        var copy = self
        copy.images = images.map { ids.contains($0.id) ? $0.rotated(by: angle) : $0 }
        return copy
    }

    /// Shows a different part of an image's source (see `ImageItem.cropped(to:)`).
    public func croppingImage(_ id: UUID, to crop: CGRect) -> Drawing {
        var copy = self
        copy.images = images.map { $0.id == id ? $0.cropped(to: crop) : $0 }
        return copy
    }

    public func removing(_ ids: Set<UUID>) -> Drawing {
        var copy = self
        copy.strokes.removeAll { ids.contains($0.id) }
        copy.math.removeAll { ids.contains($0.id) }
        copy.texts.removeAll { ids.contains($0.id) }
        copy.images.removeAll { ids.contains($0.id) }
        copy.widgets.removeAll { ids.contains($0.id) }
        return copy
    }

    public func fragment(_ ids: Set<UUID>) -> DrawingFragment {
        DrawingFragment(
            strokes: strokes.filter { ids.contains($0.id) },
            math: math.filter { ids.contains($0.id) },
            images: images.filter { ids.contains($0.id) },
            texts: texts.filter { ids.contains($0.id) },
            widgets: widgets.filter { ids.contains($0.id) }
        )
    }

    /// Adds a copy of `fragment` (with fresh IDs) moved by `offset`. Returns the new IDs.
    public func inserting(_ fragment: DrawingFragment, offset: CGVector) -> (Drawing, Set<UUID>) {
        var copy = self
        var ids = Set<UUID>()
        for stroke in fragment.strokes {
            var s = stroke.translated(by: offset)
            s.id = UUID()
            ids.insert(s.id)
            copy.strokes.append(s)
        }
        for item in fragment.math {
            var m = item.translated(by: offset)
            m.id = UUID()
            m.ink = m.ink.map { var s = $0; s.id = UUID(); return s }
            ids.insert(m.id)
            copy.math.append(m)
        }
        for item in fragment.texts {
            var t = item.translated(by: offset)
            t.id = UUID()
            ids.insert(t.id)
            copy.texts.append(t)
        }
        for item in fragment.images {
            var m = item.translated(by: offset)
            m.id = UUID()
            ids.insert(m.id)
            copy.images.append(m)
        }
        for item in fragment.widgets {
            var w = item.translated(by: offset)
            w.id = UUID()
            ids.insert(w.id)
            copy.widgets.append(w)
        }
        return (copy, ids)
    }

    /// Replaces the strokes with a math item that keeps them as its `ink`.
    /// Returns nil if none of the strokes exist any more.
    public func converting(
        strokeIDs: Set<UUID>, latex: String, fontSize: Double, frame: CGRect
    ) -> (Drawing, MathItem.ID)? {
        let source = strokes.filter { strokeIDs.contains($0.id) }
        guard !source.isEmpty else { return nil }
        // Take the most used palette slot, preferring pen strokes over highlighter.
        let pens = source.filter { $0.tool == .pen }
        let colored = pens.isEmpty ? source : pens
        var counts: [Int: Int] = [:]
        for s in colored { counts[s.swatch ?? -1, default: 0] += 1 }
        let slot = counts.max { $0.value < $1.value || ($0.value == $1.value && $0.key > $1.key) }?.key ?? 0
        let color = colored.first { ($0.swatch ?? -1) == slot }?.color ?? colored[0].color

        let item = MathItem(
            latex: latex, origin: frame.origin, fontSize: fontSize, size: frame.size,
            color: color, swatch: slot >= 0 ? slot : nil, ink: source
        )
        var copy = self
        copy.strokes.removeAll { strokeIDs.contains($0.id) }
        copy.math.append(item)
        return (copy, item.id)
    }

    /// Puts a converted item's handwriting back on the ink layer and removes the item.
    /// Returns the restored stroke IDs.
    public func revertingToInk(_ mathID: UUID) -> (Drawing, Set<UUID>)? {
        guard let index = math.firstIndex(where: { $0.id == mathID }), !math[index].ink.isEmpty else { return nil }
        var copy = self
        let item = copy.math.remove(at: index)
        copy.strokes.append(contentsOf: item.ink)
        return (copy, Set(item.ink.map(\.id)))
    }

    /// Changes an item's LaTeX, keeping its font size and top-left corner.
    public func editingLatex(_ mathID: UUID, to latex: String, size: CGSize) -> Drawing {
        var copy = self
        guard let index = math.firstIndex(where: { $0.id == mathID }) else { return self }
        copy.math[index].latex = latex
        copy.math[index].size = size
        return copy
    }

    /// Adds a widget on top of the widget layer.
    public func addingWidget(_ item: WidgetItem) -> Drawing {
        var copy = self
        copy.widgets.append(item)
        return copy
    }

    /// Changes how many cells a widget spans (its top-left corner stays). Unknown IDs are ignored.
    public func resizingWidget(_ id: UUID, columns: Int, rows: Int) -> Drawing {
        var copy = self
        guard let index = widgets.firstIndex(where: { $0.id == id }) else { return self }
        copy.widgets[index] = widgets[index].resized(columns: columns, rows: rows)
        return copy
    }

    /// Adds a text item on top of the text layer.
    public func addingText(_ item: TextItem) -> Drawing {
        var copy = self
        copy.texts.append(item)
        return copy
    }

    /// Changes the font of the text items with these IDs, keeping their top-left corners.
    public func settingTextStyle(_ ids: Set<UUID>, to style: TextStyle) -> Drawing {
        var copy = self
        copy.texts = texts.map { item in
            guard ids.contains(item.id), item.style != style else { return item }
            var t = item
            t.style = style
            t.size = TextRenderer.layoutSize(text: t.text, fontSize: t.fontSize, style: style)
            return t
        }
        return copy
    }

    /// Replaces the text item with the same ID (after editing it). Unknown IDs are ignored.
    public func replacingText(_ item: TextItem) -> Drawing {
        var copy = self
        guard let index = texts.firstIndex(where: { $0.id == item.id }) else { return self }
        copy.texts[index] = item
        return copy
    }
}
