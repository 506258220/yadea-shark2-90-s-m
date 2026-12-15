import AppKit

// Draw the fin at each native icon scale without external assets.
for side in [120, 180, 1024] {
    let scale = CGFloat(side) / 60
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    let c = NSGraphicsContext(bitmapImageRep: bitmap)!.cgContext
    c.scaleBy(x: CGFloat(scale), y: CGFloat(scale))
    c.setFillColor(CGColor(red: 0.03, green: 0.09, blue: 0.14, alpha: 1))
    c.fill(CGRect(x: 0, y: 0, width: 60, height: 60))
    c.move(to: CGPoint(x: 5, y: 19))
    c.addQuadCurve(to: CGPoint(x: 39, y: 49), control: CGPoint(x: 25, y: 24))
    c.addQuadCurve(to: CGPoint(x: 36, y: 25), control: CGPoint(x: 43, y: 34))
    c.addLine(to: CGPoint(x: 55, y: 30))
    c.addLine(to: CGPoint(x: 32, y: 16))
    c.addLine(to: CGPoint(x: 13, y: 11))
    c.addLine(to: CGPoint(x: 26, y: 21))
    c.setFillColor(CGColor(red: 0.22, green: 0.96, blue: 0.80, alpha: 1))
    c.fillPath()
    let file = side == 1024 ? "AppIcon.png" : "Shark60@\(side / 60)x.png"
    let url = URL(fileURLWithPath: CommandLine.arguments[1]).appendingPathComponent(file)
    try bitmap.representation(using: .png, properties: [:])!.write(to: url)
}
