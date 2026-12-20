import CoreGraphics
import CoreText
import Foundation
import PDFKit

/// A line of text with its position on the page (display space, bottom-left, points).
public struct TextLine: Hashable, Sendable {
    public var text: String
    public var rect: CGRect

    public init(text: String, rect: CGRect) {
        self.text = text
        self.rect = rect
    }
}

/// Writes text that cannot be seen but can be searched, selected and copied –
/// the same technique scanners use for "searchable PDFs".
public enum InvisibleTextLayer {

    public static func draw(_ lines: [TextLine], in context: CGContext) {
        guard !lines.isEmpty else { return }
        context.saveGState()
        context.setTextDrawingMode(.invisible)
        for line in lines {
            let text = line.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty, line.rect.width > 1, line.rect.height > 1 else { continue }
            let font = CTFontCreateWithName("Helvetica" as CFString, line.rect.height * 0.9, nil)
            let attributed = NSAttributedString(string: text, attributes: [
                NSAttributedString.Key(kCTFontAttributeName as String): font
            ])
            let ctLine = CTLineCreateWithAttributedString(attributed)
            var descent: CGFloat = 0
            let width = CGFloat(CTLineGetTypographicBounds(ctLine, nil, &descent, nil))
            guard width > 0 else { continue }
            // Stretch the line horizontally so a selection covers exactly the visible words.
            context.textMatrix = CGAffineTransform(scaleX: line.rect.width / width, y: 1)
            context.textPosition = CGPoint(x: line.rect.minX, y: line.rect.minY + descent * 0.5)
            CTLineDraw(ctLine, context)
        }
        context.restoreGState()
    }
}

/// Reads the existing text layer of a page, line by line.
public enum PageTextLayer {

    public static func hasText(_ page: PDFPage) -> Bool {
        guard let string = page.string else { return false }
        return !string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// The page's text lines, positioned in display space (bottom-left).
    public static func lines(of page: PDFPage, geometry: PageGeometry) -> [TextLine] {
        guard hasText(page),
              let selection = page.selection(for: page.bounds(for: .mediaBox))
        else { return [] }
        return selection.selectionsByLine().compactMap { lineSelection in
            guard let text = lineSelection.string?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !text.isEmpty
            else { return nil }
            let rect = lineSelection.bounds(for: page).applying(geometry.pageToDisplay)
            return TextLine(text: text, rect: rect)
        }
    }
}
