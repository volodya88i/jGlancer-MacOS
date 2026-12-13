import AppKit
import Carbon.HIToolbox
import JGDesign
import JGModel

// MARK: Data source

extension ColumnController: NSBrowserDelegate {
    func rootItem(for _: NSBrowser) -> Any? {
        rootItem
    }

    func browser(_: NSBrowser, numberOfChildrenOfItem item: Any?) -> Int {
        children(of: item).count
    }

    func browser(_: NSBrowser, child index: Int, ofItem item: Any?) -> Any {
        let rows = children(of: item)
        // A row asked for after the rows changed under the browser: the top level stands in until it reloads.
        return rows.indices.contains(index) ? self.item(for: rows[index]) : rootItem
    }

    func browser(_: NSBrowser, isLeafItem item: Any?) -> Bool {
        (item as? ColumnItem)?.assetID != nil
    }

    func browser(_: NSBrowser, objectValueForItem item: Any?) -> Any? {
        (item as? ColumnItem).map(name(of:))
    }

    /// Name (shortened in its middle, as Finder), thumbnail or glyph, at the list's text size.
    func browser(_ sender: NSBrowser, willDisplayCell cell: Any, atRow row: Int, column: Int) {
        guard let cell = cell as? ColumnCell, let item = sender.item(atRow: row, inColumn: column) as? ColumnItem else { return }
        cell.font = NSFont.systemFont(ofSize: JGTextStyle.body.size)
        cell.stringValue = name(of: item)
        cell.thumbnail = image(for: item)
        cell.star = item.assetID.flatMap { rows[$0] }.flatMap { asset in
            asset.flag == .none ? nil : asset.flag.starImage(pointSize: JGMetrics.flagStarSize, appearance: sender.effectiveAppearance)
        }
    }

    /// Several rows of a column are files only: a folder chosen with them drops out.
    func browser(_ browser: NSBrowser, selectionIndexesForProposedSelection proposed: IndexSet, inColumn column: Int) -> IndexSet {
        guard proposed.count > 1 else { return proposed }
        let files = proposed.filter { (browser.item(atRow: $0, inColumn: column) as? ColumnItem)?.assetID != nil }
        return files.isEmpty ? IndexSet(integer: proposed.last ?? 0) : IndexSet(files)
    }

    // MARK: Dragging files out (as the grid and the list, D-35)

    func browser(_ browser: NSBrowser, canDragRowsWith rows: IndexSet, inColumn column: Int, with _: NSEvent) -> Bool {
        rows.allSatisfy { (browser.item(atRow: $0, inColumn: column) as? ColumnItem)?.assetID != nil }
    }

    func browser(_ browser: NSBrowser, writeRowsWith rows: IndexSet, inColumn column: Int, to pasteboard: NSPasteboard) -> Bool {
        let urls = rows.compactMap { row -> NSURL? in
            guard let id = (browser.item(atRow: row, inColumn: column) as? ColumnItem)?.assetID else { return nil }
            return self.rows[id]?.url as NSURL?
        }
        guard !urls.isEmpty else { return false }
        pasteboard.clearContents()
        InternalDrag.isActive = true
        return pasteboard.writeObjects(urls)
    }
}

// MARK: Selection and opening

extension ColumnController {
    /// A click or an arrow key: the files chosen in the last column with a choice become the library's selection; a
    /// folder chosen there clears it (its column opens by itself).
    @objc func clicked() {
        InternalDrag.isActive = false
        guard !isApplying else { return }
        let column = browser.selectedColumn
        var selection = SelectionModel()
        if column >= 0, let rows = browser.selectedRowIndexes(inColumn: column) {
            let ids = rows.compactMap { (browser.item(atRow: $0, inColumn: column) as? ColumnItem)?.assetID }
            let focused = (browser.item(atRow: browser.selectedRow(inColumn: column), inColumn: column) as? ColumnItem)?.assetID
            selection.restore(ids, focus: focused ?? ids.last)
        }
        lastSelection = selection
        model.selection = selection
    }

    /// Double-click: a folder shows alone (as the sidebar does); a file opens in the viewer, a song with ⌥ in the
    /// window's mini player (D-88).
    @objc func doubleClicked() {
        guard let item = browser.item(atRow: browser.clickedRow, inColumn: browser.clickedColumn) as? ColumnItem else { return }
        open(item, option: NSEvent.modifierFlags.contains(.option))
    }

    private func open(_ item: ColumnItem, option: Bool) {
        if let folder = item.folderID {
            model.select(folderID: folder)
        } else if let id = item.assetID {
            if option, rows[id]?.kind == .audio {
                model.onPlayInMiniPlayer?(id)
            } else {
                model.open(id)
            }
        }
    }

    /// The library's selection shown (after a reload, back from the viewer, a reveal): the columns open down to the
    /// focused file's folder and choose it with the other selected files there.
    func applySelection() {
        guard model.selection != lastSelection else { return }
        lastSelection = model.selection
        guard let focus = model.selection.focus, let path = indexPath(toAsset: focus) else { return }
        var paths = [path]
        let folder = path.dropLast()
        for id in model.selection.selected where id != focus {
            if let other = indexPath(toAsset: id), other.dropLast() == folder {
                paths.append(other)
            }
        }
        isApplying = true
        browser.selectionIndexPaths = paths
        browser.scrollColumnToVisible(path.count - 1)
        isApplying = false
    }

    /// Rows from the first column down to the file.
    private func indexPath(toAsset id: Int64) -> IndexPath? {
        var indexes: [Int] = []
        var parent: Int64?
        for folder in outline.folderPath(toAsset: id) {
            guard let index = outline.children(of: parent).firstIndex(of: .folder(folder)) else { return nil }
            indexes.append(index)
            parent = folder
        }
        guard let index = outline.children(of: parent).firstIndex(of: .asset(id)) else { return nil }
        indexes.append(index)
        return IndexPath(indexes: indexes)
    }

    // MARK: Keys and menus

    /// The keys the grid answers to: Space, Return, Esc and F for Quick Preview, F2 to rename, ⌫ in an album. Arrows
    /// and typing a name are the browser's own. Returns true when used.
    func handleKey(_ event: NSEvent) -> Bool {
        let plain = event.modifierFlags.isDisjoint(with: [.command, .control, .option, .shift])
        switch Int(event.keyCode) {
        case kVK_Space where plain:
            return model.onQuickPreviewKey?(.space) ?? false
        case kVK_Return, kVK_ANSI_KeypadEnter:
            if model.onQuickPreviewKey?(.returnKey) != true {
                openSelection()
            }
            return true
        case kVK_Escape:
            if model.onQuickPreviewKey?(.escape) != true, model.selection.focus != nil {
                model.selection = SelectionModel()
            }
            return true
        case kVK_F2:
            model.performAction?(.rename)
            return true
        case kVK_ANSI_F where plain:
            return model.onQuickPreviewKey?(.fullScreen) ?? false
        case kVK_Delete where plain && model.state.albumID != nil:
            model.performAction?(.removeFromAlbum)
            return true
        default:
            return false
        }
    }

    /// Return: the focused file opens, or the chosen folder shows alone.
    private func openSelection() {
        if let focus = model.selection.focus {
            model.open(focus)
        } else if browser.selectedColumn >= 0,
                  let item = browser.item(atRow: browser.selectedRow(inColumn: browser.selectedColumn), inColumn: browser.selectedColumn)
                  as? ColumnItem
        {
            open(item, option: false)
        }
    }

    /// Right-click: a file not chosen becomes the selection first (as in Finder); a folder gets Open and Show in
    /// Finder; empty space has no menu.
    func contextMenu(for event: NSEvent) -> NSMenu? {
        var row = -1
        var column = -1
        guard browser.getRow(&row, column: &column, for: browser.convert(event.locationInWindow, from: nil)),
              let item = browser.item(atRow: row, inColumn: column) as? ColumnItem
        else { return nil }
        if let folder = item.folderID {
            return folderMenu(folder)
        }
        guard let id = item.assetID else { return nil }
        if !model.selection.contains(id) {
            browser.selectRow(row, inColumn: column)
            clicked()
        }
        guard let target = model.actionTarget(sample: rows[id]?.url) else { return nil }
        return model.makeContextMenu?(target)
    }

    private func folderMenu(_ id: Int64) -> NSMenu {
        let menu = NSMenu()
        let open = NSMenuItem(
            title: String(localized: "Open", comment: "Action: open the file"), action: #selector(openFolder(_:)), keyEquivalent: ""
        )
        let reveal = NSMenuItem(
            title: String(localized: "Show in Finder", comment: "Sidebar folder menu"), action: #selector(showFolderInFinder(_:)),
            keyEquivalent: ""
        )
        for item in [open, reveal] {
            item.target = self
            item.representedObject = id
            menu.addItem(item)
        }
        return menu
    }

    @objc private func openFolder(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? Int64 else { return }
        model.select(folderID: id)
    }

    @objc private func showFolderInFinder(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? Int64, let folder = outline.folders[id] else { return }
        model.showInFinder(folder)
    }
}

/// The browser, with its controller for the keys and menus its columns pass up.
final class ColumnBrowser: NSBrowser {
    weak var controller: ColumnController?

    override func menu(for event: NSEvent) -> NSMenu? {
        controller?.contextMenu(for: event)
    }
}

/// A column: the controller's keys first (Space, Return, Esc…), then the column's own (arrows, typing a name).
final class ColumnMatrix: NSMatrix {
    private var controller: ColumnController? {
        var view = superview
        while let current = view, !(current is ColumnBrowser) {
            view = current.superview
        }
        return (view as? ColumnBrowser)?.controller
    }

    override func keyDown(with event: NSEvent) {
        if controller?.handleKey(event) != true {
            super.keyDown(with: event)
        }
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        controller?.contextMenu(for: event)
    }
}
