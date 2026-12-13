import Foundation
import JGModel

/// Convert… (WIN-091): one file into the chosen format, as a new file. Nothing is replaced: the file is written as a
/// hidden "partial" beside its target and renamed when complete; a stopped or failed file leaves nothing. The source
/// is only read.
public enum MediaConverter {
    /// Converts `source` (of `kind`) into `folder`, or beside it when nil; `progress` gets 0…1 from any thread.
    /// Returns the new file.
    public static func convert(
        _ source: URL, kind: MediaKind, choice: ConvertChoice, into folder: URL?,
        progress: @escaping @Sendable (Double) -> Void = { _ in }
    ) async throws -> URL {
        let target = ConvertNaming.target(for: source, kind: kind, choice: choice, folder: folder)
        let partial = ConvertNaming.partial(for: target)
        let files = FileManager.default
        // Only this call's own temporary file is ever removed.
        try? files.removeItem(at: partial)
        do {
            switch kind {
            case .photo:
                try PhotoConverter.convert(source, to: partial, choice: choice)
            case .video where choice.videoFormat == .soundOnly, .audio:
                try await AudioConverter.convert(
                    source, to: partial, format: choice.audioFormat, quality: choice.audioQuality, progress: progress
                )
            case .video:
                try await VideoConverter.convert(source, to: partial, choice: choice, progress: progress)
            }
            try Task.checkCancellation()
            let final = ConvertNaming.vacant(target)
            try files.moveItem(at: partial, to: final)
            await settle(partial)
            progress(1)
            return final
        } catch {
            removeLeftovers(of: partial)
            throw error
        }
    }

    /// AVAssetWriter reports a file written a moment before it deletes its own safe-save copy
    /// (".Name.partial.mp4.sb-…"), more often under load: this waits for that (at most a second), then removes what is
    /// still there, so the folder holds only the new file when `convert` returns.
    private static func settle(_ partial: URL) async {
        for _ in 0 ..< 100 where !leftovers(of: partial).isEmpty {
            try? await Task.sleep(for: .milliseconds(10))
        }
        removeLeftovers(of: partial)
    }

    /// The partial file and what the writers made from its name: AVAssetWriter's safe-save copy stays behind when
    /// writing is cancelled. Nothing else is touched.
    private static func removeLeftovers(of partial: URL) {
        try? FileManager.default.removeItem(at: partial)
        for leftover in leftovers(of: partial) {
            try? FileManager.default.removeItem(at: leftover)
        }
    }

    /// Files named after the partial file (".Name.partial.mp4.…").
    private static func leftovers(of partial: URL) -> [URL] {
        let folder = partial.deletingLastPathComponent()
        let prefix = partial.lastPathComponent + "."
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        return names.filter { $0.hasPrefix(prefix) }.map { folder.appendingPathComponent($0) }
    }
}
