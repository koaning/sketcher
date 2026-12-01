import AppKit
import CoreGraphics
import Foundation

/// Lays out and draws text items with TextKit, the same machinery as the inline `NSTextView`
/// editor, so text sits in exactly the same place while editing and afterwards.
public enum TextRenderer {
    public static let minFontSize: Double = 4
    public static let maxFontSize: Double = 2000

    /// The font for text items. The inline editor uses this too.
    public static func font(size: Double, style: TextStyle = .sans) -> NSFont {
        let size = CGFloat(size)
        let system = NSFont.systemFont(ofSize: size)
        func design(_ design: NSFontDescriptor.SystemDesign) -> NSFont {
            system.fontDescriptor.withDesign(design).flatMap { NSFont(descriptor: $0, size: size) } ?? system
        }
        switch style {
        case .sans: return system
        case .serif: return design(.serif)
        case .rounded: return design(.rounded)
        case .mono: return design(.monospaced)
        }
    }

    /// A TextKit stack for `text`: no wrapping, no padding.
    private static func layout(
        _ text: String, fontSize: Double, style: TextStyle, color: RGBA?
    ) -> (NSLayoutManager, NSTextContainer, NSTextStorage) {
        var attributes: [NSAttributedString.Key: Any] = [.font: font(size: fontSize, style: style)]
        if let color { attributes[.foregroundColor] = NSColor(cgColor: color.cgColor) ?? .textColor }
        let storage = NSTextStorage(string: text, attributes: attributes)
        let manager = NSLayoutManager()
        let container = NSTextContainer(size: CGSize(width: CGFloat.greatestFiniteMagnitude,
                                                     height: CGFloat.greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        manager.addTextContainer(container)
        storage.addLayoutManager(manager)
        manager.ensureLayout(for: container)
        return (manager, container, storage)
    }

    /// Size of `text` laid out at `fontSize` without wrapping. Empty text (or an empty last line)
    /// still takes up a line.
    public static func layoutSize(text: String, fontSize: Double, style: TextStyle = .sans) -> CGSize {
        let (manager, container, storage) = layout(text, fontSize: fontSize, style: style, color: nil)
        // The layout manager doesn't retain its storage.
        defer { withExtendedLifetime(storage) {} }
        // `usedRect` includes the extra line fragment after a trailing newline; empty text has none.
        let rect = manager.usedRect(for: container)
        let minWidth = CGFloat(fontSize) * 0.1
        let line = manager.defaultLineHeight(for: font(size: fontSize, style: style))
        return CGSize(width: ceil(max(rect.width, minWidth) + 1), height: ceil(max(rect.height, line)))
    }

    /// Draws a text item. Assumes the context is in (y-down) canvas coordinates.
    public static func draw(_ item: TextItem, theme: Theme, in ctx: CGContext) {
        guard !item.text.isEmpty else { return }
        let (manager, container, storage) = layout(
            item.text, fontSize: item.fontSize, style: item.style, color: theme.color(for: item))
        defer { withExtendedLifetime(storage) {} }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
        manager.drawGlyphs(forGlyphRange: manager.glyphRange(for: container), at: item.origin)
        NSGraphicsContext.restoreGraphicsState()
    }
}
