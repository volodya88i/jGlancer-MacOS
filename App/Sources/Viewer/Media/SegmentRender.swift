import AppKit
import JGPlayback
import UniformTypeIdentifiers

/// One export of a segment into a private temporary folder, started at once and shared by whoever needs the file
/// (D-74): a drag (through its kept copy, D-132), Save As, Edit In. The temporary folder is left to macOS to clear.
final class SegmentRender: @unchecked Sendable {
    let request: SegmentExportRequest
    /// The file's name, "Name (1m02.0s–1m15.4s).ext".
    let name: String
    private let task: Task<URL, Error>
    private let lock = NSLock()
    /// The copy drags carry, once made (`keptCopy`); guarded by `lock`.
    private var kept: URL?

    init(request: SegmentExportRequest) {
        self.request = request
        name = SegmentExporter.suggestedName(for: request)
        let target = FileManager.default.temporaryDirectory
            .appendingPathComponent("jGlancer-segments/\(UUID().uuidString)", isDirectory: true)
            .appendingPathComponent(name)
        task = Task.detached(priority: .userInitiated) {
            try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            return try await SegmentExporter.save(request, to: target)
        }
    }

    var contentType: UTType? {
        Self.contentType(for: request)
    }

    static func contentType(for request: SegmentExportRequest) -> UTType? {
        UTType(filenameExtension: SegmentExporter.fileExtension(for: request))
    }

    func file() async throws -> URL {
        try await task.value
    }

    /// The copy a drag carries (D-132): apps such as DaVinci Resolve use a dropped file where it lies, so it stays,
    /// in `folder` ▸ a folder of its own named by the time ("2026-12-03 14-05-33"), and keeps its name wherever it is
    /// dropped. Made once per render, and again if it has gone (deleted in Finder).
    func keptCopy(in folder: URL) async throws -> URL {
        let file = try await file()
        let files = FileManager.default
        if let kept = lock.withLock({ kept }), files.fileExists(atPath: kept.path) {
            return kept
        }
        let place = Self.vacantFolder(folder.appendingPathComponent(Self.folderName(for: Date()), isDirectory: true))
        try files.createDirectory(at: place, withIntermediateDirectories: true)
        let copy = place.appendingPathComponent(name)
        // A clone on the same APFS volume: no room taken until one of the two changes.
        try files.copyItem(at: file, to: copy)
        lock.withLock { kept = copy }
        return copy
    }

    private static func folderName(for date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH-mm-ss"
        return formatter.string(from: date)
    }

    /// `url`, or "Name 2", "Name 3"… next to it when it exists.
    private static func vacantFolder(_ url: URL) -> URL {
        var candidate = url
        var number = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = url.deletingLastPathComponent().appendingPathComponent("\(url.lastPathComponent) \(number)", isDirectory: true)
            number += 1
        }
        return candidate
    }

    /// A copy at `url`, or at "Name 2.ext"… when something is there already (nothing is replaced).
    @discardableResult
    func copy(to url: URL) async throws -> URL {
        let file = try await file()
        let target = SegmentExporter.vacant(url)
        try FileManager.default.copyItem(at: file, to: target)
        return target
    }
}

/// Save As… and Edit In for a segment (D-74).
@MainActor
enum SegmentSaving {
    /// A save panel; the segment is written where the user says. A file the user agreed to replace goes to the
    /// Trash first (never deleted).
    static func saveAs(_ render: SegmentRender) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = render.name
        panel.allowedContentTypes = render.contentType.map { [$0] } ?? []
        panel.canCreateDirectories = true
        panel.isExtensionHidden = false
        let save = { (response: NSApplication.ModalResponse) in
            guard response == .OK, let url = panel.url else { return }
            Task {
                do {
                    if FileManager.default.fileExists(atPath: url.path) {
                        try FileManager.default.trashItem(at: url, resultingItemURL: nil)
                    }
                    try await render.copy(to: url)
                } catch {
                    NSApp.presentError(error)
                }
            }
        }
        if let window = NSApp.keyWindow {
            panel.beginSheetModal(for: window, completionHandler: save)
        } else {
            save(panel.runModal())
        }
    }

    /// Opens a copy of the segment in `app` (kept in Application Support ▸ Edited Segments).
    static func edit(_ render: SegmentRender, in app: URL) {
        Task {
            do {
                let folder = AppPaths.editedSegments
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                let copy = try await render.copy(to: folder.appendingPathComponent(render.name))
                _ = try await NSWorkspace.shared.open([copy], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
            } catch {
                NSApp.presentError(error)
            }
        }
    }

    /// Any app, from a panel opened at /Applications.
    static func editInOtherApp(_ render: SegmentRender) {
        let panel = NSOpenPanel()
        panel.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)
        panel.allowedContentTypes = [.application]
        panel.prompt = String(localized: "Edit", comment: "Edit In ▸ Other…: the panel's button")
        guard panel.runModal() == .OK, let app = panel.url else { return }
        edit(render, in: app)
    }
}
