import Foundation
import GRDB
import JGModel

public extension LibraryStore {
    /// Adds a library root and its top folder row. Never touches files.
    ///
    /// - Parameters:
    ///   - path: absolute path with symlinks resolved.
    ///   - absorbContained: library roots inside `path` become part of the new root instead of refusing it (WIN-105):
    ///     their folder rows move under it, so their files keep their ids (and flags, albums, details, thumbnails).
    /// - Throws: `StoreError.rootAlreadyExists` or `.rootOverlapsExisting`.
    func addRoot(
        path: String,
        bookmark: Data? = nil,
        volumeUUID: String? = nil,
        isRecursive: Bool = true,
        isWatched: Bool = true,
        absorbContained: Bool = false,
        now: Date = Date()
    ) async throws -> RootFolder {
        let path = Self.normalized(path)
        return try await writer.write { db in
            var contained: [RootRecord] = []
            for existing in try RootRecord.fetchAll(db) {
                if existing.path == path {
                    throw StoreError.rootAlreadyExists(path: path)
                }
                if Self.isInside(path, existing.path) {
                    throw StoreError.rootOverlapsExisting(path: path, existing: existing.path)
                }
                if Self.isInside(existing.path, path) {
                    guard absorbContained else { throw StoreError.rootOverlapsExisting(path: path, existing: existing.path) }
                    contained.append(existing)
                }
            }
            var root = RootRecord(
                id: nil, path: path, bookmark: bookmark, volumeUuid: volumeUUID, eventDatabaseUuid: nil,
                lastEventId: nil, isRecursive: isRecursive, isWatched: isWatched, addedAt: now.millisecondsSince1970
            )
            try root.insert(db)
            guard let rootID = root.id else { throw StoreError.rootNotFound(id: 0) }
            var folder = FolderRecord(
                id: nil, rootId: rootID, parentId: nil, relPath: "",
                name: (path as NSString).lastPathComponent, state: AssetState.present.rawValue
            )
            try folder.insert(db)
            for inner in contained {
                try Self.absorb(db, rootID: rootID, rootPath: path, inner: inner)
            }
            return root.model
        }
    }

    /// Makes root `inner`, which lies inside `rootPath`, part of root `rootID`: its folder rows move there under their
    /// new relative paths (its top folder becomes an ordinary folder under the nearest folder above it), so its files
    /// keep their ids; then the old root goes, with its folder icon.
    private static func absorb(_ db: Database, rootID: Int64, rootPath: String, inner: RootRecord) throws {
        guard let innerID = inner.id else { return }
        let prefix = String(inner.path.dropFirst(rootPath == "/" ? 1 : rootPath.count + 1))
        let parent = try ensureFolder(db, rootID: rootID, relativePath: (prefix as NSString).deletingLastPathComponent)
        try db.execute(
            sql: """
            UPDATE folder SET
              rel_path = CASE WHEN rel_path = '' THEN :prefix ELSE :prefix || '/' || rel_path END,
              name = CASE WHEN parent_id IS NULL THEN :name ELSE name END,
              parent_id = CASE WHEN parent_id IS NULL THEN :parent ELSE parent_id END,
              root_id = :root
            WHERE root_id = :inner
            """,
            arguments: [
                "prefix": prefix, "name": (prefix as NSString).lastPathComponent, "parent": parent.id, "root": rootID,
                "inner": innerID,
            ]
        )
        try RootRecord.deleteOne(db, key: innerID)
    }

    /// Whether `path` lies inside `folder` (not the folder itself).
    internal static func isInside(_ path: String, _ folder: String) -> Bool {
        path.hasPrefix(folder == "/" ? "/" : folder + "/") && path != folder
    }

    /// All roots, in the order they were added.
    func roots() async throws -> [RootFolder] {
        try await writer.read { db in
            try RootRecord.order(Column("id")).fetchAll(db).map(\.model)
        }
    }

    /// One root.
    func root(id: Int64) async throws -> RootFolder {
        try await writer.read { db in try Self.rootRecord(db, id: id).model }
    }

    /// Removes a root with all its folder and asset rows. Files on disk are untouched.
    func removeRoot(id: Int64) async throws {
        _ = try await writer.write { db in try RootRecord.deleteOne(db, key: id) }
    }

    /// Records the last fully processed FSEvents event id of a root.
    func updateEventState(rootID: Int64, lastEventID: UInt64, eventDatabaseUUID: String?) async throws {
        try await writer.write { db in
            try db.execute(
                sql: "UPDATE root_folder SET last_event_id = ?, event_database_uuid = ? WHERE id = ?",
                arguments: [Int64(bitPattern: lastEventID), eventDatabaseUUID, rootID]
            )
        }
    }

    internal static func rootRecord(_ db: Database, id: Int64) throws -> RootRecord {
        guard let root = try RootRecord.fetchOne(db.cachedStatement(sql: "SELECT * FROM root_folder WHERE id = ?"), arguments: [id])
        else { throw StoreError.rootNotFound(id: id) }
        return root
    }

    /// Paths are compared without a trailing slash.
    internal static func normalized(_ path: String) -> String {
        path.count > 1 && path.hasSuffix("/") ? String(path.dropLast()) : path
    }
}
