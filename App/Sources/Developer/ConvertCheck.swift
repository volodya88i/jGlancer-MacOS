import AppKit
import JGConvert
import SwiftUI

/// `-JGConvertCheck <folder>` with `-JGAddFolder <files>`: Convert… for every file of the added folder, the window
/// rendered to `<folder>/convert.png` (and the card to `convert-card.png` while running), then everything converted
/// into `<folder>` (photos to HEIC, videos to HEVC at 480p, songs to Opus) and the results logged. WIN-091, MAC-070.
@MainActor
enum ConvertCheck {
    static func run(appModel: AppModel, files folder: URL, output: URL) async {
        try? await Task.sleep(for: .seconds(1))
        let urls = ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        appModel.requestConvert(urls)
        guard let request = appModel.converter.request else {
            log("no window")
            return
        }
        let converter = appModel.converter
        var choice = ConvertChoice()
        choice.photoFormat = .heic
        choice.videoFormat = .hevc
        choice.videoSize = 480
        choice.audioFormat = .opus
        converter.choice = choice
        render(ConvertSheet(converter: converter, request: request), to: output.appendingPathComponent("convert.png"))
        converter.request = nil
        converter.convert(request.files, into: output)
        var renderedCard = false
        let start = Date()
        while converter.running != nil || !converter.waiting.isEmpty, Date().timeIntervalSince(start) < 60 {
            if !renderedCard, converter.running != nil {
                renderedCard = true
                render(ConvertProgressCard(converter: converter).padding(), to: output.appendingPathComponent("convert-card.png"))
            }
            try? await Task.sleep(for: .milliseconds(50))
        }
        let made = ((try? FileManager.default.contentsOfDirectory(atPath: output.path)) ?? []).filter { !$0.hasSuffix(".png") }.sorted()
        log("made: \(made.joined(separator: ", "))")
        log("toast: \(appModel.fileOps?.toast?.message ?? "none")")
    }

    private static func render(_ view: some View, to url: URL) {
        let host = NSHostingView(rootView: view)
        host.appearance = NSAppearance(named: .darkAqua)
        host.frame.size = host.fittingSize
        host.layoutSubtreeIfNeeded()
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
        host.cacheDisplay(in: host.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }

    private static func log(_ line: String) {
        DeveloperHooks.log("convert check: " + line)
    }
}
