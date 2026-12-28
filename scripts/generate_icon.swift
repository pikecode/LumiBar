#!/usr/bin/env swift
import AppKit
import Foundation

let outputPath = CommandLine.arguments.dropFirst().first ?? "dist/AppIcon.icns"
let outputURL = URL(fileURLWithPath: outputPath)
let iconsetURL = outputURL.deletingPathExtension().appendingPathExtension("iconset")

try? FileManager.default.removeItem(at: iconsetURL)
try FileManager.default.createDirectory(at: iconsetURL, withIntermediateDirectories: true)

func renderIcon(pixelSize: Int) -> Data? {
    let size = CGFloat(pixelSize)
    guard let rep = NSBitmapImageRep(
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
    ) else { return nil }

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

    let rect = NSRect(x: 0, y: 0, width: size, height: size)
    let inset = size * 0.08
    let cardRect = rect.insetBy(dx: inset, dy: inset)
    let cornerRadius = size * 0.22

    // Squircle background with indigo-to-cyan gradient
    let bgPath = NSBezierPath(roundedRect: cardRect, xRadius: cornerRadius, yRadius: cornerRadius)
    let gradient = NSGradient(
        colors: [
            NSColor(calibratedRed: 0.11, green: 0.16, blue: 0.34, alpha: 1.0),
            NSColor(calibratedRed: 0.12, green: 0.42, blue: 0.68, alpha: 1.0),
            NSColor(calibratedRed: 0.18, green: 0.68, blue: 0.78, alpha: 1.0)
        ]
    )
    gradient?.draw(in: bgPath, angle: -45)

    // Subtle inner highlight
    NSColor.white.withAlphaComponent(0.22).setStroke()
    bgPath.lineWidth = max(1.0, size * 0.012)
    bgPath.stroke()

    // Floating frosted menu bar pill in center
    let pillWidth = cardRect.width * 0.72
    let pillHeight = cardRect.height * 0.24
    let pillRect = NSRect(
        x: cardRect.midX - pillWidth / 2,
        y: cardRect.midY - pillHeight / 2 + size * 0.04,
        width: pillWidth,
        height: pillHeight
    )
    let pillPath = NSBezierPath(roundedRect: pillRect, xRadius: pillHeight / 2, yRadius: pillHeight / 2)
    NSColor.white.withAlphaComponent(0.24).setFill()
    pillPath.fill()
    NSColor.white.withAlphaComponent(0.55).setStroke()
    pillPath.lineWidth = max(1.0, size * 0.01)
    pillPath.stroke()

    // Three status dots inside the pill
    let dotRadius = pillHeight * 0.19
    let spacing = pillWidth * 0.22
    for idx in -1...1 {
        let cx = pillRect.midX + CGFloat(idx) * spacing
        let cy = pillRect.midY
        let dotRect = NSRect(x: cx - dotRadius, y: cy - dotRadius, width: dotRadius * 2, height: dotRadius * 2)
        let dotColor: NSColor = (idx == 1)
            ? NSColor(calibratedRed: 0.48, green: 0.95, blue: 0.88, alpha: 1.0)
            : NSColor.white.withAlphaComponent(0.92)
        dotColor.setFill()
        NSBezierPath(ovalIn: dotRect).fill()
    }

    // Subtle divider bar below pill representing collapsed/expanded dock
    let barWidth = cardRect.width * 0.36
    let barHeight = max(2.0, size * 0.045)
    let barRect = NSRect(
        x: cardRect.midX - barWidth / 2,
        y: pillRect.minY - size * 0.12,
        width: barWidth,
        height: barHeight
    )
    NSColor.white.withAlphaComponent(0.7).setFill()
    NSBezierPath(roundedRect: barRect, xRadius: barHeight / 2, yRadius: barHeight / 2).fill()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])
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
    ("icon_512x512@2x.png", 1024)
]

for (filename, px) in specs {
    if let png = renderIcon(pixelSize: px) {
        try png.write(to: iconsetURL.appendingPathComponent(filename))
    }
}

let process = Process()
process.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
process.arguments = ["-c", "icns", iconsetURL.path, "-o", outputURL.path]
try process.run()
process.waitUntilExit()

try? FileManager.default.removeItem(at: iconsetURL)
if process.terminationStatus != 0 {
    fputs("iconutil failed with status \(process.terminationStatus)\n", stderr)
    exit(1)
}
print("Generated \(outputURL.path)")
