#!/usr/bin/env swift
import AppKit
import Foundation

// Zero-dependency generator for Hikari's Retina Aurora DMG background (1320x800 px).
let args = CommandLine.arguments
let outputPath = args.count > 1 ? args[1] : "dmg-background.png"
let size = NSSize(width: 660, height: 400)
let scale: CGFloat = 2.0
let pixelW = Int(size.width * scale)
let pixelH = Int(size.height * scale)

guard let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil,
    pixelsWide: pixelW,
    pixelsHigh: pixelH,
    bitsPerSample: 8,
    samplesPerPixel: 4,
    hasAlpha: true,
    isPlanar: false,
    colorSpaceName: .deviceRGB,
    bytesPerRow: 0,
    bitsPerPixel: 0
) else {
    fputs("Failed to allocate bitmap\n", stderr)
    exit(1)
}
rep.size = size

NSGraphicsContext.saveGraphicsState()
let ctx = NSGraphicsContext(bitmapImageRep: rep)!
NSGraphicsContext.current = ctx

let rect = NSRect(origin: .zero, size: size)
let bg = NSGradient(colors: [
    NSColor(srgbRed: 0.03, green: 0.05, blue: 0.12, alpha: 1.0),
    NSColor(srgbRed: 0.05, green: 0.10, blue: 0.22, alpha: 1.0),
    NSColor(srgbRed: 0.04, green: 0.06, blue: 0.15, alpha: 1.0)
])!
bg.draw(in: rect, angle: 35)

// Soft aurora orbs
if let orb1 = NSGradient(starting: NSColor(srgbRed: 0.19, green: 0.91, blue: 0.51, alpha: 0.28), ending: .clear) {
    orb1.draw(in: NSRect(x: -40, y: 120, width: 420, height: 340), relativeCenterPosition: .zero)
}
if let orb2 = NSGradient(starting: NSColor(srgbRed: 0.43, green: 0.27, blue: 1.0, alpha: 0.25), ending: .clear) {
    orb2.draw(in: NSRect(x: 290, y: 60, width: 430, height: 340), relativeCenterPosition: .zero)
}

// Title
let titleAttrs: [NSAttributedString.Key: Any] = [
    .font: NSFont.systemFont(ofSize: 28, weight: .bold),
    .foregroundColor: NSColor.white.withAlphaComponent(0.95)
]
let title = "Hikari" as NSString
let ts = title.size(withAttributes: titleAttrs)
title.draw(at: NSPoint(x: (size.width - ts.width) * 0.5, y: 318), withAttributes: titleAttrs)

let subAttrs: [NSAttributedString.Key: Any] = [
    .font: NSFont.systemFont(ofSize: 12, weight: .medium),
    .foregroundColor: NSColor.white.withAlphaComponent(0.65)
]
let sub = "Drag Hikari.app to Applications" as NSString
let ss = sub.size(withAttributes: subAttrs)
sub.draw(at: NSPoint(x: (size.width - ss.width) * 0.5, y: 64), withAttributes: subAttrs)

// Center arrow
let arrowPath = NSBezierPath()
arrowPath.move(to: NSPoint(x: 285, y: 205))
arrowPath.line(to: NSPoint(x: 375, y: 205))
arrowPath.move(to: NSPoint(x: 360, y: 218))
arrowPath.line(to: NSPoint(x: 375, y: 205))
arrowPath.line(to: NSPoint(x: 360, y: 192))
arrowPath.lineWidth = 3.0
arrowPath.lineCapStyle = .round
arrowPath.lineJoinStyle = .round
NSColor.white.withAlphaComponent(0.55).setStroke()
arrowPath.stroke()

NSGraphicsContext.restoreGraphicsState()

guard let png = rep.representation(using: .png, properties: [:]) else {
    fputs("Failed to encode PNG\n", stderr)
    exit(1)
}
try png.write(to: URL(fileURLWithPath: outputPath))
print("Generated DMG background: \(outputPath) (\(pixelW)x\(pixelH))")
