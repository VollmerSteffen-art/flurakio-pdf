import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Encoding, decoding and small clean-up steps for bitmaps.
public enum ImageCoding {

    public static func cgImage(from data: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    public static func pngData(_ image: CGImage) -> Data? {
        encode(image, type: .png, properties: [:])
    }

    public static func jpegData(_ image: CGImage, quality: CGFloat) -> Data? {
        encode(image, type: .jpeg, properties: [kCGImageDestinationLossyCompressionQuality: quality])
    }

    /// Re-encodes a bitmap as JPEG and decodes it again. A `CGImage` that comes from JPEG
    /// data is embedded into a PDF as JPEG (DCT) by Core Graphics, which keeps files small.
    public static func jpegImage(_ image: CGImage, quality: CGFloat) -> CGImage? {
        guard let data = jpegData(image, quality: quality) else { return nil }
        return cgImage(from: data)
    }

    private static func encode(_ image: CGImage, type: UTType, properties: [CFString: Any]) -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return data as Data
    }

    /// Prepares a photographed or scanned signature: scales it down, makes the light
    /// paper background transparent (optional) and cuts off empty margins.
    public static func prepareSignature(_ image: CGImage, removeBackground: Bool, maxWidth: Int = 1400) -> CGImage? {
        let factor = min(1, CGFloat(maxWidth) / CGFloat(image.width))
        let width = max(1, Int(CGFloat(image.width) * factor))
        let height = max(1, Int(CGFloat(image.height) * factor))
        guard let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let pixels = context.data?.bindMemory(to: UInt8.self, capacity: width * height * 4)
        else { return nil }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))

        if removeBackground {
            // Brightness above `upper` becomes fully transparent, below `lower` stays
            // opaque, in between it fades – this keeps the edges of the ink smooth.
            let lower: Double = 0.55, upper: Double = 0.85
            for index in stride(from: 0, to: width * height * 4, by: 4) {
                let alpha = Double(pixels[index + 3]) / 255
                guard alpha > 0 else { continue }
                let r = Double(pixels[index]) / 255 / alpha
                let g = Double(pixels[index + 1]) / 255 / alpha
                let b = Double(pixels[index + 2]) / 255 / alpha
                let brightness = 0.299 * r + 0.587 * g + 0.114 * b
                let keep = brightness <= lower ? 1 : (brightness >= upper ? 0 : (upper - brightness) / (upper - lower))
                let newAlpha = alpha * keep
                pixels[index] = UInt8(min(255, r * newAlpha * 255))
                pixels[index + 1] = UInt8(min(255, g * newAlpha * 255))
                pixels[index + 2] = UInt8(min(255, b * newAlpha * 255))
                pixels[index + 3] = UInt8(min(255, newAlpha * 255))
            }
        }
        guard let result = context.makeImage() else { return nil }
        return trimTransparentMargins(result) ?? result
    }

    /// Cuts away fully transparent rows and columns around the content.
    public static func trimTransparentMargins(_ image: CGImage, padding: Int = 8) -> CGImage? {
        let width = image.width, height = image.height
        guard let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let pixels = context.data?.bindMemory(to: UInt8.self, capacity: width * height * 4)
        else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))

        var minX = width, minY = height, maxX = -1, maxY = -1
        for y in 0..<height {
            for x in 0..<width where pixels[(y * width + x) * 4 + 3] > 8 {
                minX = min(minX, x); maxX = max(maxX, x)
                minY = min(minY, y); maxY = max(maxY, y)
            }
        }
        guard maxX >= minX, maxY >= minY else { return nil }
        // Bitmap memory rows run top to bottom, which matches `cropping(to:)`.
        let crop = CGRect(
            x: max(0, minX - padding), y: max(0, minY - padding),
            width: min(width, maxX + padding + 1) - max(0, minX - padding),
            height: min(height, maxY + padding + 1) - max(0, minY - padding))
        return image.cropping(to: crop)
    }
}
