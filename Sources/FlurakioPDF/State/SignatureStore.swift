import AppKit
import FlurakioPDFCore
import SwiftUI

/// Saved signatures as PNG files in
/// ~/Library/Application Support/Flurakio PDF/Unterschriften. They never leave the Mac.
@MainActor
final class SignatureStore: ObservableObject {
    struct Signature: Identifiable, Equatable {
        let id: String
        let url: URL
        let pngData: Data
        let image: NSImage
        var pixelSize: CGSize { CGSize(width: image.size.width, height: image.size.height) }
        static func == (a: Signature, b: Signature) -> Bool { a.id == b.id }
    }

    @Published private(set) var signatures: [Signature] = []
    @Published var activeID: String?

    let directory: URL

    init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        directory = base.appendingPathComponent("Flurakio PDF/Unterschriften", isDirectory: true)
        reload()
    }

    var active: Signature? {
        signatures.first { $0.id == activeID } ?? signatures.first
    }

    func reload() {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let files = (try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: [.creationDateKey])) ?? []
        signatures = files
            .filter { $0.pathExtension.lowercased() == "png" }
            .sorted { creationDate($0) < creationDate($1) }
            .compactMap { url in
                guard let data = try? Data(contentsOf: url), let image = NSImage(data: data) else { return nil }
                return Signature(id: url.lastPathComponent, url: url, pngData: data, image: image)
            }
        if activeID == nil || !signatures.contains(where: { $0.id == activeID }) {
            activeID = signatures.last?.id
        }
    }

    private func creationDate(_ url: URL) -> Date {
        (try? url.resourceValues(forKeys: [.creationDateKey]))?.creationDate ?? .distantPast
    }

    /// Saves a new signature and makes it the active one.
    func add(_ image: CGImage) throws {
        guard let data = ImageCoding.pngData(image) else {
            throw NSError(domain: "FlurakioPDF", code: 2, userInfo: [
                NSLocalizedDescriptionKey: "Die Unterschrift konnte nicht gespeichert werden."])
        }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let name = "Unterschrift-\(UUID().uuidString.prefix(8)).png"
        try data.write(to: directory.appendingPathComponent(name), options: .atomic)
        reload()
        activeID = name
    }

    /// Loads a picture of a signature from a file.
    func importImage(from url: URL, removeBackground: Bool) throws {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
              let prepared = ImageCoding.prepareSignature(image, removeBackground: removeBackground)
        else {
            throw NSError(domain: "FlurakioPDF", code: 3, userInfo: [
                NSLocalizedDescriptionKey: "Das Bild konnte nicht gelesen werden."])
        }
        try add(prepared)
    }

    func delete(_ signature: Signature) {
        try? FileManager.default.trashItem(at: signature.url, resultingItemURL: nil)
        reload()
    }
}
