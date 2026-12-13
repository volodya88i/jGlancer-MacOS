import Foundation
import JGModel

/// Where a converted file goes: the original's name with the new extension, in the chosen folder or beside the
/// original; never over an existing file, the original included ("IMG_1.jpg" to JPEG → "IMG_1 2.jpg").
public enum ConvertNaming {
    public static func target(for source: URL, kind: MediaKind, choice: ConvertChoice, folder: URL?) -> URL {
        let directory = folder ?? source.deletingLastPathComponent()
        let name = source.deletingPathExtension().lastPathComponent
        return vacant(directory.appendingPathComponent(name).appendingPathExtension(choice.fileExtension(for: kind)))
    }

    /// The hidden file written first, beside the target, renamed to it when complete (".IMG_1.partial.jpg": the
    /// extension stays last, for the writers that read the type from it).
    public static func partial(for target: URL) -> URL {
        let name = target.deletingPathExtension().lastPathComponent
        return target.deletingLastPathComponent().appendingPathComponent(".\(name).partial.\(target.pathExtension)")
    }

    /// `url`, or the first "Name N.ext" beside it that does not exist.
    public static func vacant(_ url: URL) -> URL {
        let files = FileManager.default
        guard files.fileExists(atPath: url.path) else { return url }
        let base = url.deletingPathExtension().lastPathComponent
        let folder = url.deletingLastPathComponent()
        var number = 2
        while true {
            let candidate = folder.appendingPathComponent("\(base) \(number)").appendingPathExtension(url.pathExtension)
            if !files.fileExists(atPath: candidate.path) {
                return candidate
            }
            number += 1
        }
    }
}
