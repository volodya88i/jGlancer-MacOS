import Foundation
import JGStore

/// Folder listings waiting to be recorded together (WIN-103): a tree of many small folders is written in batches of up
/// to `maxFolders` folders or `maxFiles` media files, or what `maxListing` of listing found, not one transaction per
/// folder.
struct ListingBatch {
    static let maxFolders = 128
    static let maxFiles = 500
    static let maxListing: Duration = .milliseconds(100)

    private(set) var scans: [DirectoryScan] = []
    private var files = 0
    private var started: ContinuousClock.Instant?

    mutating func add(_ scan: DirectoryScan) {
        if scans.isEmpty {
            started = .now
        }
        scans.append(scan)
        files += scan.files.count
    }

    var isFull: Bool {
        scans.count >= Self.maxFolders || files >= Self.maxFiles
            || started.map { ContinuousClock.now - $0 >= Self.maxListing } ?? false
    }

    /// The listings, in the order they were listed (a folder before its subfolders); the batch starts empty again.
    mutating func take() -> [DirectoryScan] {
        defer {
            scans = []
            files = 0
            started = nil
        }
        return scans
    }
}
