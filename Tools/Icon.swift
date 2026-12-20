import AppKit

// Original Horizon artwork. Render from geometry at each output resolution.
func icon(_ size: Int, mac: Bool) -> Data {
    let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8,
        samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0,
        bitsPerPixel: 0)!
    let context = NSGraphicsContext(bitmapImageRep: bitmap)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = context
    let c = context.cgContext
    let scale = CGFloat(size) / 1024
    c.scaleBy(x: scale, y: scale)
    func fill(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) { c.setFillColor(red: r, green: g, blue: b, alpha: 1) }
    fill(0.055, 0.14, 0.22)
    let inset = mac ? 88 : 0
    let rect = CGRect(x: inset, y: inset, width: 1024 - 2 * inset, height: 1024 - 2 * inset)
    c.addPath(CGPath(roundedRect: rect, cornerWidth: mac ? 190 : 0, cornerHeight: mac ? 190 : 0, transform: nil))
    c.fillPath()
    fill(1, 0.66, 0.23)
    c.addArc(center: CGPoint(x: 512, y: 544), radius: 215, startAngle: 0, endAngle: .pi, clockwise: false)
    c.closePath()
    c.fillPath()
    fill(0.95, 0.98, 1)
    c.addPath(
        CGPath(
            roundedRect: CGRect(x: 174, y: 475, width: 676, height: 30), cornerWidth: 15, cornerHeight: 15,
            transform: nil))
    c.fillPath()
    fill(0.18, 0.82, 0.76)
    c.move(to: CGPoint(x: 251, y: 433))
    c.addLine(to: CGPoint(x: 795, y: 433))
    c.addQuadCurve(to: CGPoint(x: 251, y: 260), control: CGPoint(x: 410, y: 407))
    c.closePath()
    c.fillPath()
    NSGraphicsContext.restoreGraphicsState()
    return bitmap.representation(using: .png, properties: [:])!
}
let path = "Artwork/Horizon.iconset"
try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
    for factor in [1, 2] {
        let name = "icon_\(size)x\(size)" + (factor == 2 ? "@2x" : "") + ".png"
        try icon(size * factor, mac: true).write(to: URL(filePath: path + "/" + name))
    }
}
try icon(1024, mac: false).write(to: URL(filePath: "Sources/App/Assets.xcassets/AppIcon.appiconset/Horizon.png"))
