import AppKit
import JGModel
import SwiftUI

/// SwiftUI host of the column view (WIN-106), as `LibraryListView` hosts the list: the model's versioned properties
/// read here make SwiftUI call `updateNSView` when they change.
struct LibraryColumnsView: NSViewRepresentable {
    let model: LibraryModel
    let refsVersion: Int
    let selection: AnyHashable
    let rowHeight: Double
    let focusRequest: Int
    let rowsVersion: Int
    /// The folder whose subfolders become the columns; nil for one column of files (an album, a search everywhere).
    let shown: FolderNode?
    var onOpen: (([URL]) -> Void)?

    init(model: LibraryModel, onOpen: (([URL]) -> Void)? = nil) {
        self.model = model
        self.onOpen = onOpen
        refsVersion = model.refsVersion
        selection = AnyHashable(model.selection.selected)
        rowHeight = model.state.listRowHeight
        focusRequest = model.focusRequest
        rowsVersion = model.rowsVersion
        shown = Self.shownFolder(model)
    }

    @MainActor
    static func shownFolder(_ model: LibraryModel) -> FolderNode? {
        guard model.state.albumID == nil, !(model.searchEverywhere && model.isSearching), let id = model.state.folderID else {
            return nil
        }
        return model.trees.values.lazy.compactMap { $0.find(id) }.first
    }

    func makeCoordinator() -> ColumnController {
        ColumnController(model: model)
    }

    func makeNSView(context: Context) -> NSBrowser {
        context.coordinator.browser
    }

    func updateNSView(_: NSBrowser, context: Context) {
        context.coordinator.onOpen = onOpen
        context.coordinator.sync(shown: shown)
    }
}
