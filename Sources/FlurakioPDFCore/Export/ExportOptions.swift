import CoreGraphics
import Foundation

/// How strongly the export reduces the file size.
public enum ExportQuality: String, CaseIterable, Identifiable, Sendable {
    case original, high, medium, small

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .original: return "Original"
        case .high: return "Hoch"
        case .medium: return "Mittel"
        case .small: return "Klein"
        }
    }

    public var explanation: String {
        switch self {
        case .original:
            return "Seiten bleiben unverändert (Text, Schrift und Grafiken bleiben echt). Nur geschwärzte Seiten werden als Bild neu geschrieben."
        case .high:
            return "150 dpi, gute Bildqualität. Gut zum Drucken."
        case .medium:
            return "110 dpi, kleinere Datei. Gut für E-Mails."
        case .small:
            return "75 dpi, möglichst kleine Datei. Zum Ansehen am Bildschirm."
        }
    }

    /// Resolution used when a page is rasterised.
    public var dpi: CGFloat {
        switch self {
        case .original: return 200
        case .high: return 150
        case .medium: return 110
        case .small: return 75
        }
    }

    public var jpegQuality: CGFloat {
        switch self {
        case .original: return 0.9
        case .high: return 0.75
        case .medium: return 0.6
        case .small: return 0.45
        }
    }

    public var compresses: Bool { self != .original }
}

public struct ExportOptions: Sendable {
    public var quality: ExportQuality
    /// Run text recognition on pages without a text layer and on redacted pages.
    public var recognizeText: Bool

    public init(quality: ExportQuality = .original, recognizeText: Bool = false) {
        self.quality = quality
        self.recognizeText = recognizeText
    }
}

/// What the export did, shown to the user afterwards.
public struct ExportReport: Sendable {
    public var data: Data
    public var pageCount: Int
    public var redactedPages: Int
    public var recognizedPages: Int
    public var compressedPages: Int
}

public enum ExportError: LocalizedError {
    case missingPage(Int)
    case renderingFailed(Int)
    case writeFailed
    case cancelled

    public var errorDescription: String? {
        switch self {
        case .missingPage(let number):
            return "Seite \(number) wurde in der Originaldatei nicht gefunden."
        case .renderingFailed(let number):
            return "Seite \(number) konnte nicht neu gezeichnet werden."
        case .writeFailed:
            return "Das PDF konnte nicht erzeugt werden."
        case .cancelled:
            return "Der Export wurde abgebrochen."
        }
    }
}
