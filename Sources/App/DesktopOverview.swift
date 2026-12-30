#if os(iOS)
    import SwiftUI

    /// A position indicator, never a second copy of the shared screen.
    struct DesktopOverview: View {
        let region: CGRect
        let aspect: CGFloat
        let move: (CGPoint) -> Void

        var body: some View {
            let width = min(118, max(64, 82 * aspect))
            let height = min(100, max(44, width / aspect))
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 7).fill(.black.opacity(0.7))
                RoundedRectangle(cornerRadius: 4)
                    .fill(HorizonStyle.pointer.opacity(0.22))
                    .overlay { RoundedRectangle(cornerRadius: 4).strokeBorder(HorizonStyle.pointer, lineWidth: 2) }
                    .frame(width: width * region.width, height: height * region.height)
                    .offset(x: width * region.minX, y: height * region.minY)
            }
            .frame(width: width, height: height)
            .overlay { RoundedRectangle(cornerRadius: 7).strokeBorder(.white.opacity(0.6)) }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0).onChanged { drag in
                    move(CGPoint(x: drag.location.x / width, y: drag.location.y / height))
                }
            )
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Desktop overview")
            .accessibilityValue(
                "Center at \(Int(region.midX * 100)) percent across, \(Int(region.midY * 100)) percent down"
            )
            .accessibilityHint("Choose an action to move to a corner or the center.")
            .accessibilityAction(named: "Top left") { move(.zero) }
            .accessibilityAction(named: "Top right") { move(CGPoint(x: 1, y: 0)) }
            .accessibilityAction(named: "Bottom left") { move(CGPoint(x: 0, y: 1)) }
            .accessibilityAction(named: "Bottom right") { move(CGPoint(x: 1, y: 1)) }
            .accessibilityAction(named: "Center") { move(CGPoint(x: 0.5, y: 0.5)) }
        }
    }
#endif
