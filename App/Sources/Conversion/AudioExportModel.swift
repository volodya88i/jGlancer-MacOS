import AppKit
import JGActions
import JGPlayback

/// A video whose sound the Export Audio window is about, with its audio tracks (read before the window opens).
struct AudioExportRequest: Identifiable {
    let id = UUID()
    let video: URL
    let tracks: [AudioTrackInfo]
}

/// Export Audio… (WIN-079): the open request and the remembered format.
@MainActor @Observable
final class AudioExportModel {
    var request: AudioExportRequest?
    var format: AudioExportFormat {
        didSet {
            if isPersistent {
                UserDefaults.standard.set(format.rawValue, forKey: Self.formatKey)
            }
        }
    }

    @ObservationIgnored private let isPersistent: Bool
    private static let formatKey = "audioExportFormat"

    init(isPersistent: Bool) {
        self.isPersistent = isPersistent
        let saved = isPersistent ? UserDefaults.standard.string(forKey: Self.formatKey) : nil
        format = saved.flatMap(AudioExportFormat.init(rawValue:)) ?? .m4a
    }
}

extension AppModel {
    /// Split into Stems…, Export Audio… and Convert…: their windows.
    func requestMaking(_ id: ActionID, from target: ActionTarget) async {
        switch id {
        case .exportAudio: await requestAudioExport(target)
        case .convert: await requestConvert(target.urls())
        default: await requestStemSplit(target)
        }
    }

    /// Export Audio… on a video: its tracks, then the window; a video without sound gets a toast instead.
    func requestAudioExport(_ target: ActionTarget) async {
        guard let video = await target.urls().first else { return }
        let tracks = await (try? AudioExport.tracks(of: video)) ?? []
        guard !tracks.isEmpty else {
            fileOps?.showMessage(String(
                localized: "“\(video.lastPathComponent)” has no sound",
                comment: "Export Audio: the video has no audio track; the argument is its file name"
            ))
            return
        }
        audioExport.request = AudioExportRequest(video: video, tracks: tracks)
    }

    /// Saves each of `tracks` as its own file in `folder`, in the background; a toast at the end with Show in Finder,
    /// and ⌘Z moves the new files to the Trash. Files saved before a failure stay (undoable). The video is only read.
    func exportAudio(_ request: AudioExportRequest, tracks: [AudioTrackInfo], into folder: URL) {
        let name = request.video.lastPathComponent
        let format = audioExport.format
        fileOps?.showMessage(String(
            localized: "Exporting the audio of “\(name)”…",
            comment: "Toast while Export Audio runs; the argument is the video's file name"
        ))
        Task {
            var saved: [URL] = []
            var failed = false
            for track in tracks {
                let fileName = AudioExport.fileName(
                    video: request.video, track: track, trackCount: request.tracks.count, format: format
                )
                do {
                    try await saved.append(AudioExport.save(video: request.video, track: track.id, as: fileName, into: folder))
                } catch {
                    failed = true
                    break
                }
            }
            audioExported(saved, of: name, failed: failed)
        }
    }

    private func audioExported(_ saved: [URL], of name: String, failed: Bool) {
        if !saved.isEmpty {
            fileOps?.register(CustomUndo(name: String(
                localized: "Export Audio…", comment: "Action: saves a video's sound tracks as audio files"
            )) {
                for url in saved {
                    try? FileManager.default.trashItem(at: url, resultingItemURL: nil)
                }
                return nil
            })
        }
        let message = if failed {
            String(localized: "Couldn't export the audio of “\(name)”", comment: "Toast: Export Audio failed; the argument is the video")
        } else if saved.count == 1 {
            String(localized: "Exported “\(saved[0].lastPathComponent)”", comment: "Toast after Export Audio; the argument is the new file")
        } else {
            String(localized: "Exported audio tracks: \(saved.count)", comment: "Toast after Export Audio of several tracks")
        }
        fileOps?.showMessage(message, reveal: saved.first)
    }
}
