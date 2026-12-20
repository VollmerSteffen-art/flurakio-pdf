import CoreGraphics
import Foundation

/// One page in the working document.
///
/// A page item never changes the original PDF. It points to a page of a loaded source
/// document and stores everything the user did to it: an extra rotation, redactions and
/// overlays (signatures, text). The final PDF is only produced on export.
///
/// All rectangles are in **display space**: PDF points, origin top-left, y pointing down,
/// measured on the page exactly as it is shown (after the page's own rotation and the
/// extra rotation). This is the space the user draws in.
public struct PageItem: Identifiable, Hashable, Sendable {
    public let id: UUID
    public let sourceID: UUID
    public let pageIndex: Int
    /// Additional clockwise rotation in degrees (0, 90, 180 or 270).
    public private(set) var extraRotation: Int
    public var redactions: [Redaction]
    public var overlays: [Overlay]

    public init(
        id: UUID = UUID(),
        sourceID: UUID,
        pageIndex: Int,
        extraRotation: Int = 0,
        redactions: [Redaction] = [],
        overlays: [Overlay] = []
    ) {
        self.id = id
        self.sourceID = sourceID
        self.pageIndex = pageIndex
        self.extraRotation = PageGeometry.normalized(extraRotation)
        self.redactions = redactions
        self.overlays = overlays
    }

    /// Rotates the page by 90° and moves all redactions and overlays with it,
    /// so they keep covering the same content.
    /// - Parameter displaySize: the display size *before* the rotation.
    public mutating func rotate(clockwise: Bool, displaySize: CGSize) {
        extraRotation = PageGeometry.normalized(extraRotation + (clockwise ? 90 : -90))
        for index in redactions.indices {
            redactions[index].rect = PageGeometry.rotate(
                rect: redactions[index].rect, in: displaySize, clockwise: clockwise)
        }
        for index in overlays.indices {
            // Overlays keep their size and stay upright, only their centre moves.
            let rect = overlays[index].rect
            let centre = PageGeometry.rotate(
                point: CGPoint(x: rect.midX, y: rect.midY), in: displaySize, clockwise: clockwise)
            overlays[index].rect = CGRect(
                x: centre.x - rect.width / 2, y: centre.y - rect.height / 2,
                width: rect.width, height: rect.height)
        }
    }

    /// True if this page needs more than a plain copy of the original page.
    public var hasEdits: Bool { !redactions.isEmpty || !overlays.isEmpty }
}

/// A black box. On export the page is rasterised with the box burnt in,
/// so the covered text no longer exists in the file.
public struct Redaction: Identifiable, Hashable, Sendable {
    public let id: UUID
    public var rect: CGRect

    public init(id: UUID = UUID(), rect: CGRect) {
        self.id = id
        self.rect = rect
    }
}

/// Something placed on top of the page: a signature image or a text box.
public struct Overlay: Identifiable, Hashable, Sendable {
    public let id: UUID
    public var rect: CGRect
    public var content: OverlayContent

    public init(id: UUID = UUID(), rect: CGRect, content: OverlayContent) {
        self.id = id
        self.rect = rect
        self.content = content
    }

    public var isText: Bool {
        if case .text = content { return true }
        return false
    }
}

public enum OverlayContent: Hashable, Sendable {
    /// PNG data of the signature (usually with a transparent background).
    case signature(pngData: Data)
    case text(TextStyle)
}

public struct TextStyle: Hashable, Sendable {
    public var text: String
    public var fontSize: CGFloat
    public var color: RGBAColor

    public init(text: String, fontSize: CGFloat = 14, color: RGBAColor = .black) {
        self.text = text
        self.fontSize = fontSize
        self.color = color
    }
}

/// A colour that can be stored, compared and used in Core Graphics.
public struct RGBAColor: Hashable, Sendable {
    public var red: CGFloat
    public var green: CGFloat
    public var blue: CGFloat
    public var alpha: CGFloat

    public init(red: CGFloat, green: CGFloat, blue: CGFloat, alpha: CGFloat = 1) {
        self.red = red
        self.green = green
        self.blue = blue
        self.alpha = alpha
    }

    public static let black = RGBAColor(red: 0, green: 0, blue: 0)
    public static let blue = RGBAColor(red: 0.05, green: 0.2, blue: 0.6)

    public var cgColor: CGColor {
        CGColor(srgbRed: red, green: green, blue: blue, alpha: alpha)
    }
}
