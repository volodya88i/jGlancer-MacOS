import AppKit
import ScreenCaptureKit

/// A check's picture of the app's own window as it is on screen (Metal, 3D turns and all), through ScreenCaptureKit's
/// content of the current process, which needs no screen-recording permission (macOS 14.4). Only this app's windows.
@MainActor
enum WindowCapture {
    /// `window` as shown now, to a PNG at `url`; false when it could not be taken.
    static func write(_ window: NSWindow, to url: URL) async -> Bool {
        guard #available(macOS 14.4, *) else { return false }
        do {
            let content = try await SCShareableContent.currentProcess
            guard let shown = content.windows.first(where: { $0.windowID == CGWindowID(window.windowNumber) }) else { return false }
            let filter = SCContentFilter(desktopIndependentWindow: shown)
            let configuration = SCStreamConfiguration()
            let scale = window.backingScaleFactor
            configuration.width = Int(shown.frame.width * scale)
            configuration.height = Int(shown.frame.height * scale)
            configuration.showsCursor = false
            let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
            return (try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: url)) != nil
        } catch {
            DeveloperHooks.log("window capture: \(error.localizedDescription)")
            return false
        }
    }
}
