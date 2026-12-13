import JGDesign
import JGSettings
import SwiftUI

/// The audio player between its top bar and its filmstrip: the cover and tags, and with Song Text on, the song's text
/// beside them (MAC-073, MAC-077; Windows `MediaViewerView.Lyrics` and `.Perspective`). Laid out by
/// `LyricsStageLayout` from the space offered and the text mode's glide (0.55 s, ease in and out): the cover glides
/// left and the text comes in, flat or turned in perspective; in a narrow window the cover fades and the text takes
/// the middle. Only the glide animates: a new window size gives a new layout at once.
struct AudioMiddle<Stage: View>: View {
    let model: MediaViewerModel
    let showsLyrics: Bool
    let reducesMotion: Bool
    let online: Bool?
    let onConsent: (Bool) -> Void
    @ViewBuilder let stage: Stage
    @Environment(\.appSettings) private var settings
    @State private var mode: Double
    @State private var stageHeight: CGFloat = 0

    /// Windows' ease in and out (cubic): the cover leaves gently and settles gently.
    private static var glide: Animation {
        .timingCurve(0.65, 0, 0.35, 1, duration: JGMetrics.lyricsModeDuration)
    }

    init(
        model: MediaViewerModel, showsLyrics: Bool, reducesMotion: Bool, online: Bool?, onConsent: @escaping (Bool) -> Void,
        @ViewBuilder stage: () -> Stage
    ) {
        self.model = model
        self.showsLyrics = showsLyrics
        self.reducesMotion = reducesMotion
        self.online = online
        self.onConsent = onConsent
        self.stage = stage()
        _mode = State(initialValue: showsLyrics ? 1 : 0)
    }

    var body: some View {
        GeometryReader { proxy in
            LyricsArrangement(
                mode: mode, size: proxy.size, stageHeight: stageHeight, perspective: settings.lyricsPerspective,
                parts: LyricsArrangement.Parts(model: model, online: online, onConsent: onConsent, stage: stage) { stageHeight = $0 }
            )
        }
        .onChange(of: showsLyrics) { _, shows in
            withAnimation(reducesMotion ? nil : Self.glide) { mode = shows ? 1 : 0 }
        }
    }
}

/// The stage and the text column at the glide's progress `mode` (animated) for `size` (not animated).
private struct LyricsArrangement<Stage: View>: View, Animatable {
    /// What is placed, and where the stage's height goes once measured.
    struct Parts {
        let model: MediaViewerModel
        let online: Bool?
        let onConsent: (Bool) -> Void
        let stage: Stage
        let onStageHeight: (CGFloat) -> Void
    }

    var mode: Double
    let size: CGSize
    let stageHeight: CGFloat
    let perspective: LyricsPerspective
    let parts: Parts

    nonisolated var animatableData: Double {
        get { mode }
        set { mode = newValue }
    }

    /// The top bar above the stage row (the chrome's coordinates start at the window's top).
    private static var rowTop: CGFloat {
        JGMetrics.barHeight
    }

    var body: some View {
        let layout = LyricsStageLayout(input)
        ZStack(alignment: .topLeading) {
            stageView(layout)
            if mode > 0.001 {
                pane(layout)
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
    }

    private var input: LyricsStageLayout.Input {
        let side = JGMetrics.coverArtSide
        // The stage is centered in the row, the cover at its top.
        let coverMiddle = size.height / 2 - stageHeight / 2 + side / 2
        return LyricsStageLayout.Input(
            width: size.width, rowTop: Self.rowTop, rowHeight: size.height, stageHeight: stageHeight, coverWidth: side,
            coverMiddle: coverMiddle, mode: mode, perspective: perspective != .off, coverTurns: perspective == .textAndCover
        )
    }

    private func stageView(_ layout: LyricsStageLayout) -> some View {
        VStack(spacing: 0) {
            Spacer(minLength: JGSpacing.l)
            parts.stage
                // In perspective the title wraps under the cover (wider, it would reach toward the vanishing line).
                .environment(\.audioTitleWidth, layout.isPerspective ? JGMetrics.coverArtSide : JGMetrics.readableTextWidth)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { parts.onStageHeight($0) }
            Spacer(minLength: JGSpacing.l)
        }
        .frame(width: size.width, height: size.height)
        .projectionEffect(layout.stage.transform)
        .opacity(layout.stageOpacity)
        .allowsHitTesting(layout.stageTakesPointer)
    }

    @ViewBuilder
    private func pane(_ layout: LyricsStageLayout) -> some View {
        let placed = LyricsColumn(
            lyrics: parts.model.lyrics, playback: parts.model.playback, online: parts.online, onConsent: parts.onConsent,
            anchor: layout.anchor, fadesEdges: layout.fadesEdges, lines: layout.lines
        )
        .frame(width: max(layout.pane.width, 0), height: max(layout.pane.height, 0))
        .projectionEffect(layout.paneTransform.transform)
        .offset(x: layout.pane.minX, y: layout.pane.minY - Self.rowTop)
        .opacity(layout.paneOpacity)
        .allowsHitTesting(layout.paneTakesPointer)
        if let mask = layout.mask {
            // The lines fade out where the flat text's do, at the same places whatever line is there.
            placed
                .frame(width: size.width, height: size.height, alignment: .topLeading)
                .mask(fade(mask))
        } else {
            placed
        }
    }

    private func fade(_ mask: LyricsStageLayout.Mask) -> some View {
        let height = max(size.height, 1)
        let (top, bottom) = ((mask.top - Self.rowTop) / height, (mask.bottom - Self.rowTop) / height)
        let edge = min(max(mask.fade / max(1, mask.bottom - mask.top), 0), 0.5)
        return LinearGradient(
            stops: [
                .init(color: .clear, location: 0), .init(color: .black, location: edge),
                .init(color: .black, location: 1 - edge), .init(color: .clear, location: 1),
            ],
            startPoint: UnitPoint(x: 0, y: top), endPoint: UnitPoint(x: 0, y: bottom)
        )
    }
}
