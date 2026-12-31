#!/usr/bin/env swift
// Generates Resources/AppIcon.icns for Chime (清韵):
// Pure 2D flat editorial design — warm alabaster paper squircle, Songti SC "韵" in deep ink,
// and a restrained vermilion seal dot, sized to Apple's official macOS 824/1024 icon grid.

import AppKit
import CoreGraphics
import Foundation

let scriptURL = URL(fileURLWithPath: CommandLine.arguments[0]).standardizedFileURL
let repoRoot = scriptURL.deletingLastPathComponent().deletingLastPathComponent()
let outputICNS = repoRoot.appendingPathComponent("Resources/AppIcon.icns")

/// Apple macOS continuous rounded-rectangle (squircle) approximation using Bezier superellipse control points.
func makeSquirclePath(in rect: CGRect) -> CGPath {
    let r = rect.width * 0.225
    return CGPath(roundedRect: rect, cornerWidth: r, cornerHeight: r, transform: nil)
}

func drawCenteredGlyph(_ text: String, font: NSFont, color: NSColor, center: CGPoint, in ctx: CGContext) {
    let attr = NSAttributedString(string: text, attributes: [.font: font])
    let line = CTLineCreateWithAttributedString(attr)
    let runs = CTLineGetGlyphRuns(line) as! [CTRun]
    let fullPath = CGMutablePath()

    for run in runs {
        let count = CTRunGetGlyphCount(run)
        var glyphs = [CGGlyph](repeating: 0, count: count)
        var positions = [CGPoint](repeating: .zero, count: count)
        CTRunGetGlyphs(run, CFRangeMake(0, count), &glyphs)
        CTRunGetPositions(run, CFRangeMake(0, count), &positions)
        let runFont = (CTRunGetAttributes(run) as NSDictionary)[kCTFontAttributeName as NSString] as! CTFont
        for i in 0..<count {
            if let gPath = CTFontCreatePathForGlyph(runFont, glyphs[i], nil) {
                let t = CGAffineTransform(translationX: positions[i].x, y: positions[i].y)
                fullPath.addPath(gPath, transform: t)
            }
        }
    }

    let bounds = fullPath.boundingBoxOfPath
    let dx = center.x - bounds.midX
    let dy = center.y - bounds.midY
    var shift = CGAffineTransform(translationX: dx, y: dy)
    guard let centered = fullPath.copy(using: &shift) else { return }

    ctx.saveGState()
    ctx.addPath(centered)
    ctx.setFillColor(color.cgColor)
    ctx.fillPath()
    ctx.restoreGState()
}

func renderIconPNG(pixelSize: Int) -> Data {
    let canvas = CGFloat(pixelSize)
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pixelSize,
        pixelsHigh: pixelSize,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    )!

    NSGraphicsContext.saveGraphicsState()
    let nsCtx = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = nsCtx
    let ctx = nsCtx.cgContext
    ctx.clear(CGRect(x: 0, y: 0, width: canvas, height: canvas))

    // Apple macOS App Icon grid: 824x824 tile centered within 1024x1024 canvas (~9.765% margin)
    let tileSize = canvas * (824.0 / 1024.0)
    let inset = (canvas - tileSize) / 2.0
    let tileRect = CGRect(x: inset, y: inset, width: tileSize, height: tileSize)
    let tilePath = makeSquirclePath(in: tileRect)

    // Subtle standard macOS icon drop shadow (matches first-party Dock icons)
    ctx.saveGState()
    if pixelSize >= 32 {
        ctx.setShadow(
            offset: CGSize(width: 0, height: -canvas * 0.012),
            blur: canvas * 0.024,
            color: CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.22)
        )
    }
    ctx.addPath(tilePath)
    ctx.setFillColor(CGColor(srgbRed: 0.984, green: 0.980, blue: 0.962, alpha: 1))
    ctx.fillPath()
    ctx.restoreGState()

    // Clipped interior: pure matte porcelain paper + Songti "韵" + vermilion seal dot
    ctx.saveGState()
    ctx.addPath(tilePath)
    ctx.clip()

    let paperGrad = CGGradient(
        colorsSpace: CGColorSpaceCreateDeviceRGB(),
        colors: [
            CGColor(srgbRed: 0.984, green: 0.980, blue: 0.962, alpha: 1),
            CGColor(srgbRed: 0.949, green: 0.941, blue: 0.914, alpha: 1),
        ] as CFArray,
        locations: [0, 1]
    )!
    ctx.drawLinearGradient(
        paperGrad,
        start: CGPoint(x: tileRect.midX, y: tileRect.maxY),
        end: CGPoint(x: tileRect.midX, y: tileRect.minY),
        options: []
    )

    let glyphFont = NSFont(name: "STSongti-SC-Bold", size: tileSize * 0.54)
        ?? NSFont(name: "Songti SC", size: tileSize * 0.54)
        ?? NSFont.systemFont(ofSize: tileSize * 0.54, weight: .semibold)
    let glyphCenter = CGPoint(
        x: tileRect.minX + tileSize * 0.49,
        y: tileRect.minY + tileSize * 0.505
    )
    drawCenteredGlyph(
        "韵",
        font: glyphFont,
        color: NSColor(srgbRed: 0.11, green: 0.12, blue: 0.14, alpha: 1),
        center: glyphCenter,
        in: ctx
    )

    // Restrained vermilion seal square dot
    let dotSize = tileSize * 0.082
    let dotRect = CGRect(
        x: tileRect.minX + tileSize * 0.755,
        y: tileRect.minY + tileSize * 0.185,
        width: dotSize,
        height: dotSize
    )
    ctx.addPath(CGPath(roundedRect: dotRect, cornerWidth: dotSize * 0.24, cornerHeight: dotSize * 0.24, transform: nil))
    ctx.setFillColor(CGColor(srgbRed: 0.78, green: 0.25, blue: 0.22, alpha: 1))
    ctx.fillPath()
    ctx.restoreGState()

    // Crisp hairline border so the light paper tile remains razor-sharp on light wallpapers & Finder
    ctx.saveGState()
    ctx.addPath(tilePath)
    ctx.setStrokeColor(CGColor(srgbRed: 0.10, green: 0.11, blue: 0.13, alpha: 0.10))
    ctx.setLineWidth(max(0.75, canvas * 0.0022))
    ctx.strokePath()
    ctx.restoreGState()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let tmpDir = FileManager.default.temporaryDirectory
    .appendingPathComponent("chime-appicon-\(UUID().uuidString)", isDirectory: true)
let iconsetDir = tmpDir.appendingPathComponent("AppIcon.iconset", isDirectory: true)
try FileManager.default.createDirectory(at: iconsetDir, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: tmpDir) }

let specs: [(name: String, size: Int)] = [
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

for spec in specs {
    let data = renderIconPNG(pixelSize: spec.size)
    try data.write(to: iconsetDir.appendingPathComponent(spec.name))
}

let proc = Process()
proc.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
proc.arguments = ["-c", "icns", iconsetDir.path, "-o", outputICNS.path]
try proc.run()
proc.waitUntilExit()
guard proc.terminationStatus == 0 else {
    fputs("iconutil failed with exit code \(proc.terminationStatus)\n", stderr)
    exit(1)
}

let bytes = (try? FileManager.default.attributesOfItem(atPath: outputICNS.path)[.size] as? Int) ?? 0
print("Generated \(outputICNS.path) (\(bytes) bytes)")
