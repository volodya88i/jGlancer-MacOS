import AppKit
import AVFoundation
import JGPlayback
import SwiftUI

/// `-JGAudioExportCheck <folder>` with `-JGAddFolder` and `-JGOpen <video>`: Export Audio… on the open video, the
/// window rendered to `<folder>/export-audio.png`, then every track saved into `<folder>` (logged with its channels).
/// WIN-079, MAC-069.
@MainActor
enum AudioExportCheck {
    static func run(appModel: AppModel, output: URL) async {
        try? await Task.sleep(for: .seconds(2))
        guard let target = appModel.currentTarget else {
            log("no open file")
            return
        }
        appModel.actions.perform(.exportAudio, on: target)
        for _ in 0 ..< 50 where appModel.audioExport.request == nil {
            try? await Task.sleep(for: .milliseconds(100))
        }
        guard let request = appModel.audioExport.request else {
            log("no window")
            return
        }
        log("tracks: " + request.tracks.map { "\($0.number) \(AudioExportSheet.about($0) ?? "-") \(AudioExportSheet.sound($0))" }
            .joined(separator: "; "))
        render(
            AudioExportSheet(model: appModel.audioExport, request: request) { _, _ in },
            to: output.appendingPathComponent("export-audio.png")
        )
        appModel.audioExport.request = nil
        appModel.audioExport.format = .flac
        appModel.exportAudio(request, tracks: request.tracks, into: output)
        let start = Date()
        var made: [String] = []
        while Date().timeIntervalSince(start) < 30 {
            made = ((try? FileManager.default.contentsOfDirectory(atPath: output.path)) ?? []).filter { $0.hasSuffix(".flac") }.sorted()
            if made.count == request.tracks.count {
                break
            }
            try? await Task.sleep(for: .milliseconds(200))
        }
        for name in made {
            guard let file = try? AVAudioFile(forReading: output.appendingPathComponent(name)) else {
                log("\(name): unreadable")
                continue
            }
            let format = file.fileFormat
            log("\(name): \(format.channelCount) channels, \(Double(file.length) / format.sampleRate) s")
        }
        log("toast: \(appModel.fileOps?.toast?.message ?? "none")")
    }

    private static func render(_ sheet: some View, to url: URL) {
        let view = NSHostingView(rootView: sheet)
        view.appearance = NSAppearance(named: .darkAqua)
        view.frame.size = view.fittingSize
        view.layoutSubtreeIfNeeded()
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }

    private static func log(_ line: String) {
        DeveloperHooks.log("audio export check: " + line)
    }
}
