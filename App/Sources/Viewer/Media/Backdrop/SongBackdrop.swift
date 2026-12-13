import JGPlayback
import JGSettings
import SwiftUI

/// The live backdrop for the song shown (MAC-074): its cover's colors, and a few seconds after it opens, its bass
/// (eased in, WIN-127). Behind the audio player instead of the blurred cover.
struct SongBackdrop: View {
    let cover: CGImage?
    let url: URL?
    let playback: PlaybackController
    let isRunning: Bool
    let rate: LiveBackdropRate
    @State private var model = LiveBackdropModel()

    var body: some View {
        LiveBackdrop(model: model, playback: playback, isRunning: isRunning, rate: rate)
            .task(id: cover) {
                let cover = cover
                await model.setColors(Task.detached { cover.map(CoverPalette.colors(of:)) }.value)
            }
            .task(id: url) {
                model.setEnvelope(nil)
                guard let url else { return }
                try? await Task.sleep(for: .seconds(2))
                guard !Task.isCancelled else { return }
                let envelope = await BassEnvelope.read(url)
                if !Task.isCancelled {
                    model.setEnvelope(envelope)
                }
            }
    }
}
