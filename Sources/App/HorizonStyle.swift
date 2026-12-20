import SwiftUI

/// Shared presentation for the host and viewer. No device or desktop data is
/// used to draw the illustration.
enum HorizonStyle {
    static let blue = Color(red: 0.035, green: 0.412, blue: 0.93)
    static func background(_ dark: Bool) -> Color {
        dark ? Color(hz: 0x191B20) : Color(hz: 0xF8F9FC)
    }
    static func ink(_ dark: Bool) -> Color {
        dark ? Color(hz: 0xF6F9FF) : Color(hz: 0x132239)
    }
    static func accent(_ dark: Bool) -> Color {
        dark ? Color(hz: 0x70C1FF) : Color(hz: 0x095CC7)
    }
}

extension Color {
    init(hz: Int) {
        self.init(
            .sRGB, red: Double((hz >> 16) & 255) / 255, green: Double((hz >> 8) & 255) / 255,
            blue: Double(hz & 255) / 255)
    }
}

/// Animate only new chrome. Removing a live surface must always be immediate.
private struct HorizonEntrance: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var revealed = false
    let delay: Double
    func body(content: Content) -> some View {
        let shown = reduceMotion || revealed
        content
            .opacity(shown ? 1 : 0)
            .offset(y: shown ? 0 : 12)
            .onAppear {
                guard !revealed else { return }
                withAnimation(reduceMotion ? nil : .smooth(duration: 0.36).delay(delay)) { revealed = true }
            }
    }
}

extension View {
    func horizonEntrance(delay: Double = 0) -> some View {
        modifier(HorizonEntrance(delay: delay))
    }
    func horizonGlass(interactive: Bool = false) -> some View {
        modifier(HorizonGlass(interactive: interactive))
    }
}

private struct HorizonGlass: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var solid
    @Environment(\.colorScheme) private var scheme
    let interactive: Bool
    func body(content: Content) -> some View {
        if solid {
            content.background(scheme == .dark ? Color(hz: 0x242931) : .white, in: Capsule())
        } else {
            content.glassEffect(interactive ? .regular.interactive() : .regular, in: .capsule)
        }
    }
}

struct HorizonAction: ButtonStyle {
    var destructive = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        let fill = destructive ? Color(hz: 0xCC2839) : HorizonStyle.blue
        configuration.label.labelStyle(.titleAndIcon)
            .frame(maxWidth: .infinity)
            #if os(iOS)
                .font(.headline).frame(minHeight: 54)
            #else
                .font(.system(size: 15, weight: .semibold))
                .frame(minHeight: 43)
            #endif
            .foregroundStyle(.white)
            .background(
                LinearGradient(
                    colors: destructive
                        ? [Color(hz: 0xEC3A50), fill] : [Color(hz: 0x237AFA), Color(hz: 0x045CDA)],
                    startPoint: .topLeading, endPoint: .bottomTrailing), in: Capsule()
            )
            .overlay { Capsule().strokeBorder(.white.opacity(0.18)) }
            .contentShape(Capsule())
            .shadow(color: fill.opacity(configuration.isPressed ? 0.05 : 0.2), radius: 9, y: 4)
            .brightness(configuration.isPressed ? -0.1 : 0)
            .opacity(enabled ? 1 : 0.5)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.978 : 1)
            .animation(reduceMotion ? nil : .smooth(duration: 0.17), value: configuration.isPressed)
    }
}

struct HorizonSymbol: View {
    let symbol: String
    var color: Color = .blue
    var size: CGFloat = 34
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        Image(systemName: symbol).font(.system(size: size * 0.47, weight: .medium))
            .foregroundStyle(color)
            .frame(width: size, height: size)
            .background(color.opacity(scheme == .dark ? 0.17 : 0.105), in: .rect(cornerRadius: size * 0.31))
            .accessibilityHidden(true)
    }
}

struct HorizonPanel<Content: View>: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var solid
    @ViewBuilder let content: Content
    var body: some View {
        let dark = scheme == .dark
        VStack(spacing: 0) { content }
            .padding(.horizontal, 15)
            .background {
                let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
                if solid {
                    shape.fill(dark ? Color(hz: 0x25282E) : .white)
                } else {
                    shape.fill(.thinMaterial)
                        .overlay { shape.fill((dark ? Color(hz: 0x313B4D) : .white).opacity(dark ? 0.23 : 0.7)) }
                        .shadow(color: .black.opacity(dark ? 0.08 : 0.04), radius: 8, y: 4)
                }
            }
            .overlay {
                RoundedRectangle(cornerRadius: 16).strokeBorder(
                    Color.primary.opacity(contrast == .increased ? 0.32 : 0.079)
                )
                .allowsHitTesting(false)
            }
    }
}

struct HorizonBackdrop: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var settled = false
    var body: some View {
        let dark = scheme == .dark
        ZStack {
            (dark ? Color(hz: 0x0E1424) : Color(hz: 0xEFF3FF))
            RadialGradient(
                colors: [Color(hz: dark ? 0x224575 : 0xBADFFF), .clear],
                center: UnitPoint(x: settled || reduceMotion ? 0.34 : 0.15, y: 0.28), startRadius: 0,
                endRadius: 275)
            RadialGradient(
                colors: [Color(hz: dark ? 0x144E5A : 0xBEF1F1).opacity(0.84), .clear],
                center: UnitPoint(x: 0.91, y: 0.16), startRadius: 0, endRadius: 230)
            RadialGradient(
                colors: [Color(hz: dark ? 0x302453 : 0xDAD7FF).opacity(0.55), .clear],
                center: UnitPoint(x: 0.05, y: 1.02), startRadius: 0, endRadius: 230)
        }.allowsHitTesting(false).accessibilityHidden(true)
            .onAppear {
                // A single gentle change of light, with no idle animation loop.
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.8)) { settled = true }
            }
    }
}

/// A single static, resolution-independent drawing. Both screens look onto
/// the same wave, with a separate crop for the tall screen.
struct PairedDisplays: View {
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        let dark = scheme == .dark
        Canvas { ctx, size in
            let scale = min(size.width / 380, size.height / 240)
            ctx.translateBy(x: (size.width - 380 * scale) / 2, y: (size.height - 240 * scale) / 2)
            ctx.scaleBy(x: scale, y: scale)
            func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ radius: CGFloat) -> Path {
                Path(
                    roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerRadius: radius, style: .continuous)
            }
            func metal(_ shape: Path, _ shades: [Int], _ horizontal: Bool = false) {
                let b = shape.boundingRect
                ctx.fill(
                    shape,
                    with: .linearGradient(
                        Gradient(colors: shades.map { Color(hz: $0) }),
                        startPoint: b.origin,
                        endPoint: CGPoint(
                            x: horizontal ? b.maxX : b.minX,
                            y: horizontal ? b.minY : b.maxY)))
            }
            func wallpaper(_ area: CGRect, radius: CGFloat, phone: Bool) {
                ctx.drawLayer { layer in
                    layer.clip(to: Path(roundedRect: area, cornerRadius: radius, style: .continuous))
                    layer.translateBy(x: area.minX, y: area.minY)
                    layer.scaleBy(x: area.width / 260, y: area.height / 164)
                    let frame = Path(CGRect(x: 0, y: 0, width: 260, height: 164))
                    layer.fill(
                        frame,
                        with: .linearGradient(
                            Gradient(colors: [
                                Color(hz: 0x092271), Color(hz: 0x327CEA), Color(hz: 0x6ADED9),
                            ]), startPoint: .zero, endPoint: CGPoint(x: 205, y: 125)))
                    layer.fill(
                        frame,
                        with: .radialGradient(
                            Gradient(colors: [
                                Color(hz: 0xFFE3A9), Color(hz: 0xFFAE83), Color(hz: 0xEC859E).opacity(0.78),
                                .clear,
                            ]), center: CGPoint(x: phone ? 248 : 214, y: 92), startRadius: 3, endRadius: 125))
                    func wave(
                        _ start: CGFloat, _ end: CGFloat, _ a: CGPoint, _ b: CGPoint,
                        _ shades: [Int], from: CGPoint, to: CGPoint
                    ) {
                        var path = Path()
                        path.move(to: CGPoint(x: -2, y: start))
                        path.addCurve(to: CGPoint(x: 262, y: end), control1: a, control2: b)
                        path.addLine(to: CGPoint(x: 262, y: 170))
                        path.addLine(to: CGPoint(x: -2, y: 170))
                        path.closeSubpath()
                        layer.fill(
                            path,
                            with: .linearGradient(
                                Gradient(colors: shades.map { Color(hz: $0) }),
                                startPoint: from, endPoint: to))
                        layer.stroke(path, with: .color(.white.opacity(0.45)), lineWidth: 0.56)
                    }
                    wave(
                        102, phone ? 27 : 55, CGPoint(x: 88, y: -6), CGPoint(x: 130, y: 158),
                        [0x9DFFF7, 0x2BDBDE, 0x0573E6, 0x153B97], from: CGPoint(x: 65, y: 55),
                        to: CGPoint(x: 126, y: 131))
                    wave(
                        phone ? 75 : 117, phone ? 61 : 29, CGPoint(x: 115, y: 138), CGPoint(x: 172, y: 12),
                        [0xD1FBFF, 0x6AB8FF, 0x4372ED, 0x2923AA], from: CGPoint(x: 132, y: 65),
                        to: CGPoint(x: 172, y: 137))
                    wave(
                        phone ? 145 : 82, 109, CGPoint(x: 88, y: 54), CGPoint(x: 120, y: 191),
                        [0x36FFFF, 0x09B8CC, 0x0D57BF, 0x10135A], from: CGPoint(x: 9, y: 75),
                        to: CGPoint(x: 91, y: 177))
                    wave(
                        154, phone ? 69 : 83, CGPoint(x: 118, y: 187), CGPoint(x: 160, y: 75),
                        [0x7199FF, 0x273DD7, 0x181976, 0x0A1642], from: CGPoint(x: 159, y: 106),
                        to: CGPoint(x: 205, y: 178))
                }
            }
            for ring in 0..<3 {
                let radius = CGFloat(108 + ring * 31)
                let path = Path(
                    ellipseIn: CGRect(x: 187 - radius, y: 119 - radius, width: 2 * radius, height: 2 * radius))
                ctx.stroke(
                    path,
                    with: .linearGradient(
                        Gradient(colors: [.clear, Color(hz: dark ? 0xA6DFFF : 0x4585BF).opacity(0.28), .clear]),
                        startPoint: CGPoint(x: 187, y: -8), endPoint: CGPoint(x: 187, y: 216)), lineWidth: 0.85)
            }
            ctx.drawLayer { layer in
                layer.addFilter(.blur(radius: 8))
                layer.fill(
                    Path(ellipseIn: CGRect(x: 32, y: 200, width: 307, height: 17)),
                    with: .color(Color(hz: 0x041531).opacity(dark ? 0.75 : 0.29)))
            }
            let lid = box(46, 34, 273, 172, 12)
            metal(lid, [0xEDF4FA, 0x919CA5, 0x606A76, 0xDCE4EB, 0x808A99], true)
            ctx.fill(box(47.5, 35.6, 270, 169, 10.5), with: .color(Color(hz: 0x080D14)))
            wallpaper(CGRect(x: 52, y: 40, width: 261, height: 158), radius: 6.5, phone: false)
            ctx.fill(box(167, 39, 31, 7, 3), with: .color(Color(hz: 0x080D14)))
            ctx.fill(
                Path(ellipseIn: CGRect(x: 181.4, y: 41.4, width: 2.2, height: 2.2)),
                with: .color(Color(hz: 0x1E3152)))
            var base = Path()
            base.move(to: CGPoint(x: 19, y: 203))
            base.addLine(to: CGPoint(x: 346, y: 203))
            base.addQuadCurve(to: CGPoint(x: 329, y: 212), control: CGPoint(x: 345, y: 212))
            base.addLine(to: CGPoint(x: 36, y: 212))
            base.addQuadCurve(to: CGPoint(x: 19, y: 203), control: CGPoint(x: 20, y: 212))
            base.closeSubpath()
            metal(base, [0x566471, 0xF2FAFF, 0xA5AEB8, 0xE7EDF4, 0x8794A0, 0xF3F9FF, 0x4B5863], true)
            ctx.fill(
                base,
                with: .linearGradient(
                    Gradient(colors: [.white.opacity(0.38), .clear, .black.opacity(0.7)]),
                    startPoint: CGPoint(x: 0, y: 203), endPoint: CGPoint(x: 0, y: 212)))
            metal(box(157, 203, 51, 3.8, 2), [0x81909E, 0xD1DBE3, 0x788795], true)
            let rim = box(269, 75, 74, 148, 13.5)
            ctx.drawLayer { layer in
                layer.addFilter(.shadow(color: .black.opacity(0.38), radius: 6, x: -4, y: 5))
                layer.fill(rim, with: .color(.black))
            }
            metal(rim, [0xD6DFEC, 0x647483, 0xE1EAFB, 0x576676, 0xE4E6F2])
            ctx.fill(box(270.4, 76.4, 71.2, 145.2, 12.3), with: .color(.black))
            wallpaper(CGRect(x: 273.2, y: 79.2, width: 65.6, height: 139.6), radius: 10, phone: true)
            ctx.fill(box(296, 82, 21, 5.6, 3), with: .color(.black))
            ctx.fill(box(296, 215.3, 21, 1.2, 0.6), with: .color(.white.opacity(0.8)))
        }.aspectRatio(380.0 / 240.0, contentMode: .fit)
            .horizonEntrance()
            .accessibilityHidden(true).allowsHitTesting(false)
    }
}

#if os(macOS)
    struct SharingLayout<Lead: View, Detail: View>: View {
        @ViewBuilder let lead: Lead
        @ViewBuilder let detail: Detail
        @Environment(\.colorScheme) private var scheme
        var body: some View {
            GeometryReader { proxy in
                let wide = proxy.size.width >= 716
                let width = min(428, proxy.size.width * 0.435)
                let layout = wide ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
                ScrollView {
                    layout {
                        lead.frame(maxWidth: .infinity)
                            .padding(.horizontal, 22).padding(.vertical, 28)
                            .frame(width: wide ? width : nil)
                            .frame(minHeight: wide ? proxy.size.height : nil)
                            .background(HorizonBackdrop())
                        if wide { Divider() }
                        detail.padding(.horizontal, wide ? 26 : 22).padding(.vertical, 24)
                            .frame(maxWidth: 545).frame(maxWidth: .infinity)
                    }.frame(maxWidth: .infinity)
                        .background(alignment: .leading) {
                            if wide { HorizonBackdrop().frame(width: width) }
                        }
                }.scrollBounceBehavior(.basedOnSize)
                    .background(
                        LinearGradient(
                            colors: [
                                Color(hz: scheme == .dark ? 0x192536 : 0xECF4FF),
                                HorizonStyle.background(scheme == .dark),
                            ],
                            startPoint: .topTrailing, endPoint: .bottomLeading))
            }
        }
    }

    struct SharingLead<Actions: View>: View {
        let title: String
        let subtitle: String
        @ViewBuilder let actions: Actions
        @Environment(\.colorScheme) private var scheme
        var body: some View {
            VStack(spacing: 0) {
                PairedDisplays().frame(maxWidth: 342)
                Text(title).font(.system(size: 29, weight: .bold)).tracking(-0.65)
                    .foregroundStyle(HorizonStyle.ink(scheme == .dark)).padding(.top, 16)
                Text(subtitle).font(.system(size: 14)).foregroundStyle(.secondary)
                    .lineSpacing(2).fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 7).frame(maxWidth: 268)
                VStack(spacing: 12) { actions }.frame(maxWidth: 234).padding(.top, 23).horizonEntrance(delay: 0.06)
            }.multilineTextAlignment(.center)
        }
    }
#endif
