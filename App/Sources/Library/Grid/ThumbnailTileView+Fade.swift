import AppKit
import JGDesign

/// The tile's fades: its hover outline, and a selection changed with the mouse (0.7.0, WIN-128).
extension ThumbnailTileView {
    func fadeHover() {
        for (layer, keyPath) in Self.fadedKeys(backgroundLayer, borderLayer) {
            let fade = CABasicAnimation(keyPath: keyPath)
            fade.duration = JGMetrics.fadeDuration
            fade.timingFunction = JGMotion.timing
            layer.add(fade, forKey: keyPath)
        }
    }

    /// Selects or clears the tile. A mouse's change fades the accent wash and edge from where they are drawn now (a fade
    /// running turns there); the keyboard's is at once and ends a running fade (0.7.0, WIN-128).
    func setSelected(_ selected: Bool, fading: Bool) {
        guard selected != isSelected else { return }
        let keys = Self.fadedKeys(backgroundLayer, borderLayer)
        guard fading else {
            keys.forEach { $0.layer.removeAnimation(forKey: $0.keyPath) }
            isSelected = selected
            return
        }
        let from = keys.map { ($0.layer.presentation() ?? $0.layer).value(forKeyPath: $0.keyPath) }
        isSelected = selected
        for ((layer, keyPath), start) in zip(keys, from) {
            let fade = CABasicAnimation(keyPath: keyPath)
            fade.fromValue = start
            fade.duration = JGMetrics.fadeDuration
            fade.timingFunction = JGMotion.timing
            layer.add(fade, forKey: keyPath)
        }
    }

    private static func fadedKeys(_ background: CALayer, _ border: CALayer) -> [(layer: CALayer, keyPath: String)] {
        [(background, "backgroundColor"), (border, "borderColor"), (border, "borderWidth")]
    }
}
