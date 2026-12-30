import SwiftUI

#if SWIFT_PACKAGE
    import HorizonKit
#endif

#if os(macOS)
    /// A free-standing row has its own outline. Rows inside one panel share
    /// the outer corners and meet at the separators, with just one text inset.
    struct DashboardRowStyle: ButtonStyle {
        enum Placement {
            case standalone
            case grouped(first: Bool, last: Bool)

            var inset: CGFloat {
                switch self {
                case .standalone: DashboardRowStyle.inset
                case .grouped: 16
                }
            }

            var shape: UnevenRoundedRectangle {
                let top: CGFloat
                let bottom: CGFloat
                switch self {
                case .standalone:
                    top = 8
                    bottom = 8
                case .grouped(let first, let last):
                    top = first ? 12 : 0
                    bottom = last ? 12 : 0
                }
                return UnevenRoundedRectangle(
                    topLeadingRadius: top, bottomLeadingRadius: bottom,
                    bottomTrailingRadius: bottom, topTrailingRadius: top, style: .continuous)
            }
        }

        nonisolated static let inset: CGFloat = 10
        var selected = false
        var placement = Placement.standalone

        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .padding(.horizontal, placement.inset)
                .frame(maxWidth: .infinity, alignment: .leading)
                .modifier(DashboardRowSurface(placement: placement, selected: selected, pressed: configuration.isPressed))
        }
    }

    private struct DashboardRowSurface: ViewModifier {
        let placement: DashboardRowStyle.Placement
        let selected: Bool
        let pressed: Bool
        @Environment(\.accessibilityReduceMotion) private var reduced
        @Environment(\.colorSchemeContrast) private var contrast
        @Environment(\.isEnabled) private var enabled
        @Environment(\.appearsActive) private var active
        @State private var over = false

        func body(content: Content) -> some View {
            let shape = placement.shape
            let hover = enabled && active && over && !selected
            let opacity = enabled && pressed ? 0.11 : hover ? (contrast == .increased ? 0.10 : 0.045) : 0
            content
                .background {
                    shape.fill(selected ? HorizonStyle.selection : .clear)
                        .overlay {
                            // Clear immediately on exit. A fast sweep must never light up two rows.
                            shape.fill(HorizonStyle.text.opacity(opacity))
                                .animation(reduced || pressed || !hover ? nil : .easeOut(duration: 0.09), value: hover)
                        }
                        .allowsHitTesting(false)
                }
                .contentShape(shape)
                .onHover { over = $0 }
                .onChange(of: enabled) { _, enabled in if !enabled { over = false } }
                .onDisappear { over = false }
        }
    }
#endif

extension View {
    func horizonGlass(interactive: Bool = false) -> some View {
        modifier(HorizonGlass(interactive: interactive))
    }
}

private struct HorizonGlass: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var solid
    let interactive: Bool
    func body(content: Content) -> some View {
        if solid {
            content.background(HorizonStyle.panel, in: Capsule())
        } else {
            content.glassEffect(interactive ? .regular.interactive() : .regular, in: .capsule)
        }
    }
}

struct HorizonAction: ButtonStyle {
    var destructive = false
    var secondary = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        let fill =
            destructive ? HorizonStyle.destructive : secondary ? HorizonStyle.panel : HorizonStyle.primaryFill
        let ink = destructive ? Color.white : secondary ? HorizonStyle.text : HorizonStyle.primaryInk
        configuration.label.labelStyle(.titleAndIcon)
            .frame(maxWidth: .infinity)
            #if os(iOS)
                .font(.headline).frame(minHeight: 54)
            #else
                .font(.system(size: 15, weight: .semibold))
                .frame(minHeight: 43)
            #endif
            .foregroundStyle(ink)
            .background(fill, in: Capsule())
            .overlay { Capsule().strokeBorder(secondary ? HorizonStyle.edge.opacity(0.14) : .white.opacity(0.12)) }
            .contentShape(Capsule())
            .brightness(configuration.isPressed ? -0.1 : 0)
            .opacity(enabled ? 1 : 0.5)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.978 : 1)
            .animation(reduceMotion ? nil : .smooth(duration: 0.17), value: configuration.isPressed)
    }
}

struct HorizonSymbol: View {
    let symbol: String
    var color: Color = HorizonStyle.action
    var size: CGFloat = 34
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        Image(systemName: symbol).font(.system(size: size * 0.47, weight: .medium))
            .foregroundStyle(color)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

struct HorizonPanel<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        VStack(spacing: 0) { content }
            .padding(.horizontal, 16)
            .background(HorizonStyle.panel, in: .rect(cornerRadius: 12))
    }
}

struct HorizonBackdrop: View {
    var body: some View { HorizonStyle.canvas.ignoresSafeArea().allowsHitTesting(false) }
}

#if os(macOS)
    struct SharingLayout<Lead: View, Detail: View>: View {
        @ViewBuilder let lead: Lead
        @ViewBuilder let detail: Detail
        var body: some View {
            GeometryReader { proxy in
                let wide = proxy.size.width >= 716
                let width = min(428, proxy.size.width * 0.435)
                let layout = wide ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
                HorizonScroll {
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
                    .background(HorizonStyle.panel)
            }
        }
    }

    struct SharingLead<Actions: View>: View {
        let title: String
        let subtitle: String
        @ViewBuilder let actions: Actions
        var body: some View {
            VStack(spacing: 0) {
                ServerIllustration()
                Text(title).font(DashboardText.impact)
                    .lineLimit(3).minimumScaleFactor(0.72).privacySensitive()
                    .foregroundStyle(HorizonStyle.text).padding(.top, 16)
                Text(subtitle).font(.system(size: 14)).foregroundStyle(.secondary)
                    .lineSpacing(2).fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 7).frame(maxWidth: 268)
                VStack(spacing: 12) { actions }.frame(maxWidth: 234).padding(.top, 23)
            }.multilineTextAlignment(.center)
        }
    }
#endif

/// Keep the reading column independent of the height of the document.
/// Legacy (Always) scrollbars consume space, overlay indicators do not.
/// Place any slack on the trailing edge so controls never re-center.
struct HorizonScroll<Content: View>: View {
    @ViewBuilder var content: () -> Content

    #if os(macOS)
        @State private var style = NSScroller.preferredScrollerStyle

        static func lane(_ style: NSScroller.Style) -> CGFloat {
            style == .legacy ? ceil(NSScroller.scrollerWidth(for: .regular, scrollerStyle: style)) : 0
        }
    #endif

    var body: some View {
        #if os(macOS)
            GeometryReader { bounds in
                ScrollView {
                    content()
                        .frame(width: max(0, bounds.size.width - Self.lane(style)), alignment: .topLeading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(width: bounds.size.width, height: bounds.size.height)
            }
            .onReceive(
                NotificationCenter.default.publisher(for: NSScroller.preferredScrollerStyleDidChangeNotification)
            ) { _ in
                style = NSScroller.preferredScrollerStyle
            }
        #else
            ScrollView { content() }
        #endif
    }
}
