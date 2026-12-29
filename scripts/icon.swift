import AppKit
// Draws the app icon: a chat bubble behind bars. Usage: icon <out.iconset>
let out = CommandLine.arguments[1]
try FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
for (name, px) in [("16x16", 16), ("16x16@2x", 32), ("32x32", 32), ("32x32@2x", 64), ("128x128", 128), ("128x128@2x", 256), ("256x256", 256), ("256x256@2x", 512), ("512x512", 512), ("512x512@2x", 1024)] {
    let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: r)
    let t = NSAffineTransform(); t.scale(by: CGFloat(px) / 1024); t.concat()
    let plate = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 185, yRadius: 185)
    NSGradient(starting: NSColor(red: 0.13, green: 0.20, blue: 0.27, alpha: 1), ending: NSColor(red: 0.22, green: 0.33, blue: 0.42, alpha: 1))!.draw(in: plate, angle: 90)
    NSColor(red: 0.40, green: 0.83, blue: 0.66, alpha: 1).setFill()
    NSBezierPath(roundedRect: NSRect(x: 252, y: 370, width: 520, height: 380), xRadius: 120, yRadius: 120).fill()
    let tail = NSBezierPath(); tail.move(to: NSPoint(x: 350, y: 400)); tail.line(to: NSPoint(x: 330, y: 270)); tail.line(to: NSPoint(x: 480, y: 385)); tail.close(); tail.fill()
    NSColor(white: 1, alpha: 0.92).setFill()
    for x in [300, 412, 524, 636] { NSBezierPath(roundedRect: NSRect(x: CGFloat(x) + 25, y: 200, width: 38, height: 624), xRadius: 19, yRadius: 19).fill() }
    NSGraphicsContext.restoreGraphicsState()
    try r.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(out)/icon_\(name).png"))
}
