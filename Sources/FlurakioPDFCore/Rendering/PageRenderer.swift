import CoreGraphics
import PDFKit

/// Draws pages, redactions and overlays. Used for the on-screen preview, the thumbnails
/// and the export, so all three always look the same.
public enum PageRenderer {

    /// Draws the page content (including annotations such as filled-in form fields)
    /// into `context`, whose user space must be display space (bottom-left, points).
    public static func drawPage(_ page: PDFPage, geometry: PageGeometry, in context: CGContext) {
        context.saveGState()
        context.concatenate(geometry.baseToDisplay)
        // PDFKit applies the page's own rotation itself (verified), we only add ours.
        page.draw(with: .cropBox, to: context)
        context.restoreGState()
    }

    /// Fills the redaction boxes with solid black.
    public static func drawRedactions(_ redactions: [Redaction], geometry: PageGeometry, in context: CGContext) {
        guard !redactions.isEmpty else { return }
        context.saveGState()
        context.setFillColor(CGColor(gray: 0, alpha: 1))
        for redaction in redactions {
            context.fill(geometry.flipped(redaction.rect))
        }
        context.restoreGState()
    }

    /// Draws signatures and text boxes.
    public static func drawOverlays(_ overlays: [Overlay], geometry: PageGeometry, in context: CGContext) {
        for overlay in overlays {
            drawOverlay(overlay, in: geometry.flipped(overlay.rect), context: context)
        }
    }

    /// Draws one overlay into `rect` (bottom-left coordinates of `context`).
    public static func drawOverlay(_ overlay: Overlay, in rect: CGRect, context: CGContext) {
        switch overlay.content {
        case .signature(let data):
            guard let image = ImageCoding.cgImage(from: data) else { return }
            context.saveGState()
            context.interpolationQuality = .high
            context.draw(image, in: aspectFit(CGSize(width: image.width, height: image.height), in: rect))
            context.restoreGState()
        case .text(let style):
            TextBoxLayout.draw(style, in: rect, context: context)
        }
    }

    /// Renders an overlay on its own (transparent background), for the editor preview.
    public static func overlayImage(_ overlay: Overlay, scale: CGFloat) -> CGImage? {
        let size = overlay.rect.size
        guard let context = makeBitmapContext(size: size, scale: scale, opaque: false) else { return nil }
        drawOverlay(overlay, in: CGRect(origin: .zero, size: size), context: context)
        return context.makeImage()
    }

    /// Renders the page to a bitmap.
    /// - Parameters:
    ///   - scale: pixels per point (dpi / 72).
    ///   - redactions: burnt into the bitmap when given.
    ///   - overlays: drawn on top when given.
    public static func rasterize(
        page: PDFPage,
        geometry: PageGeometry,
        scale: CGFloat,
        redactions: [Redaction] = [],
        overlays: [Overlay] = []
    ) -> CGImage? {
        guard let context = makeBitmapContext(size: geometry.displaySize, scale: scale, opaque: true) else {
            return nil
        }
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(geometry.displayBounds)
        drawPage(page, geometry: geometry, in: context)
        drawRedactions(redactions, geometry: geometry, in: context)
        drawOverlays(overlays, geometry: geometry, in: context)
        return context.makeImage()
    }

    /// A bitmap context whose user space is `size` in points (bottom-left origin).
    static func makeBitmapContext(size: CGSize, scale: CGFloat, opaque: Bool) -> CGContext? {
        let width = max(1, Int((size.width * scale).rounded(.up)))
        let height = max(1, Int((size.height * scale).rounded(.up)))
        let info = opaque
            ? CGImageAlphaInfo.noneSkipLast.rawValue
            : CGImageAlphaInfo.premultipliedLast.rawValue
        guard let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: info)
        else { return nil }
        context.interpolationQuality = .high
        context.scaleBy(x: CGFloat(width) / size.width, y: CGFloat(height) / size.height)
        return context
    }

    static func aspectFit(_ content: CGSize, in rect: CGRect) -> CGRect {
        guard content.width > 0, content.height > 0 else { return rect }
        let factor = min(rect.width / content.width, rect.height / content.height)
        let size = CGSize(width: content.width * factor, height: content.height * factor)
        return CGRect(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2,
                      width: size.width, height: size.height)
    }
}
