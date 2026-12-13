import AppKit
import JGDesign
import JGModel
import SwiftUI

/// -JGSidebarSample YES (with `-JGRootIcon <emoji | sf:symbol | /path/to/picture | photo>`): two albums of the first photos
/// (none moved; albums are only rows in the test library) and the first library folder's icon, for snapshots of the
/// sidebar and its strip (D-128, D-129).
@MainActor
enum SidebarSample {
    static func run(_ library: LibraryModel) async {
        if library.albums.isEmpty {
            let photos = await (try? library.store.assetRefs(for: AssetQuery(kinds: [.photo]))) ?? []
            let ids = photos.map(\.id)
            _ = await library.createAlbum(name: "Trip", with: Array(ids.prefix(3)))
            _ = await library.createAlbum(name: "Portraits", with: Array(ids.dropFirst(3).prefix(2)))
        }
        if let value = UserDefaults.standard.string(forKey: "JGRootIcon"), let root = library.roots.first {
            if value == "photo" {
                // Use as Folder Icon on the first photo.
                let photos = await (try? library.store.assetRefs(for: AssetQuery(kinds: [.photo]))) ?? []
                if let first = photos.first {
                    await library.setFolderIcon(fromAsset: first.id)
                }
            } else if value.hasPrefix("/") {
                library.setRootIcon(fromFile: URL(fileURLWithPath: value), for: root.id)
            } else if value.hasPrefix("sf:") {
                library.setRootIcon(.symbol(String(value.dropFirst(3))), for: root.id)
            } else {
                library.setRootIcon(.emoji(value), for: root.id)
            }
        }
        try? await Task.sleep(for: .milliseconds(800))
        FileHandle.standardError
            .write(Data("sidebar sample: albums \(library.albums.map(\.name)), icons \(library.rootIcons.count)\n".utf8))
        // `-JGIconPickerSnapshot <png>`: Folder Icon… for the first library folder, drawn offscreen.
        if let output = UserDefaults.standard.string(forKey: "JGIconPickerSnapshot"), let root = library.roots.first {
            let view = NSHostingView(rootView: FolderIconPicker(model: library, root: root))
            view.appearance = DeveloperHooks.mainWindow?.effectiveAppearance
            view.frame = NSRect(origin: .zero, size: view.fittingSize)
            view.layoutSubtreeIfNeeded()
            if let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
                view.cacheDisplay(in: view.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: output))
            }
        }
    }

    /// -JGSidebarHitCheck YES: what takes a click beside the folded strip, where the unfolded sidebar would be (the
    /// files should), and on the strip itself (the sidebar should); logged.
    static func hitCheck(_ library: LibraryModel) async {
        library.setSidebarCollapsed(true)
        try? await Task.sleep(for: .seconds(1))
        guard let window = DeveloperHooks.mainWindow, let content = window.contentView else { return }
        let buttons = [NSWindow.ButtonType.closeButton, .zoomButton].compactMap { window.standardWindowButton($0)?.frame }
        let spans = buttons.map { "\($0.minX)…\($0.maxX)" }
        let room = "close \(spans.first ?? "-"), zoom \(spans.last ?? "-")"
        DeveloperHooks.log("sidebar hit check: buttons \(room), room \(WindowControlsRoom.shared.width)")
        let height = content.bounds.height
        for x in [CGFloat(20), 120, 200] {
            let point = NSPoint(x: x, y: height / 2)
            let hit = content.hitTest(point)
            var chain: [String] = []
            var view = hit
            while let current = view, chain.count < 12 {
                chain.append(String(describing: type(of: current)))
                view = current.superview
            }
            let isFiles = chain.contains { $0.contains("CollectionView") || $0.contains("ListController") || $0.contains("OutlineView") }
            let line = "sidebar hit check: x \(Int(x)) → \(isFiles ? "files" : "not files") [\(chain.prefix(3).joined(separator: " < "))]"
            DeveloperHooks.log(line)
        }
    }

    /// -JGSidebarMorph <folder> (with -JGSnapshotSize `W`x`H`): the sidebar panel drawn offscreen at 13 steps of its
    /// fold, the first library folder unfolded and its deepest folder pinned: unfolding from the strip (`unfold-00.png`
    /// … `unfold-12.png`) and folding back (`fold-00.png` … `fold-12.png`), with `log.txt`. The panel draws everything
    /// from its fold (`SidebarMorph`), so each picture is what a frame of the spring shows at that point.
    static func morph(_ appModel: AppModel, _ library: LibraryModel, size: String, to folder: URL) async {
        let parts = size.split(separator: "x").compactMap { Double($0) }
        guard parts.count == 2 else { return }
        await unfoldAndPin(library)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var log = ""
        func note(_ line: String) {
            log += line + "\n"
            try? Data(log.utf8).write(to: folder.appendingPathComponent("log.txt"))
        }
        let pins = "\(library.pinnedFolders.count) of \(library.state.pinnedFolders.count)"
        note("start, roots \(library.roots.count), sidebar width \(library.state.sidebarWidth), pins \(pins)")
        let window = NSWindow(
            contentRect: NSRect(x: -10000, y: -10000, width: parts[0], height: parts[1]), styleMask: [.borderless],
            backing: .buffered, defer: false
        )
        window.isReleasedWhenClosed = false
        window.appearance = DeveloperHooks.mainWindow?.effectiveAppearance
        let host = NSHostingView(rootView: AnyView(EmptyView()))
        window.contentView = host
        window.orderBack(nil)
        let steps = 12
        for (name, isFolded) in [("unfold", false), ("fold", true)] {
            for step in 0 ... steps {
                let openness = isFolded ? 1 - Double(step) / Double(steps) : Double(step) / Double(steps)
                host.rootView = AnyView(
                    SidebarPanel(
                        model: library, target: library, openness: openness, isFolded: isFolded, showsOpenRows: true,
                        isDocked: false, contentWidth: library.state.sidebarWidth, peek: library.sidebarPeek
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                    .background(JGColor.bgBase)
                    .appSettings(appModel.settingsStore)
                )
                try? await Task.sleep(for: .milliseconds(120))
                DeveloperHooks.snapshot(window, to: folder.appendingPathComponent(String(format: "%@-%02d.png", name, step)))
                note("\(name) \(step): layer \(host.layer != nil), fitting \(host.fittingSize)")
            }
        }
        window.orderOut(nil)
        if DeveloperHooks.defaults.bool(forKey: "JGSidebarMorphLive"), let main = DeveloperHooks.mainWindow {
            await live(library, main, to: folder, note: note)
        }
    }

    /// Waits for the library's folders (they load a moment after launch), unfolds the first and pins its deepest
    /// folder, for the PINNED section.
    private static func unfoldAndPin(_ library: LibraryModel) async {
        for _ in 0 ..< 50 where library.roots.first.flatMap({ library.trees[$0.id] }) == nil {
            try? await Task.sleep(for: .milliseconds(100))
        }
        guard let root = library.roots.first, var node = library.trees[root.id] else { return }
        library.expandedFolders.insert(root.id)
        while let child = node.children?.first {
            node = child
        }
        library.pin(node.folder)
    }

    /// `-JGSidebarMorphLive YES`: the real spring in the main window (wider than the auto-fold width), drawn every 35 ms:
    /// folding, out over the files, back, docking (`live-1-fold-00.png` …).
    private static func live(_ library: LibraryModel, _ window: NSWindow, to folder: URL, note: (String) -> Void) async {
        library.setSidebarCollapsed(false)
        try? await Task.sleep(for: .seconds(1))
        let moves: [(String, () -> Void)] = [
            ("live-1-fold", { library.setSidebarCollapsed(true) }),
            ("live-2-peek", { library.sidebarPeek.open() }),
            ("live-3-unpeek", { library.sidebarPeek.close() }),
            ("live-4-dock", { library.setSidebarCollapsed(false) }),
        ]
        for (name, change) in moves {
            change()
            let start = Date()
            for index in 0 ..< 14 {
                DeveloperHooks.snapshot(window, to: folder.appendingPathComponent(String(format: "%@-%02d.png", name, index)))
                try? await Task.sleep(for: .milliseconds(35))
            }
            note("\(name): 14 frames in \(Int(Date().timeIntervalSince(start) * 1000)) ms")
            try? await Task.sleep(for: .milliseconds(600))
        }
    }
}
