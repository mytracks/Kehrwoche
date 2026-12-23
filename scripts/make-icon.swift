// Draws the app icon: swift scripts/make-icon.swift App/Assets.xcassets/AppIcon.appiconset
import AppKit

let folder = URL(filePath: CommandLine.arguments[1])

func draw(_ pixels: Int) -> Data {
    let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    let graphics = NSGraphicsContext(bitmapImageRep: bitmap)!
    NSGraphicsContext.current = graphics
    let context = graphics.cgContext
    context.scaleBy(x: CGFloat(pixels) / 1024, y: CGFloat(pixels) / 1024)

    func color(_ hex: Int) -> NSColor {
        NSColor(
            srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255,
            blue: CGFloat(hex & 255) / 255, alpha: 1)
    }
    let tile = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 186, yRadius: 186)
    NSGradient(starting: color(0x0B5D66), ending: color(0x23A6A0))!.draw(in: tile, angle: 90)
    tile.addClip()

    // The broom stands in its own coordinates and is tilted as a whole.
    context.translateBy(x: 512, y: 512)
    context.rotate(by: -.pi / 5)
    color(0xE9C893).setFill()
    NSBezierPath(roundedRect: NSRect(x: -24, y: -40, width: 48, height: 400), xRadius: 24, yRadius: 24).fill()
    let bristles = NSBezierPath()
    bristles.move(to: NSPoint(x: -84, y: -70))
    bristles.line(to: NSPoint(x: 84, y: -70))
    bristles.curve(to: NSPoint(x: 176, y: -330), controlPoint1: NSPoint(x: 100, y: -170), controlPoint2: NSPoint(x: 140, y: -260))
    bristles.line(to: NSPoint(x: -176, y: -330))
    bristles.curve(to: NSPoint(x: -84, y: -70), controlPoint1: NSPoint(x: -140, y: -260), controlPoint2: NSPoint(x: -100, y: -170))
    color(0xF7D774).setFill()
    bristles.fill()
    color(0xD9A93A).setStroke()
    for (top, bottom) in [(-42.0, -88.0), (0, 0), (42, 88)] {
        let line = NSBezierPath()
        line.move(to: NSPoint(x: top, y: -130))
        line.line(to: NSPoint(x: bottom, y: -330))
        line.lineWidth = 14
        line.stroke()
    }
    color(0xC8503C).setFill()
    NSBezierPath(roundedRect: NSRect(x: -100, y: -96, width: 200, height: 66), xRadius: 22, yRadius: 22).fill()
    context.rotate(by: .pi / 5)

    color(0xFFFFFF).withAlphaComponent(0.9).setFill()
    for (x, y, size) in [(110.0, -300.0, 58.0), (212, -262, 42), (196, -346, 34), (286, -318, 26)] {
        NSBezierPath(roundedRect: NSRect(x: x, y: y, width: size, height: size), xRadius: size / 5, yRadius: size / 5).fill()
    }
    NSGraphicsContext.restoreGraphicsState()
    return bitmap.representation(using: .png, properties: [:])!
}

var images: [[String: String]] = []
for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let name = "icon_\(size)@\(scale)x.png"
        try draw(size * scale).write(to: folder.appending(path: name))
        images.append(["idiom": "mac", "size": "\(size)x\(size)", "scale": "\(scale)x", "filename": name])
    }
}
let contents: [String: Any] = ["images": images, "info": ["author": "xcode", "version": 1]]
try JSONSerialization.data(withJSONObject: contents, options: [.prettyPrinted, .sortedKeys])
    .write(to: folder.appending(path: "Contents.json"))
