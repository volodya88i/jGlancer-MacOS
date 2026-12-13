import AppKit
import JGDesign
import VisionKit

/// Live Text on the viewer's photo (WIN-097, as in Preview): once a photo has been shown `JGMetrics.liveTextDelay`,
/// VisionKit reads its text on the device, and the text can then be selected right on the photo with the pointer
/// (an I-beam over words), copied with ⌘C or the selection's menu (Copy, Look Up, Translate…). Links, dates and
/// addresses work as in Preview. Elsewhere on the photo clicks and drags go through to the viewer (swipes, panning).
/// The overlay covers the image view, so it follows zoom and pan; nothing is stored.
@MainActor
final class LiveText: NSObject, ImageAnalysisOverlayViewDelegate {
    let overlay = ImageAnalysisOverlayView()
    /// What goes over the image view: the overlay in a holder that passes clicks off the text through.
    let view = PassThroughHolder()
    private static let analyzer = ImageAnalyzer()
    private var task: Task<Void, Never>?
    /// The image the current analysis was made from.
    private var analyzed: CGImage?

    override init() {
        super.init()
        overlay.delegate = self
        overlay.preferredInteractionTypes = .automaticTextOnly
        // No Live Text button over the photo: the text is selectable as soon as it is read.
        overlay.isSupplementaryInterfaceHidden = true
        overlay.autoresizingMask = [.width, .height]
        view.autoresizingMask = [.width, .height]
        overlay.frame = view.bounds
        view.addSubview(overlay)
        view.overlay = overlay
    }

    /// Reads `image` after the delay (another photo first drops the old reading; a larger image of the same photo is
    /// read again, its small print sharper).
    func show(_ image: CGImage?, isNewPhoto: Bool) {
        guard ImageAnalyzer.isSupported else { return }
        if isNewPhoto {
            task?.cancel()
            overlay.analysis = nil
            analyzed = nil
        }
        guard let image, image !== analyzed else { return }
        task?.cancel()
        task = Task { [weak self] in
            try? await Task.sleep(for: .seconds(JGMetrics.liveTextDelay))
            guard !Task.isCancelled else { return }
            let analysis = try? await Self.analyzer.analyze(
                image, orientation: .up, configuration: ImageAnalyzer.Configuration([.text])
            )
            guard !Task.isCancelled, let self, let analysis else { return }
            analyzed = image
            overlay.analysis = analysis
        }
    }

    /// The text read from the photo shown, if any (for checks).
    var transcript: String? {
        overlay.analysis?.transcript
    }

    func contentsRect(for _: ImageAnalysisOverlayView) -> CGRect {
        CGRect(x: 0, y: 0, width: 1, height: 1)
    }
}

/// Holds the Live Text overlay and lets it take the pointer only over text it read (or while text is selected, so a
/// click elsewhere clears the selection): everywhere else clicks, drags, the wheel and pinches reach the viewer
/// underneath (swipes, panning, zoom). The overlay itself would take them all.
final class PassThroughHolder: NSView {
    weak var overlay: ImageAnalysisOverlayView?

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let overlay, let hit = super.hitTest(point) else { return nil }
        let local = overlay.convert(point, from: superview)
        return overlay.hasActiveTextSelection || overlay.hasInteractiveItem(at: local) ? hit : nil
    }
}
