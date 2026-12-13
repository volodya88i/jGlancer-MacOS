import AppKit
import JGDesign
import JGModel

/// What a scrubbed video's tile shows (WIN-093): the frame at the pointer's place (nil until it is read: the thumbnail
/// stays), that place across the video (0…1) and its time.
struct TileScrub {
    var fraction: Double
    var time: String
    var frame: CGImage?
}

/// Scrubbing a video by hovering its tile (WIN-093, WIN-096): the pointer's place across the picture is reported to
/// the grid; while `scrub` is set the tile shows its frame and time, and a bar along the bottom of the picture in the
/// badge's colors — a dark track, the part up to the frame's time in the badge's text color, fully rounded, above
/// the selection edge — with the time badge just above it.
extension ThumbnailTileView {
    func setUpScrubLayers() {
        scrubTrack.addSublayer(scrubFill)
        for layer in [scrubTrack, scrubFill] {
            layer.actions = Self.quietActions
            layer.cornerCurve = .circular
        }
        scrubTrack.isHidden = true
    }

    func applyScrub() {
        imageLayer.contents = scrub?.frame ?? image
        updateTextAndGlyph()
        needsLayout = true
    }

    /// The bar along the picture's bottom, inside the selection edge, and the badge lifted above it.
    func layoutScrub(in square: CGRect) {
        guard let scrub else {
            scrubTrack.isHidden = true
            return
        }
        let height = JGMetrics.tileScrubBarHeight
        let inset = JGMetrics.selectionEdgeWidth + JGSpacing.xxs / 2
        let picture = imageLayer.frame
        let left = max(picture.minX, square.minX) + inset
        let right = min(picture.maxX, square.maxX) - inset
        let bottom = min(picture.maxY, square.maxY) - inset
        guard right - left >= height else {
            scrubTrack.isHidden = true
            return
        }
        scrubTrack.isHidden = false
        scrubTrack.frame = CGRect(x: left, y: bottom - height, width: right - left, height: height)
        scrubTrack.cornerRadius = height / 2
        let filled = max(height, (right - left) * min(max(scrub.fraction, 0), 1))
        scrubFill.frame = CGRect(x: 0, y: 0, width: filled, height: height)
        scrubFill.cornerRadius = height / 2
        badgeLayer.frame.origin.y = scrubTrack.frame.minY - JGSpacing.xxs - badgeLayer.frame.height
    }

    /// The pointer's place across a video's picture, for the grid (photos and songs report nothing).
    func reportPointer(_ event: NSEvent) {
        guard content.kind == .video, let onPointer else { return }
        let picture = imageLayer.frame
        guard picture.width > 0 else { return }
        let x = convert(event.locationInWindow, from: nil).x
        onPointer(min(max(Double((x - picture.minX) / picture.width), 0), 1))
    }
}

// MARK: Hover

extension ThumbnailTileView {
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea {
            removeTrackingArea(trackingArea)
        }
        let area = NSTrackingArea(
            rect: bounds, options: [.mouseEnteredAndExited, .mouseMoved, .activeInKeyWindow, .inVisibleRect], owner: self
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        isHovered = true
        reportPointer(event)
    }

    override func mouseExited(with _: NSEvent) {
        isHovered = false
        onPointer?(nil)
    }

    override func mouseMoved(with event: NSEvent) {
        reportPointer(event)
    }
}
