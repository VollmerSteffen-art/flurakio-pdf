import AppKit
import PDFKit
import XCTest
@testable import FlurakioPDFCore

/// Checks the promises the app makes: redacted text is really gone, rotation keeps
/// redactions in place, compression shrinks scans, OCR makes scans searchable.
final class ExportTests: XCTestCase {

    // MARK: - Fixtures

    /// A4 page with real text: "Max Mustermann" at the top, "Oeffentlicher Hinweis" further down.
    private func textDocument() -> PDFDocument {
        let data = PDFExporter.singlePagePDF(size: CGSize(width: 595, height: 842)) { context in
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
            let font = NSFont(name: "Helvetica", size: 24)!
            ("Max Mustermann" as NSString).draw(at: CGPoint(x: 72, y: 742), withAttributes: [.font: font])
            ("Oeffentlicher Hinweis" as NSString).draw(at: CGPoint(x: 72, y: 400), withAttributes: [.font: font])
            NSGraphicsContext.restoreGraphicsState()
        }
        return PDFDocument(data: data)!
    }

    /// A "scan": the same page, but only as an image without a text layer.
    private func scannedDocument() -> PDFDocument {
        let source = textDocument().page(at: 0)!
        let geometry = PageGeometry(page: source, extraRotation: 0)
        let image = PageRenderer.rasterize(page: source, geometry: geometry, scale: 300 / 72)!
        let data = PDFExporter.singlePagePDF(size: geometry.displaySize) { context in
            context.draw(image, in: geometry.displayBounds)
        }
        return PDFDocument(data: data)!
    }

    private func export(_ document: PDFDocument, item: (UUID) -> PageItem, options: ExportOptions = .init()) throws -> PDFDocument {
        let id = UUID()
        let report = try PDFExporter(documents: [id: document]).export([item(id)], options: options)
        return PDFDocument(data: report.data)!
    }

    /// Top-left display rect covering "Max Mustermann" on the unrotated page.
    private let nameRect = CGRect(x: 60, y: 842 - 742 - 34, width: 260, height: 44)

    // MARK: - Tests

    func testUntouchedPageKeepsText() throws {
        let result = try export(textDocument()) { PageItem(sourceID: $0, pageIndex: 0) }
        XCTAssertTrue(result.page(at: 0)!.string!.contains("Max Mustermann"))
    }

    func testRedactionRemovesText() throws {
        let result = try export(textDocument()) {
            PageItem(sourceID: $0, pageIndex: 0, redactions: [Redaction(rect: nameRect)])
        }
        let text = result.page(at: 0)?.string ?? ""
        XCTAssertFalse(text.contains("Mustermann"), "redacted text must be gone")
        XCTAssertFalse(text.contains("Oeffentlicher"), "redacted pages get no original text layer back")
        // Not hidden in the raw file either (e.g. as uncompressed text).
        let raw = String(decoding: result.dataRepresentation()!, as: UTF8.self)
        XCTAssertFalse(raw.contains("Mustermann"))
    }

    func testRedactedPageWithOCRKeepsOnlyVisibleText() throws {
        let result = try export(textDocument(), item: {
            PageItem(sourceID: $0, pageIndex: 0, redactions: [Redaction(rect: nameRect)])
        }, options: ExportOptions(recognizeText: true))
        let text = result.page(at: 0)?.string ?? ""
        XCTAssertFalse(text.contains("Mustermann"))
        XCTAssertTrue(text.contains("Hinweis"), "OCR should find the visible text, got: \(text)")
    }

    func testRedactionFollowsRotation() throws {
        let document = textDocument()
        let page = document.page(at: 0)!
        var item = PageItem(sourceID: UUID(), pageIndex: 0, redactions: [Redaction(rect: nameRect)])
        item.rotate(clockwise: true, displaySize: PageGeometry(page: page, extraRotation: 0).displaySize)
        let id = UUID()
        let rotated = PageItem(id: item.id, sourceID: id, pageIndex: 0, extraRotation: item.extraRotation,
                               redactions: item.redactions)
        let report = try PDFExporter(documents: [id: document]).export([rotated], options: .init())
        let result = PDFDocument(data: report.data)!.page(at: 0)!
        XCTAssertEqual(result.bounds(for: .mediaBox).size, CGSize(width: 842, height: 595))
        // Turn the export back upright and read it: the name must be covered,
        // the rest of the page must still be readable (proves OCR works here).
        let geometry = PageGeometry(page: result, extraRotation: 270)
        let image = PageRenderer.rasterize(page: result, geometry: geometry, scale: 200 / 72)!
        let recognized = try TextRecognizer.recognize(in: image, displaySize: geometry.displaySize)
            .map(\.text).joined(separator: " ")
        XCTAssertTrue(recognized.contains("Hinweis"), "page not readable: \(recognized)")
        XCTAssertFalse(recognized.contains("Mustermann"), "box moved off the name: \(recognized)")
    }

    func testOCRMakesScanSearchable() throws {
        let scan = scannedDocument()
        XCTAssertFalse(PageTextLayer.hasText(scan.page(at: 0)!))
        let result = try export(scan, item: { PageItem(sourceID: $0, pageIndex: 0) },
                                options: ExportOptions(recognizeText: true))
        let text = result.page(at: 0)?.string ?? ""
        XCTAssertTrue(text.contains("Mustermann"), "got: \(text)")
    }

    func testCompressionShrinksScan() throws {
        let scan = scannedDocument()
        let original = scan.dataRepresentation()!.count
        let id = UUID()
        let report = try PDFExporter(documents: [id: scan]).export(
            [PageItem(sourceID: id, pageIndex: 0)], options: ExportOptions(quality: .small))
        XCTAssertLessThan(report.data.count, original / 2, "original \(original), compressed \(report.data.count)")
    }

    func testOverlaysAreDrawn() throws {
        let style = TextStyle(text: "Genehmigt", fontSize: 20)
        let size = TextBoxLayout.fittingSize(for: style)
        let result = try export(textDocument()) {
            PageItem(sourceID: $0, pageIndex: 0, overlays: [
                Overlay(rect: CGRect(origin: CGPoint(x: 300, y: 600), size: size), content: .text(style))
            ])
        }
        let text = result.page(at: 0)?.string ?? ""
        XCTAssertTrue(text.contains("Genehmigt"))
        XCTAssertTrue(text.contains("Max Mustermann"), "vector path keeps the original text")
    }

    func testMergeKeepsOrderAndCount() throws {
        let a = textDocument(), b = scannedDocument()
        let idA = UUID(), idB = UUID()
        let report = try PDFExporter(documents: [idA: a, idB: b]).export([
            PageItem(sourceID: idB, pageIndex: 0),
            PageItem(sourceID: idA, pageIndex: 0)
        ], options: .init())
        let result = PDFDocument(data: report.data)!
        XCTAssertEqual(result.pageCount, 2)
        XCTAssertFalse(PageTextLayer.hasText(result.page(at: 0)!))
        XCTAssertTrue(PageTextLayer.hasText(result.page(at: 1)!))
    }

    func testRotationHelpersRoundTrip() {
        let size = CGSize(width: 595, height: 842)
        let rect = CGRect(x: 10, y: 20, width: 100, height: 50)
        let once = PageGeometry.rotate(rect: rect, in: size, clockwise: true)
        let back = PageGeometry.rotate(rect: once, in: CGSize(width: 842, height: 595), clockwise: false)
        XCTAssertEqual(back, rect)
    }
}
