import Foundation
import JGLyrics

extension MediaViewerModel {
    /// Looks for the playing song's text, by the player's tags once it has read them (WIN-109): the request waits a
    /// moment for them, and runs at once when they come.
    func loadLyrics(online: Bool?) async {
        guard kind == .audio, let item = current else { return }
        lyrics.begin(item.url)
        if playback.info == nil {
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
        }
        let info = playback.info
        let song = SongInfo(title: info?.title, artist: info?.artist, album: info?.album, duration: info?.duration ?? playback.duration)
        await lyrics.load(item.url, song: song, online: online)
    }
}

/// What the song text's search depends on: the song (nil while the text is hidden), the user's answer about
/// lrclib.net, whether the player has read the tags, and Try Again.
struct LyricsRequest: Equatable {
    let url: URL?
    let online: Bool?
    let hasTags: Bool
    let attempt: Int
}
