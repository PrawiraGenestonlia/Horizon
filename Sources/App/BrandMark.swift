import SwiftUI

#if SWIFT_PACKAGE
    import HorizonKit
#endif

/// Keep redraws inside the artwork. The dashboard and its navigation never
/// observe a clock. Paused scenes and accessibility settings use a still frame.
struct HorizonMotion<Content: View>: View {
    var enabled = true
    var fps: Double = 24
    @ViewBuilder let content: (TimeInterval?) -> Content
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var phase
    @State private var lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
    var body: some View {
        let motion = enabled && !reduceMotion && !lowPower
        // Freeze on the current orbit when Face ID or another app takes focus.
        // A shared absolute phase keeps artwork aligned across destinations.
        TimelineView(.animation(minimumInterval: 1 / fps, paused: !motion || phase != .active)) { tick in
            content(motion ? tick.date.timeIntervalSinceReferenceDate : nil)
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange)) { _ in
            lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        }
    }
}

struct BrandMark: View {
    let size: CGFloat
    @Environment(\.colorScheme) private var scheme
    @State private var sunrise = false
    @Environment(\.accessibilityReduceMotion) private var reduced
    var body: some View {
        HorizonMotion(enabled: size >= 32, fps: 20) { time in
            HorizonGlyph(
                rise: sunrise || reduced ? 1 : 0.08,
                water: time.map { sin($0 * 1.65) } ?? 0,
                dark: scheme == .dark, small: size <= 24
            )
            .animation(reduced ? nil : .smooth(duration: 0.46), value: sunrise)
        }.frame(width: size, height: size).accessibilityHidden(true)
            .onAppear { sunrise = true }
    }
    #if os(macOS)
        @MainActor static let menuIcon: NSImage = {
            let image = NSImage(size: NSSize(width: 22, height: 20), flipped: false) { _ in
                guard let context = NSGraphicsContext.current?.cgContext else { return false }
                context.translateBy(x: 1, y: 0)
                context.scaleBy(x: 20.0 / 1024.0, y: 20.0 / 1024.0)
                Brand.draw(context, treatment: .template, tile: false, small: true)
                return true
            }
            image.isTemplate = true
            return image
        }()
    #endif
}

private struct HorizonGlyph: View, Animatable {
    nonisolated var rise: CGFloat
    let water: CGFloat
    let dark, small: Bool
    nonisolated var animatableData: CGFloat {
        get { rise }
        set { rise = newValue }
    }
    var body: some View {
        Canvas { context, bounds in
            context.withCGContext { canvas in
                canvas.translateBy(x: 0, y: bounds.height)
                canvas.scaleBy(x: bounds.width / 1024, y: -bounds.height / 1024)
                Brand.draw(
                    canvas, treatment: dark ? .ink : .paper, tile: false, small: small, rise: rise, water: water)
            }
        }
    }
}

/// The OS launch snapshot stays static. The first app frame carries the
/// mark into the real Home, whose setup starts underneath without delay.
struct HorizonArrival: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.scenePhase) private var phase
    @State private var finished = false
    func body(content: Content) -> some View {
        content.overlay {
            if !finished && !reduced {
                ZStack {
                    HorizonStyle.canvas.ignoresSafeArea()
                    BrandMark(size: 104)
                }
                .transition(.opacity)
                .accessibilityHidden(true)
                .task(id: phase) {
                    guard phase == .active else { return }
                    do { try await Task.sleep(for: .milliseconds(420)) } catch { return }
                    withAnimation(.easeOut(duration: 0.18)) { finished = true }
                }
            }
        }
        .onChange(of: reduced, initial: true) { _, value in if value { finished = true } }
        .onChange(of: phase) { _, value in if value == .background { finished = true } }
    }
}
