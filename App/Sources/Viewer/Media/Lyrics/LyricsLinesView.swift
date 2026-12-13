import AppKit
import JGDesign
import JGLyrics
import JGPlayback
import SwiftUI

/// A song's lines (MAC-077, Windows `LyricsView`): one column of bold lines. Synced text follows the song: the line
/// sung sits at `anchor` of the height, bright and full size, the others dimmed and a little smaller; moving to the
/// next line the lines glide as a wave (`LinesMotion`); timed words light up; a long pause shows three dots that fill
/// as it passes. A click on a line plays from it; the wheel scrolls, and the text returns to the line sung a few
/// seconds later. Unsynced text is lines to scroll through.
struct LyricsLinesView: View {
    let lyrics: SongLyrics
    let playback: PlaybackController
    /// The column's own size.
    let size: CGSize
    /// The line sung's middle, as a share of the height.
    var anchor: CGFloat = JGMetrics.lyricsAnchor
    /// False in perspective: the chrome fades the turned lines instead.
    var fadesEdges = true

    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @Environment(\.reduceMotionOverride) private var reduceMotionOverride
    @State private var motion: LinesMotion
    @State private var hovered: Int?

    private static let space = "lyricsLines"

    init(
        lyrics: SongLyrics, playback: PlaybackController, size: CGSize, anchor: CGFloat = JGMetrics.lyricsAnchor, fadesEdges: Bool = true
    ) {
        self.lyrics = lyrics
        self.playback = playback
        self.size = size
        self.anchor = anchor
        self.fadesEdges = fadesEdges
        _motion = State(initialValue: LinesMotion(lyrics: lyrics))
    }

    private var reducesMotion: Bool {
        systemReduceMotion || reduceMotionOverride
    }

    /// The lines are laid out this wide: the column less the wash's room, at most 600.
    private var lineWidth: CGFloat {
        max(min(size.width - 2 * JGMetrics.lyricsInset, JGMetrics.lyricsColumnMaxWidth), 0)
    }

    private static var lineHeight: CGFloat {
        JGTextStyle.lyric.size + 2 * JGMetrics.lyricsLineSpacing
    }

    var body: some View {
        VStack(alignment: .leading, spacing: JGMetrics.lyricsLineGap) {
            ForEach(motion.slots.indices, id: \.self) { slot in
                row(slot)
            }
        }
        .frame(width: lineWidth, alignment: .leading)
        .coordinateSpace(.named(Self.space))
        .padding(.leading, JGMetrics.lyricsInset)
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .mask {
            if fadesEdges {
                edgeFade
            } else {
                Rectangle()
            }
        }
        .background(WheelCatcher(onWheel: { motion.scroll(by: Double($0)) }, notch: 2 * Self.lineHeight))
        .background(LinesClock(motion: motion))
        .onAppear {
            motion.playback = playback
            motion.song = playback.queue.current?.url
            motion.configure(height: size.height, anchor: anchor, isMotionOn: !reducesMotion)
        }
        .onChange(of: ConfigureKey(height: size.height, anchor: anchor, isMotionOn: !reducesMotion)) { _, key in
            motion.configure(height: key.height, anchor: key.anchor, isMotionOn: key.isMotionOn)
        }
        .onChange(of: lineWidth) { motion.snap() }
        .background(MotionReports(playback: playback, motion: motion))
    }

    // MARK: Rows

    /// A slot at its laid-out place, moved by its motion: y = top − scroll (+ the rise while it appears).
    private func row(_ index: Int) -> some View {
        let slot = motion.slots[index]
        let isSynced = lyrics.isSynced
        return rowContent(index)
            .scaleEffect(isSynced ? JGMetrics.lyricsDimScale + (1 - JGMetrics.lyricsDimScale) * slot.emphasis : 1, anchor: .leading)
            .opacity(opacity(index, slot))
            .offset(y: -slot.scroll + (1 - slot.appear) * JGMetrics.lyricsAppearRise)
            // Measured outside its offset: where the row is laid out, not where it is drawn.
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(Self.space)) } action: { motion.place(index, $0) }
    }

    /// Bright as it is sung (at least the hover's brightness under the pointer); far lines fade a little more, so the
    /// eye stays near the one sung; a line with timed words carries its own brightness.
    private func opacity(_ index: Int, _ slot: SlotMotion) -> Double {
        let active = motion.active
        let distance = active >= 0 ? abs(index - active) : 0
        let far = lyrics.isSynced && distance > JGMetrics.lyricsNearLines
            ? max(JGMetrics.lyricsFarFadeFloor, 1 - Double(distance - JGMetrics.lyricsNearLines) * JGMetrics.lyricsFarFadeStep) : 1
        if index == active, hasWords(index) || motion.isDots(index) {
            return slot.appear * far
        }
        let dim = lyrics.isSynced ? JGMetrics.lyricsDimOpacity : JGMetrics.lyricsUnsyncedOpacity
        var bright = dim + (1 - dim) * slot.emphasis
        if hovered == index, lyrics.isSynced {
            bright = max(bright, JGMetrics.lyricsHoverOpacity)
        }
        return bright * slot.appear * far
    }

    private func hasWords(_ index: Int) -> Bool {
        let line = motion.line(ofSlot: index)
        return line >= 0 && !(lyrics.lines[line].words ?? []).isEmpty
    }

    @ViewBuilder
    private func rowContent(_ index: Int) -> some View {
        let line = motion.line(ofSlot: index)
        if motion.isDots(index) {
            let start = line >= 0 ? lyrics.lines[line].start : 0
            let end = line >= 0 ? LyricsTiming
                .lineEnd(lyrics.lines, index: line, duration: playback.duration) : (lyrics.lines.first?.start ?? 0)
            PauseDots(start: start, end: end, isActive: motion.active == index, playback: playback, height: Self.lineHeight)
        } else if lyrics.lines[line].isBreak {
            // A short break: the room of a gap.
            Color.clear.frame(height: 0)
        } else if lyrics.isSynced {
            lineRow(index, line: line)
        } else {
            lineText(lyrics.lines[line].text)
        }
    }

    private func lineRow(_ index: Int, line: Int) -> some View {
        lineContent(index, line: line)
            .contentShape(Rectangle())
            .background {
                if hovered == index {
                    JGShape(.medium).fill(JGColor.textPrimary.opacity(JGMetrics.lyricsHoverWashOpacity)).padding(-JGSpacing.xs)
                }
            }
            .onHover { inside in hover(index, inside) }
            .onTapGesture { play(from: line) }
            .accessibilityAddTraits(index == motion.active ? [.isSelected, .isButton] : .isButton)
            .accessibilityAction { play(from: line) }
    }

    @ViewBuilder
    private func lineContent(_ index: Int, line: Int) -> some View {
        let lyricLine = lyrics.lines[line]
        if index == motion.active, !(lyricLine.words ?? []).isEmpty {
            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !playback.isPlaying)) { _ in
                wordText(lyricLine, line: line)
                    .jgTextStyle(.lyric)
                    .lineSpacing(JGMetrics.lyricsLineSpacing)
                    .fixedSize(horizontal: false, vertical: true)
            }
        } else {
            lineText(lyricLine.text)
        }
    }

    private func lineText(_ text: String) -> some View {
        Text(verbatim: text)
            .jgTextStyle(.lyric)
            .lineSpacing(JGMetrics.lyricsLineSpacing)
            .foregroundStyle(JGColor.textPrimary)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// The line sung with its words: sung ones bright, the one being sung brightening with its time, the rest dim.
    private func wordText(_ line: LyricLine, line index: Int) -> Text {
        let end = LyricsTiming.lineEnd(lyrics.lines, index: index, duration: playback.duration)
        let progress = LyricsTiming.wordsAt(line, time: playback.mediaSeconds, lineEnd: end)
        let dim = JGMetrics.lyricsUnsungWordOpacity
        var pieces: [Text] = []
        var cursor = line.text.startIndex
        for (position, word) in (line.words ?? []).enumerated() {
            guard let range = line.text.range(of: word.text, range: cursor ..< line.text.endIndex) else { continue }
            let alpha = position < progress.sung ? 1 : position == progress.sung ? dim + (1 - dim) * progress.partial : dim
            pieces
                .append(Text(verbatim: String(line.text[cursor ..< range.upperBound])).foregroundStyle(JGColor.textPrimary.opacity(alpha)))
            cursor = range.upperBound
        }
        let restAlpha = progress.sung >= (line.words?.count ?? 0) ? 1 : dim
        pieces.append(Text(verbatim: String(line.text[cursor...])).foregroundStyle(JGColor.textPrimary.opacity(restAlpha)))
        return pieces.reduce(Text(verbatim: ""), +)
    }

    /// Lines fade out toward the top and the bottom (only when the column is taller than both fades).
    private var edgeFade: some View {
        let edge = size.height > 2 * JGMetrics.lyricsEdgeFade ? JGMetrics.lyricsEdgeFade / size.height : 0
        return LinearGradient(
            stops: [
                .init(color: edge > 0 ? .clear : .black, location: 0), .init(color: .black, location: edge),
                .init(color: .black, location: 1 - edge), .init(color: edge > 0 ? .clear : .black, location: 1),
            ],
            startPoint: .top, endPoint: .bottom
        )
    }

    // MARK: Input

    private func hover(_ index: Int, _ inside: Bool) {
        withAnimation(reducesMotion ? nil : JGMotion.curve(JGMetrics.fadeDuration)) {
            if inside {
                hovered = index
            } else if hovered == index {
                hovered = nil
            }
        }
        if inside {
            NSCursor.pointingHand.push()
        } else {
            NSCursor.pop()
        }
    }

    private func play(from line: Int) {
        motion.choose()
        playback.seek(to: lyrics.lines[line].start)
    }

    private struct ConfigureKey: Equatable {
        let height: CGFloat
        let anchor: CGFloat
        let isMotionOn: Bool
    }
}

/// Tells the motion when the player's time or state changes; on its own, so the rows do not redraw on every tick.
private struct MotionReports: View {
    let playback: PlaybackController
    let motion: LinesMotion

    var body: some View {
        Color.clear
            .onChange(of: playback.currentTime) { motion.report() }
            .onChange(of: playback.isPlaying) { motion.report() }
    }
}

/// Three dots where a line would be, through a pause of three seconds or more: while it lasts they fill one by one
/// and breathe, and fade at its very end.
private struct PauseDots: View {
    let start: Double
    let end: Double
    let isActive: Bool
    let playback: PlaybackController
    let height: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reducesMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !(isActive && playback.isPlaying))) { context in
            let time = playback.mediaSeconds
            let progress = end > start ? min(max((time - start) / (end - start), 0), 1) : 1
            let phase = context.date.timeIntervalSinceReferenceDate / JGMetrics.lyricsDotPeriod * 2 * .pi
            let breath = isActive && !reducesMotion ? 1 + JGMetrics.lyricsDotBreath * sin(phase) : 1
            HStack(spacing: JGMetrics.lyricsDotSide) {
                ForEach(0 ..< 3, id: \.self) { dot in
                    let fill = isActive ? min(max(progress * 3 - Double(dot), 0), 1) : 1
                    Circle()
                        .fill(JGColor.textPrimary)
                        .frame(width: JGMetrics.lyricsDotSide, height: JGMetrics.lyricsDotSide)
                        .scaleEffect(breath)
                        .opacity(JGMetrics.lyricsUnsungWordOpacity + (1 - JGMetrics.lyricsUnsungWordOpacity) * fill)
                }
            }
            .opacity(isActive ? min(max((end - time) / JGMetrics.lyricsLookingDelay, 0), 1) : 1)
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}
