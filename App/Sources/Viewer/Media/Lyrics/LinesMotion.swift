import AppKit
import JGDesign
import JGLyrics
import JGPlayback
import Observation
import SwiftUI

/// One thing in the column (a line, a pause's dots, a short break): where it is laid out and its motion. Rows observe
/// only their own slot, so a frame redraws only what moved.
@MainActor
@Observable
final class SlotMotion {
    /// How far the column is scrolled for this slot (each follows on its own), how bright it is (0 dim, 1 sung), how
    /// far it has appeared.
    var scroll = 0.0
    var emphasis = 0.0
    var appear = 1.0
    @ObservationIgnored var velocity = 0.0
    @ObservationIgnored var goal = 0.0
    @ObservationIgnored var top = 0.0
    @ObservationIgnored var height = 0.0
    @ObservationIgnored var isPlaced = false
}

/// The song text's motion (MAC-077), Windows' `LyricsView.Motion` ported as it is: every slot follows the column's
/// scroll goal on its own critically damped spring, solved exactly each frame; when the goal moves to the next line,
/// the slots below the one sung last start a little later each, so the lines spread apart and close up again as a wave
/// (going back to an earlier line, the slots above it do, so lines never cross). Brightness and size ease toward the
/// line sung; a new text rises in line by line. Frames run only while something moves, else one wake at the next
/// line's start. Reduce Motion: every change is immediate.
@MainActor
@Observable
final class LinesMotion {
    let lyrics: SongLyrics
    let slots: [SlotMotion]
    /// The slot of the line sung, or -1.
    private(set) var active = -1
    /// The intro's dots come first when the first line starts late.
    @ObservationIgnored let hasLead: Bool
    @ObservationIgnored weak var playback: PlaybackController?
    /// The song these lines belong to: once the player moves on, their time stops.
    @ObservationIgnored var song: URL?
    @ObservationIgnored weak var clock: LinesClock.ClockView?
    @ObservationIgnored var isMotionOn = true
    @ObservationIgnored private var height = 0.0
    @ObservationIgnored private var anchor = Double(JGMetrics.lyricsAnchor)
    @ObservationIgnored private var lastTime = 0.0
    @ObservationIgnored private var lastFrame = 0.0
    @ObservationIgnored private var manualUntil = 0.0
    @ObservationIgnored private var manualScroll = 0.0
    @ObservationIgnored private var goal = Double.nan
    @ObservationIgnored private var waveAt = 0.0
    @ObservationIgnored private var waveOrigin = -1
    @ObservationIgnored private var waveBack = false
    @ObservationIgnored private var lastActive = -1
    @ObservationIgnored private var appearStart = 0.0
    @ObservationIgnored private var isPlaced = false
    @ObservationIgnored private var wake: Task<Void, Never>?
    /// Developer checks: called after every frame with the song's time.
    @ObservationIgnored static var trace: ((LinesMotion, Double) -> Void)?

    init(lyrics: SongLyrics) {
        self.lyrics = lyrics
        hasLead = lyrics.isSynced && (lyrics.lines.first?.start ?? 0) >= LyricsTiming.shortestPause
        slots = (0 ..< lyrics.lines.count + (hasLead ? 1 : 0)).map { _ in SlotMotion() }
    }

    var isSynced: Bool {
        lyrics.isSynced
    }

    /// The line of a slot (-1: the intro's dots).
    func line(ofSlot slot: Int) -> Int {
        hasLead ? slot - 1 : slot
    }

    private static var clock: Double {
        CACurrentMediaTime()
    }

    /// The song's time now; still once the player has moved to another song.
    private var time: Double {
        guard let playback, playback.queue.current?.url == song else { return lastTime }
        lastTime = playback.mediaSeconds
        return lastTime
    }

    // MARK: Layout

    /// A row laid out at `frame` (in the column, before its motion).
    func place(_ slot: Int, _ frame: CGRect) {
        guard slots.indices.contains(slot) else { return }
        let motion = slots[slot]
        motion.top = frame.minY
        motion.height = frame.height
        motion.isPlaced = true
        guard !isPlaced, slots.allSatisfy(\.isPlaced) else { return }
        // A new text rises in line by line.
        isPlaced = true
        if isMotionOn {
            appearStart = Self.clock
            for slot in slots {
                slot.appear = 0
            }
        }
        snap()
    }

    /// The column's height and where the line sung sits in it; everything at its place at once when they change.
    func configure(height: Double, anchor: Double, isMotionOn: Bool) {
        self.isMotionOn = isMotionOn
        guard height != self.height || anchor != self.anchor else { return }
        self.height = height
        self.anchor = anchor
        snap()
    }

    /// Everything at its place at once (a new size, a new text).
    func snap() {
        guard isPlaced, height > 0 else { return }
        if !isSynced, manualUntil == 0 {
            // Unsynced text starts at its top, a little below the column's edge.
            manualScroll = -Double(JGMetrics.lyricsEdgeFade)
            manualUntil = .infinity
        }
        let time = time
        let now = Self.clock
        let goal = goalAt(time: time, now: now)
        let active = activeSlot(time)
        self.goal = goal
        lastActive = active
        self.active = active
        for (index, slot) in slots.enumerated() {
            (slot.scroll, slot.goal, slot.velocity) = (goal, goal, 0)
            slot.emphasis = index == active ? 1 : 0
        }
        requestFrame()
    }

    // MARK: Input

    /// The player's time or state changed (a report, a seek, play or pause).
    func report() {
        requestFrame()
    }

    /// A line was chosen: the text follows the song again.
    func choose() {
        manualUntil = 0
        requestFrame()
    }

    /// Scrolls by hand; synced text goes back to the line sung a few seconds later.
    func scroll(by delta: Double) {
        guard let last = slots.last else { return }
        let now = Self.clock
        if now >= manualUntil {
            // From where the column is drawn now.
            manualScroll = goal.isNaN ? 0 : goal
        }
        manualScroll = min(max(manualScroll + delta, -height * anchor), max(0, last.top + last.height - height * anchor))
        manualUntil = isSynced ? now + JGMetrics.lyricsWheelReturn : .infinity
        requestFrame()
    }

    // MARK: Frames

    func requestFrame() {
        wake?.cancel()
        wake = nil
        if clock?.isRunning != true {
            lastFrame = Self.clock
        }
        clock?.run(true)
    }

    /// One frame: every slot moves on; then frames go on, or stop until the next line.
    func frame() {
        guard isPlaced else { return }
        let now = Self.clock
        let step = min(max(now - lastFrame, 0), 0.05)
        lastFrame = now
        let time = time
        let moving = self.step(step, now: now, time: time)
        Self.trace?(self, time)
        // Unlike Windows, timed words and a pause's dots draw on their own clocks: frames stop once nothing moves.
        if !moving {
            clock?.run(false)
            scheduleWake(time: time, now: now)
        }
    }

    /// Where the column should be scrolled: the line sung at the anchor, or where the hand left it.
    private func goalAt(time: Double, now: Double) -> Double {
        if now < manualUntil || !isSynced {
            return manualScroll
        }
        let slot = slots[max(0, activeSlot(time))]
        return slot.top + slot.height / 2 - height * anchor
    }

    /// The slot of the line sung at `time` (the intro's dots before the first line), or -1.
    func activeSlot(_ time: Double) -> Int {
        guard isSynced, !slots.isEmpty else { return -1 }
        let line = LyricsTiming.lineAt(lyrics.lines, time: time)
        if line < 0 {
            return hasLead ? 0 : -1
        }
        return min(hasLead ? line + 1 : line, slots.count - 1)
    }

    /// The intro's dots, or a break of three seconds or more.
    func isDots(_ slot: Int) -> Bool {
        let line = line(ofSlot: slot)
        guard line >= 0 else { return slot == 0 && hasLead }
        guard lyrics.isSynced, lyrics.lines[line].isBreak else { return false }
        let end = LyricsTiming.lineEnd(lyrics.lines, index: line, duration: playback?.duration)
        return end - lyrics.lines[line].start >= LyricsTiming.shortestPause
    }

    /// Nothing moves now: one wake for the next line's start (or the end of a hand scroll).
    private func scheduleWake(time: Double, now: Double) {
        var wait: Double?
        if manualUntil > now, manualUntil < .infinity {
            wait = manualUntil - now
        }
        if let playback, playback.isPlaying, isSynced {
            let line = LyricsTiming.lineAt(lyrics.lines, time: time)
            if line + 1 < lyrics.lines.count {
                let untilNext = (lyrics.lines[line + 1].start - time) / Double(max(playback.rate, 0.1))
                wait = min(wait ?? untilNext, untilNext)
            }
        }
        guard let wait else { return }
        wake = Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(0.005, wait)))
            guard !Task.isCancelled else { return }
            self?.requestFrame()
        }
    }
}

extension LinesMotion {
    /// Moves every slot one frame on; true while anything is still on its way.
    private func step(_ seconds: Double, now: Double, time: Double) -> Bool {
        let goal = goalAt(time: time, now: now)
        let active = activeSlot(time)
        startWaveIfNeeded(goal: goal, now: now)
        lastActive = active
        if self.active != active {
            self.active = active
        }
        let omega = JGMetrics.lyricsSpringRate
        let easing = 1 - exp(-seconds / JGMetrics.lyricsEmphasisEase)
        let firstVisible = firstVisibleSlot()
        var moving = false
        for (index, slot) in slots.enumerated() {
            let steps = waveBack ? waveOrigin - index : index - waveOrigin
            let delay = !isMotionOn || waveOrigin < 0 ? 0 : JGMetrics.lyricsWaveStep * Double(min(max(steps, 0), 12))
            if now - waveAt >= delay {
                slot.goal = goal
            } else {
                moving = true
            }
            let emphasis = isSynced && index == active ? 1.0 : 0
            guard isMotionOn else {
                (slot.scroll, slot.velocity, slot.emphasis, slot.appear) = (slot.goal, 0, emphasis, 1)
                continue
            }
            moving = spring(slot, omega: omega, seconds: seconds) || moving
            moving = ease(slot, to: emphasis, by: easing) || moving
            moving = appear(slot, index: index, firstVisible: firstVisible, now: now) || moving
        }
        return moving
    }

    /// A new goal: the wave starts at the line that was sung. Going on, the lines above it move at once and the ones
    /// below follow; going back (a click on an earlier line) the other way round, so a line never runs into one that
    /// has not moved yet.
    private func startWaveIfNeeded(goal: Double, now: Double) {
        guard self.goal.isNaN || abs(goal - self.goal) > 0.01 else { return }
        waveAt = now
        waveOrigin = now < manualUntil || lastActive < 0 ? -1 : lastActive
        waveBack = !self.goal.isNaN && goal < self.goal
        self.goal = goal
    }

    /// The critically damped spring, solved exactly for this frame; true while it moves.
    private func spring(_ slot: SlotMotion, omega: Double, seconds: Double) -> Bool {
        let offset = slot.scroll - slot.goal
        let velocity = slot.velocity
        let decay = exp(-omega * seconds)
        let scroll = slot.goal + (offset + (velocity + omega * offset) * seconds) * decay
        let newVelocity = (velocity - omega * (velocity + omega * offset) * seconds) * decay
        if abs(scroll - slot.goal) < 0.2, abs(newVelocity) < 0.5 {
            if slot.scroll != slot.goal {
                slot.scroll = slot.goal
            }
            slot.velocity = 0
            return false
        }
        slot.scroll = scroll
        slot.velocity = newVelocity
        return true
    }

    private func ease(_ slot: SlotMotion, to emphasis: Double, by ease: Double) -> Bool {
        guard slot.emphasis != emphasis else { return false }
        let next = slot.emphasis + (emphasis - slot.emphasis) * ease
        slot.emphasis = abs(next - emphasis) < 0.002 ? emphasis : next
        return slot.emphasis != emphasis
    }

    /// A new text's slots rise in one after another from the first one shown.
    private func appear(_ slot: SlotMotion, index: Int, firstVisible: Int, now: Double) -> Bool {
        guard slot.appear < 1 else { return false }
        let top = slot.top - slot.scroll
        let visible = top < height && top + slot.height > 0
        let order = Double(max(0, index - firstVisible))
        let progress = (now - appearStart - order * JGMetrics.lyricsAppearStagger) / JGMetrics.lyricsAppearDuration
        slot.appear = visible ? 1 - pow(1 - min(max(progress, 0), 1), 3) : 1
        return slot.appear < 1
    }

    private func firstVisibleSlot() -> Int {
        slots.firstIndex { $0.top + $0.height - $0.scroll > 0 } ?? 0
    }
}

/// Drives a text's frames from the screen's refreshes (`CADisplayLink`), only while asked; nothing in a hidden window.
struct LinesClock: NSViewRepresentable {
    let motion: LinesMotion

    func makeNSView(context _: Context) -> ClockView {
        let view = ClockView()
        view.motion = motion
        motion.clock = view
        return view
    }

    func updateNSView(_ view: ClockView, context _: Context) {
        view.motion = motion
        motion.clock = view
    }

    static func dismantleNSView(_ view: ClockView, coordinator _: ()) {
        view.stop()
    }

    final class ClockView: NSView {
        weak var motion: LinesMotion?
        private var link: CADisplayLink?
        private(set) var isRunning = false

        override func hitTest(_: NSPoint) -> NSView? {
            nil
        }

        func run(_ running: Bool) {
            isRunning = running
            if running, link == nil, window != nil {
                let link = displayLink(target: self, selector: #selector(tick))
                link.add(to: .main, forMode: .common)
                self.link = link
            }
            link?.isPaused = !running
        }

        func stop() {
            link?.invalidate()
            link = nil
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window == nil {
                stop()
            } else if isRunning {
                run(true)
            }
        }

        @objc private func tick() {
            motion?.frame()
        }
    }
}
