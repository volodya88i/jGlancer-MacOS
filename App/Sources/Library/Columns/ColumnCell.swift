import AppKit
import JGDesign

/// A row of a column, drawn whole (the table-based `NSBrowser` draws no cell image): the thumbnail or glyph, the name
/// shortened in its middle as Finder does, and the flag star after it. The selection behind it and a folder's chevron
/// are the browser's.
final class ColumnCell: NSBrowserCell {
    var thumbnail: NSImage?
    var star: NSImage?

    /// AppKit copies a cell byte for byte (`NSCopyObject`; the browser copies its prototype for each column, the
    /// table for its drawing): the copy holds these pictures without having retained them and would release them again
    /// when it goes, freeing them under the original and the column's glyph cache (the 0.7.0 crash opening a folder in
    /// columns). The copy takes its own reference, as an Objective-C subclass retains its ivars in `copyWithZone:`.
    override func copy(with zone: NSZone? = nil) -> Any {
        let copy = super.copy(with: zone)
        if let cell = copy as? ColumnCell {
            for image in [cell.thumbnail, cell.star].compactMap(\.self) {
                _ = Unmanaged.passUnretained(image).retain()
            }
        }
        return copy
    }

    override func drawInterior(withFrame frame: NSRect, in _: NSView) {
        let inset = JGMetrics.listThumbnailInset
        let side = max(frame.height - 2 * inset, 0)
        var x = frame.minX + JGSpacing.s
        if let thumbnail {
            let box = NSRect(x: x, y: frame.minY + inset, width: side, height: side)
            let size = thumbnail.size
            let scale = min(box.width / max(size.width, 1), box.height / max(size.height, 1), 1)
            let drawn = NSRect(
                x: box.midX - size.width * scale / 2, y: box.midY - size.height * scale / 2,
                width: size.width * scale, height: size.height * scale
            )
            thumbnail.draw(in: drawn, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            x += side + JGSpacing.s
        }
        let emphasized = backgroundStyle == .emphasized
        var right = frame.maxX - JGSpacing.xs
        if let star {
            let size = star.size
            right -= size.width + JGSpacing.s
            star.draw(in: NSRect(x: right + JGSpacing.s, y: frame.midY - size.height / 2, width: size.width, height: size.height))
        }
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingMiddle
        let title = NSAttributedString(string: stringValue, attributes: [
            .font: font ?? NSFont.systemFont(ofSize: JGTextStyle.body.size),
            .foregroundColor: emphasized ? NSColor.alternateSelectedControlTextColor : NSColor.labelColor,
            .paragraphStyle: style,
        ])
        let height = title.size().height
        title.draw(in: NSRect(x: x, y: frame.midY - height / 2, width: max(right - x, 0), height: height))
    }
}
