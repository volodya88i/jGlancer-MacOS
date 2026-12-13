import AppKit
import JGDesign
import JGModel
import JGThumbs

/// A row of a column: a folder or a file of the `ListOutline`; the top level has no row.
final class ColumnItem: NSObject {
    let row: ListOutline.Row?

    init(_ row: ListOutline.Row?) {
        self.row = row
    }

    var folderID: Int64? {
        if case let .folder(id)? = row {
            id
        } else {
            nil
        }
    }

    var assetID: Int64? {
        if case let .asset(id)? = row {
            id
        } else {
            nil
        }
    }
}

/// Drives the column view (WIN-106) on AppKit's `NSBrowser`, Finder's own kind of view: the first column lists the
/// folder shown, a folder chosen opens its rows in the next column, a file chosen is the library's selection (the
/// preview pane shows it). Rows are those of the list's outline (subfolders holding files of the query first, then
/// the files in the query's order); names and thumbnails load lazily. Arrows, typing a name, column widths (kept per
/// pane) and scrolling to the newest column are the browser's own.
@MainActor
final class ColumnController: NSObject {
    let browser = ColumnBrowser()
    let model: LibraryModel
    var onOpen: (([URL]) -> Void)?

    private(set) var outline = ListOutline()
    /// The top level (the browser's root item).
    let rootItem = ColumnItem(nil)
    private var items: [ListOutline.Row: ColumnItem] = [:]
    /// Full rows of the files named so far (bounded), and the ones being fetched.
    var rows: [Int64: Asset] = [:]
    private var rowsInFlight: Set<Int64> = []
    private var wantedRows: Set<Int64> = []
    private var staleRows: Set<Int64> = []
    private var fetchScheduled = false
    /// Thumbnails drawn at the current row height, and the ones loading.
    private var images: [Int64: NSImage] = [:]
    private var loadingImages: Set<Int64> = []
    private var glyphs: [String: NSImage] = [:]

    private var lastRefsVersion = -1
    private var lastRowsVersion = 0
    private var lastShown: FolderNode?
    private var lastFocusRequest = 0
    private var lastRowHeight = 0.0
    var lastSelection: SelectionModel?
    /// True while the controller itself changes the browser's selection (no echo back to the model).
    var isApplying = false
    private static let rowCapacity = 10000
    private static let imageCapacity = 4000

    init(model: LibraryModel) {
        self.model = model
        super.init()
        browser.controller = self
        browser.setCellClass(ColumnCell.self)
        browser.setMatrixClass(ColumnMatrix.self)
        browser.delegate = self
        browser.target = self
        browser.action = #selector(clicked)
        browser.doubleAction = #selector(doubleClicked)
        browser.isTitled = false
        browser.separatesColumns = true
        browser.hasHorizontalScroller = true
        browser.autohidesScroller = true
        browser.allowsMultipleSelection = true
        browser.allowsBranchSelection = true
        browser.allowsEmptySelection = true
        browser.sendsActionOnArrowKeys = true
        browser.backgroundColor = .clear
        browser.columnResizingType = .userColumnResizing
        browser.minColumnWidth = JGMetrics.columnMinWidth
        browser.setDefaultColumnWidth(JGMetrics.columnWidth)
        browser.columnsAutosaveName = model.isFollower ? "LibraryColumns.secondPane" : "LibraryColumns"
        browser.setDraggingSourceOperationMask(.copy, forLocal: false)
        browser.setDraggingSourceOperationMask([.move, .copy], forLocal: true)
        browser.setAccessibilityLabel(String(localized: "Library", comment: "Accessibility label of the thumbnail grid"))
    }

    // MARK: Model sync

    /// Applies model changes; cheap when nothing relevant changed.
    func sync(shown: FolderNode?) {
        if model.state.listRowHeight != lastRowHeight {
            lastRowHeight = model.state.listRowHeight
            images.removeAll()
            browser.rowHeight = CGFloat(lastRowHeight)
        }
        if model.rowsVersion != lastRowsVersion {
            // Flagged, moved or renamed files keep their ids: rows are fetched again while the old ones stay drawn.
            lastRowsVersion = model.rowsVersion
            staleRows = Set(rows.keys)
            images.removeAll()
            redraw()
        }
        if model.refsVersion != lastRefsVersion || shown != lastShown {
            lastRefsVersion = model.refsVersion
            lastShown = shown
            rebuild(shown: shown)
        }
        applySelection()
        if model.focusRequest != lastFocusRequest {
            lastFocusRequest = model.focusRequest
            browser.window?.makeFirstResponder(browser)
        }
    }

    /// New rows; the folders open before stay open as far as they still exist.
    private func rebuild(shown: FolderNode?) {
        let open = openFolders()
        outline = ListOutline(
            refs: model.refs, shown: shown, foldersDescending: model.state.sort == .name && !model.state.ascending
        )
        isApplying = true
        browser.loadColumnZero()
        var indexes: [Int] = []
        var parent: Int64?
        for folder in open {
            guard let index = outline.children(of: parent).firstIndex(of: .folder(folder)) else { break }
            indexes.append(index)
            parent = folder
        }
        if !indexes.isEmpty {
            browser.selectionIndexPath = IndexPath(indexes: indexes)
        }
        isApplying = false
        lastSelection = nil
        applySelection()
    }

    /// The folders chosen in the columns, from the first.
    private func openFolders() -> [Int64] {
        guard let path = browser.selectionIndexPath else { return [] }
        var folders: [Int64] = []
        for column in 0 ..< path.count {
            guard let folder = (browser.item(atRow: path[column], inColumn: column) as? ColumnItem)?.folderID else { break }
            folders.append(folder)
        }
        return folders
    }

    // MARK: Rows

    func item(for row: ListOutline.Row) -> ColumnItem {
        if let item = items[row] {
            return item
        }
        let item = ColumnItem(row)
        items[row] = item
        return item
    }

    func children(of item: Any?) -> [ListOutline.Row] {
        outline.children(of: (item as? ColumnItem)?.folderID)
    }

    /// The asset's row, asked for (in one batch with the others shown) when missing or stale.
    func asset(_ id: Int64) -> Asset? {
        if rows[id] == nil || staleRows.contains(id) {
            want(id)
        }
        return rows[id]
    }

    private func want(_ id: Int64) {
        guard !rowsInFlight.contains(id) else { return }
        wantedRows.insert(id)
        guard !fetchScheduled else { return }
        fetchScheduled = true
        Task { [weak self] in
            await Task.yield()
            self?.fetchWanted()
        }
    }

    private func fetchWanted() {
        fetchScheduled = false
        let ids = Array(wantedRows)
        wantedRows.removeAll()
        guard !ids.isEmpty else { return }
        rowsInFlight.formUnion(ids)
        let store = model.store
        Task { [weak self] in
            let assets = await (try? store.assets(ids: ids)) ?? []
            guard let self else { return }
            rowsInFlight.subtract(ids)
            staleRows.subtract(ids)
            if rows.count + assets.count > Self.rowCapacity {
                rows.removeAll()
            }
            for asset in assets {
                rows[asset.id] = asset
            }
            redraw()
        }
    }

    /// A folder's or file's name, as the row shows it.
    func name(of item: ColumnItem) -> String {
        switch item.row {
        case let .folder(id)?: outline.folders[id]?.name ?? ""
        case let .asset(id)?: asset(id)?.name ?? ""
        case nil: ""
        }
    }

    /// The thumbnail of a file, fitted into a square of the row's height less its insets; nil until loaded.
    func image(for item: ColumnItem) -> NSImage? {
        switch item.row {
        case .folder?:
            return glyph("folder")
        case let .asset(id)?:
            guard let asset = asset(id) else { return nil }
            return thumbnail(of: asset) ?? glyph(Self.symbol(for: asset))
        case nil:
            return nil
        }
    }

    private func thumbnail(of asset: Asset) -> NSImage? {
        if let image = images[asset.id] {
            return image
        }
        guard loadingImages.insert(asset.id).inserted else { return nil }
        let side = max(CGFloat(lastRowHeight) - 2 * JGMetrics.listThumbnailInset, JGMetrics.listGlyphSize)
        let scale = browser.window?.backingScaleFactor ?? 2
        let request = ThumbnailRequest(
            assetID: asset.id, url: asset.url, kind: asset.kind, typeIdentifier: asset.typeIdentifier,
            modifiedAt: asset.modifiedAt, duration: asset.duration,
            bucket: ThumbnailBucket.covering(longestSidePixels: Int(side * scale))
        )
        let service = model.thumbnails
        if let cached = service.cachedThumbnail(for: request) {
            // Known: a thumbnail, or none for this file (its glyph shows).
            loadingImages.remove(asset.id)
            return cached.map { store(Self.fitted($0, side: side), for: asset.id) }
        }
        Task { [weak self] in
            // Kept only in the cloud: a stored thumbnail shows, none is made (D-124).
            let image = asset.isCloudOnly ? await service.storedThumbnail(for: request)
                : await service.thumbnail(for: request, priority: .visible)
            guard let self else { return }
            loadingImages.remove(asset.id)
            if let image {
                store(Self.fitted(image, side: side), for: asset.id)
                redraw()
            }
        }
        return nil
    }

    @discardableResult
    private func store(_ image: NSImage, for id: Int64) -> NSImage {
        if images.count > Self.imageCapacity {
            images.removeAll()
        }
        images[id] = image
        return image
    }

    private func glyph(_ symbol: String) -> NSImage? {
        if let glyph = glyphs[symbol] {
            return glyph
        }
        // Coloured as the list's glyphs (a symbol drawn into a cell is not tinted).
        let configuration = NSImage.SymbolConfiguration(pointSize: JGMetrics.listGlyphSize + 2, weight: .regular)
            .applying(.init(paletteColors: [JGColor.textSecondary.nsColor]))
        let glyph = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?.withSymbolConfiguration(configuration)
        glyphs[symbol] = glyph
        return glyph
    }

    private static func symbol(for asset: Asset) -> String {
        switch asset.kind {
        case _ where asset.isCloudOnly: "icloud"
        case .photo: "photo"
        case .video: "film"
        case .audio: "waveform"
        }
    }

    /// The thumbnail drawn aspect-fit in a square, rounded a little.
    private static func fitted(_ image: CGImage, side: CGFloat) -> NSImage {
        NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
            let width = CGFloat(image.width)
            let height = CGFloat(image.height)
            let scale = min(rect.width / max(width, 1), rect.height / max(height, 1))
            let drawn = CGRect(
                x: rect.midX - width * scale / 2, y: rect.midY - height * scale / 2, width: width * scale, height: height * scale
            )
            NSBezierPath(roundedRect: drawn, xRadius: JGMetrics.listThumbnailInset, yRadius: JGMetrics.listThumbnailInset).addClip()
            NSGraphicsContext.current?.cgContext.draw(image, in: drawn)
            return true
        }
    }

    /// Every column redrawn (names and thumbnails that arrived); the browser's cells ask again as they draw.
    func redraw() {
        func mark(_ view: NSView) {
            view.needsDisplay = true
            view.subviews.forEach(mark)
        }
        mark(browser)
    }
}
