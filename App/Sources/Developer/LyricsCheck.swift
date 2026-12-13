import AppKit
import JGLyrics

/// `-JGLyricsCheck YES` with `-JGOpen <song>`: turns the song's text on (lrclib.net off: a check never goes online),
/// lets the song play and logs what the column shows and which line is sung. MAC-073.
@MainActor
enum LyricsCheck {
    static func run(appModel: AppModel) async {
        appModel.settingsStore.update {
            $0.showsLyrics = true
            $0.lyricsOnline = false
        }
        for _ in 0 ..< 40 {
            if case .media = appModel.viewer {
                break
            }
            try? await Task.sleep(for: .milliseconds(100))
        }
        guard case let .media(model) = appModel.viewer else {
            log("no player")
            return
        }
        if !model.playback.isPlaying {
            model.perform(.togglePlay)
        }
        try? await Task.sleep(for: .seconds(3.2))
        let time = model.playback.mediaSeconds
        switch model.lyrics.phase {
        case let .found(text, source):
            let index = LyricsTiming.lineAt(text.lines, time: time)
            let line = text.lines.indices.contains(index) ? text.lines[index].text : "-"
            log("found \(text.lines.count) lines, synced \(text.isSynced), words \(text.hasWordTiming), source \(source)")
            log(String(format: "at %.1f s the line sung is %d: %@", time, index, line))
        case let phase:
            log("phase \(phase)")
        }
    }

    private static func log(_ line: String) {
        DeveloperHooks.log("lyrics check: " + line)
    }
}
