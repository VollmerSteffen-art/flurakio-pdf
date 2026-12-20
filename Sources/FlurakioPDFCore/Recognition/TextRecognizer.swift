import CoreGraphics
import Foundation
import Vision

/// Optical character recognition (OCR) with Apple's Vision framework.
/// Runs completely on the Mac, nothing is sent anywhere.
public enum TextRecognizer {

    /// Preferred languages; Vision ignores the ones it does not support.
    public static let preferredLanguages = ["de-DE", "en-US", "fr-FR", "it-IT", "es-ES"]

    /// Recognises the text in a rendered page.
    /// - Parameters:
    ///   - image: the page as a bitmap (any resolution, about 200 dpi works well).
    ///   - displaySize: the page size in points, used to place the lines.
    /// - Returns: lines in display space (bottom-left).
    public static func recognize(in image: CGImage, displaySize: CGSize) throws -> [TextLine] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        if let supported = try? request.supportedRecognitionLanguages() {
            let languages = preferredLanguages.filter { supported.contains($0) }
            if !languages.isEmpty { request.recognitionLanguages = languages }
        }
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        try handler.perform([request])

        let observations = request.results ?? []
        return observations.compactMap { observation in
            guard let candidate = observation.topCandidates(1).first else { return nil }
            // Vision uses normalised coordinates with the origin bottom-left –
            // the same orientation as our bottom-left display space.
            let box = observation.boundingBox
            let rect = CGRect(
                x: box.minX * displaySize.width, y: box.minY * displaySize.height,
                width: box.width * displaySize.width, height: box.height * displaySize.height)
            return TextLine(text: candidate.string, rect: rect)
        }
    }
}
