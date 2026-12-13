import AppKit
import SwiftUI

/// Motion (0.7.0, Windows W-138): one curve for everything that fades, slides or grows, cubic-bezier(0.2, 0.7, 0.2, 1),
/// a quick start and a long soft settle. Springs stay where a gesture hands over its speed (the sidebar, swipes).
/// Reduce Motion (the system's or the app's) turns motion off where it is used.
public enum JGMotion {
    /// The curve over `duration` seconds.
    public static func curve(_ duration: Double) -> Animation {
        .timingCurve(0.2, 0.7, 0.2, 1, duration: duration)
    }

    /// The app's own Reduce Motion setting, for AppKit views (SwiftUI views read `jgReducesMotion`).
    @MainActor public static var isReducedByApp = false

    /// Whether motion is off: the system's Reduce Motion or the app's.
    @MainActor public static var isReduced: Bool {
        isReducedByApp || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    /// The same curve for Core Animation.
    public static var timing: CAMediaTimingFunction {
        CAMediaTimingFunction(controlPoints: 0.2, 0.7, 0.2, 1)
    }

    /// A wave (Settings, Get Info, files appearing): each item starts this much after the one before…
    public static let waveStep: Double = 0.035
    /// …and rises this far while it fades in (12; 8 for small items: a fact in Get Info, a row), over this long.
    public static let waveRise: CGFloat = 12
    public static let waveRiseSmall: CGFloat = 8
    public static let waveDuration: Double = 0.42
    /// No item waits longer than this (12 steps), however long the list.
    public static let waveMaxDelay: Double = 12 * waveStep

    /// A control answering the pointer (a primary button's lift).
    public static let hoverDuration: Double = 0.25
    /// A chosen segment gliding to the next one.
    public static let glideDuration: Double = 0.32

    /// The delay of the item at `index` in a wave.
    public static func waveDelay(_ index: Int) -> Double {
        min(Double(index) * waveStep, waveMaxDelay)
    }
}

public extension EnvironmentValues {
    /// The app's own Reduce Motion setting (D-115), on top of the system's `accessibilityReduceMotion`.
    @Entry var jgReducesMotion: Bool = false
}

public extension View {
    /// Comes in as item `index` of a wave: fades in while rising `rise` points into place, `JGMotion.waveDelay(index)`
    /// after the wave starts (when the view appears). Still under Reduce Motion (the system's or the app's).
    func jgWave(_ index: Int, rise: CGFloat = JGMotion.waveRise) -> some View {
        modifier(JGWaveIn(index: index, rise: rise))
    }
}

private struct JGWaveIn: ViewModifier {
    let index: Int
    let rise: CGFloat
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @Environment(\.jgReducesMotion) private var appReducesMotion
    @State private var isIn = false

    func body(content: Content) -> some View {
        // Windows without the app's environment (Get Info) read the app's setting directly.
        let shown = isIn || systemReduceMotion || appReducesMotion || JGMotion.isReducedByApp
        content
            .opacity(shown ? 1 : 0)
            .offset(y: shown ? 0 : rise)
            .onAppear {
                guard !isIn else { return }
                withAnimation(JGMotion.curve(JGMotion.waveDuration).delay(JGMotion.waveDelay(index))) {
                    isIn = true
                }
            }
    }
}
