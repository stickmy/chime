#!/usr/bin/env swift
import AppKit
import CoreGraphics
import CoreText
import Foundation

/// Generates Apple-native 22x16pt rounded keycap template icons with knocked-out vector 「中」:
/// - `Resources/menu-icon.pdf`: pure vector outline PDF (zero font dependency, crisp at any DPI)
/// - `Resources/menu-icon.png`: 44x32 px (@2x) transparent RGBA PNG fallback

let scriptURL = URL(fileURLWithPath: CommandLine.arguments[0]).standardizedFileURL
let repoRoot = scriptURL.deletingLastPathComponent().deletingLastPathComponent()
let pdfURL = repoRoot.appendingPathComponent("Resources/menu-icon.pdf")
let pngURL = repoRoot.appendingPathComponent("Resources/menu-icon.png")

let widthPt: CGFloat = 22.0
let heightPt: CGFloat = 16.0

func makeGlyphPath(for character: String, fontSize: CGFloat) -> CGPath {
    let font = CTFontCreateWithName("PingFangSC-Semibold" as CFString, fontSize, nil)
    let attr = NSAttributedString(string: character, attributes: [.font: font])
    let line = CTLineCreateWithAttributedString(attr)
    let runs = CTLineGetGlyphRuns(line) as! [CTRun]

    let combined = CGMutablePath()
    for run in runs {
        let runFont = (CTRunGetAttributes(run) as NSDictionary)[kCTFontAttributeName] as! CTFont
        let count = CTRunGetGlyphCount(run)
        var glyphs = [CGGlyph](repeating: 0, count: count)
        var positions = [CGPoint](repeating: .zero, count: count)
        CTRunGetGlyphs(run, CFRangeMake(0, count), &glyphs)
        CTRunGetPositions(run, CFRangeMake(0, count), &positions)

        for i in 0..<count {
            if let path = CTFontCreatePathForGlyph(runFont, glyphs[i], nil) {
                let transform = CGAffineTransform(translationX: positions[i].x, y: positions[i].y)
                combined.addPath(path, transform: transform)
            }
        }
    }
    return combined
}

func drawKeycapIcon(in ctx: CGContext, width: CGFloat, height: CGFloat) {
    // Fill the entire 22x16pt mediaBox edge-to-edge (exact match to ABC & Squirrel's rime.pdf;
    // macOS System Settings & menu bar apply their own outer margins around the mediaBox).
    let badgeRect = CGRect(x: 0.0, y: 0.0, width: width, height: height)
    let badgeRadius: CGFloat = 3.8
    let badgePath = CGPath(
        roundedRect: badgeRect,
        cornerWidth: badgeRadius,
        cornerHeight: badgeRadius,
        transform: nil
    )

    // Vector 「中」 glyph optically centered inside the full 22x16pt keycap
    let rawGlyph = makeGlyphPath(for: "中", fontSize: 11.8)
    let glyphBounds = rawGlyph.boundingBoxOfPath
    let dx = badgeRect.midX - glyphBounds.midX
    let dy = badgeRect.midY - glyphBounds.midY
    var centerTransform = CGAffineTransform(translationX: dx, y: dy)
    let centeredGlyph = rawGlyph.copy(using: &centerTransform) ?? rawGlyph

    ctx.saveGState()
    ctx.setFillColor(CGColor(gray: 0.0, alpha: 1.0))
    ctx.addPath(badgePath)
    ctx.addPath(centeredGlyph)
    // Even-odd knocks 「中」 cleanly out of the filled rounded keycap (and preserves inner holes of 口!)
    ctx.fillPath(using: .evenOdd)
    ctx.restoreGState()
}

try FileManager.default.createDirectory(
    at: pdfURL.deletingLastPathComponent(),
    withIntermediateDirectories: true
)

// 1. Generate infinite-resolution vector PDF (22x16 pt)
var mediaBox = CGRect(x: 0, y: 0, width: widthPt, height: heightPt)
guard let pdfCtx = CGContext(pdfURL as CFURL, mediaBox: &mediaBox, nil) else {
    fputs("Failed to create PDF context\n", stderr)
    exit(1)
}
pdfCtx.beginPDFPage(nil)
drawKeycapIcon(in: pdfCtx, width: widthPt, height: heightPt)
pdfCtx.endPDFPage()
pdfCtx.closePDF()

// 2. Generate crisp @2x transparent RGBA PNG fallback (44x32 px)
let scale = 2
let colorSpace = CGColorSpaceCreateDeviceRGB()
guard let pngCtx = CGContext(
    data: nil,
    width: Int(widthPt) * scale,
    height: Int(heightPt) * scale,
    bitsPerComponent: 8,
    bytesPerRow: 0,
    space: colorSpace,
    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
) else {
    fputs("Failed to create PNG context\n", stderr)
    exit(1)
}
pngCtx.setAllowsAntialiasing(true)
pngCtx.setShouldAntialias(true)
pngCtx.clear(CGRect(x: 0, y: 0, width: Int(widthPt) * scale, height: Int(heightPt) * scale))
pngCtx.scaleBy(x: CGFloat(scale), y: CGFloat(scale))
drawKeycapIcon(in: pngCtx, width: widthPt, height: heightPt)

guard let image = pngCtx.makeImage() else {
    fputs("Failed to render CGImage\n", stderr)
    exit(1)
}
let rep = NSBitmapImageRep(cgImage: image)
rep.size = NSSize(width: widthPt, height: heightPt)
guard let pngData = rep.representation(using: .png, properties: [:]) else {
    fputs("Failed to encode PNG\n", stderr)
    exit(1)
}
try pngData.write(to: pngURL)

let pdfSize = (try? FileManager.default.attributesOfItem(atPath: pdfURL.path)[.size] as? Int) ?? 0
print("Generated \(pdfURL.path) (\(pdfSize) bytes) & \(pngURL.path) (\(pngData.count) bytes)")
