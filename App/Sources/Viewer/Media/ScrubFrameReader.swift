import AVFoundation
import CoreGraphics
import JGDesign
import Observation

/// Reads the frame under the pointer over a video's seek bar (WIN-092): while the pointer moves, the keyframe before
/// the time (fast); once it rests `JGMetrics.scrubFrameExactDelay`, the exact frame. One read at a time: a newer
/// place replaces one still waiting, so a quick sweep shows frames as fast as they decode without a queue behind it.
/// Kept open `JGMetrics.scrubFrameKeepOpen` after the pointer leaves; a file AVFoundation cannot read shows no frame.
@MainActor
@Observable
final class ScrubFrameReader {
    /// The last frame read.
    private(set) var image: CGImage?
    /// The file gave no frame: the card is not shown.
    private(set) var isUnreadable = false
    /// Hears every read's result (a new `image`, or `isUnreadable`), for AppKit users such as the grid's tiles.
    @ObservationIgnored var onChange: (() -> Void)?

    private struct Request {
        let seconds: Double
        let isExact: Bool
    }

    @ObservationIgnored private var url: URL?
    @ObservationIgnored private var fast: FrameSource?
    @ObservationIgnored private var exact: FrameSource?
    @ObservationIgnored private var wanted: Request?
    @ObservationIgnored private var isReading = false
    @ObservationIgnored private var exactTask: Task<Void, Never>?
    @ObservationIgnored private var closeTask: Task<Void, Never>?

    /// The pointer rests at `seconds` over the bar of the video at `url`; nil: it left the bar.
    /// `pixels`: the largest frame wanted (the card's frame at the screen's scale).
    func hover(_ seconds: Double?, url: URL, pixels: CGSize) {
        exactTask?.cancel()
        guard let seconds else {
            wanted = nil
            closeLater()
            return
        }
        closeTask?.cancel()
        open(url, pixels: pixels)
        guard !isUnreadable else { return }
        want(Request(seconds: seconds, isExact: false))
        exactTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(JGMetrics.scrubFrameExactDelay))
            guard !Task.isCancelled else { return }
            self?.want(Request(seconds: seconds, isExact: true))
        }
    }

    /// Lets the file go (the video changed or the pointer stayed away).
    func close() {
        exactTask?.cancel()
        closeTask?.cancel()
        fast?.cancel()
        exact?.cancel()
        fast = nil
        exact = nil
        url = nil
        wanted = nil
        isReading = false
        image = nil
        isUnreadable = false
    }

    private func open(_ url: URL, pixels: CGSize) {
        guard url != self.url else { return }
        close()
        self.url = url
        let asset = AVURLAsset(url: url)
        fast = FrameSource(asset, pixels: pixels, toleranceBefore: .positiveInfinity)
        exact = FrameSource(asset, pixels: pixels, toleranceBefore: .zero)
    }

    private func want(_ request: Request) {
        wanted = request
        if !isReading {
            readNext()
        }
    }

    private func readNext() {
        guard let request = wanted, let source = request.isExact ? exact : fast else { return }
        wanted = nil
        isReading = true
        let url = url
        let time = CMTime(seconds: max(0, request.seconds), preferredTimescale: 600)
        Task { [weak self] in
            let image = await source.image(at: time)
            // A stale read of a file closed meanwhile changes nothing.
            guard let self, self.url == url else { return }
            isReading = false
            if let image {
                self.image = image
            } else if self.image == nil {
                isUnreadable = true
            }
            onChange?()
            readNext()
        }
    }

    private func closeLater() {
        closeTask?.cancel()
        closeTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(JGMetrics.scrubFrameKeepOpen))
            guard !Task.isCancelled else { return }
            self?.close()
        }
    }
}

/// An image generator set up once and then only asked for frames, which AVFoundation allows from any thread.
private final class FrameSource: @unchecked Sendable {
    private let generator: AVAssetImageGenerator

    init(_ asset: AVAsset, pixels: CGSize, toleranceBefore: CMTime) {
        generator = AVAssetImageGenerator(asset: asset)
        // Upright for videos filmed turned.
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = pixels
        generator.requestedTimeToleranceBefore = toleranceBefore
        generator.requestedTimeToleranceAfter = .zero
    }

    func image(at time: CMTime) async -> CGImage? {
        try? await generator.image(at: time).image
    }

    func cancel() {
        generator.cancelAllCGImageGeneration()
    }
}
