import JGModel
import MediaPlayer

/// -JGNowPlayingCheck YES (in a test library with songs, run muted with -JGMute YES): plays the library's songs in the
/// window's mini player, goes to the last one (the fixtures' tagged song with a cover, by name), pauses it, moves the
/// position as Control Center's bar does, plays on and closes the player, logging after each step what Now Playing was
/// given: title, artist, album, cover, length, position, speed and state, and whether Next and Previous are offered
/// (WIN-098, MAC-064). MediaPlayer reads the cover on a queue of its own, so a cover handler bound to the main actor
/// stops the app here.
@MainActor
enum NowPlayingCheck {
    static func run(_ appModel: AppModel, library: LibraryModel) async {
        try? await Task.sleep(for: .seconds(1))
        let songs = library.refs.filter { $0.kind == .audio }.map(\.id)
        guard !songs.isEmpty else {
            log("no song in the library")
            return
        }
        await appModel.playInMiniPlayer(songs)
        try? await Task.sleep(for: .seconds(0.5))
        log("first song: " + summary())
        appModel.windowPlayer.playback.select(songs.count - 1)
        try? await Task.sleep(for: .seconds(0.3))
        appModel.windowPlayer.togglePlay()
        try? await Task.sleep(for: .seconds(0.7))
        log("last song, paused: " + summary())
        _ = appModel.mediaKeys.changePosition(to: 1.5)
        try? await Task.sleep(for: .seconds(0.5))
        log("bar moved to 1.5 s: " + summary())
        appModel.windowPlayer.togglePlay()
        try? await Task.sleep(for: .seconds(0.2))
        log("playing on: " + summary())
        appModel.windowPlayer.close()
        try? await Task.sleep(for: .seconds(0.5))
        log("closed: " + summary())
    }

    private static func summary() -> String {
        let center = MPNowPlayingInfoCenter.default()
        guard let info = center.nowPlayingInfo else { return "nothing, state \(center.playbackState.rawValue)" }
        func text(_ key: String) -> String {
            (info[key] as? String) ?? "–"
        }
        func number(_ key: String) -> String {
            (info[key] as? Double).map { String(format: "%.1f", $0) } ?? "–"
        }
        let commands = MPRemoteCommandCenter.shared()
        return "title \(text(MPMediaItemPropertyTitle)), artist \(text(MPMediaItemPropertyArtist)), "
            + "album \(text(MPMediaItemPropertyAlbumTitle)), cover \(info[MPMediaItemPropertyArtwork] != nil), "
            + "length \(number(MPMediaItemPropertyPlaybackDuration)), "
            + "position \(number(MPNowPlayingInfoPropertyElapsedPlaybackTime)), "
            + "speed \(number(MPNowPlayingInfoPropertyPlaybackRate)), state \(center.playbackState.rawValue), "
            + "next \(commands.nextTrackCommand.isEnabled), previous \(commands.previousTrackCommand.isEnabled)"
    }

    private static func log(_ line: String) {
        DeveloperHooks.log("now playing check: " + line)
    }
}
