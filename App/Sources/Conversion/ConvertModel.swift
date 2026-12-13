import AppKit
import JGConvert
import JGModel

/// A file the Convert window is about.
struct ConvertFile: Sendable {
    let url: URL
    let kind: MediaKind
}

/// The files the Convert window was opened for.
struct ConvertRequest: Identifiable {
    let id = UUID()
    let files: [ConvertFile]

    func count(_ kind: MediaKind) -> Int {
        files.count { $0.kind == kind }
    }
}

/// Convert… (WIN-091): the open request, the remembered choice, and the queue converted one file at a time in the
/// background (the card at the bottom of the window shows it). A run ends with `onFinished`.
@MainActor @Observable
final class ConvertModel {
    /// A file waiting or converting, with the choice and folder it was queued with.
    struct Job: Identifiable {
        let id = UUID()
        let file: ConvertFile
        let choice: ConvertChoice
        let folder: URL?
    }

    struct Running {
        let job: Job
        /// Its place in this run, from 1, and the run's size so far.
        let number: Int
        let total: Int
        var progress = 0.0
        let started = Date()
    }

    /// What a run made: the new files, how many failed, whether it was stopped.
    struct Outcome {
        var made: [URL] = []
        var failed = 0
        var stopped = false
        /// The first file's name, for a one-file toast.
        var firstName: String?
    }

    var request: ConvertRequest?
    var choice: ConvertChoice {
        didSet {
            if isPersistent, let data = try? JSONEncoder().encode(choice) {
                UserDefaults.standard.set(data, forKey: Self.choiceKey)
            }
        }
    }

    private(set) var running: Running?
    private(set) var waiting: [Job] = []
    @ObservationIgnored var onFinished: ((Outcome) -> Void)?
    @ObservationIgnored private var outcome = Outcome()
    @ObservationIgnored private var total = 0
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private let isPersistent: Bool
    private static let choiceKey = "convertChoice"

    init(isPersistent: Bool) {
        self.isPersistent = isPersistent
        let saved = isPersistent ? UserDefaults.standard.data(forKey: Self.choiceKey) : nil
        choice = saved.flatMap { try? JSONDecoder().decode(ConvertChoice.self, from: $0) } ?? ConvertChoice()
    }

    /// Queues `files` with the current choice, into `folder` (nil: beside each original).
    func convert(_ files: [ConvertFile], into folder: URL?) {
        guard !files.isEmpty else { return }
        waiting += files.map { Job(file: $0, choice: choice, folder: folder) }
        total += files.count
        if outcome.firstName == nil {
            outcome.firstName = files[0].url.lastPathComponent
        }
        if task == nil {
            task = Task { await runQueue() }
        }
    }

    /// Stops the file converting (nothing of it is left) and drops the waiting ones.
    func stop() {
        guard task != nil else { return }
        outcome.stopped = true
        waiting = []
        task?.cancel()
    }

    /// The current file's time left, once it is under way.
    var secondsLeft: Double? {
        guard let running, running.progress > 0.05 else { return nil }
        let spent = Date().timeIntervalSince(running.started)
        return spent / running.progress * (1 - running.progress)
    }

    private func runQueue() async {
        var number = 0
        while !waiting.isEmpty, !outcome.stopped {
            let job = waiting.removeFirst()
            number += 1
            running = Running(job: job, number: number, total: total)
            do {
                let made = try await MediaConverter.convert(
                    job.file.url, kind: job.file.kind, choice: job.choice, into: job.folder
                ) { [weak self] fraction in
                    Task { @MainActor in self?.progressed(job.id, fraction) }
                }
                outcome.made.append(made)
            } catch {
                if !outcome.stopped {
                    outcome.failed += 1
                }
            }
        }
        let finished = outcome
        running = nil
        task = nil
        outcome = Outcome()
        total = 0
        onFinished?(finished)
    }

    private func progressed(_ id: Job.ID, _ fraction: Double) {
        guard running?.job.id == id else { return }
        running?.progress = fraction
    }
}

extension AppModel {
    func makeConverter() -> ConvertModel {
        let model = ConvertModel(isPersistent: AppPaths.dataOverride == nil)
        model.onFinished = { [weak self] outcome in self?.converted(outcome) }
        return model
    }

    /// Convert… on files: the window, for the photos, videos and songs among them.
    func requestConvert(_ urls: [URL]) {
        let files = urls.compactMap { url in
            classifier.classify(fileName: url.lastPathComponent).map { ConvertFile(url: url, kind: $0.kind) }
        }
        guard !files.isEmpty else {
            NSSound.beep()
            return
        }
        converter.request = ConvertRequest(files: files)
    }

    /// Finder ▸ Services ▸ "Convert with …": the app (its library window, when the service launched it) and the window.
    func convertFromFinder(_ urls: [URL]) async {
        await start()
        if isViewerOnly, viewer == nil {
            isViewerOnly = false
            await ensureLibrary()
        }
        NSApp.activate()
        requestConvert(urls)
    }

    /// The toast at the end of a run, with Show in Finder; ⌘Z moves the new files to the Trash.
    private func converted(_ outcome: ConvertModel.Outcome) {
        let made = outcome.made
        if !made.isEmpty {
            fileOps?.register(CustomUndo(name: String(
                localized: "Convert…", comment: "Action: photos, videos and songs into other formats"
            )) {
                for url in made {
                    try? FileManager.default.trashItem(at: url, resultingItemURL: nil)
                }
                return nil
            })
        }
        var parts: [String] = []
        if made.count == 1 {
            parts.append(String(
                localized: "Converted to “\(made[0].lastPathComponent)”",
                comment: "Toast after Convert; the argument is the new file"
            ))
        } else if made.count > 1 {
            parts.append(String(localized: "Converted files: \(made.count)", comment: "Toast after Convert of several files"))
        }
        if outcome.failed > 0 {
            parts.append(made.isEmpty && outcome.failed == 1 && outcome.firstName != nil
                ? String(localized: "Couldn't convert “\(outcome.firstName ?? "")”", comment: "Toast: the only file failed")
                : String(localized: "Couldn't convert: \(outcome.failed)", comment: "Toast after Convert: files that failed"))
        }
        if outcome.stopped {
            parts.append(String(localized: "Converting stopped", comment: "Toast after Convert was stopped"))
        }
        fileOps?.showMessage(parts.joined(separator: " · "), reveal: made.first)
    }
}
