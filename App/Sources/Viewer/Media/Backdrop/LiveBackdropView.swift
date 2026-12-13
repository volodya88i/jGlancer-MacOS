import AppKit
import JGDesign
import JGPlayback
import JGSettings
import Metal
import QuartzCore
import SwiftUI

/// The live backdrop behind songs (MAC-074, Windows WIN-119, WIN-120, WIN-129): drawn at a quarter of the window's
/// resolution and stretched smoothly, at the chosen frame rate while the song plays; still when paused or under Reduce
/// Motion (one frame, drawn again only when the cover, theme or size changes).
struct LiveBackdrop: NSViewRepresentable {
    let model: LiveBackdropModel
    let playback: PlaybackController
    let isRunning: Bool
    let rate: LiveBackdropRate

    func makeNSView(context _: Context) -> LiveBackdropMetalView {
        LiveBackdropMetalView(model: model)
    }

    func updateNSView(_ view: LiveBackdropMetalView, context _: Context) {
        view.playback = playback
        view.run(isRunning, rate: rate)
        if !isRunning {
            // A new accent, theme or cover while it holds still.
            view.needsDisplay = true
        }
    }

    static func dismantleNSView(_ view: LiveBackdropMetalView, coordinator _: ()) {
        view.stop()
    }
}

final class LiveBackdropMetalView: NSView {
    let model: LiveBackdropModel
    weak var playback: PlaybackController?
    private let device = MTLCreateSystemDefaultDevice()
    private let queue: MTLCommandQueue?
    private var pipeline: MTLRenderPipelineState?
    private var link: CADisplayLink?
    private var isRunning = false
    private var rate: LiveBackdropRate = .fps30
    private var lastFrame: CFTimeInterval = 0
    /// The share of the window's pixels drawn.
    private static let resolution: CGFloat = 0.25
    private static let format = MTLPixelFormat.bgra8Unorm_srgb
    /// Frames drawn, and the view shown, for the check.
    private(set) static var framesDrawn = 0
    private(set) weak static var shown: LiveBackdropMetalView?

    private var metalLayer: CAMetalLayer? {
        layer as? CAMetalLayer
    }

    init(model: LiveBackdropModel) {
        self.model = model
        queue = device?.makeCommandQueue()
        super.init(frame: .zero)
        wantsLayer = true
        Self.shown = self
        layerContentsRedrawPolicy = .duringViewResize
        setAccessibilityElement(false)
        model.needsFrame = { [weak self] in
            self?.needsDisplay = true
        }
        Task { [weak self] in
            guard let device = self?.device else { return }
            let pipeline = await LiveBackdropShader.pipeline(device, format: Self.format)
            self?.pipeline = pipeline
            self?.needsDisplay = true
        }
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("not used")
    }

    override func makeBackingLayer() -> CALayer {
        let layer = CAMetalLayer()
        layer.device = device
        layer.pixelFormat = Self.format
        layer.framebufferOnly = true
        layer.isOpaque = true
        layer.magnificationFilter = .linear
        layer.contentsGravity = .resize
        return layer
    }

    override var wantsUpdateLayer: Bool {
        true
    }

    override func updateLayer() {
        render()
    }

    override func hitTest(_: NSPoint) -> NSView? {
        nil
    }

    /// Runs at `rate` frames a second, or holds still.
    func run(_ running: Bool, rate: LiveBackdropRate) {
        self.rate = rate
        isRunning = running
        if running, window != nil {
            if link == nil {
                let link = displayLink(target: self, selector: #selector(step(_:)))
                link.add(to: .main, forMode: .common)
                self.link = link
            }
            let fps = Float(rate.framesPerSecond ?? 0)
            link?.preferredFrameRateRange = rate.framesPerSecond == nil
                ? .default : CAFrameRateRange(minimum: fps / 2, maximum: fps, preferred: fps)
            link?.isPaused = false
        } else {
            link?.isPaused = true
            needsDisplay = true
        }
    }

    func stop() {
        link?.invalidate()
        link = nil
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil {
            stop()
        } else {
            sizeDrawable()
            run(isRunning, rate: rate)
        }
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        sizeDrawable()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        sizeDrawable()
    }

    private func sizeDrawable() {
        let scale = window?.backingScaleFactor ?? 2
        let size = CGSize(
            width: max((bounds.width * scale * Self.resolution).rounded(), 1),
            height: max((bounds.height * scale * Self.resolution).rounded(), 1)
        )
        if metalLayer?.drawableSize != size {
            metalLayer?.drawableSize = size
            needsDisplay = true
        }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    /// A frame at most every 0.9 / rate s, so frames land evenly on the screen's refreshes (WIN-129); every refresh
    /// for the screen's own rate.
    @objc private func step(_ link: CADisplayLink) {
        let interval = rate.framesPerSecond.map { 0.9 / Double($0) } ?? 0
        guard link.timestamp - lastFrame >= interval else { return }
        lastFrame = link.timestamp
        render()
    }

    private func render() {
        guard let metalLayer, let drawable = metalLayer.nextDrawable() else { return }
        encode(into: drawable.texture, size: metalLayer.drawableSize) { $0.present(drawable) }
    }

    /// One frame into `texture`; `finish` before the commit (present, or a blit).
    @discardableResult
    private func encode(into texture: MTLTexture, size: CGSize, finish: (MTLCommandBuffer) -> Void) -> MTLCommandBuffer? {
        guard let pipeline, let queue, let commands = queue.makeCommandBuffer() else { return nil }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = texture
        pass.colorAttachments[0].loadAction = .dontCare
        pass.colorAttachments[0].storeAction = .store
        guard let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else { return nil }
        var uniforms = uniforms(size: size)
        encoder.setRenderPipelineState(pipeline)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<LiveBackdropShader.Uniforms>.stride, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
        finish(commands)
        commands.commit()
        Self.framesDrawn += 1
        return commands
    }

    private func uniforms(size: CGSize) -> LiveBackdropShader.Uniforms {
        let appearance = effectiveAppearance
        let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        let accent = LiveBackdropModel.linear(JGColor.accent, in: appearance)
        let grey = LiveBackdropModel.linear(JGColor.textSecondary, in: appearance)
        let theme = BackdropTheme(
            isDark: isDark, palette: [accent, grey, (accent + grey) / 2], base: LiveBackdropModel.linear(JGColor.bgBase, in: appearance)
        )
        return model.uniforms(now: CACurrentMediaTime(), size: size, playback: playback, isRunning: isRunning, theme: theme)
    }
}

extension LiveBackdropMetalView {
    /// For the check: the run state.
    var state: String {
        "running \(isRunning), link \(link.map { $0.isPaused ? "paused" : "on" } ?? "none"), window \(window != nil), "
            + "drawable \(Int(metalLayer?.drawableSize.width ?? 0))×\(Int(metalLayer?.drawableSize.height ?? 0)), "
            + "pipeline \(pipeline != nil)"
    }

    /// For the check (a window snapshot misses Metal): the next frame, at the drawable's size, as a PNG.
    func writeFrame(to url: URL) {
        guard let device, let size = metalLayer?.drawableSize, size.width >= 1 else { return }
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: Self.format, width: Int(size.width), height: Int(size.height), mipmapped: false
        )
        descriptor.usage = .renderTarget
        descriptor.storageMode = .shared
        guard let texture = device.makeTexture(descriptor: descriptor),
              let commands = encode(into: texture, size: size, finish: { _ in })
        else { return }
        // A check only: a small frame, waited for on the spot.
        commands.waitUntilCompleted()
        var bytes = [UInt8](repeating: 0, count: texture.width * texture.height * 4)
        texture.getBytes(
            &bytes, bytesPerRow: texture.width * 4, from: MTLRegionMake2D(0, 0, texture.width, texture.height), mipmapLevel: 0
        )
        let info = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        guard let provider = CGDataProvider(data: Data(bytes) as CFData),
              let image = CGImage(
                  width: texture.width, height: texture.height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: texture.width * 4,
                  space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(), bitmapInfo: info,
                  provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent
              )
        else { return }
        try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: url)
    }
}
