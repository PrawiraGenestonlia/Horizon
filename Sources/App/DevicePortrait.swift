import SwiftUI

/// A device-sized edition of the sun and its reflection. The wallpaper is
/// drawn locally. It contains neither desktop pixels nor connection state.
struct DevicePortrait: View {
    enum Style { case desktop, notebook, pair, phone }

    private let style: Style
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var appeared = false
    var reveal = false

    init(_ style: Style, reveal: Bool = false) {
        self.style = style
        self.reveal = reveal
    }

    init(mac name: String, reveal: Bool = false) {
        self.init(name.localizedCaseInsensitiveContains("MacBook") ? .notebook : .desktop, reveal: reveal)
    }

    var body: some View {
        let show = !reveal || reduced || appeared
        HorizonMotion { time in
            Canvas { context, size in
                let width: CGFloat = style == .phone ? 106 : 320
                let scale = min(size.width / width, size.height / 218)
                context.translateBy(x: (size.width - width * scale) / 2, y: (size.height - 218 * scale) / 2)
                context.scaleBy(x: scale, y: scale)
                let drawing = PortraitDrawing(context: context, dark: scheme == .dark, time: time)
                switch style {
                case .desktop: drawing.display()
                case .notebook: drawing.notebook()
                case .pair: drawing.pair()
                case .phone: drawing.phone()
                }
            }
        }
        .aspectRatio(style == .phone ? 106.0 / 218 : 320.0 / 218, contentMode: .fit)
        .scaleEffect(show ? 1 : 0.965)
        .opacity(show ? 1 : 0.64)
        .animation(reduced ? nil : .smooth(duration: 0.32), value: show)
        .onAppear { if reveal { appeared = true } }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}

private struct PortraitDrawing {
    let context: GraphicsContext
    let dark: Bool
    let time: TimeInterval?
    private var rim: Color { Color(hz: dark ? 0xADBED2 : 0x667991) }

    func display() {
        // Brushed metal foot and neck are behind the single, dark bezel.
        let neck = CGRect(x: 130, y: 144, width: 60, height: 59)
        context.fill(Path(neck), with: metal(neck, [0x404D60, 0x7B8DA5, 0xCAD5E2, 0xECF2F8]))
        let stand = CGRect(x: 111, y: 200, width: 98, height: 6)
        context.fill(
            Path(roundedRect: stand, cornerRadius: 2.5),
            with: metal(stand, [0xF7F9FB, 0xB4C2D2, 0x71849B]))
        frame(CGRect(x: 19, y: 10, width: 282, height: 163), radius: 10, inset: 7)
    }

    func notebook() {
        frame(CGRect(x: 29, y: 17, width: 262, height: 173), radius: 12, inset: 6)
        let camera = CGRect(x: 142, y: 20, width: 36, height: 10)
        context.fill(Path(roundedRect: camera, cornerRadius: 4), with: .color(Color(hz: 0x080E18)))
        let bottom = CGRect(x: 5, y: 187, width: 310, height: 13)
        var base = Path()
        base.move(to: CGPoint(x: 5, y: 187))
        base.addLine(to: CGPoint(x: 315, y: 187))
        base.addQuadCurve(to: CGPoint(x: 300, y: 200), control: CGPoint(x: 315, y: 200))
        base.addLine(to: CGPoint(x: 20, y: 200))
        base.addQuadCurve(to: CGPoint(x: 5, y: 187), control: CGPoint(x: 5, y: 200))
        base.closeSubpath()
        context.fill(base, with: metal(bottom, [0xEDF2F9, 0xC3CFDC, 0x9BAABD, 0x617187]))
        context.fill(
            Path(roundedRect: CGRect(x: 133, y: 187, width: 54, height: 4), cornerRadius: 2),
            with: .color(Color(hz: 0x65758B)))
    }

    func pair() {
        var mac = context
        mac.translateBy(x: -8, y: 0)
        mac.scaleBy(x: 0.96, y: 0.96)
        Self(context: mac, dark: dark, time: time).display()
        var handset = context
        handset.translateBy(x: 237, y: 69)
        handset.scaleBy(x: 0.68, y: 0.68)
        Self(context: handset, dark: dark, time: time).phone()
    }

    func phone() {
        frame(CGRect(x: 3, y: 4, width: 100, height: 210), radius: 21, inset: 5)
        context.fill(
            Path(roundedRect: CGRect(x: 38, y: 13, width: 30, height: 8), cornerRadius: 4),
            with: .color(Color(hz: 0x080E18)))
    }

    private func metal(_ rect: CGRect, _ colors: [Int]) -> GraphicsContext.Shading {
        .linearGradient(
            Gradient(colors: colors.map { Color(hz: $0) }),
            startPoint: CGPoint(x: rect.midX, y: rect.minY),
            endPoint: CGPoint(x: rect.midX, y: rect.maxY))
    }

    private func frame(_ rect: CGRect, radius: CGFloat, inset: CGFloat) {
        let bezel = Path(roundedRect: rect, cornerRadius: radius, style: .continuous)
        context.fill(bezel, with: .color(Color(hz: 0x080E18)))
        context.stroke(bezel, with: .color(rim), lineWidth: 1.8)
        let glass = rect.insetBy(dx: inset, dy: inset)
        var screen = context
        screen.clip(to: Path(roundedRect: glass, cornerRadius: radius - inset, style: .continuous))
        screen.translateBy(x: glass.midX, y: glass.minY + glass.height * 0.60)
        let scale = min(glass.height / 150, glass.width / 144)
        screen.scaleBy(x: scale, y: scale)
        Self(context: screen, dark: dark, time: time).wallpaper()
    }

    // Each visible star is fixed to a ring. The whole sky turns together,
    // with the sun as its pole. Water masks the lower half of every orbit.
    private func orbits() {
        let turn = (time ?? 0).truncatingRemainder(dividingBy: 64) * (.pi / 32)
        let ice = Color(hz: 0xE0EDFF)
        for (track, radius) in [54.0, 80, 109, 139].enumerated() {
            var path = Path()
            path.addArc(
                center: .zero, radius: radius, startAngle: .degrees(180), endAngle: .degrees(360),
                clockwise: false)
            context.stroke(path, with: .color(ice.opacity(0.34)), lineWidth: 0.75)

            let count = 4 + 2 * track
            let offset = [0.43, 0.93, 0.20, 0.54][track]
            for index in 0..<count {
                let angle = offset + .pi * 2 * Double(index) / Double(count) + turn
                let point = CGPoint(x: cos(angle) * radius, y: sin(angle) * radius)
                guard point.y < -4 else { continue }
                let altitude = min(1, (-point.y - 4) / 21)
                let leading = index.isMultiple(of: count / 2)
                let r = leading ? 1.9 : 1.15
                let ink = ice.opacity(altitude * (leading ? 1 : 0.79))
                context.fill(
                    Path(ellipseIn: CGRect(x: point.x - r, y: point.y - r, width: r * 2, height: r * 2)),
                    with: .color(ink))
                if leading && track < 3 {
                    var rays = Path()
                    rays.move(to: CGPoint(x: point.x - 3.6, y: point.y))
                    rays.addLine(to: CGPoint(x: point.x + 3.6, y: point.y))
                    rays.move(to: CGPoint(x: point.x, y: point.y - 3.6))
                    rays.addLine(to: CGPoint(x: point.x, y: point.y + 3.6))
                    context.stroke(rays, with: .color(ink), style: .init(lineWidth: 0.95, lineCap: .round))
                }
            }
        }
    }

    private func wallpaper() {
        let sky = CGRect(x: -160, y: -210, width: 320, height: 210)
        context.fill(
            Path(sky),
            with: .linearGradient(
                Gradient(stops: [
                    .init(color: Color(hz: 0x0D1D34), location: 0),
                    .init(color: Color(hz: 0x193461), location: 0.43),
                    .init(color: Color(hz: 0x3F69AB), location: 0.73),
                    .init(color: Color(hz: 0x91B0DB), location: 0.9),
                    .init(color: Color(hz: 0xFFCA96), location: 1),
                ]), startPoint: CGPoint(x: 0, y: -138), endPoint: .zero))
        orbits()
        let sun = CGRect(x: -40, y: -40, width: 80, height: 80)
        context.fill(
            Path(ellipseIn: sun),
            with: .linearGradient(
                Gradient(colors: [Color(hz: 0xFFF3CD), Color(hz: 0xF8C477)]),
                startPoint: CGPoint(x: 0, y: -40), endPoint: .zero))
        let water = CGRect(x: -160, y: 0, width: 320, height: 140)
        context.fill(
            Path(water),
            with: .linearGradient(
                Gradient(colors: [Color(hz: 0x33578C), Color(hz: 0x0D1D34)]),
                startPoint: .zero, endPoint: CGPoint(x: 0, y: 55)))
        // Echo the long horizon and shorter reflections from the app mark.
        for (half, y, weight) in [(145.0, 0.0, 2.0), (47, 9, 3), (24, 18, 3)] {
            var line = Path()
            let tide = y == 0 ? 0 : time.map { sin($0 * 1.65 + y * 0.27) * 4 } ?? 0
            line.move(to: CGPoint(x: -half + tide * 0.55, y: y))
            line.addLine(to: CGPoint(x: half + tide, y: y))
            context.stroke(
                line, with: .color(Color(hz: 0xD5E5FF)), style: .init(lineWidth: weight, lineCap: .round))
        }
    }
}

/// Identity remains prominent on pages where a person is about to act on a Mac.
struct MacIdentity<Detail: View>: View {
    let name: String
    @ViewBuilder var detail: () -> Detail
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        HStack(spacing: 14) {
            if !type.isAccessibilitySize {
                DevicePortrait(mac: name).frame(width: 84)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(name).font(.headline).foregroundStyle(HorizonStyle.text).privacySensitive()
                    .fixedSize(horizontal: false, vertical: true)
                detail()
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}
