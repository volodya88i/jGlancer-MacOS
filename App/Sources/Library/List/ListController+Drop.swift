import AppKit
import JGDesign
import JGModel

/// Files dropped onto the list's folder rows (WIN-085): the row under the pointer takes them as a sidebar folder does
/// (moved there, copied with ⌥), with the sidebar's drop mark; a folded folder held under the drag for a moment
/// unfolds. Over the rest of the list, files from Finder open as on the rest of the pane (folders join the library,
/// a photo opens); the app's own drags have nowhere to go there.
extension ListController {
    func outlineView(
        _ outlineView: NSOutlineView, validateDrop info: any NSDraggingInfo, proposedItem _: Any?, proposedChildIndex _: Int
    ) -> NSDragOperation {
        let urls = Self.fileURLs(info)
        guard !urls.isEmpty else { return [] }
        if let (id, folder) = folderUnderPointer(info), urls.contains(where: { !Self.isInside($0, folder) }) {
            outlineView.setDropItem(item(for: .folder(id)), dropChildIndex: NSOutlineViewDropOnItemIndex)
            unfoldLater(id)
            return NSEvent.modifierFlags.contains(.option) ? .copy : .move
        }
        cancelUnfold()
        guard !InternalDrag.isActive, onOpen != nil else { return [] }
        outlineView.setDropItem(nil, dropChildIndex: NSOutlineViewDropOnItemIndex)
        return .copy
    }

    func outlineView(_: NSOutlineView, acceptDrop info: any NSDraggingInfo, item: Any?, childIndex _: Int) -> Bool {
        cancelUnfold()
        let urls = Self.fileURLs(info)
        guard !urls.isEmpty else { return false }
        if let id = (item as? ListItem)?.folderID, let folder = folderURL(id) {
            let moving = urls.filter { !Self.isInside($0, folder) }
            guard !moving.isEmpty else { return false }
            model.onDropFiles?(moving, folder, NSEvent.modifierFlags.contains(.option))
            return true
        }
        guard !InternalDrag.isActive, let onOpen else { return false }
        onOpen(urls)
        return true
    }

    /// The drag left the list, or ended: a folder waiting to unfold stays folded.
    func cancelUnfold() {
        unfoldTask?.cancel()
        unfoldTask = nil
        unfoldTarget = nil
    }

    /// Unfolds the folder row under the drag after `listDropUnfoldDelay`, if the drag is still on it.
    private func unfoldLater(_ id: Int64) {
        guard unfoldTarget != id else { return }
        cancelUnfold()
        let row = item(for: .folder(id))
        guard !outlineView.isItemExpanded(row) else { return }
        unfoldTarget = id
        unfoldTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(JGMetrics.listDropUnfoldDelay))
            guard let self, !Task.isCancelled, unfoldTarget == id else { return }
            outlineView.animator().expandItem(row)
        }
    }

    /// The folder row under the pointer, with the folder on disk.
    private func folderUnderPointer(_ info: any NSDraggingInfo) -> (Int64, URL)? {
        let row = outlineView.row(at: outlineView.convert(info.draggingLocation, from: nil))
        guard row >= 0, let id = (outlineView.item(atRow: row) as? ListItem)?.folderID, let folder = folderURL(id) else {
            return nil
        }
        return (id, folder)
    }

    private func folderURL(_ id: Int64) -> URL? {
        outline.folders[id].flatMap { model.url(of: $0) }
    }

    private static func fileURLs(_ info: any NSDraggingInfo) -> [URL] {
        info.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
    }

    /// Whether `url` is already in `folder` (nothing to move).
    private static func isInside(_ url: URL, _ folder: URL) -> Bool {
        url.deletingLastPathComponent().standardizedFileURL == folder.standardizedFileURL
    }
}
