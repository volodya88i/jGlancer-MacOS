import JGDesign
import JGLyrics
import JGPlayback
import SwiftUI

/// The song's text beside the cover (MAC-073, Windows `LyricsPane`): the lines, or where the search stands, at the
/// height of the line sung. Clicks and the wheel over it stay here (no pause, no swipe). In perspective the pane stays
/// flat and only the lines turn (`lines`, from `LyricsStageLayout`).
struct LyricsColumn: View {
    let lyrics: LyricsModel
    let playback: PlaybackController
    let online: Bool?
    /// The answer to the question about lrclib.net.
    let onConsent: (Bool) -> Void
    /// Where the line sung (and a message) sits, as a share of the height.
    var anchor: CGFloat = JGMetrics.lyricsAnchor
    /// The lines fade at the pane's own edges (flat), or the chrome fades them (perspective).
    var fadesEdges = true
    /// The lines' transform in the pane (the turn, in perspective).
    var lines = JGProjection.identity
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @Environment(\.reduceMotionOverride) private var reduceMotionOverride

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .topLeading) {
                content(size: proxy.size)
                    .frame(maxHeight: .infinity, alignment: .top)
                    .id(PhaseKey(lyrics.phase, url: lyrics.url, revision: lyrics.revision))
                    .transition(.opacity)
            }
            .animation(
                systemReduceMotion || reduceMotionOverride ? nil : JGMotion.curve(JGMetrics.fadeDuration * 2),
                value: PhaseKey(lyrics.phase, url: lyrics.url, revision: lyrics.revision)
            )
        }
        .contentShape(Rectangle())
        .onTapGesture {}
    }

    @ViewBuilder
    private func content(size: CGSize) -> some View {
        let height = size.height
        switch lyrics.phase {
        case .none:
            Color.clear
        case let .found(text, _) where !text.isInstrumental:
            LyricsLinesView(lyrics: text, playback: playback, size: size, anchor: anchor, fadesEdges: fadesEdges)
                .projectionEffect(lines.transform)
        case .found:
            message(height: height) {
                Text("An instrumental, no words", comment: "Song text: the song has no words").jgTextStyle(.lyric)
                    .foregroundStyle(JGColor.textSecondary)
            }
        case .looking:
            message(height: height) {
                Text("Looking for the text…", comment: "Song text: the search is running").jgTextStyle(.heading)
                    .foregroundStyle(JGColor.textSecondary)
            }
        case .notFound:
            message(height: height) { notFound }
        case .unreachable:
            message(height: height) { unreachable }
        case .needsConsent:
            message(height: height) { consent }
        }
    }

    private var notFound: some View {
        VStack(alignment: .leading, spacing: JGSpacing.xs) {
            Text("No text for this song", comment: "Song text: nothing found").jgTextStyle(.heading)
                .foregroundStyle(JGColor.textPrimary)
            Group {
                if online == true {
                    Text("Put a .lrc file of the same name beside the song.", comment: "Song text: how to add a text")
                } else {
                    Text(
                        "Put a .lrc file of the same name beside the song, or turn on Song Text in Settings → Playback.",
                        comment: "Song text: how to add a text while looking online is off"
                    )
                }
            }
            .jgTextStyle(.body)
            .foregroundStyle(JGColor.textTertiary)
        }
    }

    private var unreachable: some View {
        VStack(alignment: .leading, spacing: JGSpacing.s) {
            Text("lrclib.net could not be reached.", comment: "Song text: the site did not answer").jgTextStyle(.heading)
                .foregroundStyle(JGColor.textPrimary)
            Button(action: lyrics.retry) {
                Text("Try Again", comment: "Song text: asks lrclib.net once more")
            }
            .buttonStyle(.jg(.secondary))
        }
    }

    private var consent: some View {
        VStack(alignment: .leading, spacing: JGSpacing.s) {
            Text("Look for song texts on lrclib.net?", comment: "Song text: the question before asking the site")
                .jgTextStyle(.heading)
                .foregroundStyle(JGColor.textPrimary)
            Text(
                "Only the title, artist, album and length of the song playing are sent. Settings → Playback can change this.",
                comment: "Song text: what asking lrclib.net sends"
            )
            .jgTextStyle(.body)
            .foregroundStyle(JGColor.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: JGSpacing.xs) {
                Button { onConsent(true) } label: {
                    Text("Look Online", comment: "Song text: allows asking lrclib.net")
                }
                .buttonStyle(.jg(.primary))
                Button { onConsent(false) } label: {
                    Text("Not Now", comment: "Song text: does not ask lrclib.net")
                }
                .buttonStyle(.jg(.secondary))
            }
        }
    }

    /// A message where the line sung would stand.
    private func message(height: CGFloat, @ViewBuilder _ body: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            body()
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.leading, JGMetrics.lyricsInset)
        .padding(.top, max(height * anchor - JGTextStyle.lyric.size / 2, 0))
        .frame(height: height, alignment: .top)
    }
}

/// The credit of a found text, for the Song Text button's tooltip (WIN-130).
enum LyricsCredit {
    static func text(_ phase: LyricsModel.Phase) -> Text? {
        guard case let .found(text, source) = phase, !text.isInstrumental else { return nil }
        let from = switch source {
        case .file: Text("Text from the .lrc file", comment: "Song text credit: a file beside the song")
        case .tags: Text("Text from the song's tags", comment: "Song text credit: the song's own tags")
        case .lrcLib: Text("Text: \(LRCLib.site)", comment: "Song text credit: the site the text came from")
        }
        return text.isSynced ? from : from + Text(verbatim: " · ") + Text("Not synced", comment: "Song text credit: lines without timing")
    }
}

/// The phase without the text itself, to crossfade on what is shown.
private struct PhaseKey: Hashable {
    let kind: Int
    let url: URL?
    let revision: Int

    init(_ phase: LyricsModel.Phase, url: URL?, revision: Int) {
        kind = switch phase {
        case .none: 0
        case .looking: 1
        case .found: 2
        case .notFound: 3
        case .needsConsent: 4
        case .unreachable: 5
        }
        // A text belongs to its song; messages stay from song to song (WIN-135).
        self.url = kind == 2 ? url : nil
        self.revision = kind == 2 ? revision : 0
    }
}
