import AppKit
import JGModel

/// `-JGColumnsCheck YES` with `-JGViewMode columns`: selects the file deepest in the folder shown, as a reveal does,
/// and logs the columns that opened down to it and what the last one lists. WIN-106, MAC-071.
@MainActor
enum ColumnsCheck {
    static func run(library: LibraryModel, window: NSWindow?) async {
        log("a copied cell keeps its pictures: \(copiedCellKeepsImages())")
        try? await Task.sleep(for: .seconds(1.5))
        guard let browser = window?.contentView.flatMap(find) else {
            log("no columns")
            return
        }
        let outline = ListOutline(refs: library.refs, shown: LibraryColumnsView.shownFolder(library))
        guard let deepest = library.refs.max(by: { outline.folderPath(toAsset: $0.id).count < outline.folderPath(toAsset: $1.id).count })
        else {
            log("no files")
            return
        }
        var selection = SelectionModel()
        selection.restore([deepest.id], focus: deepest.id)
        library.selection = selection
        try? await Task.sleep(for: .seconds(1.5))
        log("columns \(browser.lastColumn + 1), chosen \(browser.selectionIndexPath.map { "\($0)" } ?? "none")")
        for column in 0 ... max(browser.lastColumn, 0) {
            let count = (browser.delegate as? ColumnController)?.children(of: browser.parentForItems(inColumn: column)).count ?? 0
            let rows = (0 ..< min(count, 6)).compactMap { row in
                (browser.loadedCell(atRow: row, column: column) as? NSCell)?.stringValue
            }
            log("column \(column): \(rows.joined(separator: " | "))")
        }
        log("selection focus \(library.selection.focus.map(String.init) ?? "none"), file \(deepest.id)")
    }

    private static func find(_ view: NSView) -> NSBrowser? {
        (view as? NSBrowser) ?? view.subviews.lazy.compactMap(find).first
    }

    /// AppKit copies cells (a column's prototype for each new column) byte for byte: a copy that does not retain its
    /// own pictures releases them when it goes, and the original's (and the glyph cache's) are freed under them.
    private static func copiedCellKeepsImages() -> Bool {
        let cell = ColumnCell()
        weak var weakThumbnail: NSImage?
        weak var weakStar: NSImage?
        autoreleasepool {
            let thumbnail = NSImage(size: NSSize(width: 4, height: 4))
            let star = NSImage(size: NSSize(width: 4, height: 4))
            weakThumbnail = thumbnail
            weakStar = star
            cell.thumbnail = thumbnail
            cell.star = star
            for _ in 0 ..< 3 {
                _ = cell.copy()
            }
        }
        return weakThumbnail != nil && weakStar != nil && cell.thumbnail === weakThumbnail
    }

    private static func log(_ line: String) {
        DeveloperHooks.log("columns check: " + line)
    }
}
