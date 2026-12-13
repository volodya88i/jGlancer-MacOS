import AppKit
import JGPlayback
import MediaPlayer

/// The keyboard's media keys (play/pause, next, previous) and the system's Now Playing (D-92, WIN-098): they drive the
/// open video or audio viewer, else the window's mini player. macOS sends the keys to the app that last reported
/// playing, so Now Playing follows every player's start and stop. It shows the song's title (the tag, else the file
/// name), artist, album and cover, and its position, which Control Center's bar moves; Next is offered only while the
/// queue has a next file.
@MainActor
final class MediaKeys {
    private weak var appModel: AppModel?
    /// What Now Playing was last told: only changes are sent, and the position when it drifts from where macOS expects
    /// it (`NowPlayingState.driftLimit`).
    private var shown: NowPlayingState?

    init(appModel: AppModel) {
        self.appModel = appModel
    }

    func start() {
        let center = MPRemoteCommandCenter.shared()
        handle(center.togglePlayPauseCommand) { $0.togglePlay() }
        handle(center.playCommand) { $0.play() }
        handle(center.pauseCommand) { $0.pause() }
        handle(center.nextTrackCommand) { $0.next() }
        handle(center.previousTrackCommand) { $0.previous() }
        center.changePlaybackPositionCommand.isEnabled = true
        center.changePlaybackPositionCommand.addTarget { [weak self] event in
            let seconds = (event as? MPChangePlaybackPositionCommandEvent)?.positionTime
            return MainActor.assumeIsolated {
                guard let self, let seconds else { return .commandFailed }
                return self.changePosition(to: seconds)
            }
        }
        follow()
    }

    /// Control Center's bar moved: the player seeks there.
    func changePosition(to seconds: Double) -> MPRemoteCommandHandlerStatus {
        guard let target else { return .noActionableNowPlayingItem }
        target.playback.seek(to: max(0, seconds))
        update()
        return .success
    }

    private func handle(_ command: MPRemoteCommand, _ action: @escaping @MainActor (Target) -> Void) {
        command.isEnabled = true
        command.addTarget { [weak self] _ in
            MainActor.assumeIsolated {
                guard let target = self?.target else { return .noActionableNowPlayingItem }
                action(target)
                self?.update()
                return .success
            }
        }
    }

    /// Updates Now Playing now and whenever what it reads changes: the player in front, its file, tags, cover, speed,
    /// play state and time.
    private func follow() {
        withObservationTracking {
            update()
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                self?.follow()
            }
        }
    }

    private func update() {
        let info = MPNowPlayingInfoCenter.default()
        guard let target, let item = target.playback.queue.current else {
            if shown != nil {
                shown = nil
                info.nowPlayingInfo = nil
                info.playbackState = .stopped
            }
            return
        }
        let playback = target.playback
        _ = playback.currentTime // Seeks and the shown second: checked for drift below.
        MPRemoteCommandCenter.shared().nextTrackCommand.isEnabled = playback.queue.hasNext
        let state = NowPlayingState(item: item, playback: playback, cover: target.cover)
        guard state.differs(from: shown) else { return }
        shown = state
        info.nowPlayingInfo = state.info
        info.playbackState = playback.isPlaying ? .playing : .paused
    }

    /// The player the keys drive.
    @MainActor
    private enum Target {
        case viewer(MediaViewerModel)
        case miniPlayer(WindowPlayerModel)

        func togglePlay() {
            switch self {
            case let .viewer(model): model.perform(.togglePlay)
            case let .miniPlayer(player): player.togglePlay()
            }
        }

        func play() {
            if !playback.isPlaying {
                togglePlay()
            }
        }

        func pause() {
            if playback.isPlaying {
                togglePlay()
            }
        }

        func next() {
            switch self {
            case let .viewer(model): model.perform(.next)
            case let .miniPlayer(player): player.next()
            }
        }

        func previous() {
            switch self {
            case let .viewer(model): model.perform(.previous)
            case let .miniPlayer(player): player.previous()
            }
        }

        var playback: PlaybackController {
            switch self {
            case let .viewer(model): model.playback
            case let .miniPlayer(player): player.playback
            }
        }

        /// The song's cover, once loaded.
        var cover: CGImage? {
            switch self {
            case let .viewer(model):
                if case let .image(image) = model.cover {
                    image
                } else {
                    nil
                }
            case let .miniPlayer(player): player.cover
            }
        }
    }

    private var target: Target? {
        guard let appModel else { return nil }
        if let viewer = appModel.mediaViewer {
            return .viewer(viewer)
        }
        return appModel.windowPlayer.isOpen ? .miniPlayer(appModel.windowPlayer) : nil
    }
}
