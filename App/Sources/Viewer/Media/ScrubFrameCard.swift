import JGDesign
import JGModel
import JGPlayback
import SwiftUI

/// The card above a video's seek bar while the pointer rests on the bar (WIN-092): the frame at that time, in the
/// video's shape and fitted to `JGMetrics.scrubFrameMaxWidth` × `scrubFrameMaxHeight`, and the time under it. A
/// floating panel's surface (glass, hairline, shadow), the frame's corners concentric with the card's. Before the
/// first frame arrives only the time shows.
struct ScrubFrameCard: View {
    let image: CGImage?
    let seconds: Double
    let frameSize: CGSize

    private static let inset = JGSpacing.xxs

    var body: some View {
        VStack(spacing: Self.inset) {
            if let image {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .scaledToFill()
                    .frame(width: frameSize.width, height: frameSize.height)
                    .clipShape(JGShape(.large).inset(by: Self.inset))
            }
            Text(verbatim: DurationFormat.positional(seconds) ?? "0:00")
                .jgTextStyle(.mono)
                .foregroundStyle(JGColor.textPrimary)
                .monospacedDigit()
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, Self.inset)
                .padding(.bottom, Self.inset / 2)
        }
        .padding(Self.inset)
        .jgPanelBackground(JGColor.bgRaised, in: JGShape(.large))
        .overlay(JGShape(.large).strokeBorder(JGColor.lineHair, lineWidth: JGMetrics.outlineWidth))
        .shadow(color: .black.opacity(JGMetrics.toastShadowOpacity), radius: JGMetrics.toastShadowRadius)
        .fixedSize()
        .accessibilityHidden(true)
    }
}

/// Shows `ScrubFrameCard` above a video's seek bar at `hover` (nil: none), centred on the pointer and kept over the
/// bar; reads the frames as the pointer moves and lets the file go when the video changes or the bar goes.
struct ScrubFrameOverlay: ViewModifier {
    let hover: JGScrubberHover?
    let playback: PlaybackController
    let barWidth: CGFloat
    @State private var reader = ScrubFrameReader()
    /// The card's measured size, to place it above the bar.
    @State private var cardSize = CGSize.zero
    @Environment(\.displayScale) private var displayScale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .topLeading) {
                if let hover, !reader.isUnreadable {
                    ScrubFrameCard(image: reader.image, seconds: seconds(hover), frameSize: frameSize)
                        .onGeometryChange(for: CGSize.self) { $0.size } action: { cardSize = $0 }
                        .offset(
                            x: Self.leading(of: cardSize.width, at: hover.x, over: barWidth),
                            y: -(cardSize.height + JGSpacing.xxs)
                        )
                        .allowsHitTesting(false)
                        .transition(.opacity)
                }
            }
            .animation(reduceMotion ? nil : JGMotion.curve(JGMetrics.dropMarkFadeDuration), value: hover == nil)
            .onChange(of: hover) {
                guard let url = playback.queue.current?.url else { return }
                let pixels = CGSize(width: frameSize.width * displayScale, height: frameSize.height * displayScale)
                reader.hover(hover.map(seconds), url: url, pixels: pixels)
            }
            .onChange(of: playback.queue.current?.url) { reader.close() }
            .onDisappear { reader.close() }
    }

    /// The time under the pointer, inside the video (its very end has no frame to show).
    private func seconds(_ hover: JGScrubberHover) -> Double {
        min(max(hover.seconds, 0), max((playback.duration ?? hover.seconds) - Self.endMargin, 0))
    }

    private static let endMargin = 0.05

    /// The video's shape fitted to the card's frame box.
    private var frameSize: CGSize {
        let video = playback.info?.videoSize ?? CGSize(width: 16, height: 9)
        let scale = min(
            JGMetrics.scrubFrameMaxWidth / max(video.width, 1), JGMetrics.scrubFrameMaxHeight / max(video.height, 1)
        )
        return CGSize(width: (video.width * scale).rounded(), height: (video.height * scale).rounded())
    }

    /// The card's leading edge: centred on the pointer, kept over the bar (centred on it when wider).
    static func leading(of width: CGFloat, at x: CGFloat, over barWidth: CGFloat) -> CGFloat {
        guard width < barWidth else { return (barWidth - width) / 2 }
        return min(max(x - width / 2, 0), barWidth - width)
    }
}
