import AppKit

/// Receives files and folders opened from Finder, the Dock or other apps (docs/FEATURES.md §13).
/// LaunchServices keeps one instance and forwards later opens to it.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let appModel = AppModel()

    /// True once launching is over; files that arrive before that launched the app.
    private var didFinishLaunching = false

    func application(_: NSApplication, open urls: [URL]) {
        if !didFinishLaunching {
            appModel.launchedWithFiles = true
        }
        Task { await appModel.open(urls) }
    }

    /// A viewer opened on its own quits with its window; the whole app stays (as Mac apps do).
    func applicationShouldTerminateAfterLastWindowClosed(_: NSApplication) -> Bool {
        appModel.isViewerOnly
    }

    /// Launched by opening files (Finder, Open With): the viewer alone, without the library (`AppModel.isViewerOnly`).
    func applicationWillFinishLaunching(_: Notification) {
        let event = NSAppleEventManager.shared().currentAppleEvent
        if event?.eventClass == AEEventClass(kCoreEventClass), event?.eventID == AEEventID(kAEOpenDocuments) {
            appModel.launchedWithFiles = true
        }
        // Developer hook: a launch by the Finder service (`-JGServiceLaunch <file>`, see ServiceLaunchCheck).
        if UserDefaults.standard.string(forKey: "JGServiceLaunch") != nil {
            appModel.launchedWithFiles = true
        }
        // Developer hook: the same launch, for tests (`-JGViewerOnly <file>`).
        if let path = UserDefaults.standard.string(forKey: "JGViewerOnly") {
            appModel.launchedWithFiles = true
            Task { await appModel.open([URL(fileURLWithPath: path)]) }
        }
        // Files opened from now on come to `openDocuments` first.
        NSAppleEventManager.shared().setEventHandler(
            self, andSelector: #selector(openDocuments(_:withReplyEvent:)),
            forEventClass: AEEventClass(kCoreEventClass), andEventID: AEEventID(kAEOpenDocuments)
        )
    }

    /// Finder's (the Dock's, Open With's) open-documents event, in place of AppKit's and SwiftUI's handling (MAC-058).
    /// With the main window there, the files open in it. SwiftUI's own handling closes that window to open it again for
    /// the event: a viewer opened on its own quit with it, and the whole app stopped what was playing. Without the main
    /// window (closed, or not made yet at launch) SwiftUI's handling runs as before and opens it.
    @objc private func openDocuments(_ event: NSAppleEventDescriptor, withReplyEvent _: NSAppleEventDescriptor) {
        let urls = Self.fileURLs(in: event)
        guard !urls.isEmpty else { return }
        guard let window = MainWindow.window, window.isVisible || window.isMiniaturized else {
            if let swiftUI = NSApp.delegate, swiftUI !== self,
               swiftUI.responds(to: #selector(NSApplicationDelegate.application(_:open:)))
            {
                swiftUI.application?(NSApp, open: urls)
            } else {
                application(NSApp, open: urls)
            }
            return
        }
        if window.isMiniaturized {
            window.deminiaturize(nil)
        }
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        application(NSApp, open: urls)
    }

    /// The files an open-documents event names: a list of file URLs, or one.
    private static func fileURLs(in event: NSAppleEventDescriptor) -> [URL] {
        guard let files = event.paramDescriptor(forKeyword: keyDirectObject) else { return [] }
        guard files.numberOfItems > 0 else { return files.fileURLValue.map { [$0] } ?? [] }
        return (1 ... files.numberOfItems).compactMap { files.atIndex($0)?.fileURLValue }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // False when LaunchServices started the app to open (or print) files. Developer launches (`open -n -a … --args
        // -JG…`) are sometimes called "not default" too: they say themselves whether they open files.
        if notification.userInfo?[NSApplication.launchIsDefaultUserInfoKey] as? Bool == false, !DeveloperHooks.isActive {
            appModel.launchedWithFiles = true
        }
        didFinishLaunching = true
        appModel.launchDecided()
        appModel.mediaKeys.start()
        NSApp.servicesProvider = self
        // Lets macOS pick up the Services entry of a new or moved app without a new login.
        NSUpdateDynamicServices()
    }

    /// Finder ▸ Services ▸ "Quick Preview": the selected files in the app's Quick Preview (Info.plist `NSServices`).
    @objc func quickPreview(_ pasteboard: NSPasteboard, userData _: String?, error _: AutoreleasingUnsafeMutablePointer<NSString>?) {
        let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        Task { await appModel.quickPreviewFromFinder(urls) }
    }

    /// Finder ▸ Services ▸ "Convert with …": the Convert window for the selected files (WIN-091).
    @objc func convertFiles(_ pasteboard: NSPasteboard, userData _: String?, error _: AutoreleasingUnsafeMutablePointer<NSString>?) {
        let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        Task { await appModel.convertFromFinder(urls) }
    }
}
