import AppKit
import Foundation

let output = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
for (name, pixels) in [("icon_16x16", 16), ("icon_16x16@2x", 32), ("icon_32x32", 32), ("icon_32x32@2x", 64), ("icon_128x128", 128), ("icon_128x128@2x", 256), ("icon_256x256", 256), ("icon_256x256@2x", 512), ("icon_512x512", 512), ("icon_512x512@2x", 1024)] {
    let size = CGFloat(pixels)
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
                                  bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                  isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    let context = NSGraphicsContext(bitmapImageRep: bitmap)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = context
    let background = NSBezierPath(roundedRect: NSRect(x: size * 0.08, y: size * 0.08, width: size * 0.84, height: size * 0.84), xRadius: size * 0.19, yRadius: size * 0.19)
    NSGradient(starting: NSColor(calibratedRed: 0.08, green: 0.56, blue: 1, alpha: 1), ending: NSColor(calibratedRed: 0.05, green: 0.32, blue: 0.87, alpha: 1))!.draw(in: background, angle: 90)
    NSColor.white.withAlphaComponent(0.30).setFill()
    NSBezierPath(roundedRect: NSRect(x: size * 0.23, y: size * 0.24, width: size * 0.46, height: size * 0.49), xRadius: size * 0.075, yRadius: size * 0.075).fill()
    NSColor.white.setFill()
    NSBezierPath(roundedRect: NSRect(x: size * 0.32, y: size * 0.31, width: size * 0.47, height: size * 0.48), xRadius: size * 0.07, yRadius: size * 0.07).fill()
    NSColor(calibratedRed: 0.19, green: 0.53, blue: 0.91, alpha: 1).setFill()
    let mountain = NSBezierPath()
    mountain.move(to: NSPoint(x: size * 0.37, y: size * 0.38))
    mountain.line(to: NSPoint(x: size * 0.49, y: size * 0.59))
    mountain.line(to: NSPoint(x: size * 0.59, y: size * 0.47))
    mountain.line(to: NSPoint(x: size * 0.65, y: size * 0.54))
    mountain.line(to: NSPoint(x: size * 0.75, y: size * 0.38))
    mountain.close(); mountain.fill()
    NSColor(calibratedRed: 0.56, green: 0.77, blue: 1, alpha: 1).setFill()
    NSBezierPath(ovalIn: NSRect(x: size * 0.65, y: size * 0.65, width: size * 0.055, height: size * 0.055)).fill()
    NSGraphicsContext.restoreGraphicsState()
    let data = bitmap.representation(using: .png, properties: [:])!
    try data.write(to: output.appendingPathComponent("\(name).png"))
}
