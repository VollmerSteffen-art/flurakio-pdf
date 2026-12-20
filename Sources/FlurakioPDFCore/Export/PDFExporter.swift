import CoreGraphics
import Foundation
import PDFKit

/// Builds the final PDF from a list of page items.
///
/// Every page takes one of three paths:
/// 1. **Copy** – untouched page, original quality: the original page is copied, so text,
///    fonts, links and form fields stay exactly as they were.
/// 2. **Vector** – signatures, text boxes or OCR text are added, no redaction and no
///    compression: the original page is drawn as vectors into a new page and the
///    additions are drawn on top.
/// 3. **Raster** – the page has redactions or should be compressed: the page is rendered
///    to a bitmap, the black boxes are burnt in, and a new page is written that contains
///    only that bitmap. The text below a redaction therefore no longer exists in the
///    file. Redacted pages never get the original text layer back; they can only receive
///    text recognised from the already blackened bitmap.
public final class PDFExporter {

    /// Loaded source documents by id. The exporter only reads from them.
    private let documents: [UUID: PDFDocument]

    public init(documents: [UUID: PDFDocument]) {
        self.documents = documents
    }

    /// - Parameters:
    ///   - progress: called after each page with (finished pages, total pages).
    ///   - isCancelled: polled before each page.
    public func export(
        _ items: [PageItem],
        options: ExportOptions,
        progress: ((Int, Int) -> Void)? = nil,
        isCancelled: () -> Bool = { false }
    ) throws -> ExportReport {
        let output = PDFDocument()
        // Generated one-page documents must stay alive until the output is written.
        var keepAlive: [PDFDocument] = []
        var redacted = 0, recognized = 0, compressed = 0

        for (index, item) in items.enumerated() {
            if isCancelled() { throw ExportError.cancelled }
            let number = index + 1
            guard let page = documents[item.sourceID]?.page(at: item.pageIndex) else {
                throw ExportError.missingPage(number)
            }
            let result = try exportPage(page, item: item, options: options, number: number)
            if result.wasRedacted { redacted += 1 }
            if result.wasRecognized { recognized += 1 }
            if result.wasCompressed { compressed += 1 }
            if let document = result.document { keepAlive.append(document) }
            output.insert(result.page, at: output.pageCount)
            progress?(number, items.count)
        }

        output.documentAttributes = [PDFDocumentAttribute.creatorAttribute: "Flurakio PDF"]
        guard let data = output.dataRepresentation() else { throw ExportError.writeFailed }
        withExtendedLifetime(keepAlive) {}
        return ExportReport(data: data, pageCount: items.count, redactedPages: redacted,
                            recognizedPages: recognized, compressedPages: compressed)
    }

    // MARK: - One page

    private struct PageResult {
        var page: PDFPage
        var document: PDFDocument?
        var wasRedacted = false
        var wasRecognized = false
        var wasCompressed = false
    }

    private func exportPage(_ page: PDFPage, item: PageItem, options: ExportOptions, number: Int) throws -> PageResult {
        let geometry = PageGeometry(page: page, extraRotation: item.extraRotation)
        let isRedacted = !item.redactions.isEmpty
        let hasText = PageTextLayer.hasText(page)
        let wantsOCR = options.recognizeText && (!hasText || isRedacted)
        let quality = options.quality

        // Path 3: raster.
        if isRedacted || quality.compresses {
            let raster = try rasterPage(page, item: item, geometry: geometry, quality: quality,
                                        wantsOCR: wantsOCR, hasText: hasText, number: number)
            if isRedacted {
                return PageResult(page: raster.page, document: raster.document, wasRedacted: true,
                                  wasRecognized: raster.recognized)
            }
            // Compression only pays off for scans and photos. If the original page is
            // smaller (typical for plain text pages), keep the original.
            let alternative = try vectorOrCopy(page, item: item, geometry: geometry,
                                               wantsOCR: wantsOCR, number: number)
            if raster.size < alternative.size {
                return PageResult(page: raster.page, document: raster.document,
                                  wasRecognized: raster.recognized, wasCompressed: true)
            }
            return PageResult(page: alternative.page, document: alternative.document,
                              wasRecognized: alternative.recognized)
        }

        // Paths 1 and 2.
        let result = try vectorOrCopy(page, item: item, geometry: geometry, wantsOCR: wantsOCR, number: number)
        return PageResult(page: result.page, document: result.document, wasRecognized: result.recognized)
    }

    private struct Candidate {
        var page: PDFPage
        var document: PDFDocument?
        var size: Int
        var recognized: Bool
    }

    /// Path 1 (copy) or path 2 (vector).
    private func vectorOrCopy(_ page: PDFPage, item: PageItem, geometry: PageGeometry,
                              wantsOCR: Bool, number: Int) throws -> Candidate {
        if item.overlays.isEmpty && !wantsOCR {
            guard let copy = page.copy() as? PDFPage else { throw ExportError.renderingFailed(number) }
            copy.rotation = PageGeometry.normalized(page.rotation + item.extraRotation)
            let single = PDFDocument()
            single.insert(copy, at: 0)
            let size = single.dataRepresentation()?.count ?? Int.max
            guard let again = single.page(at: 0) else { throw ExportError.renderingFailed(number) }
            return Candidate(page: again, document: single, size: size, recognized: false)
        }

        var lines: [TextLine] = []
        if wantsOCR, let image = PageRenderer.rasterize(page: page, geometry: geometry, scale: 200 / 72) {
            lines = try TextRecognizer.recognize(in: image, displaySize: geometry.displaySize)
        }
        let data = Self.singlePagePDF(size: geometry.displaySize) { context in
            PageRenderer.drawPage(page, geometry: geometry, in: context)
            InvisibleTextLayer.draw(lines, in: context)
            PageRenderer.drawOverlays(item.overlays, geometry: geometry, in: context)
        }
        return try candidate(from: data, recognized: wantsOCR, number: number)
    }

    /// Path 3 (raster).
    private func rasterPage(_ page: PDFPage, item: PageItem, geometry: PageGeometry, quality: ExportQuality,
                            wantsOCR: Bool, hasText: Bool, number: Int) throws -> Candidate {
        let scale = quality.dpi / 72
        // The redactions are burnt into the bitmap *before* anything else happens.
        guard let bitmap = PageRenderer.rasterize(page: page, geometry: geometry, scale: scale,
                                                  redactions: item.redactions),
              let jpeg = ImageCoding.jpegImage(bitmap, quality: quality.jpegQuality)
        else { throw ExportError.renderingFailed(number) }

        var lines: [TextLine] = []
        if wantsOCR {
            // OCR always reads the blackened page, so it cannot bring back redacted text.
            let ocrSource = quality.dpi >= 150
                ? bitmap
                : PageRenderer.rasterize(page: page, geometry: geometry, scale: 200 / 72,
                                         redactions: item.redactions)
            if let ocrSource {
                lines = try TextRecognizer.recognize(in: ocrSource, displaySize: geometry.displaySize)
            }
        } else if hasText && item.redactions.isEmpty {
            // Compressed but not redacted: keep the page searchable with its own text.
            lines = PageTextLayer.lines(of: page, geometry: geometry)
        }

        let data = Self.singlePagePDF(size: geometry.displaySize) { context in
            context.interpolationQuality = .high
            context.draw(jpeg, in: geometry.displayBounds)
            InvisibleTextLayer.draw(lines, in: context)
            PageRenderer.drawOverlays(item.overlays, geometry: geometry, in: context)
        }
        return try candidate(from: data, recognized: wantsOCR, number: number)
    }

    private func candidate(from data: Data, recognized: Bool, number: Int) throws -> Candidate {
        guard let document = PDFDocument(data: data), let page = document.page(at: 0) else {
            throw ExportError.renderingFailed(number)
        }
        return Candidate(page: page, document: document, size: data.count, recognized: recognized)
    }

    /// Creates a one-page PDF whose user space is display space (bottom-left, points).
    static func singlePagePDF(size: CGSize, draw: (CGContext) -> Void) -> Data {
        let data = NSMutableData()
        var mediaBox = CGRect(origin: .zero, size: size)
        guard let consumer = CGDataConsumer(data: data),
              let context = CGContext(consumer: consumer, mediaBox: &mediaBox, nil)
        else { return Data() }
        context.beginPDFPage(nil)
        draw(context)
        context.endPDFPage()
        context.closePDF()
        return data as Data
    }
}
