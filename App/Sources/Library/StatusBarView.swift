import JGDesign
import SwiftUI

/// Counts and sizes in mono, background activity, the latest problem (docs/DESIGN.md §8), in a frosted bubble
/// floating at the bottom of the pane instead of a full-width bar (D-116). Nothing shows while it has nothing to say.
struct StatusBarView: View {
    let model: LibraryModel

    var body: some View {
        HStack(spacing: JGSpacing.s) {
            Group {
                let count = model.allRefs.count // files, with the frames of folded sequences (D-84)
                let selected = model.selection.selected.count
                if selected > 0 {
                    Text("\(selected) of \(count) selected", comment: "Status bar; first number selected, second shown")
                    Text(verbatim: "·").foregroundStyle(JGColor.textSecondary)
                    Text(verbatim: ByteCountFormatter.string(fromByteCount: model.selectedBytes, countStyle: .file))
                } else if model.isLoaded, !model.roots.isEmpty {
                    Text("\(count) items", comment: "Status bar: number of files shown")
                    Text(verbatim: "·").foregroundStyle(JGColor.textSecondary)
                    Text(verbatim: ByteCountFormatter.string(fromByteCount: model.totalBytes, countStyle: .file))
                }
            }
            // The bubble floats over thumbnails: its words are primary text (readable over any picture, D-124).
            .foregroundStyle(JGColor.textPrimary)
            if let problem = model.problem {
                Image(systemName: "exclamationmark.circle.fill")
                    .foregroundStyle(JGColor.danger)
                    .accessibilityHidden(true)
                problemText(problem)
                    .foregroundStyle(JGColor.textPrimary)
                    .truncationMode(.middle)
                    .frame(maxWidth: JGMetrics.statusProblemMaxWidth, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .help(problemDetail(problem))
                Button {
                    model.problem = nil
                } label: {
                    Image(systemName: "xmark")
                        .foregroundStyle(JGColor.textTertiary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Dismiss"))
            } else if let activity = model.activity {
                Group {
                    switch activity {
                    case .indexing: Text("Indexing…", comment: "Status bar: scanning folders")
                    case .readingDetails: Text("Reading details…", comment: "Status bar: reading dimensions, durations, dates")
                    }
                }
                .foregroundStyle(JGColor.textSecondary)
            }
        }
        .jgTextStyle(.mono)
        .lineLimit(1)
        .fixedSize()
        .padding(.horizontal, JGSpacing.m)
        .frame(height: JGMetrics.statusBubbleHeight)
        .jgBarBackground(JGColor.bgRaised, in: Capsule(), tintOpacity: JGMetrics.statusBubbleTintOpacity)
        .overlay { Capsule().strokeBorder(JGColor.lineHair, lineWidth: JGMetrics.outlineWidth) }
        .opacity(hasContent ? 1 : 0)
    }

    private var hasContent: Bool {
        !model.selection.selected.isEmpty || (model.isLoaded && !model.roots.isEmpty) || model.problem != nil
            || model.activity != nil
    }

    private func problemText(_ problem: LibraryModel.Problem) -> Text {
        switch problem {
        case .alreadyInLibrary: Text("This folder is already in the library.")
        case .overlapsLibraryFolder: Text("This folder is inside a library folder.", comment: "Status bar: Add Folder refused")
        case .folderUnavailable: Text("The folder is not available.")
        case let .unreadable(folder, places, count):
            if let place = places.first, !place.isEmpty, count > 1 {
                Text(
                    "Couldn't read “\(place)” and \(count - 1) more in “\(folder)”",
                    comment: "Status bar: folders a scan left out; a folder's place, how many more, the library folder"
                )
            } else if let place = places.first, !place.isEmpty {
                Text("Couldn't read “\(place)” in “\(folder)”", comment: "Status bar: a folder a scan left out, then its library folder")
            } else {
                Text("Couldn't read “\(folder)”", comment: "Status bar: a library folder its scan could not open")
            }
        }
    }

    /// The tooltip: the places a scan left out and what to do about them.
    private func problemDetail(_ problem: LibraryModel.Problem) -> Text {
        guard case let .unreadable(folder, places, count) = problem else { return Text(verbatim: "") }
        var lines = places.map { $0.isEmpty ? folder : $0 }
        if count > places.count {
            lines.append(String(
                localized: "…and \(count - places.count) more",
                comment: "Status bar tooltip: the number of left-out folders not listed"
            ))
        }
        lines.append("")
        let advice: String.LocalizationValue =
            "No access to these folders. Give access in Finder (Get Info ▸ Sharing & Permissions); they are read again at the next launch."
        lines.append(String(localized: advice, comment: "Status bar tooltip under the folders a scan left out"))
        return Text(verbatim: lines.joined(separator: "\n"))
    }
}
