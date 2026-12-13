import CoreGraphics
import Foundation
import Vision

/// Reads the text in a photo for Copy Text (WIN-094): Vision's accurate recognizer, offline, in the user's languages
/// that it supports (it also detects the language itself), on the photo decoded upright at most `maxPixelSize`.
/// Nothing is stored or searched.
public enum PhotoTextReader {
    /// Why no text came back.
    public enum Failure: Error, Equatable, Sendable {
        /// The file could not be decoded.
        case unreadable
        /// Vision found no text.
        case noText
    }

    /// Long enough for small print in a 12-MP photo, short enough to read in well under a second.
    public static let maxPixelSize = 4096

    /// The photo's lines of text, top to bottom.
    public static func lines(in url: URL, languages: [String] = Locale.preferredLanguages) async throws -> [String] {
        guard let image = PhotoDecoder.image(at: url, maxPixelSize: maxPixelSize) else { throw Failure.unreadable }
        return try await lines(in: image, languages: languages)
    }

    /// The image's lines of text, top to bottom.
    public static func lines(in image: CGImage, languages: [String] = Locale.preferredLanguages) async throws -> [String] {
        let lines = try await Task.detached(priority: .userInitiated) {
            try recognize(image, languages: languages)
        }.value
        guard !lines.isEmpty else { throw Failure.noText }
        return lines
    }

    private static func recognize(_ image: CGImage, languages: [String]) throws -> [String] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.automaticallyDetectsLanguage = true
        let supported = (try? request.supportedRecognitionLanguages()) ?? []
        let wanted = recognitionLanguages(for: languages, supported: supported)
        if !wanted.isEmpty {
            request.recognitionLanguages = wanted
        }
        try VNImageRequestHandler(cgImage: image, orientation: .up).perform([request])
        let observations = (request.results ?? []).compactMap { observation in
            observation.topCandidates(1).first.map { (box: observation.boundingBox, text: $0.string) }
        }
        return readingOrder(observations.map { ($0.box, $0.text) })
    }

    /// The user's languages Vision can read, in their order: "ru-MD" matches "ru-RU", "en-GB" matches "en-US".
    static func recognitionLanguages(for preferred: [String], supported: [String]) -> [String] {
        var result: [String] = []
        for language in preferred {
            let code = String(language.prefix { $0 != "-" && $0 != "_" }).lowercased()
            let match = supported.first { $0.lowercased() == language.lowercased() }
                ?? supported.first { $0.lowercased().hasPrefix(code + "-") || $0.lowercased() == code }
            if let match, !result.contains(match) {
                result.append(match)
            }
        }
        return result
    }

    /// Lines top to bottom (Vision's boxes have their origin at the bottom left), left to right within a row.
    static func readingOrder(_ lines: [(box: CGRect, text: String)]) -> [String] {
        lines.sorted { first, second in
            let sameRow = abs(first.box.midY - second.box.midY) < min(first.box.height, second.box.height) / 2
            return sameRow ? first.box.minX < second.box.minX : first.box.midY > second.box.midY
        }
        .map(\.text)
        .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
    }
}
