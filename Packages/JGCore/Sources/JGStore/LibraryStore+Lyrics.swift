import Foundation
import GRDB

/// lrclib.net's answer for one version of a song file (MAC-073): the text found, or a miss and the query asked.
public struct StoredLyrics: Equatable, Sendable {
    public var found: Bool
    public var instrumental: Bool
    public var synced: String?
    public var plain: String?
    public var askedAt: Date
    public var query: String?

    public init(found: Bool, instrumental: Bool, synced: String?, plain: String?, askedAt: Date, query: String?) {
        self.found = found
        self.instrumental = instrumental
        self.synced = synced
        self.plain = plain
        self.askedAt = askedAt
        self.query = query
    }
}

public extension LibraryStore {
    /// What lrclib.net answered for the file at `path` while it had this size and modification time (milliseconds).
    func lyrics(path: String, size: Int64, modified: Int64) async throws -> StoredLyrics? {
        try await writer.read { db in
            try Row.fetchOne(
                db, sql: "SELECT * FROM lyrics WHERE path = ? AND size = ? AND modified = ?", arguments: [path, size, modified]
            ).map { row in
                StoredLyrics(
                    found: row["found"], instrumental: row["instrumental"], synced: row["synced"], plain: row["plain"],
                    askedAt: Date(millisecondsSince1970: row["asked_at"]), query: row["query"]
                )
            }
        }
    }

    /// Keeps lrclib.net's answer for this version of the file, replacing an older one.
    func saveLyrics(_ lyrics: StoredLyrics, path: String, size: Int64, modified: Int64) async throws {
        try await writer.write { db in
            try db.execute(
                sql: """
                INSERT OR REPLACE INTO lyrics (path, size, modified, found, instrumental, synced, plain, asked_at, query)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
                """,
                arguments: [
                    path, size, modified, lyrics.found, lyrics.instrumental, lyrics.synced, lyrics.plain,
                    lyrics.askedAt.millisecondsSince1970, lyrics.query,
                ]
            )
        }
    }
}
