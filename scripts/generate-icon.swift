#!/usr/bin/env swift
import AppKit
import CoreGraphics
import Foundation

/// Generates a crisp transparent monochrome template menu bar icon for macOS 26+ InputMethodKit.
/// Output: 36x36 px (@2x for 18x18pt) PNG with true alpha transparency so the macOS 26+ input
/// switcher HUD renders a clean glyph without an opaque light backing box.

let scriptURL = URL(fileURLWithPath: CommandLine.arguments[0]).standardizedFileURL
let repoRoot = scriptURL.deletingLastPathComponent().deletingLastPathComponent()
let outputURL = repoRoot.appendingPathComponent("Resources/menu-icon.png")

let size = 36
let colorSpace = CGColorSpaceCreateDeviceRGB()
guard let ctx = CGContext(
    data: nil,
    width: size,
    height: size,
    bitsPerComponent: 8,
    bytesPerRow: 0,
    space: colorSpace,
    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
) else {
    fputs("Failed to create graphics context\n", stderr)
    exit(1)
}

ctx.setAllowsAntialiasing(true)
ctx.setShouldAntialias(true)
ctx.clear(CGRect(x: 0, y: 0, width: size, height: size))

// Outer refined droplet silhouette (centered in 36x36 with comfortable optical margins)
let droplet = CGMutablePath()
droplet.move(to: CGPoint(x: 18.0, y: 31.5))
droplet.addCurve(
    to: CGPoint(x: 27.6, y: 15.2),
    control1: CGPoint(x: 22.8, y: 25.4),
    control2: CGPoint(x: 27.6, y: 20.6)
)
droplet.addCurve(
    to: CGPoint(x: 18.0, y: 4.6),
    control1: CGPoint(x: 27.6, y: 9.2),
    control2: CGPoint(x: 23.4, y: 4.6)
)
droplet.addCurve(
    to: CGPoint(x: 8.4, y: 15.2),
    control1: CGPoint(x: 12.6, y: 4.6),
    control2: CGPoint(x: 8.4, y: 9.2)
)
droplet.addCurve(
    to: CGPoint(x: 18.0, y: 31.5),
    control1: CGPoint(x: 8.4, y: 20.6),
    control2: CGPoint(x: 13.2, y: 25.4)
)
droplet.closeSubpath()

// Inner refractive crescent highlight (knocked out via even-odd fill for crisp template contrast)
let highlight = CGMutablePath()
highlight.move(to: CGPoint(x: 13.4, y: 16.4))
highlight.addCurve(
    to: CGPoint(x: 16.7, y: 9.2),
    control1: CGPoint(x: 13.0, y: 12.8),
    control2: CGPoint(x: 14.5, y: 10.2)
)
highlight.addCurve(
    to: CGPoint(x: 18.0, y: 10.4),
    control1: CGPoint(x: 17.6, y: 8.8),
    control2: CGPoint(x: 18.3, y: 9.5)
)
highlight.addCurve(
    to: CGPoint(x: 15.6, y: 16.1),
    control1: CGPoint(x: 16.3, y: 11.4),
    control2: CGPoint(x: 15.4, y: 13.6)
)
highlight.addCurve(
    to: CGPoint(x: 13.4, y: 16.4),
    control1: CGPoint(x: 15.7, y: 17.4),
    control2: CGPoint(x: 13.6, y: 17.6)
)
highlight.closeSubpath()

ctx.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
ctx.addPath(droplet)
ctx.addPath(highlight)
ctx.fillPath(using: .evenOdd)

guard let image = ctx.makeImage() else {
    fputs("Failed to render CGImage\n", stderr)
    exit(1)
}

let rep = NSBitmapImageRep(cgImage: image)
rep.size = NSSize(width: 18, height: 18) // Declare 18pt @2x DPI metadata
guard let pngData = rep.representation(using: .png, properties: [:]) else {
    fputs("Failed to encode PNG\n", stderr)
    exit(1)
}

try FileManager.default.createDirectory(
    at: outputURL.deletingLastPathComponent(),
    withIntermediateDirectories: true
)
try pngData.write(to: outputURL)
print("Generated \(outputURL.path) (\(pngData.count) bytes)")
