import AppKit
import FlurakioPDFCore
import PDFKit

/// Renders page images in the background and keeps recent ones in memory.
///
/// All drawing of the window's PDF documents happens on one serial queue, because
/// PDFKit documents should not be drawn from several threads at the same time.
final class RenderCache: @unchecked Sendable {
    static let shared = RenderCache()

    private let cache = NSCache<NSString, CGImage>()
    private let queue = DispatchQueue(label: "de.flurakio.pdf.render", qos: .userInitiated)

    private init() {
        cache.totalCostLimit = 400 * 1024 * 1024
    }

    /// A rendered page.
    /// - Parameters:
    ///   - key: must change whenever the result would look different.
    ///   - includeEdits: draw redactions and overlays (thumbnails) or only the page (editor).
    func image(
        key: String,
        page: PDFPage,
        item: PageItem,
        pixelsPerPoint: CGFloat,
        includeEdits: Bool
    ) async -> CGImage? {
        if let cached = cache.object(forKey: key as NSString) { return cached }
        let box = PageBox(page: page)
        return await withCheckedContinuation { continuation in
            queue.async { [self] in
                let geometry = PageGeometry(page: box.page, extraRotation: item.extraRotation)
                let image = PageRenderer.rasterize(
                    page: box.page, geometry: geometry, scale: pixelsPerPoint,
                    redactions: includeEdits ? item.redactions : [],
                    overlays: includeEdits ? item.overlays : [])
                if let image {
                    self.cache.setObject(image, forKey: key as NSString, cost: image.bytesPerRow * image.height)
                }
                continuation.resume(returning: image)
            }
        }
    }

    /// Overlays are small; they are rendered right away and cached.
    func overlayImage(_ overlay: Overlay, pixelsPerPoint: CGFloat) -> CGImage? {
        let key = "overlay-\(overlay.hashValue)-\(Int(pixelsPerPoint * 100))" as NSString
        if let cached = cache.object(forKey: key) { return cached }
        guard let image = PageRenderer.overlayImage(overlay, scale: pixelsPerPoint) else { return nil }
        cache.setObject(image, forKey: key, cost: image.bytesPerRow * image.height)
        return image
    }
}

/// Moves a PDFPage reference onto the render queue.
private struct PageBox: @unchecked Sendable {
    let page: PDFPage
}
