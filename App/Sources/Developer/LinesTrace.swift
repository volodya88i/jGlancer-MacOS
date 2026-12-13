import AppKit
import QuartzCore

/// `-JGLinesTrace <file>` with `-JGOpen <synced song>`: Song Text on; for 14 s every frame of the lines' motion goes
/// to the file as "clock songTime active y0 y1 …" (each slot's drawn top, before its rise); at 11 s the song goes back
/// to its second line, for the wave going back. MAC-077.
@MainActor
enum LinesTrace {
    static func run(appModel: AppModel, file: URL) async {
        appModel.settingsStore.update {
            $0.showsLyrics = true
            $0.lyricsOnline = false
        }
        var lines: [String] = []
        let start = CACurrentMediaTime()
        LinesMotion.trace = { motion, time in
            let tops = motion.slots.map { String(format: "%.2f", $0.top - $0.scroll) }.joined(separator: " ")
            lines.append(String(format: "%.4f %.3f %d ", CACurrentMediaTime() - start, time, motion.active) + tops)
        }
        try? await Task.sleep(for: .seconds(11))
        if case let .media(model) = appModel.viewer {
            model.playback.seek(to: 1.7)
        }
        try? await Task.sleep(for: .seconds(3))
        LinesMotion.trace = nil
        try? lines.joined(separator: "\n").write(to: file, atomically: true, encoding: .utf8)
        DeveloperHooks.log("lines trace: \(lines.count) frames")
    }
}
