import AppKit
import JGDesign
import JGPlayback
import SwiftUI

/// The Export Audio window (WIN-079): where the files go (the video's folder, or a chosen one; the whole path when one
/// file will be made), a tick per audio track when the video has several (the default track ticked; one always stays
/// ticked), and the format (remembered) with a line on what it gives.
struct AudioExportSheet: View {
    let model: AudioExportModel
    let request: AudioExportRequest
    let onExport: ([AudioTrackInfo], URL) -> Void
    @State private var folder: URL?
    @State private var ticked: Set<AudioTrackInfo.ID>
    @Environment(\.dismiss) private var dismiss

    init(model: AudioExportModel, request: AudioExportRequest, onExport: @escaping ([AudioTrackInfo], URL) -> Void) {
        self.model = model
        self.request = request
        self.onExport = onExport
        _ticked = State(initialValue: AudioExport.initiallyTicked(request.tracks))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: JGSpacing.l) {
            Text(String(
                localized: "Export Audio from “\(request.video.lastPathComponent)”",
                comment: "Export Audio window title; the argument is the video's file name"
            ))
            .jgTextStyle(.heading)
            .foregroundStyle(JGColor.textPrimary)
            .lineLimit(2)
            folderRow
            if request.tracks.count > 1 {
                trackList
            }
            formatPicker
            HStack {
                Spacer()
                Button(role: .cancel) { dismiss() } label: { Text("Cancel") }
                    .buttonStyle(.jg(.secondary))
                    .keyboardShortcut(.cancelAction)
                Button {
                    onExport(chosen, target)
                    dismiss()
                } label: {
                    Text("Export", comment: "Export Audio: starts saving the files")
                }
                .buttonStyle(.jg(.primary))
                .keyboardShortcut(.defaultAction)
                .disabled(chosen.isEmpty)
            }
        }
        .padding(JGSpacing.l)
        .frame(width: JGMetrics.batchRenameWidth)
        .background(JGColor.bgPanel)
    }

    private var chosen: [AudioTrackInfo] {
        request.tracks.filter { ticked.contains($0.id) }
    }

    private var target: URL {
        folder ?? request.video.deletingLastPathComponent()
    }

    private var folderRow: some View {
        HStack(spacing: JGSpacing.s) {
            VStack(alignment: .leading, spacing: JGSpacing.xxs) {
                Text("Save To", comment: "Split into Stems: the target folder")
                    .jgTextStyle(.label)
                    .foregroundStyle(JGColor.textTertiary)
                Text(verbatim: destination)
                    .jgTextStyle(.body)
                    .foregroundStyle(JGColor.textPrimary)
                    .lineLimit(1)
                    .truncationMode(.head)
                    .help(destination)
            }
            Spacer(minLength: JGSpacing.m)
            if folder != nil {
                Button { folder = nil } label: { Text("Next to the Video", comment: "Export Audio: back to the video's folder") }
                    .buttonStyle(.jg(.tertiary))
            }
            Button(action: chooseFolder) { Text("Choose…", comment: "Split into Stems: picks a folder") }
                .buttonStyle(.jg(.secondary))
        }
    }

    /// The folder, or the file itself when one will be made.
    private var destination: String {
        guard chosen.count == 1, let track = chosen.first else {
            return (target.path as NSString).abbreviatingWithTildeInPath
        }
        let name = AudioExport.fileName(video: request.video, track: track, trackCount: request.tracks.count, format: model.format)
        return (target.appendingPathComponent(name).path as NSString).abbreviatingWithTildeInPath
    }

    private var trackList: some View {
        VStack(alignment: .leading, spacing: JGSpacing.xs) {
            Text("Audio Tracks", comment: "Export Audio: the list of the video's sound tracks")
                .jgTextStyle(.label)
                .foregroundStyle(JGColor.textTertiary)
            ForEach(request.tracks) { track in
                Toggle(isOn: Binding(get: { ticked.contains(track.id) }, set: { tick(track, $0) })) {
                    HStack(spacing: JGSpacing.s) {
                        Text("Track \(track.number)", comment: "Export Audio: a sound track by its number")
                            .jgTextStyle(.body)
                            .foregroundStyle(JGColor.textPrimary)
                        if let about = Self.about(track) {
                            Text(verbatim: about)
                                .jgTextStyle(.body)
                                .foregroundStyle(JGColor.textSecondary)
                                .lineLimit(1)
                                .truncationMode(.tail)
                        }
                        Spacer(minLength: JGSpacing.s)
                        Text(verbatim: Self.sound(track))
                            .jgTextStyle(.mono)
                            .foregroundStyle(JGColor.textTertiary)
                    }
                }
                .toggleStyle(.jgCheckbox)
            }
        }
    }

    private var formatPicker: some View {
        VStack(alignment: .leading, spacing: JGSpacing.xs) {
            Text("Format", comment: "Export Audio: the file format")
                .jgTextStyle(.label)
                .foregroundStyle(JGColor.textTertiary)
            JGSegmented(
                selection: Binding(get: { model.format }, set: { model.format = $0 }),
                options: AudioExportFormat.allCases.map { ($0, Text(verbatim: $0.rawValue.uppercased())) }
            )
            Text(Self.explanation(model.format))
                .jgTextStyle(.body)
                .foregroundStyle(JGColor.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// Ticks or unticks; the last ticked track stays ticked.
    private func tick(_ track: AudioTrackInfo, _ isOn: Bool) {
        if isOn {
            ticked.insert(track.id)
        } else if ticked.count > 1 {
            ticked.remove(track.id)
        }
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.directoryURL = target
        panel.prompt = String(localized: "Choose", comment: "Folder panel button")
        if panel.runModal() == .OK {
            folder = panel.url
        }
    }

    /// The track's language (in the user's language) and title.
    static func about(_ track: AudioTrackInfo) -> String? {
        let language = track.language.map { Locale.current.localizedString(forLanguageCode: $0) ?? $0 }
        let parts = [language, track.title].compactMap(\.self)
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }

    /// "AAC 5.1", "PCM Stereo", "AC-3 Mono".
    static func sound(_ track: AudioTrackInfo) -> String {
        let codec = switch track.codec {
        case "ac3": "AC-3"
        case "eac3": "E-AC-3"
        case "opus": "Opus"
        default: track.codec.uppercased()
        }
        let channels = switch track.channels {
        case 1: String(localized: "Mono", comment: "Audio channels")
        case 2: String(localized: "Stereo", comment: "Audio channels")
        case 6: "5.1"
        case 8: "7.1"
        default: String(localized: "\(track.channels) ch", comment: "Export Audio: a track's number of channels")
        }
        return "\(codec) \(channels)"
    }

    static func explanation(_ format: AudioExportFormat) -> String {
        switch format {
        case .m4a:
            String(
                localized: "AAC, small files; a lossless track stays lossless (Apple Lossless).",
                comment: "Export Audio: what M4A gives"
            )
        case .wav: String(localized: "Uncompressed, as the track decodes: the largest files.", comment: "Export Audio: what WAV gives")
        case .flac: String(localized: "Lossless, about half the size of WAV.", comment: "Export Audio: what FLAC gives")
        }
    }
}
