import Foundation
import JGDesign
import JGLyrics
import JGStore

/// The song's text beside the cover (MAC-073, Windows WIN-108): what the search for the song playing found.
@MainActor
@Observable
final class LyricsModel {
    enum Phase: Equatable {
        /// Nothing to show yet.
        case none
        /// The search takes a while ("Looking for the text…", after `JGMetrics.lyricsLookingDelay`).
        case looking
        case found(SongLyrics, LyricsSource)
        case notFound
        case needsConsent
        case unreachable
    }

    private(set) var phase: Phase = .none
    /// The song the phase belongs to.
    private(set) var url: URL?
    /// Raised with every new text shown, so its lines start afresh even for the same song.
    private(set) var revision = 0
    /// Raised by Try Again: the search runs once more.
    private(set) var attempt = 0
    /// The app's finder (with the library's memory of lrclib.net's answers); nil: no text is looked for.
    @ObservationIgnored var finder: LyricsFinder?

    /// Looks for the text of the song at `url`. A message shown for the last song stays until this one's answer
    /// arrives, so "No text for this song" does not blink from song to song (WIN-135); a text never shows on another
    /// song.
    func load(_ url: URL, song: SongInfo, online: Bool?) async {
        guard let finder else { return }
        begin(url)
        let looking = Task { [weak self] in
            try? await Task.sleep(for: .seconds(JGMetrics.lyricsLookingDelay))
            if !Task.isCancelled, self?.phase == Phase.none {
                self?.phase = .looking
            }
        }
        defer { looking.cancel() }
        let result = await finder.find(url, song: song, online: online)
        guard !Task.isCancelled else { return }
        let next: Phase = switch result.state {
        case .found: result.lyrics.map { .found($0, result.source ?? .lrcLib) } ?? .notFound
        case .notFound: .notFound
        case .needsConsent: .needsConsent
        case .unreachable: .unreachable
        }
        guard next != phase else { return }
        if case .found = next {
            revision += 1
        }
        phase = next
    }

    /// Another song: the last one's text goes at once (its lines would follow the new song's time); a message stays.
    func begin(_ url: URL) {
        if url != self.url, case .found = phase {
            phase = .none
        }
        self.url = url
    }

    func retry() {
        attempt += 1
    }
}

/// The library's `lyrics` table as the finder's memory.
struct StoreLyricsMemory: LyricsMemory {
    let store: LibraryStore

    func recall(path: String, size: Int64, modified: Int64) async -> LyricsRecord? {
        guard let stored = try? await store.lyrics(path: path, size: size, modified: modified) else { return nil }
        return LyricsRecord(
            found: stored.found, instrumental: stored.instrumental, synced: stored.synced, plain: stored.plain,
            askedAt: stored.askedAt, query: stored.query
        )
    }

    func remember(_ record: LyricsRecord, path: String, size: Int64, modified: Int64) async {
        let stored = StoredLyrics(
            found: record.found, instrumental: record.instrumental, synced: record.synced, plain: record.plain,
            askedAt: record.askedAt, query: record.query
        )
        try? await store.saveLyrics(stored, path: path, size: size, modified: modified)
    }
}
