import AppKit
import JGDesign

/// Another folder or album shown: the tiles on screen come in as a diagonal wave from the top left (0.7.0, Windows
/// WIN-113). Each fades in rising `JGMotion.waveRise` over `JGMotion.waveDuration`, (row + column) steps after the
/// first, rows counted from the first visible one, at most 12 steps. Nothing moves under Reduce Motion.
extension GridController {
    /// What the grid shows; a wave runs when it changes and files are there.
    var shownKey: [Int64?] {
        [model.state.rootID, model.state.folderID, model.state.albumID]
    }

    /// Runs the wave after a reload when another folder or album came in.
    func waveIfShownChanged() {
        let key = shownKey
        guard key != lastWaveKey, !model.refs.isEmpty else { return }
        lastWaveKey = key
        guard !JGMotion.isReduced else { return }
        collectionView.layoutSubtreeIfNeeded()
        let geometry = layout.currentGeometry()
        let items = collectionView.indexPathsForVisibleItems().compactMap { path in
            collectionView.item(at: path).map { (index: path.item, item: $0) }
        }
        guard let first = items.map(\.index).min() else { return }
        let firstRow = first / max(geometry.columns, 1)
        let now = CACurrentMediaTime()
        for (index, item) in items {
            guard let layer = item.view.layer else { continue }
            let row = index / max(geometry.columns, 1) - firstRow
            let step = row + index % max(geometry.columns, 1)
            wave(layer, start: now + JGMotion.waveDelay(step))
        }
    }

    private func wave(_ layer: CALayer, start: CFTimeInterval) {
        let below = layer.superlayer?.contentsAreFlipped() == true ? JGMotion.waveRise : -JGMotion.waveRise
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0
        fade.toValue = 1
        let rise = CABasicAnimation(keyPath: "transform.translation.y")
        rise.fromValue = below
        rise.toValue = 0
        rise.isAdditive = true
        for (animation, key) in [(fade, "waveFade"), (rise, "waveRise")] {
            animation.beginTime = start
            animation.duration = JGMotion.waveDuration
            animation.timingFunction = JGMotion.timing
            // Held at its start until its turn comes.
            animation.fillMode = .backwards
            layer.add(animation, forKey: key)
        }
    }
}
