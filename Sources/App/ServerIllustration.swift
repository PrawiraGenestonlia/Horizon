import SwiftUI

/// Status words carry the meaning. The glyph is redundant for VoiceOver.
struct StatusLight: View {
    let tint: Color
    var size: CGFloat = 8
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.scenePhase) private var phase
    @State private var lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
    var live = true
    var body: some View {
        ZStack {
            if live {
                Image(systemName: "circle").font(.system(size: size + 7, weight: .medium))
                    .foregroundStyle(tint.opacity(0.75))
                    .symbolEffect(
                        .breathe, options: .repeating.speed(0.6),
                        isActive: !reduced && !lowPower && phase == .active)
            }
            Circle().fill(tint).frame(width: size, height: size)
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange)) { _ in
            lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        }
        .frame(width: size + 7, height: size + 7)
        .accessibilityHidden(true)
    }
}

/// A moving crease along the horizon during discovery and verification.
/// It deliberately has no track, percentages or fictitious time estimate.
struct ConnectionSweep: View {
    @Environment(\.layoutDirection) private var direction
    var body: some View {
        HorizonMotion(fps: 30) { time in
            let position = time.map { 0.5 - 0.41 * cos($0 * 2.3) } ?? 0.5
            Canvas { context, size in
                let y = size.height * 0.5
                let x = size.width * position
                var path = Path()
                path.move(to: CGPoint(x: 0, y: y))
                path.addLine(to: CGPoint(x: size.width, y: y))
                context.stroke(path, with: .color(HorizonStyle.rule), lineWidth: 1.6)
                let count = 9
                for index in -count...count {
                    let intensity = pow(1 - Double(abs(index)) / Double(count + 1), 2)
                    let height = 1 + 5 * intensity
                    let point = x + CGFloat(index) * 4
                    guard point > 1 && point < size.width - 1 else { continue }
                    var mark = Path()
                    mark.move(to: CGPoint(x: point, y: y - height))
                    mark.addLine(to: CGPoint(x: point, y: y + height))
                    context.stroke(
                        mark, with: .color(HorizonStyle.action.opacity(0.15 + 0.85 * intensity)),
                        style: .init(lineWidth: 2.3, lineCap: .round))
                }
            }
        }.frame(width: 152, height: 16)
            .scaleEffect(x: direction == .rightToLeft ? -1 : 1, y: 1)
            .accessibilityHidden(true).allowsHitTesting(false)
    }
}

struct ServerIllustration: View {
    var body: some View {
        DevicePortrait(.pair).frame(maxWidth: 180).padding(.vertical, 8)
    }
}
