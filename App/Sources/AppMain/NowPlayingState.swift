import AppKit
import JGPlayback
import MediaPlayer

/// What Now Playing shows for one moment of a player (`MediaKeys`): the file, its tags and cover, and where playback
/// is, with when that was read, so a later state can tell whether macOS's own estimate has drifted.
@MainActor
struct NowPlayingState {
    /// Seconds the position may differ from where macOS expects it before it is sent again.
    static let driftLimit = 1.0

    let item: PlaybackItem.ID
    let title: String
    let artist: String?
    let album: String?
    let isVideo: Bool
    let duration: Double
    /// Playback speed while playing, 0 when paused.
    let rate: Double
    let elapsed: Double
    let readAt: ContinuousClock.Instant
    let cover: CGImage?

    init(item: PlaybackItem, playback: PlaybackController, cover: CGImage?) {
        self.item = item.id
        title = playback.info?.title ?? (item.name as NSString).deletingPathExtension
        artist = playback.info?.artist
        album = playback.info?.album
        isVideo = item.kind == .video
        duration = playback.duration ?? item.duration ?? 0
        rate = playback.isPlaying ? Double(playback.rate) : 0
        elapsed = playback.mediaSeconds
        readAt = .now
        self.cover = cover
    }

    /// Whether this state must be sent: anything shown changed, or the position is off from `previous`'s
    /// extrapolation by more than `driftLimit`.
    func differs(from previous: Self?) -> Bool {
        guard let previous else { return true }
        let same = item == previous.item && title == previous.title && artist == previous.artist
            && album == previous.album && duration == previous.duration && rate == previous.rate
            && cover === previous.cover
        guard same else { return true }
        let since = Double((readAt - previous.readAt) / .seconds(1))
        return abs(previous.elapsed + since * previous.rate - elapsed) > Self.driftLimit
    }

    /// The `nowPlayingInfo` dictionary.
    var info: [String: Any] {
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: title,
            MPMediaItemPropertyPlaybackDuration: duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: elapsed,
            MPNowPlayingInfoPropertyPlaybackRate: rate,
            MPNowPlayingInfoPropertyDefaultPlaybackRate: 1.0,
            MPNowPlayingInfoPropertyMediaType: (isVideo ? MPNowPlayingInfoMediaType.video : .audio).rawValue,
        ]
        info[MPMediaItemPropertyArtist] = artist
        info[MPMediaItemPropertyAlbumTitle] = album
        if let cover {
            info[MPMediaItemPropertyArtwork] = Self.artwork(NowPlayingCover(cover))
        }
        return info
    }

    /// Made outside the main actor: MediaPlayer calls the handler on a queue of its own, and a handler made in
    /// main-actor code would stop the app there.
    private nonisolated static func artwork(_ picture: NowPlayingCover) -> MPMediaItemArtwork {
        MPMediaItemArtwork(boundsSize: picture.image.size) { @Sendable _ in picture.image }
    }
}

/// A cover for `MPMediaItemArtwork`, whose handler macOS may call on any thread; the image is never changed after it
/// is made.
private final class NowPlayingCover: @unchecked Sendable {
    let image: NSImage

    init(_ cover: CGImage) {
        image = NSImage(cgImage: cover, size: NSSize(width: cover.width, height: cover.height))
    }
}
