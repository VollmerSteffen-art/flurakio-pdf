// Draws Resources/AppIcon.png (1024 px) and builds Resources/AppIcon.icns from it.
// Run: swift scripts/make_icon.swift
import AppKit

let size = 1024
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8,
                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                           bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let ctx = NSGraphicsContext.current!.cgContext

// Background: rounded square, navy to sky blue.
let inset: CGFloat = 100
let tile = CGRect(x: inset, y: inset, width: CGFloat(size) - inset * 2, height: CGFloat(size) - inset * 2)
let tilePath = CGPath(roundedRect: tile, cornerWidth: 185, cornerHeight: 185, transform: nil)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 30, color: NSColor.black.withAlphaComponent(0.3).cgColor)
ctx.addPath(tilePath); ctx.setFillColor(NSColor.black.cgColor); ctx.fillPath()
ctx.restoreGState()
ctx.saveGState()
ctx.addPath(tilePath); ctx.clip()
let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [
    NSColor(red: 0.05, green: 0.13, blue: 0.30, alpha: 1).cgColor,
    NSColor(red: 0.30, green: 0.66, blue: 0.93, alpha: 1).cgColor] as CFArray, locations: [0, 1])!
ctx.drawLinearGradient(gradient, start: CGPoint(x: 0, y: tile.minY), end: CGPoint(x: 0, y: tile.maxY), options: [])
ctx.restoreGState()

// Page with folded corner.
let page = CGRect(x: 300, y: 215, width: 424, height: 560)
let fold: CGFloat = 110
let pagePath = CGMutablePath()
pagePath.move(to: CGPoint(x: page.minX, y: page.minY))
pagePath.addLine(to: CGPoint(x: page.maxX, y: page.minY))
pagePath.addLine(to: CGPoint(x: page.maxX, y: page.maxY - fold))
pagePath.addLine(to: CGPoint(x: page.maxX - fold, y: page.maxY))
pagePath.addLine(to: CGPoint(x: page.minX, y: page.maxY))
pagePath.closeSubpath()
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -8), blur: 24, color: NSColor.black.withAlphaComponent(0.35).cgColor)
ctx.addPath(pagePath); ctx.setFillColor(NSColor.white.cgColor); ctx.fillPath()
ctx.restoreGState()
let foldPath = CGMutablePath()
foldPath.move(to: CGPoint(x: page.maxX - fold, y: page.maxY))
foldPath.addLine(to: CGPoint(x: page.maxX - fold, y: page.maxY - fold))
foldPath.addLine(to: CGPoint(x: page.maxX, y: page.maxY - fold))
foldPath.closeSubpath()
ctx.addPath(foldPath); ctx.setFillColor(NSColor(white: 0.82, alpha: 1).cgColor); ctx.fillPath()

// Text lines, one of them redacted.
let gray = NSColor(red: 0.72, green: 0.78, blue: 0.86, alpha: 1).cgColor
let lines: [(CGFloat, CGFloat, Bool)] = [(600, 210, false), (535, 330, false), (470, 330, true), (405, 290, false), (340, 330, false)]
for (y, width, redacted) in lines {
    let rect = CGRect(x: page.minX + 48, y: y, width: width, height: redacted ? 44 : 26)
    let path = CGPath(roundedRect: rect, cornerWidth: 8, cornerHeight: 8, transform: nil)
    ctx.addPath(path)
    ctx.setFillColor(redacted ? NSColor.black.cgColor : gray)
    ctx.fillPath()
}
// Signature stroke.
let sig = CGMutablePath()
sig.move(to: CGPoint(x: page.minX + 60, y: 270))
sig.addCurve(to: CGPoint(x: page.minX + 170, y: 275), control1: CGPoint(x: page.minX + 90, y: 330), control2: CGPoint(x: page.minX + 120, y: 210))
sig.addCurve(to: CGPoint(x: page.minX + 330, y: 285), control1: CGPoint(x: page.minX + 220, y: 335), control2: CGPoint(x: page.minX + 260, y: 230))
ctx.addPath(sig)
ctx.setStrokeColor(NSColor(red: 0.10, green: 0.30, blue: 0.75, alpha: 1).cgColor)
ctx.setLineWidth(14); ctx.setLineCap(.round); ctx.strokePath()

NSGraphicsContext.restoreGraphicsState()
let png = rep.representation(using: .png, properties: [:])!
try! png.write(to: URL(fileURLWithPath: "Resources/AppIcon.png"))

// iconset → icns
let iconset = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("AppIcon.iconset")
try? FileManager.default.removeItem(at: iconset)
try! FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
let image = NSImage(data: png)!
for base in [16, 32, 128, 256, 512] {
    for factor in [1, 2] {
        let px = base * factor
        let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                                 samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                 bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: r)
        NSGraphicsContext.current!.imageInterpolation = .high
        image.draw(in: NSRect(x: 0, y: 0, width: px, height: px))
        NSGraphicsContext.restoreGraphicsState()
        let name = factor == 1 ? "icon_\(base)x\(base).png" : "icon_\(base)x\(base)@2x.png"
        try! r.representation(using: .png, properties: [:])!.write(to: iconset.appendingPathComponent(name))
    }
}
let task = Process()
task.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
task.arguments = ["-c", "icns", iconset.path, "-o", "Resources/AppIcon.icns"]
try! task.run(); task.waitUntilExit()
print(task.terminationStatus == 0 ? "Fertig: Resources/AppIcon.icns" : "iconutil fehlgeschlagen")
