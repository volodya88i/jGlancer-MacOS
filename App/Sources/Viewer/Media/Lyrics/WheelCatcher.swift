import AppKit
import SwiftUI

/// Takes the scroll wheel over the song's text, so it scrolls the text and never reaches the player underneath (no
/// swipe to the next song). Every other event passes through to the SwiftUI views above it.
struct WheelCatcher: NSViewRepresentable {
    /// Points to move the text by: positive moves it up.
    let onWheel: (CGFloat) -> Void
    /// One notch of a mouse wheel.
    let notch: CGFloat

    func makeNSView(context _: Context) -> WheelView {
        WheelView(frame: .zero)
    }

    func updateNSView(_ view: WheelView, context _: Context) {
        view.onWheel = onWheel
        view.notch = notch
    }

    final class WheelView: NSView {
        var onWheel: ((CGFloat) -> Void)?
        var notch: CGFloat = 0

        override func hitTest(_ point: NSPoint) -> NSView? {
            NSApp.currentEvent?.type == .scrollWheel ? super.hitTest(point) : nil
        }

        override func scrollWheel(with event: NSEvent) {
            let delta = event.hasPreciseScrollingDeltas ? event.scrollingDeltaY : event.scrollingDeltaY * notch
            onWheel?(-delta)
        }
    }
}
