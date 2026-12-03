#!/usr/bin/env swift

import AppKit
import Foundation

// Original BetterDisplayBro artwork, rendered with AppKit. No downloaded assets.
// Usage: swift scripts/generate-icon.swift [output-resources-directory]

private struct IconGenerationError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

private func color(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: red, green: green, blue: blue, alpha: alpha)
}

private func gradient(_ colors: [NSColor], in path: NSBezierPath, angle: CGFloat) {
    NSGradient(colors: colors)?.draw(in: path, angle: angle)
}

private func drawIcon(pixels: Int) throws -> Data {
    guard let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
        isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
    ), let context = NSGraphicsContext(bitmapImageRep: bitmap) else {
        throw IconGenerationError(message: "Could not create a \(pixels)-pixel icon canvas.")
    }

    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    NSGraphicsContext.current = context
    context.imageInterpolation = .high
    context.shouldAntialias = true
    context.cgContext.scaleBy(x: CGFloat(pixels) / 1024, y: CGFloat(pixels) / 1024)

    let tile = NSBezierPath(roundedRect: NSRect(x: 76, y: 76, width: 872, height: 872), xRadius: 196, yRadius: 196)
    NSGraphicsContext.saveGraphicsState()
    let tileShadow = NSShadow()
    tileShadow.shadowColor = color(0.30, 0.16, 0.20, 0.20)
    tileShadow.shadowBlurRadius = 25
    tileShadow.shadowOffset = NSSize(width: 0, height: -12)
    tileShadow.set()
    color(0.99, 0.94, 0.90).setFill()
    tile.fill()
    NSGraphicsContext.restoreGraphicsState()
    gradient([color(1, 0.97, 0.91), color(0.97, 0.86, 0.84), color(0.84, 0.82, 0.96)], in: tile, angle: -65)

    NSGraphicsContext.saveGraphicsState()
    tile.addClip()
    let glow = NSBezierPath(ovalIn: NSRect(x: 420, y: 365, width: 720, height: 720))
    gradient([color(1, 1, 1, 0.72), color(1, 0.89, 0.78, 0)], in: glow, angle: -85)
    NSGraphicsContext.restoreGraphicsState()
    color(1, 1, 1, 0.85).setStroke()
    tile.lineWidth = 2
    tile.stroke()

    // The aluminum stand sits behind the display enclosure.
    let stand = NSBezierPath()
    stand.move(to: NSPoint(x: 480, y: 335))
    stand.line(to: NSPoint(x: 544, y: 335))
    stand.line(to: NSPoint(x: 552, y: 244))
    stand.line(to: NSPoint(x: 472, y: 244))
    stand.close()
    gradient([color(0.96, 0.91, 0.92), color(0.63, 0.55, 0.61), color(0.86, 0.80, 0.86)], in: stand, angle: 0)
    let foot = NSBezierPath(roundedRect: NSRect(x: 397, y: 224, width: 230, height: 27), xRadius: 13, yRadius: 13)
    gradient([color(0.99, 0.96, 0.96), color(0.64, 0.57, 0.64)], in: foot, angle: -90)
    color(1, 1, 1, 0.85).setStroke()
    let footHighlight = NSBezierPath()
    footHighlight.move(to: NSPoint(x: 414, y: 247))
    footHighlight.line(to: NSPoint(x: 610, y: 247))
    footHighlight.lineWidth = 2
    footHighlight.stroke()

    let enclosure = NSBezierPath(roundedRect: NSRect(x: 196, y: 317, width: 632, height: 421), xRadius: 31, yRadius: 31)
    NSGraphicsContext.saveGraphicsState()
    let monitorShadow = NSShadow()
    monitorShadow.shadowColor = color(0.40, 0.25, 0.32, 0.28)
    monitorShadow.shadowBlurRadius = 30
    monitorShadow.shadowOffset = NSSize(width: 0, height: -14)
    monitorShadow.set()
    color(0.95, 0.90, 0.92).setFill()
    enclosure.fill()
    NSGraphicsContext.restoreGraphicsState()
    gradient([color(1, 0.99, 1), color(0.81, 0.76, 0.86)], in: enclosure, angle: -90)
    color(1, 1, 1, 0.95).setStroke()
    enclosure.lineWidth = 2
    enclosure.stroke()

    let bezel = NSBezierPath(roundedRect: NSRect(x: 205, y: 343, width: 614, height: 386), xRadius: 23, yRadius: 23)
    color(0.36, 0.29, 0.38).setFill()
    bezel.fill()
    let screen = NSBezierPath(roundedRect: NSRect(x: 219, y: 356, width: 586, height: 359), xRadius: 12, yRadius: 12)
    NSGraphicsContext.saveGraphicsState()
    screen.addClip()
    gradient([color(0.75, 0.68, 0.88), color(1, 0.79, 0.68)], in: screen, angle: -40)

    let sun = NSBezierPath(ovalIn: NSRect(x: 528, y: 384, width: 294, height: 294))
    gradient([color(1, 0.95, 0.74), color(1, 0.62, 0.43)], in: sun, angle: -90)

    let farRidge = NSBezierPath()
    farRidge.move(to: NSPoint(x: 180, y: 447))
    farRidge.curve(to: NSPoint(x: 511, y: 484), controlPoint1: NSPoint(x: 316, y: 558), controlPoint2: NSPoint(x: 385, y: 548))
    farRidge.curve(to: NSPoint(x: 861, y: 482), controlPoint1: NSPoint(x: 674, y: 388), controlPoint2: NSPoint(x: 756, y: 522))
    farRidge.line(to: NSPoint(x: 861, y: 300))
    farRidge.line(to: NSPoint(x: 180, y: 300))
    farRidge.close()
    gradient([color(0.84, 0.56, 0.64), color(0.61, 0.43, 0.64)], in: farRidge, angle: -90)

    let nearRidge = NSBezierPath()
    nearRidge.move(to: NSPoint(x: 180, y: 395))
    nearRidge.curve(to: NSPoint(x: 487, y: 418), controlPoint1: NSPoint(x: 277, y: 360), controlPoint2: NSPoint(x: 390, y: 398))
    nearRidge.curve(to: NSPoint(x: 855, y: 364), controlPoint1: NSPoint(x: 653, y: 464), controlPoint2: NSPoint(x: 746, y: 430))
    nearRidge.line(to: NSPoint(x: 855, y: 300))
    nearRidge.line(to: NSPoint(x: 180, y: 300))
    nearRidge.close()
    gradient([color(0.56, 0.42, 0.65), color(0.34, 0.29, 0.46)], in: nearRidge, angle: -90)
    NSGraphicsContext.restoreGraphicsState()

    color(1, 1, 1, 0.42).setStroke()
    screen.lineWidth = 1.5
    screen.stroke()
    color(0.92, 0.46, 0.32).setFill()
    NSBezierPath(ovalIn: NSRect(x: 508, y: 327, width: 8, height: 8)).fill()

    // A small four-point glint gives the icon its own craft signature.
    let glint = NSBezierPath()
    glint.move(to: NSPoint(x: 791, y: 825))
    glint.curve(to: NSPoint(x: 827, y: 789), controlPoint1: NSPoint(x: 798, y: 797), controlPoint2: NSPoint(x: 799, y: 796))
    glint.curve(to: NSPoint(x: 791, y: 753), controlPoint1: NSPoint(x: 799, y: 782), controlPoint2: NSPoint(x: 798, y: 781))
    glint.curve(to: NSPoint(x: 755, y: 789), controlPoint1: NSPoint(x: 784, y: 781), controlPoint2: NSPoint(x: 783, y: 782))
    glint.curve(to: NSPoint(x: 791, y: 825), controlPoint1: NSPoint(x: 783, y: 796), controlPoint2: NSPoint(x: 784, y: 797))
    glint.close()
    gradient([color(1, 0.99, 0.95), color(0.94, 0.56, 0.40)], in: glint, angle: -90)

    context.flushGraphics()
    guard let data = bitmap.representation(using: .png, properties: [:]) else {
        throw IconGenerationError(message: "Could not encode the \(pixels)-pixel icon as PNG.")
    }
    return data
}

do {
    if CommandLine.arguments.dropFirst().contains("--help") {
        print("Usage: swift scripts/generate-icon.swift [output-resources-directory]")
        exit(0)
    }
    let defaultOutput = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Resources", isDirectory: true)
    let output = CommandLine.arguments.count > 1
        ? URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        : defaultOutput
    let iconset = output.appendingPathComponent("BetterDisplayBro.iconset", isDirectory: true)
    try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
    for points in [16, 32, 128, 256, 512] {
        for scale in [1, 2] {
            let suffix = scale == 2 ? "@2x" : ""
            let filename = "icon_\(points)x\(points)\(suffix).png"
            try drawIcon(pixels: points * scale).write(to: iconset.appendingPathComponent(filename), options: .atomic)
        }
    }

    let icon = output.appendingPathComponent("BetterDisplayBro.icns")
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
    process.arguments = ["-c", "icns", iconset.path, "-o", icon.path]
    let errors = Pipe()
    process.standardError = errors
    try process.run()
    process.waitUntilExit()
    guard process.terminationStatus == 0 else {
        let details = String(data: errors.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        throw IconGenerationError(message: "iconutil failed (\(process.terminationStatus)): \(details)")
    }
    print("Created original BetterDisplayBro artwork: \(icon.path)")
    print("PNG iconset: \(iconset.path)")
} catch {
    FileHandle.standardError.write(Data("Icon generation failed: \(error.localizedDescription)\n".utf8))
    exit(1)
}
