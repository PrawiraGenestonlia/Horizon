#if os(iOS)
    import SwiftUI

    /// Deliberately has no session reference. Practice taps can never reach the Mac.
    struct PracticePad: View {
        @State private var position = CGPoint(x: 0.24, y: 0.6)
        @State private var complete = false
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        var body: some View {
            Section {
                GeometryReader { geo in
                    let goal = CGPoint(x: geo.size.width * 0.76, y: geo.size.height * 0.45)
                    ZStack(alignment: .topLeading) {
                        RoundedRectangle(cornerRadius: 14).fill(HorizonStyle.action.opacity(0.1))
                        Image(systemName: complete ? "checkmark.circle.fill" : "scope")
                            .font(.largeTitle).foregroundStyle(
                                complete ? HorizonStyle.success : HorizonStyle.action
                            )
                            .position(goal)
                        Image(systemName: "cursorarrow").font(.title2.bold())
                            .position(x: position.x * geo.size.width, y: position.y * geo.size.height)
                    }
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 0).onChanged { point in
                            let p = point.location
                            position = CGPoint(
                                x: min(1, max(0, p.x / max(1, geo.size.width))),
                                y: min(1, max(0, p.y / max(1, geo.size.height))))
                            complete = hypot(goal.x - p.x, goal.y - p.y) < 23
                        }
                    )
                    .animation(reduceMotion ? nil : .smooth(duration: 0.18), value: complete)
                    .sensoryFeedback(.success, trigger: complete) { _, new in new }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Practice moving the pointer")
                    .accessibilityValue(complete ? "On target" : "Off target")
                    .accessibilityHint(
                        "Adjust up to reach the target or down to start again. Your Mac is unaffected."
                    )
                    .accessibilityAdjustableAction { direction in
                        switch direction {
                        case .increment:
                            position = CGPoint(x: 0.76, y: 0.45)
                            complete = true
                        case .decrement:
                            position = CGPoint(x: 0.24, y: 0.6)
                            complete = false
                        @unknown default: break
                        }
                    }
                }.frame(height: 110)
            } header: {
                Text(complete ? "On target" : "Practice dragging to the target")
            } footer: {
                Text("Practice here without sending clicks to your Mac.")
            }
        }
    }
#endif
