import AppKit
import CoreGraphics
import Foundation
import Testing
@testable import JGThumbs

/// Copy Text's reader (WIN-094): pictures of text drawn here, read back by Vision.
struct PhotoTextReaderTests {
    @Test func linesOfAPictureAreReadTopToBottom() async throws {
        let image = try #require(Self.picture(lines: ["Hello jGlancer", "Second line 42"]))
        let lines = try await PhotoTextReader.lines(in: image, languages: ["en-US"])
        #expect(lines.count == 2)
        #expect(lines.first?.contains("Hello") == true)
        #expect(lines.last?.contains("42") == true)
    }

    @Test func aPictureWithoutTextSaysSo() async throws {
        let image = try #require(Self.picture(lines: []))
        await #expect(throws: PhotoTextReader.Failure.noText) {
            try await PhotoTextReader.lines(in: image)
        }
    }

    @Test func aFileThatIsNoPictureIsUnreadable() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("not-a-photo-\(UUID().uuidString).jpg")
        try Data("plain text".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        await #expect(throws: PhotoTextReader.Failure.unreadable) {
            try await PhotoTextReader.lines(in: url)
        }
    }

    @Test func theUsersLanguagesAreMatchedToWhatVisionReads() {
        let supported = ["en-US", "fr-FR", "ru-RU", "uk-UA", "zh-Hans"]
        #expect(PhotoTextReader.recognitionLanguages(for: ["ru-MD", "en-GB", "de-DE", "en"], supported: supported)
            == ["ru-RU", "en-US"])
        #expect(PhotoTextReader.recognitionLanguages(for: ["zh-Hans-CN"], supported: supported) == ["zh-Hans"])
    }

    @Test func boxesOnOneRowReadLeftToRight() {
        let order = PhotoTextReader.readingOrder([
            (CGRect(x: 0.6, y: 0.8, width: 0.3, height: 0.05), "right"),
            (CGRect(x: 0.1, y: 0.4, width: 0.3, height: 0.05), "below"),
            (CGRect(x: 0.1, y: 0.81, width: 0.3, height: 0.05), "left"),
        ])
        #expect(order == ["left", "right", "below"])
    }

    /// Black text on white, 1200 × 600.
    private static func picture(lines: [String]) -> CGImage? {
        let size = CGSize(width: 1200, height: 600)
        guard let context = CGContext(
            data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(origin: .zero, size: size))
        let graphics = NSGraphicsContext(cgContext: context, flipped: false)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = graphics
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 72, weight: .medium), .foregroundColor: NSColor.black,
        ]
        for (index, line) in lines.enumerated() {
            NSAttributedString(string: line, attributes: attributes)
                .draw(at: CGPoint(x: 60, y: size.height - 180 - CGFloat(index) * 160))
        }
        NSGraphicsContext.restoreGraphicsState()
        return context.makeImage()
    }
}
