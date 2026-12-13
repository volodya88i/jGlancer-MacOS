import AppKit
import JGDesign
import JGSettings
import SwiftUI

/// `-JGLiveCheck YES` with `-JGOpen <song>`: the live backdrop and the song's text on (lrclib.net off), perspective
/// from `-JGPerspective off|text|textAndCover`; lets the song play and logs the frames drawn, the cover's colors and
/// the bass read. A window snapshot misses Metal and draws 3D turns flat, so: `-JGLiveFrame <png>` the backdrop's
/// frame, `-JGLiveRender <png>` the cover and text drawn by SwiftUI, `-JGLiveSettings <png>` Settings → Appearance
/// whole. MAC-074.
@MainActor
enum LiveBackdropCheck {
    private static let defaults = UserDefaults.standard

    static func run(appModel: AppModel) async {
        let perspective = defaults.string(forKey: "JGPerspective").flatMap(LyricsPerspective.init(rawValue:))
        appModel.settingsStore.update {
            $0.liveBackdrop = true
            $0.showsLyrics = true
            $0.lyricsOnline = false
            $0.lyricsPerspective = perspective ?? .textAndCover
        }
        guard let model = await playingModel(appModel) else {
            log("no player")
            return
        }
        let start = LiveBackdropMetalView.framesDrawn
        try? await Task.sleep(for: .seconds(6))
        let frames = LiveBackdropMetalView.framesDrawn - start
        log(String(format: "%d frames in 6 s (%.0f a second) at %.1f s", frames, Double(frames) / 6, model.playback.mediaSeconds))
        if let view = LiveBackdropMetalView.shown {
            await logBass(view, model: model)
        }
        if let output = defaults.string(forKey: "JGLiveRender") {
            write(middle(model, appModel: appModel), to: output)
        }
        if let output = defaults.string(forKey: "JGLiveSettings") {
            write(settingsPage(appModel), to: output)
        }
        await logSwitch(model)
        if let window = DeveloperHooks.mainWindow {
            log("window visible \(window.occlusionState.contains(.visible))")
        }
        log("done")
    }

    /// The player, once its song plays (it starts by itself once loaded; only then is a toggle a start).
    private static func playingModel(_ appModel: AppModel) async -> MediaViewerModel? {
        for _ in 0 ..< 40 {
            if case .media = appModel.viewer {
                break
            }
            try? await Task.sleep(for: .milliseconds(100))
        }
        guard case let .media(model) = appModel.viewer else { return nil }
        for _ in 0 ..< 30 where !model.playback.isPlaying {
            try? await Task.sleep(for: .milliseconds(100))
        }
        if !model.playback.isPlaying {
            model.perform(.togglePlay)
        }
        return model
    }

    /// The cover's colors, then eight frames drawn here (they step the backdrop on even in a hidden window, which gets
    /// no refreshes) with the bass each shows; the last to `-JGLiveFrame`.
    private static func logBass(_ view: LiveBackdropMetalView, model: MediaViewerModel) async {
        log("view: \(view.state)")
        let colors = view.model.coverColors?.map { color in
            String(format: "%02X%02X%02X", Int(color.red * 255), Int(color.green * 255), Int(color.blue * 255))
        }
        log("cover colors \(colors?.joined(separator: " ") ?? "none (the app's)")")
        let output = defaults.string(forKey: "JGLiveFrame").map { URL(fileURLWithPath: $0) }
            ?? FileManager.default.temporaryDirectory.appendingPathComponent("jg-live-frame.png")
        for _ in 0 ..< 8 {
            view.writeFrame(to: output)
            let bass = view.model.shownBass
            log(String(format: "at %.2f s bass %.2f, punch %.2f", model.playback.mediaSeconds, bass.level, bass.punch))
            try? await Task.sleep(for: .milliseconds(120))
        }
    }

    /// Another song (the next, else the one before), when there is one: the last song's text must be gone at once
    /// (its lines would follow the new song's time back to its top), and the text found again after.
    private static func logSwitch(_ model: MediaViewerModel) async {
        let playback = model.playback
        let index = playback.queue.index
        guard let other = [index + 1, index - 1].first(where: playback.queue.items.indices.contains) else { return }
        playback.select(other)
        for wait in [100, 1500] {
            try? await Task.sleep(for: .milliseconds(wait))
            let shows = if case .found = model.lyrics.phase {
                "a text"
            } else {
                "no text"
            }
            let own = model.lyrics.url == playback.queue.current?.url
            log("\(wait) ms after the switch: \(shows), \(own ? "of this song" : "of another song")")
        }
    }

    /// The player's middle (cover and song text) on the theme's base color; the backdrop is Metal, left out.
    private static func middle(_ model: MediaViewerModel, appModel: AppModel) -> some View {
        let size = DeveloperHooks.mainWindow?.contentView?.bounds.size ?? CGSize(width: 1500, height: 900)
        return AudioMiddle(
            model: model, showsLyrics: true, reducesMotion: true, online: false, onConsent: { _ in },
            stage: { AudioStage(model: model) }
        )
        .frame(width: size.width, height: size.height - 4 * JGMetrics.barHeight)
        .background(JGColor.bgBase)
        .appSettings(appModel.settingsStore)
        .environment(\.colorScheme, DeveloperHooks.mainWindow?.effectiveAppearance.name == .darkAqua ? .dark : .light)
    }

    /// Settings → Appearance whole (its window shows only the top).
    private static func settingsPage(_ appModel: AppModel) -> some View {
        VStack(alignment: .leading, spacing: JGSpacing.m) {
            AppearanceSettings(store: appModel.settingsStore)
        }
        .padding(JGSpacing.l)
        .frame(width: JGMetrics.settingsWidth - JGMetrics.sidebarWidth)
        .background(JGColor.bgBase)
        .appSettings(appModel.settingsStore)
        .environment(\.colorScheme, .dark)
    }

    /// `view` drawn by SwiftUI itself (3D turns kept) to a PNG.
    private static func write(_ view: some View, to path: String) {
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        guard let image = renderer.cgImage else { return }
        try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }

    static func log(_ line: String) {
        DeveloperHooks.log("live check: " + line)
    }
}
