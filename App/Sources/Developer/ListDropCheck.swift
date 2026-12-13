import AppKit
import JGModel

/// -JGListDropCheck YES (in a test library: it moves a file): the list view of the first library folder with its
/// subfolders; a file of its top level is "dropped" on the first folder row through the list's own drop methods (a
/// stand-in `NSDraggingInfo`), then the list's rest is tried; logs the operations, whether the folded row unfolded and
/// whether the file moved (WIN-085, MAC-062).
@MainActor
enum ListDropCheck {
    static func run(_ library: LibraryModel, window: NSWindow?) async {
        library.setIncludeSubfolders(true)
        library.setViewMode(.list)
        try? await Task.sleep(for: .seconds(1.5))
        guard let outline = window?.contentView.flatMap(find), let controller = outline.controller else {
            log("no list")
            return
        }
        let rows = (0 ..< outline.numberOfRows).compactMap { outline.item(atRow: $0) as? ListItem }
        guard let folderRow = rows.firstIndex(where: { $0.folderID != nil }),
              let fileRow = rows.firstIndex(where: { $0.assetID != nil && outline.level(forRow: rows.firstIndex(of: $0) ?? 0) == 0 }),
              let fileID = rows[fileRow].assetID, let file = controller.rows[fileID]?.url,
              let folderID = rows[folderRow].folderID
        else {
            log("no folder row or file row (\(rows.count) rows)")
            return
        }
        let onFolder = FakeDrag(file: file, at: center(of: folderRow, in: outline))
        let operation = controller.outlineView(outline, validateDrop: onFolder, proposedItem: nil, proposedChildIndex: -1)
        log("over a folder row: \(name(operation))")
        try? await Task.sleep(for: .seconds(1))
        log("folded row unfolded after a rest: \(outline.isItemExpanded(controller.item(for: .folder(folderID))))")
        // The unfolded folder moved the rows below it: the file's row is looked up again.
        let overFile = FakeDrag(file: file, at: center(of: outline.row(forItem: controller.item(for: .asset(fileID))), in: outline))
        log("over a file row: \(name(controller.outlineView(outline, validateDrop: overFile, proposedItem: nil, proposedChildIndex: -1)))")
        let accepted = controller.outlineView(
            outline, acceptDrop: onFolder, item: controller.item(for: .folder(folderID)), childIndex: -1
        )
        try? await Task.sleep(for: .seconds(1.5))
        let moved = !FileManager.default.fileExists(atPath: file.path)
        log("dropped on the folder: accepted \(accepted), moved out of the top level \(moved)")
    }

    private static func center(of row: Int, in outline: NSOutlineView) -> NSPoint {
        let rect = outline.rect(ofRow: row)
        return outline.convert(NSPoint(x: rect.midX, y: rect.midY), to: nil)
    }

    private static func name(_ operation: NSDragOperation) -> String {
        operation.contains(.move) ? "move" : operation.contains(.copy) ? "copy" : "none"
    }

    private static func find(_ view: NSView) -> ListOutlineView? {
        (view as? ListOutlineView) ?? view.subviews.lazy.compactMap(find).first
    }

    private static func log(_ line: String) {
        DeveloperHooks.log("list drop check: " + line)
    }
}

/// A drag of one file held at a point of the window.
@MainActor
private final class FakeDrag: NSObject, @MainActor NSDraggingInfo {
    let draggingPasteboard = NSPasteboard(name: NSPasteboard.Name("jGlancer.listDropCheck"))
    let draggingLocation: NSPoint

    init(file: URL, at point: NSPoint) {
        draggingLocation = point
        super.init()
        draggingPasteboard.clearContents()
        draggingPasteboard.writeObjects([file as NSURL])
    }

    var draggingDestinationWindow: NSWindow? {
        nil
    }

    var draggingSourceOperationMask: NSDragOperation {
        [.move, .copy]
    }

    var draggedImageLocation: NSPoint {
        draggingLocation
    }

    var draggedImage: NSImage? {
        nil
    }

    var draggingSource: Any? {
        nil
    }

    var draggingSequenceNumber: Int {
        1
    }

    var draggingFormation: NSDraggingFormation = .default
    var animatesToDestination = false
    var numberOfValidItemsForDrop = 1
    var springLoadingHighlight: NSSpringLoadingHighlight {
        .none
    }

    func slideDraggedImage(to _: NSPoint) {}

    func enumerateDraggingItems(
        options _: NSDraggingItemEnumerationOptions = [], for _: NSView?, classes _: [AnyClass],
        searchOptions _: [NSPasteboard.ReadingOptionKey: Any] = [:],
        using _: (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void
    ) {}

    func resetSpringLoading() {}
}
