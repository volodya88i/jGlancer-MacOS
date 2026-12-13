import AppKit
import JGDesign
import JGModel

/// The video tile under the pointer (WIN-093): after the pointer rests on it `JGMetrics.tileScrubDelay`, its place
/// across the tile picks the place in the video, and the tile shows that frame (the keyframe while moving, the exact
/// frame once the pointer rests), the bar and the time. One at a time.
@MainActor
final class TileScrubSession {
    let assetID: Int64
    weak var item: ThumbnailItem?
    let url: URL
    let duration: Double
    let reader = ScrubFrameReader()
    var isScrubbing = false
    var fraction: Double = 0
    var delay: Task<Void, Never>?

    init(assetID: Int64, item: ThumbnailItem, url: URL, duration: Double) {
        self.assetID = assetID
        self.item = item
        self.url = url
        self.duration = duration
    }

    /// The tile, while it still shows this video (a reused item shows another file).
    var tile: ThumbnailTileView? {
        item?.assetID == assetID ? item?.tile : nil
    }
}

extension GridController {
    /// The pointer is at `fraction` across the picture of `item`'s video tile; nil: it left the tile.
    func tilePointer(_ item: ThumbnailItem, at fraction: Double?) {
        guard let fraction else {
            if tileScrub?.item === item {
                endTileScrub()
            }
            return
        }
        guard let id = item.assetID else { return }
        if tileScrub?.assetID != id || tileScrub?.item !== item {
            endTileScrub()
            guard let session = startTileScrub(item, id: id) else { return }
            tileScrub = session
        }
        guard let session = tileScrub else { return }
        session.fraction = fraction
        if session.isScrubbing {
            showTileScrub(session)
        }
    }

    /// The thumbnail and the duration come back at once.
    func endTileScrub() {
        guard let session = tileScrub else { return }
        tileScrub = nil
        session.delay?.cancel()
        session.reader.onChange = nil
        session.reader.close()
        session.tile?.scrub = nil
    }

    /// A session for a video the disk has (not kept only in the cloud) with a known length; it scrubs after the rest.
    private func startTileScrub(_ item: ThumbnailItem, id: Int64) -> TileScrubSession? {
        guard let asset = rows[id], asset.kind == .video, !asset.isCloudOnly,
              let duration = asset.duration, duration > 0
        else { return nil }
        let session = TileScrubSession(assetID: id, item: item, url: asset.url, duration: duration)
        session.reader.onChange = { [weak session] in
            guard let session, let tile = session.tile, tile.scrub != nil else { return }
            // A file that gives no frame stays as it is.
            tile.scrub = session.reader.isUnreadable ? nil : TileScrub(
                fraction: tile.scrub?.fraction ?? 0, time: tile.scrub?.time ?? "", frame: session.reader.image
            )
        }
        session.delay = Task { [weak self, weak session] in
            try? await Task.sleep(for: .seconds(JGMetrics.tileScrubDelay))
            guard !Task.isCancelled, let self, let session, tileScrub === session else { return }
            session.isScrubbing = true
            showTileScrub(session)
        }
        return session
    }

    private func showTileScrub(_ session: TileScrubSession) {
        guard let tile = session.tile else {
            endTileScrub()
            return
        }
        guard !session.reader.isUnreadable else { return }
        // The very end of a video has no frame to show.
        let seconds = min(session.fraction * session.duration, max(session.duration - 0.05, 0))
        tile.scrub = TileScrub(
            fraction: session.fraction, time: DurationFormat.positional(seconds) ?? "0:00", frame: tile.scrub?.frame
        )
        let scale = tile.window?.backingScaleFactor ?? 2
        let picture = tile.imageLayer.frame.size
        session.reader.hover(seconds, url: session.url, pixels: CGSize(width: picture.width * scale, height: picture.height * scale))
    }
}
