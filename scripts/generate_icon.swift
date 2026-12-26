import AppKit
import CoreGraphics
import Foundation

// Renders a crisp 1024x1024 macOS app icon for Sigla and packs it into AppIcon.icns.
guard CommandLine.arguments.count == 2 else {
    fputs("Usage: swift generate_icon.swift <output-icns-path>\n", stderr)
    exit(1)
}
let outICNS = URL(fileURLWithPath: CommandLine.arguments[1])
let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("sigla-iconset-\(UUID().uuidString).iconset")
try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: tmpDir) }

func renderIcon(size: Int) -> Data {
    let s = CGFloat(size)
    let scale = s / 1024.0
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: size,
        pixelsHigh: size,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    )!
    NSGraphicsContext.saveGraphicsState()
    let ctx = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = ctx
    let cg = ctx.cgContext

    cg.scaleBy(x: scale, y: scale)

    // macOS squircle bounds (standard 100pt visual margin inside 1024 canvas)
    let bgRect = CGRect(x: 92, y: 92, width: 840, height: 840)
    let bgPath = NSBezierPath(roundedRect: bgRect, xRadius: 190, yRadius: 190)

    // Soft outer drop shadow
    cg.saveGState()
    cg.setShadow(offset: CGSize(width: 0, height: -20), blur: 34, color: NSColor(white: 0, alpha: 0.28).cgColor)
    NSColor(srgbRed: 0.13, green: 0.14, blue: 0.18, alpha: 1.0).setFill()
    bgPath.fill()
    cg.restoreGState()

    // Clip to squircle for rich dark ink-charcoal gradient + subtle warm top sheen
    cg.saveGState()
    bgPath.addClip()
    let bgGradient = NSGradient(colors: [
        NSColor(srgbRed: 0.17, green: 0.18, blue: 0.22, alpha: 1.0),
        NSColor(srgbRed: 0.09, green: 0.09, blue: 0.12, alpha: 1.0)
    ])!
    bgGradient.draw(in: bgRect, angle: -90)

    // Warm subtle brass radial glow top-right
    let glow = NSGradient(colors: [
        NSColor(srgbRed: 0.78, green: 0.56, blue: 0.30, alpha: 0.20),
        NSColor(srgbRed: 0.78, green: 0.56, blue: 0.30, alpha: 0.0)
    ])!
    glow.draw(fromCenter: NSPoint(x: 720, y: 780), radius: 0, toCenter: NSPoint(x: 720, y: 780), radius: 520, options: [.drawsAfterEndingLocation])

    // Fine inner rim highlight
    let rim = NSBezierPath(roundedRect: bgRect.insetBy(dx: 2, dy: 2), xRadius: 188, yRadius: 188)
    NSColor(white: 1.0, alpha: 0.14).setStroke()
    rim.lineWidth = 3.5
    rim.stroke()

    // Archival warm paper sheet floating inside
    let sheetRect = CGRect(x: 244, y: 196, width: 536, height: 632)
    let sheetPath = NSBezierPath()
    let r: CGFloat = 46
    let fold: CGFloat = 112
    sheetPath.move(to: NSPoint(x: sheetRect.minX + r, y: sheetRect.minY))
    sheetPath.line(to: NSPoint(x: sheetRect.maxX - r, y: sheetRect.minY))
    sheetPath.curve(to: NSPoint(x: sheetRect.maxX, y: sheetRect.minY + r), controlPoint1: NSPoint(x: sheetRect.maxX, y: sheetRect.minY), controlPoint2: NSPoint(x: sheetRect.maxX, y: sheetRect.minY))
    sheetPath.line(to: NSPoint(x: sheetRect.maxX, y: sheetRect.maxY - fold))
    sheetPath.line(to: NSPoint(x: sheetRect.maxX - fold, y: sheetRect.maxY))
    sheetPath.line(to: NSPoint(x: sheetRect.minX + r, y: sheetRect.maxY))
    sheetPath.curve(to: NSPoint(x: sheetRect.minX, y: sheetRect.maxY - r), controlPoint1: NSPoint(x: sheetRect.minX, y: sheetRect.maxY), controlPoint2: NSPoint(x: sheetRect.minX, y: sheetRect.maxY))
    sheetPath.line(to: NSPoint(x: sheetRect.minX, y: sheetRect.minY + r))
    sheetPath.curve(to: NSPoint(x: sheetRect.minX + r, y: sheetRect.minY), controlPoint1: NSPoint(x: sheetRect.minX, y: sheetRect.minY), controlPoint2: NSPoint(x: sheetRect.minX, y: sheetRect.minY))
    sheetPath.close()

    cg.saveGState()
    cg.setShadow(offset: CGSize(width: 0, height: -14), blur: 32, color: NSColor(white: 0, alpha: 0.42).cgColor)
    let sheetGrad = NSGradient(colors: [
        NSColor(srgbRed: 0.99, green: 0.98, blue: 0.955, alpha: 1.0),
        NSColor(srgbRed: 0.945, green: 0.925, blue: 0.885, alpha: 1.0)
    ])!
    sheetGrad.draw(in: sheetPath, angle: -90)
    cg.restoreGState()

    // Dog-ear corner fold
    let foldPath = NSBezierPath()
    foldPath.move(to: NSPoint(x: sheetRect.maxX - fold, y: sheetRect.maxY))
    foldPath.line(to: NSPoint(x: sheetRect.maxX - fold, y: sheetRect.maxY - fold + 18))
    foldPath.curve(
        to: NSPoint(x: sheetRect.maxX - fold + 18, y: sheetRect.maxY - fold),
        controlPoint1: NSPoint(x: sheetRect.maxX - fold, y: sheetRect.maxY - fold),
        controlPoint2: NSPoint(x: sheetRect.maxX - fold, y: sheetRect.maxY - fold)
    )
    foldPath.line(to: NSPoint(x: sheetRect.maxX, y: sheetRect.maxY - fold))
    foldPath.close()
    NSColor(srgbRed: 0.87, green: 0.835, blue: 0.77, alpha: 1.0).setFill()
    foldPath.fill()

    // Subtle editorial rule lines at top of sheet
    NSColor(srgbRed: 0.76, green: 0.72, blue: 0.65, alpha: 0.55).setFill()
    NSBezierPath(roundedRect: CGRect(x: 312, y: 696, width: 256, height: 14), xRadius: 7, yRadius: 7).fill()
    NSColor(srgbRed: 0.80, green: 0.76, blue: 0.70, alpha: 0.45).setFill()
    NSBezierPath(roundedRect: CGRect(x: 312, y: 656, width: 176, height: 10), xRadius: 5, yRadius: 5).fill()

    // Bold refined Markdown "M" + burnished brass down arrow
    let inkColor = NSColor(srgbRed: 0.13, green: 0.125, blue: 0.115, alpha: 1.0)
    let brassColor = NSColor(srgbRed: 0.68, green: 0.42, blue: 0.15, alpha: 1.0)

    let mPath = NSBezierPath()
    mPath.move(to: NSPoint(x: 326, y: 342))
    mPath.line(to: NSPoint(x: 326, y: 544))
    mPath.line(to: NSPoint(x: 426, y: 424))
    mPath.line(to: NSPoint(x: 526, y: 544))
    mPath.line(to: NSPoint(x: 526, y: 342))
    inkColor.setStroke()
    mPath.lineWidth = 46
    mPath.lineCapStyle = .round
    mPath.lineJoinStyle = .round
    mPath.stroke()

    let arrowPath = NSBezierPath()
    arrowPath.move(to: NSPoint(x: 646, y: 544))
    arrowPath.line(to: NSPoint(x: 646, y: 348))
    arrowPath.move(to: NSPoint(x: 586, y: 416))
    arrowPath.line(to: NSPoint(x: 646, y: 342))
    arrowPath.line(to: NSPoint(x: 706, y: 416))
    brassColor.setStroke()
    arrowPath.lineWidth = 40
    arrowPath.lineCapStyle = .round
    arrowPath.lineJoinStyle = .round
    arrowPath.stroke()

    // Thin accent baseline bar under the emblem
    brassColor.withAlphaComponent(0.32).setFill()
    NSBezierPath(roundedRect: CGRect(x: 312, y: 266, width: 400, height: 10), xRadius: 5, yRadius: 5).fill()

    cg.restoreGState()
    NSGraphicsContext.restoreGraphicsState()

    return rep.representation(using: .png, properties: [:])!
}

let specs: [(String, Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024),
]

for (filename, size) in specs {
    let data = renderIcon(size: size)
    try data.write(to: tmpDir.appendingPathComponent(filename))
}

let previewURL = outICNS.deletingLastPathComponent().appendingPathComponent("AppIcon-preview.png")
try Data(contentsOf: tmpDir.appendingPathComponent("icon_512x512@2x.png")).write(to: previewURL)

let proc = Process()
proc.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
proc.arguments = ["-c", "icns", tmpDir.path, "-o", outICNS.path]
try proc.run()
proc.waitUntilExit()
guard proc.terminationStatus == 0 else {
    fputs("iconutil failed with status \(proc.terminationStatus)\n", stderr)
    exit(1)
}
print("Generated \(outICNS.path)")
