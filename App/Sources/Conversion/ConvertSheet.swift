import AppKit
import JGConvert
import JGDesign
import JGModel
import SwiftUI

/// The Convert window (WIN-091): where the new files go (beside the originals, or a chosen folder), then a section
/// for each kind among the files: photos (format, quality, longest side, Remove the location), videos (H.264, HEVC or
/// Sound Only, quality, shorter side), audio (for songs, and videos with Sound Only). Every choice is remembered.
struct ConvertSheet: View {
    let converter: ConvertModel
    let request: ConvertRequest
    @State private var folder: URL?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: JGSpacing.m) {
            Text(title)
                .jgTextStyle(.heading)
                .foregroundStyle(JGColor.textPrimary)
                .lineLimit(2)
            folderRow
            if request.count(.photo) > 0 {
                section(.photo, count: request.count(.photo)) { photoRows }
            }
            if request.count(.video) > 0 {
                section(.video, count: request.count(.video)) { videoRows }
            }
            if audioCount > 0 {
                section(.audio, count: audioCount) { audioRows }
            }
            HStack {
                Spacer()
                Button(role: .cancel) { dismiss() } label: { Text("Cancel") }
                    .buttonStyle(.jg(.secondary))
                    .keyboardShortcut(.cancelAction)
                Button {
                    converter.convert(request.files, into: folder)
                    dismiss()
                } label: {
                    Text("Convert", comment: "Convert window: starts converting")
                }
                .buttonStyle(.jg(.primary))
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(JGSpacing.l)
        .frame(width: JGMetrics.batchRenameWidth)
        .background(JGColor.bgPanel)
    }

    private var choice: ConvertChoice {
        converter.choice
    }

    private var title: String {
        guard request.files.count == 1 else {
            return String(localized: "Convert \(request.files.count) Files", comment: "Convert window title for several files")
        }
        return String(
            localized: "Convert “\(request.files[0].url.lastPathComponent)”", comment: "Convert window title; the argument is the file"
        )
    }

    /// Songs, plus videos when they become sound.
    private var audioCount: Int {
        request.count(.audio) + (choice.videoFormat == .soundOnly ? request.count(.video) : 0)
    }

    private func binding<Value>(_ path: WritableKeyPath<ConvertChoice, Value>) -> Binding<Value> {
        Binding(get: { converter.choice[keyPath: path] }, set: { converter.choice[keyPath: path] = $0 })
    }

    // MARK: Rows

    private var folderRow: some View {
        HStack(spacing: JGSpacing.s) {
            VStack(alignment: .leading, spacing: JGSpacing.xxs) {
                Text("Save To", comment: "Split into Stems: the target folder")
                    .jgTextStyle(.label)
                    .foregroundStyle(JGColor.textTertiary)
                Text(verbatim: folder.map { ($0.path as NSString).abbreviatingWithTildeInPath }
                    ?? String(localized: "Each file beside its original", comment: "Convert: each new file goes in its original's folder"))
                    .jgTextStyle(.body)
                    .foregroundStyle(JGColor.textPrimary)
                    .lineLimit(1)
                    .truncationMode(.head)
            }
            Spacer(minLength: JGSpacing.m)
            if folder != nil {
                Button { folder = nil } label: { Text("Beside the Originals", comment: "Convert: back to the originals' folders") }
                    .buttonStyle(.jg(.tertiary))
            }
            Button(action: chooseFolder) { Text("Choose…", comment: "Split into Stems: picks a folder") }
                .buttonStyle(.jg(.secondary))
        }
    }

    @ViewBuilder private var photoRows: some View {
        row(Text("Format", comment: "Export Audio: the file format")) {
            JGSegmented(
                selection: binding(\.photoFormat),
                options: PhotoConvertFormat.allCases.map { ($0, Text(verbatim: $0.rawValue.uppercased())) }
            )
        }
        if choice.photoFormat.hasQuality {
            row(Text("Quality", comment: "Convert: how much a lossy format may give up")) { qualityPicker(binding(\.photoQuality)) }
        }
        row(Text("Size", comment: "Convert: the new file's size in pixels")) {
            sizePicker(binding(\.photoSize), sizes: ConvertChoice.photoSizes) {
                String(localized: "\($0) px longest side", comment: "Convert: a photo size")
            }
        }
        if choice.photoFormat.keepsCameraDetails {
            row(nil) {
                Toggle(isOn: binding(\.removesLocation)) {
                    Text("Remove the location", comment: "Convert: leaves the photo's GPS details out").jgTextStyle(.body)
                }
                .toggleStyle(.jgCheckbox)
            }
        }
        row(nil) { explanation(Self.about(choice.photoFormat)) }
    }

    @ViewBuilder private var videoRows: some View {
        row(Text("Format", comment: "Export Audio: the file format")) {
            JGSegmented(selection: binding(\.videoFormat), options: [
                (.h264, Text(verbatim: "H.264")),
                (.hevc, Text(verbatim: "HEVC")),
                (.soundOnly, Text("Sound Only", comment: "Convert: a video's first sound track alone")),
            ])
        }
        if choice.videoFormat != .soundOnly {
            row(Text("Quality", comment: "Convert: how much a lossy format may give up")) { qualityPicker(binding(\.videoQuality)) }
            row(Text("Size", comment: "Convert: the new file's size in pixels")) {
                sizePicker(binding(\.videoSize), sizes: ConvertChoice.videoSizes) { "\($0)p" }
            }
        }
        row(nil) {
            explanation(choice.videoFormat == .soundOnly
                ? String(localized: "The first sound track, in the audio format below.", comment: "Convert: what Sound Only gives")
                : String(
                    localized: "MP4 with the first sound track; subtitles are left out. The Mac's video encoder does the work.",
                    comment: "Convert: what H.264 and HEVC give"
                ))
        }
    }

    @ViewBuilder private var audioRows: some View {
        row(Text("Format", comment: "Export Audio: the file format")) {
            JGSegmented(selection: binding(\.audioFormat), options: [
                (.m4a, Text(verbatim: "AAC")),
                (.alac, Text(verbatim: "ALAC")),
                (.flac, Text(verbatim: "FLAC")),
                (.opus, Text(verbatim: "Opus")),
                (.wav, Text(verbatim: "WAV")),
            ])
        }
        if !choice.audioFormat.isLossless {
            row(Text("Quality", comment: "Convert: how much a lossy format may give up")) { qualityPicker(binding(\.audioQuality)) }
        }
        row(nil) { explanation(Self.about(choice.audioFormat)) }
    }

    // MARK: Pieces

    /// A kind's section: a hairline, its icon, name and number of files, then its rows in a two-column grid.
    private func section(_ kind: MediaKind, count: Int, @ViewBuilder rows: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: JGSpacing.s) {
            Rectangle()
                .fill(JGColor.lineHair)
                .frame(height: JGMetrics.outlineWidth)
            HStack(spacing: JGSpacing.s) {
                // One width for every symbol, so the names line up.
                Image(systemName: Self.symbol(kind))
                    .foregroundStyle(JGColor.accentText)
                    .frame(width: JGSpacing.l)
                    .accessibilityHidden(true)
                Self.name(kind)
                    .jgTextStyle(.body)
                    .fontWeight(.semibold)
                    .foregroundStyle(JGColor.textPrimary)
                Spacer()
                if request.files.count > 1 {
                    Text(verbatim: "\(count)")
                        .jgTextStyle(.mono)
                        .foregroundStyle(JGColor.textTertiary)
                        .accessibilityLabel(Text("\(count) files", comment: "Convert: how many files a section covers"))
                }
            }
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: JGSpacing.m, verticalSpacing: JGSpacing.s) {
                rows()
            }
        }
    }

    private func row(_ label: Text?, @ViewBuilder content: () -> some View) -> some View {
        GridRow {
            (label ?? Text(verbatim: ""))
                .jgTextStyle(.label)
                .foregroundStyle(JGColor.textTertiary)
                .gridColumnAlignment(.trailing)
            content()
                .gridColumnAlignment(.leading)
        }
    }

    private func qualityPicker(_ selection: Binding<ConvertQuality>) -> some View {
        JGSegmented(selection: selection, options: [
            (.high, Text("High", comment: "Convert: quality")),
            (.medium, Text("Medium", comment: "Convert: quality")),
            (.small, Text("Small", comment: "Convert: quality, the smallest files")),
        ])
    }

    private func sizePicker(_ selection: Binding<Int?>, sizes: [Int], name: @escaping (Int) -> String) -> some View {
        Picker(selection: selection) {
            Text("Original", comment: "Convert: the file's own size").tag(Int?.none)
            ForEach(sizes, id: \.self) { size in
                Text(verbatim: name(size)).tag(Int?.some(size))
            }
        } label: {
            EmptyView()
        }
        .labelsHidden()
        .fixedSize()
    }

    private func explanation(_ text: String) -> some View {
        Text(text)
            .jgTextStyle(.body)
            .foregroundStyle(JGColor.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.directoryURL = request.files.first?.url.deletingLastPathComponent()
        panel.prompt = String(localized: "Choose", comment: "Folder panel button")
        if panel.runModal() == .OK {
            folder = panel.url
        }
    }

    // MARK: Words

    static func symbol(_ kind: MediaKind) -> String {
        switch kind {
        case .photo: "photo"
        case .video: "film"
        case .audio: "music.note"
        }
    }

    static func name(_ kind: MediaKind) -> Text {
        switch kind {
        case .photo: Text("Photos", comment: "Convert: the photos section")
        case .video: Text("Videos", comment: "Convert: the videos section")
        case .audio: Text("Audio", comment: "Convert: the audio section")
        }
    }

    static func about(_ format: PhotoConvertFormat) -> String {
        switch format {
        case .jpeg: String(localized: "Keeps the date taken and the camera details; transparency becomes white.", comment: "Convert: JPEG")
        case .heic: String(localized: "Half the size of JPEG; keeps the date taken and the camera details.", comment: "Convert: HEIC")
        case .avif: String(localized: "Small files, read by browsers and newer apps; without the camera details.", comment: "Convert: AVIF")
        case .png: String(localized: "Lossless, keeps transparency; without the camera details.", comment: "Convert: PNG")
        case .tiff: String(localized: "Lossless; keeps the date taken and the camera details.", comment: "Convert: TIFF")
        }
    }

    static func about(_ format: AudioConvertFormat) -> String {
        switch format {
        case .m4a: String(localized: "M4A files: small, with titles, artists and the cover.", comment: "Convert: AAC")
        case .alac: String(localized: "Apple Lossless in M4A files, with titles, artists and the cover.", comment: "Convert: ALAC")
        case .flac: String(localized: "Lossless, about half the size of WAV; titles and artists are kept.", comment: "Convert: FLAC")
        case .opus: String(localized: "The smallest files for the quality; titles and artists are kept.", comment: "Convert: Opus")
        case .wav: String(localized: "Uncompressed, as the track decodes: the largest files.", comment: "Export Audio: what WAV gives")
        }
    }
}
