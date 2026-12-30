#!/usr/bin/env swift
import AppKit
import CoreGraphics
import Foundation

/// Generates crisp transparent monochrome template menu bar / cursor-pill icons for macOS 26+ InputMethodKit:
/// - `Resources/menu-icon.pdf`: 22x16 pt pure vector PDF template glyph (used by macOS menu bar & blue cursor switcher pill)
/// - `Resources/menu-icon.png`: 44x32 px (@2x for 22x16 pt) transparent RGBA PNG fallback

let scriptURL = URL(fileURLWithPath: CommandLine.arguments[0]).standardizedFileURL
let repoRoot = scriptURL.deletingLastPathComponent().deletingLastPathComponent()
let pdfURL = repoRoot.appendingPathComponent("Resources/menu-icon.pdf")
let pngURL = repoRoot.appendingPathComponent("Resources/menu-icon.png")

let widthPt: CGFloat = 22.0
let heightPt: CGFloat = 16.0

func drawDropletGlyph(in ctx: CGContext, width: CGFloat, height: CGFloat) {
    // Design in a normalized 16x16 coordinate box centered horizontally inside 22x16
    let offsetX = (width - 16.0) / 2.0
    ctx.saveGState()
    ctx.translateBy(x: offsetX, y: 0)

    // Outer refined liquid droplet silhouette (centered cleanly inside 16x16pt)
    let droplet = CGMutablePath()
    droplet.move(to: CGPoint(x: 8.0, y: 14.5))
    droplet.addCurve(
        to: CGPoint(x: 12.6, y: 6.7),
        control1: CGPoint(x: 10.3, y: 11.6),
        control2: CGPoint(x: 12.6, y: 9.3)
    )
    droplet.addCurve(
        to: CGPoint(x: 8.0, y: 1.5),
        control1: CGPoint(x: 12.6, y: 3.7),
        control2: CGPoint(x: 10.6, y: 1.5)
    )
    droplet.addCurve(
        to: CGPoint(x: 3.4, y: 6.7),
        control1: CGPoint(x: 5.4, y: 1.5),
        control2: CGPoint(x: 3.4, y: 3.7)
    )
    droplet.addCurve(
        to: CGPoint(x: 8.0, y: 14.5),
        control1: CGPoint(x: 3.4, y: 9.3),
        control2: CGPoint(x: 5.7, y: 11.6)
    )
    droplet.closeSubpath()

    // Inner refractive crescent highlight knocked out via even-odd fill
    let highlight = CGMutablePath()
    highlight.move(to: CGPoint(x: 5.8, y: 7.2))
    highlight.addCurve(
        to: CGPoint(x: 7.4, y: 3.7),
        control1: CGPoint(x: 5.6, y: 5.5),
        control2: CGPoint(x: 6.3, y: 4.2)
    )
    highlight.addCurve(
        to: CGPoint(x: 8.05, y: 4.3),
        control1: CGPoint(x: 7.85, y: 3.5),
        control2: CGPoint(x: 8.2, y: 3.85)
    )
    highlight.addCurve(
        to: CGPoint(x: 6.85, y: 7.05),
        control1: CGPoint(x: 7.2, y: 4.8),
        control2: CGPoint(x: 6.75, y: 5.85)
    )
    highlight.addCurve(
        to: CGPoint(x: 5.8, y: 7.2),
        control1: CGPoint(x: 6.9, y: 7.65),
        control2: CGPoint(x: 5.9, y: 7.75)
    )
    highlight.closeSubpath()

    ctx.setFillColor(CGColor(gray: 0.0, alpha: 1.0))
    ctx.addPath(droplet)
    ctx.addPath(highlight)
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
drawDropletGlyph(in: pdfCtx, width: widthPt, height: heightPt)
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
drawDropletGlyph(in: pngCtx, width: widthPt, height: heightPt)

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
