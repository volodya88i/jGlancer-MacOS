import AppKit
import VisionKit

/// `-JGLiveTextCheck YES` with `-JGOpen <sign.png>` (two lines of text at 40–60 % of its height, from 8 % across):
/// waits for Live Text, logs what it read and whether the overlay takes the pointer over each line but not off the
/// text, then runs Copy Text on the photo and logs what it put on the pasteboard. The pasteboard's text is logged only
/// when Copy Text changed it (never the user's own), and put back after. WIN-094, WIN-097, MAC-068.
@MainActor
enum LiveTextCheck {
    static func run(appModel: AppModel, window: NSWindow?) async {
        try? await Task.sleep(for: .seconds(2.5))
        guard let window, let scroll = window.contentView.flatMap(find) else {
            log("no photo viewer")
            return
        }
        let overlay = scroll.liveText.overlay
        log("read: \(scroll.liveText.transcript.map { $0.replacingOccurrences(of: "\n", with: " | ") } ?? "nothing")")
        let bounds = overlay.bounds
        let places = [("first line", 0.25, 0.56), ("second line", 0.25, 0.44), ("near the top", 0.5, 0.95), ("near the bottom", 0.5, 0.05)]
        for (name, x, y) in places {
            let point = CGPoint(x: bounds.minX + bounds.width * x, y: bounds.minY + bounds.height * y)
            let holder = scroll.liveText.view
            let hit = holder.hitTest(overlay.convert(point, to: holder.superview))
            let taken = hit.map { $0 === overlay || $0.isDescendant(of: overlay) } ?? false
            log("\(name): interactive \(overlay.hasInteractiveItem(at: point)), overlay takes the click \(taken)")
        }
        let pasteboard = NSPasteboard.general
        let saved = pasteboard.string(forType: .string)
        let before = pasteboard.changeCount
        guard let target = appModel.currentTarget else {
            log("Copy Text: no target")
            return
        }
        let start = Date()
        appModel.actions.perform(.copyText, on: target)
        while pasteboard.changeCount == before, Date().timeIntervalSince(start) < 30 {
            try? await Task.sleep(for: .milliseconds(100))
        }
        let seconds = String(format: "%.1f", Date().timeIntervalSince(start))
        if pasteboard.changeCount == before {
            log("Copy Text: the pasteboard did not change in \(seconds) s")
            return
        }
        let copied = pasteboard.string(forType: .string) ?? "nothing"
        log("Copy Text after \(seconds) s: \(copied.replacingOccurrences(of: "\n", with: " | "))")
        pasteboard.clearContents()
        if let saved {
            pasteboard.setString(saved, forType: .string)
        }
    }

    private static func find(_ view: NSView) -> PhotoScrollView? {
        (view as? PhotoScrollView) ?? view.subviews.lazy.compactMap(find).first
    }

    private static func log(_ line: String) {
        DeveloperHooks.log("live text check: " + line)
    }
}
