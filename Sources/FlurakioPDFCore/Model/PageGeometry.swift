import CoreGraphics
import PDFKit

/// Converts between the coordinate systems involved in showing and exporting a page.
///
/// * **Page space** – the PDF's own coordinates (origin bottom-left, unrotated).
/// * **Base space** – the page as PDFKit shows it, with the page's own `/Rotate` applied
///   (origin bottom-left). `PDFPage.draw(with:to:)` draws into this space.
/// * **Display space (bottom-left)** – base space plus our extra rotation. Used for drawing.
/// * **Display space (top-left)** – same, but y pointing down. Used for everything the
///   user draws (see `PageItem`).
public struct PageGeometry: Equatable, Sendable {
    /// Size of the page with its own rotation applied, in points.
    public let baseSize: CGSize
    /// Our extra clockwise rotation in degrees.
    public let extraRotation: Int
    /// Page space → base space, as reported by PDFKit.
    public let pageToBase: CGAffineTransform

    public init(page: PDFPage, extraRotation: Int) {
        let bounds = page.bounds(for: .cropBox)
        let own = PageGeometry.normalized(page.rotation)
        self.baseSize = (own == 90 || own == 270)
            ? CGSize(width: bounds.height, height: bounds.width)
            : bounds.size
        self.extraRotation = PageGeometry.normalized(extraRotation)
        self.pageToBase = page.transform(for: .cropBox)
    }

    public init(baseSize: CGSize, extraRotation: Int, pageToBase: CGAffineTransform = .identity) {
        self.baseSize = baseSize
        self.extraRotation = PageGeometry.normalized(extraRotation)
        self.pageToBase = pageToBase
    }

    /// Size of the page as the user sees it.
    public var displaySize: CGSize {
        (extraRotation == 90 || extraRotation == 270)
            ? CGSize(width: baseSize.height, height: baseSize.width)
            : baseSize
    }

    /// Base space → display space (both bottom-left), i.e. our extra clockwise rotation.
    public var baseToDisplay: CGAffineTransform {
        let w = baseSize.width, h = baseSize.height
        switch extraRotation {
        case 90: return CGAffineTransform(a: 0, b: -1, c: 1, d: 0, tx: 0, ty: w)
        case 180: return CGAffineTransform(a: -1, b: 0, c: 0, d: -1, tx: w, ty: h)
        case 270: return CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: h, ty: 0)
        default: return .identity
        }
    }

    /// Page space → display space (bottom-left).
    public var pageToDisplay: CGAffineTransform {
        pageToBase.concatenating(baseToDisplay)
    }

    /// Converts a top-left display rectangle into a bottom-left one (and back – the
    /// conversion is its own inverse).
    public func flipped(_ rect: CGRect) -> CGRect {
        CGRect(x: rect.minX, y: displaySize.height - rect.maxY, width: rect.width, height: rect.height)
    }

    /// The whole page in display space.
    public var displayBounds: CGRect { CGRect(origin: .zero, size: displaySize) }

    // MARK: - Helpers

    public static func normalized(_ degrees: Int) -> Int {
        let value = ((degrees % 360) + 360) % 360
        return (value / 90) * 90
    }

    /// Moves a top-left point along when a page of `size` is rotated by 90°.
    public static func rotate(point p: CGPoint, in size: CGSize, clockwise: Bool) -> CGPoint {
        clockwise
            ? CGPoint(x: size.height - p.y, y: p.x)
            : CGPoint(x: p.y, y: size.width - p.x)
    }

    /// Moves a top-left rectangle along when a page of `size` is rotated by 90°.
    public static func rotate(rect r: CGRect, in size: CGSize, clockwise: Bool) -> CGRect {
        clockwise
            ? CGRect(x: size.height - r.maxY, y: r.minX, width: r.height, height: r.width)
            : CGRect(x: r.minY, y: size.width - r.maxX, width: r.height, height: r.width)
    }
}
