import CoreGraphics

/// Master drawing for the app icons and the in-app mark. Use a square with the origin at bottom left.
public enum Brand {
    public enum Treatment { case graphite, ink, paper, template, tinted }

    public static func draw(
        _ c: CGContext, treatment: Treatment, tile: Bool, small: Bool = false,
        rise: CGFloat = 1, water: CGFloat = 0
    ) {
        c.saveGState()
        defer { c.restoreGState() }
        let mono = treatment == .template
        let tint = treatment == .tinted
        let paper = treatment == .paper
        func color(_ hex: Int) -> CGColor {
            CGColor(
                srgbRed: CGFloat(hex >> 16) / 255, green: CGFloat((hex >> 8) & 255) / 255,
                blue: CGFloat(hex & 255) / 255, alpha: 1)
        }
        if tile {
            c.setFillColor(color(tint ? 0x181818 : 0x0D1D34))
            c.fill(CGRect(x: 0, y: 0, width: 1024, height: 1024))
        }
        let reflection = color(mono ? 0 : tint ? 0xCCCCCC : paper && !tile ? 0x0D1D34 : 0xD5E5FF)
        let sun = color(mono ? 0 : tint ? 0xFFFFFF : 0xF8C477)
        let scale: CGFloat = tile ? 1 : 1.16
        c.translateBy(x: 512, y: 512)
        c.scaleBy(x: scale, y: scale)
        c.saveGState()
        c.clip(to: CGRect(x: -256, y: 0, width: 512, height: 256))
        c.translateBy(x: 0, y: (min(1, max(0, rise)) - 1) * (small ? 213 : 196))
        c.setFillColor(sun)
        c.addArc(
            center: CGPoint(x: 0, y: 0), radius: small ? 213 : 196,
            startAngle: 0, endAngle: .pi, clockwise: false)
        c.closePath()
        c.fillPath()
        c.restoreGState()
        c.setStrokeColor(reflection)
        c.setLineCap(.round)
        c.setLineWidth(small ? 62 : 36)
        for (index, half) in [CGFloat(346), 218, 104].enumerated() {
            let y = CGFloat(-index) * (small ? 113 : 93)
            let progress = max(0, min(1, rise * 1.5 - CGFloat(index) * 0.25))
            let drift = index == 0 ? 0 : water * (index == 1 ? 15 : -13)
            let width = half * (0.25 + 0.75 * progress) + drift * 0.45
            c.move(to: CGPoint(x: drift - width, y: y))
            c.addLine(to: CGPoint(x: drift + width, y: y))
            c.strokePath()
        }
    }
}
