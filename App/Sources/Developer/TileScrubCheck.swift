import AppKit
import JGModel

/// `-JGTileScrubCheck <folder>` (with `-JGAddFolder` of a folder with videos): rests the pointer on the first video's
/// tile at 30 % across (synthetic events, as the tile's tracking area sends them), then at 80 %, then leaves it;
/// snapshots the window after each (`tile-scrub-1.png`, `-2.png`, `-gone.png`) and logs what the tile shows
/// (WIN-093, WIN-096, MAC-066).
@MainActor
enum TileScrubCheck {
    static func run(window: NSWindow?, folder: URL) async {
        try? await Task.sleep(for: .seconds(1.5))
        guard let window, let grid = window.contentView.flatMap(find),
              let tile = grid.visibleItems().compactMap({ ($0 as? ThumbnailItem)?.tile })
              .first(where: { $0.content.kind == .video })
        else {
            log("no video tile")
            return
        }
        for (index, place) in [0.3, 0.8].enumerated() {
            let picture = tile.imageLayer.frame
            let point = tile.convert(CGPoint(x: picture.minX + picture.width * place, y: picture.midY), to: nil)
            if index == 0 {
                tile.mouseEntered(with: event(.mouseEntered, at: point, in: window))
            }
            tile.mouseMoved(with: event(.mouseMoved, at: point, in: window))
            try? await Task.sleep(for: .seconds(index == 0 ? 1 : 0.6))
            DeveloperHooks.snapshot(window, to: folder.appendingPathComponent("tile-scrub-\(index + 1).png"))
            log("at \(Int(place * 100)) %: \(state(tile))")
        }
        tile.mouseExited(with: event(.mouseExited, at: .zero, in: window))
        try? await Task.sleep(for: .milliseconds(300))
        DeveloperHooks.snapshot(window, to: folder.appendingPathComponent("tile-scrub-gone.png"))
        log("left: \(state(tile))")
    }

    private static func state(_ tile: ThumbnailTileView) -> String {
        guard let scrub = tile.scrub else { return "thumbnail, badge \(tile.content.duration ?? "none")" }
        return "time \(scrub.time), place \(String(format: "%.2f", scrub.fraction)), frame \(scrub.frame != nil), "
            + "bar \(!tile.scrubTrack.isHidden)"
    }

    private static func event(_ type: NSEvent.EventType, at point: CGPoint, in window: NSWindow) -> NSEvent {
        if type == .mouseMoved {
            return NSEvent.mouseEvent(
                with: type, location: point, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                context: nil, eventNumber: 0, clickCount: 0, pressure: 0
            ) ?? NSEvent()
        }
        return NSEvent.enterExitEvent(
            with: type, location: point, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
            context: nil, eventNumber: 0, trackingNumber: 0, userData: nil
        ) ?? NSEvent()
    }

    private static func find(_ view: NSView) -> GridCollectionView? {
        (view as? GridCollectionView) ?? view.subviews.lazy.compactMap(find).first
    }

    private static func log(_ line: String) {
        DeveloperHooks.log("tile scrub check: " + line)
    }
}
