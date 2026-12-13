import AppKit
import JGDesign

/// `-JGScrubFrameCheck <folder>` with `-JGOpen <video>` (and -JGMute YES): pauses the video, rests the pointer over
/// the seek bar at a third of it (synthetic mouse-moved events), then at its far right, and snapshots the window each
/// time (`scrub-frame-1.png`, `-2.png`: the card should sit above the bar, the second kept inside the bar's right end),
/// then leaves the bar and snapshots `scrub-frame-gone.png` (WIN-092, MAC-065).
@MainActor
enum ScrubFrameCheck {
    static func run(appModel: AppModel, window: NSWindow?, folder: URL) async {
        try? await Task.sleep(for: .milliseconds(800))
        guard let model = appModel.mediaViewer, let window, let scrubber = window.contentView.flatMap(find) else {
            log("no video player")
            return
        }
        if model.playback.isPlaying {
            model.perform(.togglePlay)
        }
        model.isChromeVisible = true
        try? await Task.sleep(for: .milliseconds(300))
        for (index, place) in [0.33, 0.98].enumerated() {
            let point = scrubber.convert(CGPoint(x: scrubber.bounds.width * place, y: scrubber.bounds.midY), to: nil)
            scrubber.mouseEntered(with: mouseEvent(.mouseEntered, at: point, in: window))
            scrubber.mouseMoved(with: mouseEvent(.mouseMoved, at: point, in: window))
            try? await Task.sleep(for: .milliseconds(700))
            DeveloperHooks.snapshot(window, to: folder.appendingPathComponent("scrub-frame-\(index + 1).png"))
            log("rested at \(Int(place * 100)) % of the bar")
        }
        scrubber.mouseExited(with: mouseEvent(.mouseExited, at: .zero, in: window))
        try? await Task.sleep(for: .milliseconds(400))
        DeveloperHooks.snapshot(window, to: folder.appendingPathComponent("scrub-frame-gone.png"))
        log("left the bar")
    }

    private static func mouseEvent(_ type: NSEvent.EventType, at point: CGPoint, in window: NSWindow) -> NSEvent {
        if type == .mouseMoved {
            return NSEvent.mouseEvent(
                with: type, location: point, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                context: nil, eventNumber: 0, clickCount: 0, pressure: 0
            ) ?? NSEvent()
        }
        return NSEvent.enterExitEvent(
            with: type, location: point, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
            context: nil, eventNumber: 0, trackingNumber: 0, userData: nil
        ) ?? NSEvent()
    }

    private static func find(_ view: NSView) -> ScrubberView? {
        (view as? ScrubberView) ?? view.subviews.lazy.compactMap(find).first
    }

    private static func log(_ line: String) {
        DeveloperHooks.log("scrub frame check: " + line)
    }
}
