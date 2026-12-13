import AppKit
import JGModel

/// -JGReopenCheck YES (in a test library, with -JGDataDirectory): opens the library's first video or song as Finder
/// does, with an open-documents Apple event sent to the app itself, first with the main window open, then with it
/// closed; logs whether the window stayed the same one, came back, and what the viewer shows (MAC-058). Runs apart
/// from the window's task, which ends when the window closes. (A file path as the argument would itself be opened at
/// launch: AppKit opens the paths among the arguments.)
@MainActor
enum ReopenCheck {
    static func run(_ appModel: AppModel, library: LibraryModel) async {
        try? await Task.sleep(for: .seconds(1))
        guard let ref = library.refs.first(where: { $0.kind == .video || $0.kind == .audio }),
              let file = try? await library.store.assets(ids: [ref.id]).first?.url
        else {
            log("no video or song in the library")
            return
        }
        let before = MainWindow.window
        send(file)
        try? await Task.sleep(for: .seconds(1.5))
        let same = before != nil && MainWindow.window === before
        log("window open: same window \(same), visible \(MainWindow.window?.isVisible ?? false), shows \(shown(appModel))")
        appModel.closeViewer()
        MainWindow.window?.performClose(nil)
        try? await Task.sleep(for: .seconds(1))
        log("window closed: visible \(MainWindow.window?.isVisible ?? false), app running")
        send(file)
        try? await Task.sleep(for: .seconds(2))
        log("no window before: visible \(MainWindow.window?.isVisible ?? false), shows \(shown(appModel))")
    }

    private static func send(_ file: URL) {
        let event = NSAppleEventDescriptor(
            eventClass: AEEventClass(kCoreEventClass), eventID: AEEventID(kAEOpenDocuments),
            targetDescriptor: .currentProcess(), returnID: AEReturnID(kAutoGenerateReturnID),
            transactionID: AETransactionID(kAnyTransactionID)
        )
        let files = NSAppleEventDescriptor.list()
        files.insert(NSAppleEventDescriptor(fileURL: file), at: 1)
        event.setParam(files, forKeyword: keyDirectObject)
        do {
            _ = try event.sendEvent(options: [.noReply], timeout: 5)
        } catch {
            log("could not send the event: \(error)")
        }
    }

    private static func shown(_ appModel: AppModel) -> String {
        switch appModel.viewer {
        case let .media(model): model.current?.name ?? "a player without a file"
        case let .photo(model): model.currentPhoto?.name ?? "a photo viewer without a photo"
        case .compare: "Compare"
        case nil: "no viewer"
        }
    }

    private static func log(_ line: String) {
        FileHandle.standardError.write(Data("reopen check: \(line)\n".utf8))
    }
}
