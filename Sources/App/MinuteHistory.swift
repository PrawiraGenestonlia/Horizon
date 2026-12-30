import SwiftUI

#if SWIFT_PACKAGE
    import HorizonKit
#endif

enum DashboardText {
    #if os(macOS)
        static let title = Font.system(size: 20, weight: .bold)
        static let impact = Font.system(size: 26, weight: .bold)
        static let section = Font.system(size: 16, weight: .semibold)
        static let small = Font.system(size: 12)
        static let time = Font.system(size: 11)
        static let rowHeight: CGFloat = 60
        static let target: CGFloat = 28
    #else
        static let title = Font.largeTitle.bold()
        static let impact = Font.title.bold()
        static let section = Font.headline
        static let small = Font.subheadline
        static let time = Font.footnote
        static let rowHeight: CGFloat = 64
        static let target: CGFloat = 44
    #endif
    static func time(_ date: Date, relativeTo now: Date, seconds: Bool = false) -> String {
        date.formatted(
            date: Calendar.current.isDate(date, inSameDayAs: now) ? .omitted : .abbreviated,
            time: seconds ? .standard : .shortened)
    }
}

extension HealthMinute {
    var color: Color {
        switch self {
        case .pass: HorizonStyle.success
        case .failed: HorizonStyle.warning
        case .critical: HorizonStyle.bad
        default: HorizonStyle.gap
        }
    }
}
extension MinuteReading {
    func label(at now: Date) -> String {
        let time = DashboardText.time(date, relativeTo: now)
        if mark == .failed && name != "Mac health" { return time + " · " + name }
        return time + " · " + name + " · " + mark.explanation
    }
}

struct MinuteHistory: View {
    let entries: [MinuteReading]
    let now: Date
    @Binding var selected: MinuteReading?
    @State private var showingList = false
    @FocusState private var focused: Bool
    @State private var hoveredMinute: Date?
    @Environment(\.layoutDirection) private var direction
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.dynamicTypeSize) private var type

    private var index: Int? { entries.firstIndex { $0.date == selected?.date } }
    private var current: MinuteReading? { index.map { entries[$0] } ?? selected }
    private var summary: String {
        let failed = entries.filter { $0.mark == .failed }.count
        let critical = entries.filter { $0.mark == .critical }.count
        let missing = entries.filter { ![.failed, .pass, .critical].contains($0.mark) }.count
        return "Last hour. Minutes with warnings, \(failed). Critical, \(critical). Gaps, \(missing)."
    }
    // Preview the minute under the pointer without entering history. A click
    // pins the timestamp, including while new readings shift the hour.
    private var preview: MinuteReading? {
        guard selected == nil, let hoveredMinute else { return nil }
        return entries.first { $0.date == hoveredMinute }
    }
    private var marker: Date? {
        selected?.date ?? preview?.date ?? (focused ? entries.last?.date : nil)
    }
    private func reading(_ x: CGFloat, width: CGFloat) -> MinuteReading? {
        guard width > 0, !entries.isEmpty else { return nil }
        let fraction = min(1, max(0, x / width))
        let slot = min(entries.count - 1, Int(fraction * CGFloat(entries.count)))
        return entries[direction == .rightToLeft ? entries.count - 1 - slot : slot]
    }
    private func scrub(_ x: CGFloat, width: CGFloat) {
        if let next = reading(x, width: width), next.date != selected?.date { selected = next }
    }
    private func move(_ delta: Int) {
        guard !entries.isEmpty else { return }
        let slot = index.map { $0 + delta } ?? (selected == nil ? entries.count - 1 : 0)
        selected = entries[min(entries.count - 1, max(0, slot))]
    }

    var body: some View {
        if !entries.isEmpty || selected != nil {
            VStack(alignment: .leading, spacing: 4) {
                let heading =
                    type.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                    : AnyLayout(HStackLayout(spacing: 8))
                heading {
                    Text("Health over the last hour").font(DashboardText.section).accessibilityAddTraits(.isHeader)
                    if !type.isAccessibilitySize { Spacer() }
                    HStack(spacing: 8) {
                        if selected != nil {
                            Button("Now") {
                                selected = nil
                                focused = false
                            }.frame(
                                minWidth: DashboardText.target, minHeight: DashboardText.target
                            )
                            .accessibilityLabel("Return to live status")
                        }
                        Button {
                            showingList = true
                        } label: {
                            Image(systemName: "list.bullet")
                                .frame(minWidth: DashboardText.target, minHeight: DashboardText.target)
                                .contentShape(Rectangle())
                        }.buttonStyle(.plain).foregroundStyle(HorizonStyle.action)
                            .accessibilityLabel("Browse minutes").help("Browse minutes")
                    }
                }
                if !entries.isEmpty {
                    GeometryReader { proxy in
                        let width = proxy.size.width
                        let pointerDate = marker
                        Canvas { context, size in
                            let pitch = size.width / CGFloat(entries.count)
                            let y = size.height / 2
                            let weight = min(contrast == .increased ? 3.5 : 3, pitch * 0.68)
                            for (i, entry) in entries.enumerated() {
                                let slot = direction == .rightToLeft ? entries.count - 1 - i : i
                                let x = pitch * (CGFloat(slot) + 0.5)
                                let color = entry.mark.color
                                func stroke(_ top: CGFloat, _ bottom: CGFloat) {
                                    var path = Path()
                                    path.move(to: .init(x: x, y: y + top + weight / 2))
                                    path.addLine(to: .init(x: x, y: y + bottom - weight / 2))
                                    context.stroke(
                                        path, with: .color(color), style: .init(lineWidth: weight, lineCap: .round)
                                    )
                                }
                                switch entry.mark {
                                case .pass: stroke(-6, 6)
                                case .failed: stroke(-12, 12)
                                case .critical:
                                    stroke(-13, -3)
                                    stroke(3, 13)
                                default:
                                    context.fill(
                                        Path(
                                            ellipseIn: CGRect(
                                                x: x - weight / 2, y: y - weight / 2, width: weight, height: weight
                                            )), with: .color(color))
                                }
                                if pointerDate == entry.date {
                                    var pointer = Path()
                                    pointer.move(to: .init(x: x - 4, y: y - 21))
                                    pointer.addLine(to: .init(x: x + 4, y: y - 21))
                                    pointer.addLine(to: .init(x: x, y: y - 15))
                                    pointer.closeSubpath()
                                    context.fill(pointer, with: .color(HorizonStyle.action))
                                }
                            }
                        }.contentShape(Rectangle())
                            #if os(iOS)
                                .onTapGesture { point in
                                    focused = true
                                    scrub(point.x, width: width)
                                }
                                .gesture(HorizontalScrub { x in scrub(x, width: width) })
                            #else
                                .overlay {
                                    MinutePointer { x in
                                        hoveredMinute = nil
                                        focused = true
                                        scrub(x, width: width)
                                    }
                                }
                                .onContinuousHover { phase in
                                    switch phase {
                                    case .active(let point):
                                        if selected == nil {
                                            hoveredMinute = reading(point.x, width: width)?.date
                                        }
                                    case .ended: hoveredMinute = nil
                                    }
                                }
                            #endif
                    }
                    .frame(height: 44)
                    .focusable().focused($focused)
                    #if os(macOS)
                        // The minute arrow is also the keyboard focus indicator.
                        .focusEffectDisabled()
                    #endif
                    .onKeyPress(.leftArrow) {
                        move(direction == .rightToLeft ? 1 : -1)
                        return .handled
                    }
                    .onKeyPress(.rightArrow) {
                        move(direction == .rightToLeft ? -1 : 1)
                        return .handled
                    }
                    .onKeyPress(.escape) {
                        selected = nil
                        hoveredMinute = nil
                        focused = false
                        return .handled
                    }
                    .accessibilityElement(children: .ignore).accessibilityLabel(summary)
                    .accessibilityValue(current?.label(at: now) ?? "Live")
                    .accessibilityAdjustableAction { change in move(change == .increment ? 1 : -1) }
                    .accessibilityAction(named: "Return to live status") { selected = nil }
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 16) {
                            Text(entries[0].date, style: .time).fixedSize()
                            Spacer(minLength: 0)
                            Text(entries[entries.count - 1].date, style: .time).fixedSize()
                        }
                        #if os(macOS)
                            .overlay {
                                GeometryReader { proxy in
                                    if proxy.size.width >= 410 {
                                        ForEach([15, 30, 45], id: \.self) { i in
                                            Text(entries[i].date, style: .time)
                                            .position(
                                                x: proxy.size.width * CGFloat(i) / 60, y: proxy.size.height / 2)
                                        }
                                    }
                                }
                            }
                        #endif
                        VStack(alignment: .leading, spacing: 4) {
                            Text(entries[0].date, style: .time)
                            Text(entries[entries.count - 1].date, style: .time)
                        }
                    }.monospacedDigit().foregroundStyle(HorizonStyle.secondaryText).font(DashboardText.time)
                        .accessibilityHidden(true)
                }
                Group {
                    if let current = current ?? preview {
                        Text(current.label(at: now)).monospacedDigit().foregroundStyle(HorizonStyle.text)
                    } else {
                        let last = entries.last(where: { [.failed, .critical].contains($0.mark) })
                        Text(
                            last.map { "Earlier · " + $0.label(at: now) }
                                ?? "Select a minute to review Mac health."
                        )
                        .foregroundStyle(HorizonStyle.secondaryText)
                    }
                }.font(DashboardText.small).fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, minHeight: DashboardText.target, alignment: .leading)
            }
            .sheet(isPresented: $showingList) {
                NavigationStack {
                    List(entries.reversed()) { entry in
                        Button {
                            selected = entry
                            showingList = false
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(entry.date.formatted(date: .abbreviated, time: .shortened)).monospacedDigit()
                                Text(entry.name + " · " + entry.mark.explanation).foregroundStyle(
                                    HorizonStyle.secondaryText)
                            }.frame(maxWidth: .infinity, minHeight: DashboardText.target, alignment: .leading)
                                .contentShape(Rectangle())
                        }.buttonStyle(.plain)
                    }.navigationTitle("Last hour")
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button("Cancel") { showingList = false }.keyboardShortcut(.cancelAction)
                            }
                        }
                }
                #if os(macOS)
                    .frame(width: 420, height: 480)
                #endif
            }
        }
    }
}

#if os(macOS)
    /// The scroll view retains the wheel gesture. Mouse down and drag use the
    /// same coordinate space and select immediately, even in a background window.
    private struct MinutePointer: NSViewRepresentable {
        let select: (CGFloat) -> Void

        final class Track: NSView {
            var select: ((CGFloat) -> Void)?
            override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
            override func mouseDown(with event: NSEvent) {
                select?(convert(event.locationInWindow, from: nil).x)
            }
            override func mouseDragged(with event: NSEvent) { mouseDown(with: event) }
        }

        func makeNSView(context: Context) -> Track { Track() }
        func updateNSView(_ view: Track, context: Context) { view.select = select }
    }
#else
    /// Reject the pan before recognition so scrolling and system Back still win.
    private struct HorizontalScrub: UIGestureRecognizerRepresentable {
        let update: (CGFloat) -> Void
        final class Delegate: NSObject, UIGestureRecognizerDelegate {
            func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
                guard let pan = gesture as? UIPanGestureRecognizer, let window = pan.view?.window else {
                    return false
                }
                let p = pan.location(in: window)
                let v = pan.velocity(in: window)
                return p.x > 32 && p.x < window.bounds.width - 32 && abs(v.x) > abs(v.y) * 1.3
            }
        }
        func makeCoordinator(converter: CoordinateSpaceConverter) -> Delegate { Delegate() }
        func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
            let recognizer = UIPanGestureRecognizer()
            recognizer.delegate = context.coordinator
            return recognizer
        }
        func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
            update(context.converter.location(in: .local).x)
        }
    }
#endif
