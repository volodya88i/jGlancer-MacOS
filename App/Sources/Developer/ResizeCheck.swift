import AppKit
import JGSettings

/// `-JGResizeCheck <folder>` with `-JGOpen <song>` (and `-JGPerspective off|text|textAndCover`): Song Text on, then
/// the window resized through a few sizes, the last one narrow; the window as shown (`WindowCapture`) right after each
/// resize and once it settled, to resize-N-early/late.png. MAC-077.
@MainActor
enum ResizeCheck {
    static func run(appModel: AppModel, window: NSWindow?, folder: URL) async {
        appModel.settingsStore.update {
            $0.showsLyrics = true
            $0.lyricsOnline = false
            if let perspective = UserDefaults.standard.string(forKey: "JGPerspective").flatMap(LyricsPerspective.init(rawValue:)) {
                $0.lyricsPerspective = perspective
            }
        }
        guard let window else { return }
        try? await Task.sleep(for: .seconds(3))
        let sizes = [
            CGSize(width: 1500, height: 900),
            CGSize(width: 1100, height: 700),
            CGSize(width: 1800, height: 1000),
            CGSize(width: 900, height: 650),
        ]
        for (index, size) in sizes.enumerated() {
            var frame = window.frame
            frame.origin.y += frame.height - size.height
            frame.size = size
            window.setFrame(frame, display: true)
            try? await Task.sleep(for: .milliseconds(60))
            _ = await WindowCapture.write(window, to: folder.appendingPathComponent("resize-\(index)-early.png"))
            try? await Task.sleep(for: .seconds(1.2))
            let late = await WindowCapture.write(window, to: folder.appendingPathComponent("resize-\(index)-late.png"))
            DeveloperHooks.log("resize check: \(Int(size.width))×\(Int(size.height)) captured \(late)")
        }
        DeveloperHooks.log("resize check: done")
    }
}
