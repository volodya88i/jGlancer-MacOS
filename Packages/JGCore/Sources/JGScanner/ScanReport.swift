import Foundation
import JGStore

/// Totals of one scan (stage 1) over one or more directories.
public struct ScanReport: Equatable, Sendable {
    public var directories = 0
    public var added = 0
    public var updated = 0
    public var moved = 0
    public var revived = 0
    public var missing = 0
    public var unchanged = 0
    /// Directories that could not be listed (no access, races) or recorded (the database refused them); their rows
    /// were left untouched and the scan went on without them.
    public var unreadableDirectories = 0
    /// Where the first `unreadableKept` of them are, relative to the root ("" is the root itself).
    public var unreadable: [String] = []
    public var duration: TimeInterval = 0

    /// How many unreadable places a report names.
    public static let unreadableKept = 20

    public init() {}

    /// A directory the scan had to leave out.
    mutating func skip(_ relativePath: String) {
        unreadableDirectories += 1
        if unreadable.count < Self.unreadableKept {
            unreadable.append(relativePath)
        }
    }

    /// Adds another scan's totals to this one.
    mutating func merge(_ other: ScanReport) {
        directories += other.directories
        added += other.added
        updated += other.updated
        moved += other.moved
        revived += other.revived
        missing += other.missing
        unchanged += other.unchanged
        unreadableDirectories += other.unreadableDirectories
        unreadable += other.unreadable.prefix(Self.unreadableKept - unreadable.count)
        duration += other.duration
    }

    /// Whether the scan changed the database.
    public var hasChanges: Bool {
        added + updated + moved + revived + missing > 0
    }

    mutating func add(_ result: DirectoryScanResult) {
        directories += 1
        added += result.added
        updated += result.updated
        moved += result.moved
        revived += result.revived
        missing += result.missing
        unchanged += result.unchanged
    }
}

/// Errors raised by `LibraryScanner`.
public enum ScanError: Error, Equatable, Sendable {
    /// The root folder does not exist or is not a directory (unmounted volume, moved, deleted).
    case rootUnavailable(path: String)
}

/// What a watched root's change batch did.
public struct WatchUpdate: Sendable {
    public let events: [FileSystemEvent]
    public let targets: [RescanTarget]
    public let report: ScanReport
    /// The full scan a watch starts with (a root just added, or one whose changes could not be caught up), not a
    /// rescan after changes on disk.
    public let isInitial: Bool
}

/// How far a first scan has come: media files and folders found so far (D-85).
public struct ScanProgress: Equatable, Sendable {
    public var files = 0
    public var folders = 0

    public init(files: Int = 0, folders: Int = 0) {
        self.files = files
        self.folders = folders
    }
}
