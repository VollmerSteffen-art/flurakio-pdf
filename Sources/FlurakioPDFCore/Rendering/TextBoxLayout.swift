import CoreGraphics
import CoreText
import Foundation

/// Lays out and draws the text of a text box with Core Text.
/// The same code measures the box in the editor and draws it on export.
public enum TextBoxLayout {
    /// Inner margin of a text box in points.
    public static let padding: CGFloat = 2

    static func attributed(_ style: TextStyle) -> NSAttributedString {
        let font = CTFontCreateWithName("Helvetica" as CFString, style.fontSize, nil)
        return NSAttributedString(string: style.text.isEmpty ? " " : style.text, attributes: [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): style.color.cgColor
        ])
    }

    /// The size a text box needs to show all of its text (lines are only broken at
    /// line breaks the user typed).
    public static func fittingSize(for style: TextStyle) -> CGSize {
        let setter = CTFramesetterCreateWithAttributedString(attributed(style))
        let size = CTFramesetterSuggestFrameSizeWithConstraints(
            setter, CFRange(location: 0, length: 0), nil,
            CGSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude), nil)
        return CGSize(width: ceil(size.width) + padding * 2 + 1,
                      height: ceil(size.height) + padding * 2)
    }

    /// Draws the text top-aligned into `rect` (bottom-left coordinates).
    public static func draw(_ style: TextStyle, in rect: CGRect, context: CGContext) {
        let setter = CTFramesetterCreateWithAttributedString(attributed(style))
        let inner = rect.insetBy(dx: padding, dy: padding)
        // Core Text fills a frame from its top edge. The frame is made larger to the right
        // and downwards so a line never wraps or gets cut off because of rounding;
        // its top edge stays at the top of the box.
        let frameRect = CGRect(x: inner.minX, y: inner.minY - 1000,
                               width: inner.width + 1000, height: inner.height + 1000)
        let path = CGPath(rect: frameRect, transform: nil)
        let frame = CTFramesetterCreateFrame(setter, CFRange(location: 0, length: 0), path, nil)
        context.saveGState()
        context.textMatrix = .identity
        CTFrameDraw(frame, context)
        context.restoreGState()
    }
}
