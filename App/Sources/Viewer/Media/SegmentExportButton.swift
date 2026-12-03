import AppKit
import JGDesign
import JGPlayback
import SwiftUI

/// The players' export button (D-73, D-74, D-107, D-132): the segment while one is chosen, else the whole file.
/// Pressing it starts rendering; a click opens Save As; a drag waits for the file and then carries it, as a file that
/// is already there, to Finder or any app (DaVinci Resolve takes nothing else). Disabled (dimmed) without `request`.
struct SegmentExportButton: NSViewRepresentable {
    let request: SegmentExportRequest?
    var isWhole = false
    /// Shows a toast (the player's `showMessage`).
    var showMessage: ((String) -> Void)?

    func makeNSView(context _: Context) -> SegmentDragView {
        SegmentDragView()
    }

    func updateNSView(_ view: SegmentDragView, context _: Context) {
        view.request = request
        view.showMessage = showMessage
        view.failureMessage = isWhole
            ? String(localized: "Can't export the file", comment: "Toast: the file dragged out of the player could not be written")
            : String(localized: "Can't export the segment", comment: "Toast: the segment dragged out of the player could not be written")
        let label = Self.label(isAvailable: request != nil, isWhole: isWhole)
        view.toolTip = label
        view.setAccessibilityLabel(label)
        view.alphaValue = request == nil ? JGMetrics.placeholderOpacity : 1
    }

    private static func label(isAvailable: Bool, isWhole: Bool) -> String {
        switch (isAvailable, isWhole) {
        case (false, false):
            String(localized: "This file can't be cut.", comment: "Player: export button of a file that can't be cut (MKV)")
        case (false, true):
            String(localized: "This file can't be exported.", comment: "Player: export button of a video other than MP4 or MOV")
        case (true, false):
            String(localized: "Drag to export the segment, click to save it", comment: "Player: the segment export button")
        case (true, true):
            String(localized: "Drag to export the file, click to save it", comment: "Player: the export button without a segment")
        }
    }

    func sizeThatFits(_: ProposedViewSize, nsView _: SegmentDragView, context _: Context) -> CGSize? {
        CGSize(width: JGMetrics.controlHeight, height: JGMetrics.controlHeight)
    }
}

/// A drag source showing `DragOutIcon` (D-132). A drag starts only once its file is there (the segment rendered and
/// kept in Application Support ▸ Dragged Segments); until then the button, still held, shows a spinner after a moment.
/// The drag carries nothing but the file's URL: apps such as DaVinci Resolve refuse file promises and files written on
/// demand, and use the dropped file where it lies.
final class SegmentDragView: NSView, NSDraggingSource {
    var request: SegmentExportRequest?
    var showMessage: ((String) -> Void)?
    var failureMessage = ""
    private let icon = NSHostingView(rootView: AnyView(
        DragOutIcon().foregroundStyle(JGColor.textPrimary)
    ))
    private let spinner: NSProgressIndicator = {
        let spinner = NSProgressIndicator()
        spinner.style = .spinning
        spinner.controlSize = .small
        spinner.isDisplayedWhenStopped = false
        spinner.sizeToFit()
        return spinner
    }()

    /// The press, until it becomes a click or a drag.
    private var pressed: NSEvent?
    /// While a drag waits for its file: the latest mouse-dragged event, which the drag starts from.
    private var waiting: NSEvent?
    /// Shows the spinner if the file takes longer than `JGMetrics.exportBusyDelay`.
    private var spinnerDelay: Task<Void, Never>?
    /// The button as it looked when pressed: the dragged image.
    private var dragImage: NSImage?
    /// The segment being rendered since the button was pressed.
    private var render: SegmentRender?

    override init(frame: NSRect) {
        super.init(frame: frame)
        addSubview(icon)
        addSubview(spinner)
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        nil
    }

    override func layout() {
        super.layout()
        icon.frame = centered(icon.fittingSize)
        spinner.frame = centered(spinner.frame.size)
    }

    private func centered(_ size: CGSize) -> CGRect {
        CGRect(x: (bounds.width - size.width) / 2, y: (bounds.height - size.height) / 2, width: size.width, height: size.height)
    }

    override var mouseDownCanMoveWindow: Bool {
        false
    }

    /// The whole button takes the mouse, not the icon inside it.
    override func hitTest(_ point: NSPoint) -> NSView? {
        frame.contains(point) ? self : nil
    }

    override func mouseDown(with event: NSEvent) {
        guard let request else { return }
        pressed = event
        waiting = nil
        dragImage = snapshot()
        if render?.request != request {
            render = SegmentRender(request: request)
        }
    }

    /// A click without a drag: Save As. Released while a drag waits for its file: nothing (the file is kept for the
    /// next drag).
    override func mouseUp(with _: NSEvent) {
        if waiting != nil {
            waiting = nil
            showsSpinner(false)
            return
        }
        guard pressed != nil, let render else { return }
        pressed = nil
        SegmentSaving.saveAs(render)
    }

    override func accessibilityPerformPress() -> Bool {
        guard let request else { return false }
        SegmentSaving.saveAs(render?.request == request ? render ?? SegmentRender(request: request) : SegmentRender(request: request))
        return true
    }

    override func mouseDragged(with event: NSEvent) {
        if waiting != nil {
            waiting = event
            return
        }
        guard let start = pressed?.locationInWindow, let render,
              hypot(event.locationInWindow.x - start.x, event.locationInWindow.y - start.y) >= JGMetrics.dragStartDistance
        else { return }
        pressed = nil
        waiting = event
        spinnerDelay = Task { [weak self] in
            try? await Task.sleep(for: .seconds(JGMetrics.exportBusyDelay))
            guard !Task.isCancelled else { return }
            self?.showsSpinner(true)
        }
        let folder = AppPaths.draggedSegments
        Task { [weak self] in
            let file: Result<URL, any Error>
            do {
                file = try await .success(render.keptCopy(in: folder))
            } catch {
                file = .failure(error)
            }
            self?.fileIsReady(file, of: render)
        }
    }

    /// The drag starts where the pointer is now, if the button is still held (and still drags this render).
    private func fileIsReady(_ file: Result<URL, any Error>, of finished: SegmentRender) {
        guard let event = waiting, finished === render else { return }
        waiting = nil
        showsSpinner(false)
        switch file {
        case let .success(url):
            guard NSEvent.pressedMouseButtons & 1 != 0 else { return }
            let item = NSDraggingItem(pasteboardWriter: Self.pasteboardWriter(for: url))
            let point = convert(event.locationInWindow, from: nil)
            let frame = CGRect(
                x: point.x - bounds.width / 2, y: point.y - bounds.height / 2, width: bounds.width, height: bounds.height
            )
            item.setDraggingFrame(frame, contents: dragImage)
            beginDraggingSession(with: [item], event: event, source: self)
        case .failure:
            showMessage?(failureMessage)
        }
    }

    /// What a drag writes: the file's URL itself (`public.file-url`, which also reads as the old filenames type), ready
    /// before the drag starts. No file promise and nothing provided on demand.
    static func pasteboardWriter(for file: URL) -> any NSPasteboardWriting {
        file as NSURL
    }

    private func showsSpinner(_ isShown: Bool) {
        spinnerDelay?.cancel()
        spinnerDelay = nil
        icon.isHidden = isShown
        if isShown {
            spinner.startAnimation(nil)
        } else {
            spinner.stopAnimation(nil)
        }
    }

    /// Copy or link outside the app, never move: the next drag of the same render carries the same kept file, which an
    /// app such as DaVinci Resolve may already use where it lies, so Finder must not take it out of Dragged Segments
    /// (on the same disk Finder's copy is a clone). Inside the app only a copy.
    func draggingSession(_: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        context == .outsideApplication ? [.copy, .link] : .copy
    }

    private func snapshot() -> NSImage? {
        guard let rep = bitmapImageRepForCachingDisplay(in: bounds) else { return nil }
        cacheDisplay(in: bounds, to: rep)
        let image = NSImage(size: bounds.size)
        image.addRepresentation(rep)
        return image
    }
}
