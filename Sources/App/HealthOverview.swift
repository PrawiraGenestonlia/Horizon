import SwiftUI

#if SWIFT_PACKAGE
    import HorizonKit
#endif

struct VitalRowStyle: LabeledContentStyle {
    func makeBody(configuration: Configuration) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                configuration.label.foregroundStyle(HorizonStyle.secondaryText).fixedSize()
                Spacer(minLength: 0)
                configuration.content.fontWeight(.medium).monospacedDigit().fixedSize()
            }
            VStack(alignment: .leading, spacing: 5) {
                configuration.label.foregroundStyle(HorizonStyle.secondaryText)
                configuration.content.fontWeight(.medium).monospacedDigit()
            }.frame(maxWidth: .infinity, alignment: .leading)
        }.accessibilityElement(children: .combine)
    }
}

/// The number is the reading. The half dial makes the relative load legible
/// at menu-bar size. No reading leaves an empty scale with a dash.
struct HorizonMeter: View {
    let value: Int?
    let color: Color
    var compact = false
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.scenePhase) private var phase

    var body: some View {
        let level = Double(max(0, min(100, value ?? 0))) / 100
        LoadDial(level: level, color: value == nil ? nil : color)
            .animation(reduced || phase != .active || value == nil ? nil : .smooth(duration: 0.78), value: level)
            .id(value == nil)
            .aspectRatio(1.88, contentMode: .fit)
            .frame(maxWidth: compact ? 90 : 136)
            .overlay {
                GeometryReader { proxy in
                    Text(VitalText.percent(value))
                        .font(compact ? .headline : .title2.weight(.semibold))
                        .monospacedDigit().foregroundStyle(HorizonStyle.text)
                        .lineLimit(1).minimumScaleFactor(0.5)
                        .frame(
                            width: proxy.size.width * 0.56, height: proxy.size.height * 0.54, alignment: .bottom
                        )
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(value.map { "\($0) percent" } ?? "No reading")
    }
}

private struct LoadDial: View, Animatable {
    nonisolated var level: Double
    let color: Color?
    nonisolated var animatableData: Double {
        get { level }
        set { level = newValue }
    }
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        Canvas { context, size in
            guard size.width > 0, size.height > 0 else { return }
            let stroke: CGFloat = min(7, size.width * 0.055)
            let center = CGPoint(x: size.width / 2, y: size.height - stroke * 0.85)
            let radius = min(center.y, center.x - stroke * 0.85)
            let scale = contrast == .increased ? HorizonStyle.secondaryText : HorizonStyle.rule
            func arc(to fraction: Double, ink: Color) {
                var path = Path()
                path.addArc(
                    center: center, radius: radius, startAngle: .degrees(180),
                    endAngle: .degrees(180 + 180 * fraction), clockwise: false)
                context.stroke(path, with: .color(ink), style: .init(lineWidth: stroke, lineCap: .round))
            }
            arc(to: 1, ink: scale)
            if let color {
                if level > 0 { arc(to: level, ink: color) }
                // A short index travels around the rim. The actual reading
                // stays still and updates immediately, even mid-sweep.
                let angle = Double.pi * level
                let offset = radius - stroke * 0.1
                let x = center.x - cos(angle) * offset
                let y = center.y - sin(angle) * offset
                let tip = CGRect(
                    x: x - stroke * 0.8, y: y - stroke * 0.8,
                    width: stroke * 1.6, height: stroke * 1.6)
                context.fill(Path(ellipseIn: tip), with: .color(color))
                context.fill(
                    Path(ellipseIn: tip.insetBy(dx: stroke * 0.49, dy: stroke * 0.49)),
                    with: .color(HorizonStyle.canvas))
            }
            let steps = size.width >= 94 ? 20 : 12
            for step in 0...steps {
                let angle = Double.pi * Double(step) / Double(steps)
                func point(_ r: CGFloat) -> CGPoint {
                    CGPoint(x: center.x - cos(angle) * r, y: center.y - sin(angle) * r)
                }
                var tick = Path()
                let outer = radius - stroke * 1.25
                tick.move(to: point(outer))
                tick.addLine(to: point(outer - (step % (steps / 4) == 0 ? stroke : stroke * 0.5)))
                context.stroke(tick, with: .color(HorizonStyle.secondaryText.opacity(0.66)), lineWidth: 1)
            }
        }
    }
}

struct HealthOverview: View {
    let data: ServerVitals
    var summaryOnly = false
    var showBattery = true
    var compact = false
    var energyAction: (() -> Void)?
    @Environment(\.dynamicTypeSize) private var type
    private var layout: AnyLayout {
        type.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 10))
    }
    var body: some View {
        VStack(spacing: compact ? 10 : 16) {
            layout {
                gauge(
                    summaryOnly ? "Processor" : "CPU", data.cpu, color: HorizonStyle.cpu,
                    detail: data.cpuC.map { "\($0)°C" })
                if data.gpu != nil || data.gpuC != nil {
                    gauge(
                        summaryOnly ? "Graphics" : "GPU", data.gpu, color: HorizonStyle.gpu,
                        detail: data.gpuC.map { "\($0)°C" })
                }
                gauge("Memory", data.memory, color: HorizonStyle.memory, detail: pressure)
            }
            if !summaryOnly { details }
        }
    }
    var details: some View {
        VStack(spacing: compact ? 6 : 10) {
            LabeledContent {
                Text(data.heatLabel).foregroundStyle(data.heat >= 2 ? HorizonStyle.warning : Color.primary)
            } label: {
                Text("Thermal state")
            }
            if data.fan1 != nil || data.fan2 != nil {
                let fans = [data.fan1, data.fan2].compactMap { $0 }.map { $0.formatted() }.joined(
                    separator: "  ·  ")
                LabeledContent("Fans", value: fans + " rpm")
            }
            if let value = data.watts {
                LabeledContent("System power", value: VitalText.measurement(value, "W"))
            }
            if let energyAction {
                let title = data.battery == nil ? "Energy" : "Battery"
                Button(action: energyAction) {
                    HStack {
                        Text(title).foregroundStyle(HorizonStyle.secondaryText)
                        Spacer(minLength: 4)
                        Text(data.battery.map { "\($0)% · " + data.powerSourceLabel } ?? "App usage")
                            .fontWeight(.medium).monospacedDigit()
                        Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.secondary)
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain).help("See battery health and recent app energy")
            } else if showBattery {
                if let value = data.battery {
                    LabeledContent("Battery", value: "\(value)% · " + data.powerSourceLabel)
                }
                if let health = data.batteryHealth {
                    LabeledContent("Battery health", value: "\(health)%")
                }
                if let mode = data.energyMode {
                    LabeledContent("Energy mode", value: mode.rawValue)
                }
            }
            if let value = data.adapterWatts {
                LabeledContent("Adapter input", value: VitalText.measurement(value, "W"))
            }
            if let value = data.adapterRatingWatts {
                LabeledContent("Adapter rating", value: "\(value.formatted()) W")
            }
            if let value = data.batteryMilliamps {
                LabeledContent("Battery current", value: "\(value.formatted()) mA")
            }
            if let value = data.volts {
                LabeledContent("Battery voltage", value: VitalText.measurement(value, "V"))
            }
        }.labeledContentStyle(VitalRowStyle())
    }
    private var pressure: String? {
        switch data.pressure {
        case 1: "Normal"
        case 2: "Elevated"
        case 4: "Critical"
        default: nil
        }
    }
    @ViewBuilder private func gauge(_ title: String, _ value: Int?, color: Color, detail: String?) -> some View {
        if type.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline)
                Text(VitalText.percent(value)).monospacedDigit()
                if let detail {
                    Text(detail).font(.subheadline).foregroundStyle(HorizonStyle.secondaryText).monospacedDigit()
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityElement(children: .combine)
        } else {
            VStack(spacing: compact ? 3 : 6) {
                HorizonMeter(value: value, color: color, compact: compact)
                    .padding(.vertical, 4)
                Text(title).font(.subheadline.bold())
                Text(detail ?? " ").font(.caption).foregroundStyle(HorizonStyle.secondaryText).monospacedDigit()
            }.frame(maxWidth: .infinity)
                .accessibilityElement(children: .combine)
        }
    }
}

struct AdditionalTemperatures: View {
    let data: ServerVitals
    var body: some View {
        if data.ssdC != nil || data.palmC != nil || data.batteryC != nil || data.wifiC != nil {
            Divider()
            DisclosureGroup("More temperatures") {
                VStack(spacing: 8) {
                    sensor("Storage", data.ssdC)
                    sensor("Battery", data.batteryC)
                    sensor("Palm rest", data.palmC)
                    sensor("Wi-Fi", data.wifiC)
                }.labeledContentStyle(VitalRowStyle()).padding(.top, 8)
            }
        }
    }

    @ViewBuilder private func sensor(_ title: String, _ value: Int?) -> some View {
        if let value { LabeledContent(title, value: "\(value)°C") }
    }

}

struct NetworkHistory: View {
    @Environment(\.dynamicTypeSize) private var type
    let points: [ServerVitals]
    var compact = false
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if type.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 12) {
                    LabeledContent("Upload", value: VitalText.speed(points.last?.upload))
                    LabeledContent("Download", value: VitalText.speed(points.last?.download))
                }.labeledContentStyle(VitalRowStyle())
            } else {
                HStack {
                    rate(true, points.last?.upload)
                    Spacer()
                    rate(false, points.last?.download)
                }
            }
            // Show the live rates immediately. A single reading has no trend.
            if points.lazy.filter({ $0.upload != nil || $0.download != nil }).prefix(2).count == 2 {
                ChartBars(up: points.map { $0.upload }, down: points.map { $0.download }).frame(
                    height: compact ? 45 : 94
                )
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Network activity")
                .accessibilityValue(
                    "Current upload \(VitalText.speed(points.last?.upload)), download \(VitalText.speed(points.last?.download)). Peak upload \(VitalText.speed(points.compactMap(\.upload).max())), download \(VitalText.speed(points.compactMap(\.download).max()))."
                )
            }
            if !compact {
                Text(
                    "Peak  ↑ \(VitalText.speed(points.compactMap(\.upload).max()))   ↓ \(VitalText.speed(points.compactMap(\.download).max()))"
                )
                .font(.caption).foregroundStyle(HorizonStyle.secondaryText).monospacedDigit()
            }
        }
    }
    private func rate(_ up: Bool, _ value: Int?) -> some View {
        VStack(alignment: up ? .leading : .trailing, spacing: 4) {
            Label(up ? "Upload" : "Download", systemImage: up ? "arrow.up.circle.fill" : "arrow.down.circle.fill")
                .font(.callout).foregroundStyle(up ? HorizonStyle.upload : HorizonStyle.download)
            Text(VitalText.speed(value)).font(.title3.bold()).monospacedDigit().minimumScaleFactor(0.7).lineLimit(
                1)
        }.accessibilityElement(children: .combine)
    }
    private struct ChartBars: View {
        let up, down: [Int?]
        @Environment(\.accessibilityReduceMotion) private var reduced
        @State private var visible = false
        var body: some View {
            TrafficPlot(up: up, down: down, scale: visible || reduced ? 1 : 0.1)
                .animation(reduced ? nil : .smooth(duration: 0.4), value: visible)
                .onAppear { visible = true }
        }
    }

    private struct TrafficPlot: View, Animatable {
        let up, down: [Int?]
        nonisolated var scale: CGFloat
        nonisolated var animatableData: CGFloat {
            get { scale }
            set { scale = newValue }
        }
        var body: some View {
            Canvas { context, size in
                let peak = CGFloat(max(1, (up + down).compactMap { $0 }.max() ?? 0))
                let mid = size.height / 2
                let width = size.width / CGFloat(max(48, up.count))
                context.fill(
                    Path(CGRect(x: 0, y: mid - 0.5, width: size.width, height: 1)),
                    with: .color(.secondary.opacity(0.35)))
                for i in up.indices {
                    let x = size.width - CGFloat(up.count - i) * width
                    if let value = up[i], value > 0 {
                        let h = max(1, CGFloat(value) / peak * (mid - 2) * scale)
                        context.fill(
                            Path(CGRect(x: x, y: mid - h - 1, width: max(1, width - 1), height: h)),
                            with: .color(HorizonStyle.upload))
                    }
                    if let value = down[i], value > 0 {
                        let h = max(1, CGFloat(value) / peak * (mid - 2) * scale)
                        context.fill(
                            Path(CGRect(x: x, y: mid + 1, width: max(1, width - 1), height: h)),
                            with: .color(HorizonStyle.download))
                    }
                }
            }
        }
    }
}
#if os(iOS)
    struct MobileHealth: View {
        let session: PrivateSession
        @Environment(\.scenePhase) private var phase
        var legacyActions = false
        @State private var samples = [ServerVitals]()
        @State private var unavailable = false
        @State private var measured: Date?
        @State private var refresh = 0
        var body: some View {
            HorizonScroll {
                if unavailable {
                    ContentUnavailableView(
                        "Health unavailable", systemImage: "waveform.path.ecg",
                        description: Text(
                            "Reconnect with Face ID or Touch ID. For health checks, allow Monitor this Mac in Devices → Device Settings → Health & power on your Mac."
                        ))
                    Button("Try Again", systemImage: "arrow.clockwise") { refresh += 1 }.buttonStyle(.bordered)
                } else if let last = samples.last {
                    VStack(alignment: .leading, spacing: 18) {
                        if let measured {
                            TimelineView(.periodic(from: .now, by: 3)) { clock in
                                HStack {
                                    Label(
                                        clock.date.timeIntervalSince(measured) > 10 ? "Update delayed" : "Live",
                                        systemImage: "waveform.path.ecg"
                                    ).font(.headline)
                                    Spacer()
                                    Text(measured, format: .dateTime.hour().minute().second()).monospacedDigit()
                                    Button("Refresh", systemImage: "arrow.clockwise") { refresh += 1 }.labelStyle(
                                        .iconOnly
                                    ).frame(minWidth: 44, minHeight: 44)
                                }
                            }
                        }
                        StatusAdvice(sample: last)
                        HealthOverview(data: last)
                        Divider()
                        Text("Mac network").font(.headline)
                        NetworkHistory(points: samples)
                        Text("Wi-Fi and Ethernet totals while this view is open. Alerts appear on the Mac.").font(
                            .footnote
                        ).foregroundStyle(HorizonStyle.secondaryText)
                    }.padding(20)
                } else {
                    ProgressView("Reading Mac health…").padding()
                }
            }.navigationTitle("Mac Health").navigationBarTitleDisplayMode(.inline)
                .task(id: "\(phase)-\(refresh)") {
                    guard phase == .active else {
                        samples = []
                        return
                    }
                    while !Task.isCancelled {
                        // Older Macs supplied readings as part of their Apps page.
                        // Keep that path exclusive to the original Mac Actions viewer.
                        guard session.hasMacActions && (legacyActions || session.hasMacHealth) else {
                            unavailable = true
                            samples = []
                            return
                        }
                        let reply = await session.macActions(legacyActions ? .apps : .health)
                        let summary = reply?.result == .ready ? reply?.health : nil
                        guard !Task.isCancelled else { return }
                        guard session.hasMacActions, let summary else {
                            unavailable = true
                            samples = []
                            if legacyActions { return }
                            // Health sharing can be enabled while this sheet is open.
                            try? await Task.sleep(for: .seconds(3))
                            continue
                        }
                        unavailable = false
                        measured = Date()
                        samples.append(summary)
                        if samples.count > 120 { samples.removeFirst() }
                        try? await Task.sleep(for: .seconds(3))
                    }
                }
        }
    }
#endif

struct StatusAdvice: View {
    let sample: ServerVitals
    var includeTask = true
    var body: some View {
        if includeTask, let task = sample.task {
            Label(task.label, systemImage: "checklist").font(.headline)
        }
        ForEach(sample.warnings, id: \.self) { warning in
            Label(warning, systemImage: "exclamationmark.triangle.fill").foregroundStyle(HorizonStyle.warning)
                .font(.callout)
        }
        if let active = sample.keepAwake {
            Label(
                active ? "Idle sleep paused" : "Idle sleep allowed",
                systemImage: active ? "powerplug.fill" : "moon"
            )
            .foregroundStyle(HorizonStyle.secondaryText)
        }
    }
}

struct StatusResult {
    let sample: ServerVitals?
    let permissionNeeded: Bool
    var live = false
    var interrupted = false
    var received = Date()
    var observedAt: ContinuousClock.Instant?
    var discovery: DiscoveryStep?

    var unavailableTitle: String {
        if permissionNeeded { return "Enable Monitor on your Mac" }
        if interrupted { return "Monitoring ended" }
        return discovery?.foundMac == true ? "Mac found. No connection opened." : "Can’t reach your Mac"
    }
}

private struct ChecksSummary: View {
    let counts: CheckCounts
    private var title: String {
        if counts.failed > 0 {
            return counts.failed == 1 ? "1 check needs attention" : "\(counts.failed) checks need attention"
        }
        if counts.pending > 0 { return "Checks in progress" }
        if counts.apps == 0 { return counts.services == 1 ? "Service available" : "Services available" }
        if counts.services == 0 { return counts.apps == 1 ? "App open" : "Apps open" }
        return "Apps and services available"
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            Label(
                title,
                systemImage: counts.failed > 0
                    ? "exclamationmark.triangle.fill" : counts.pending > 0 ? "clock" : "checkmark.circle.fill"
            )
            .foregroundStyle(
                counts.failed > 0 ? HorizonStyle.warning
                    : counts.pending > 0 ? HorizonStyle.secondaryText : HorizonStyle.success)
            .font(.headline)
            if counts.apps > 0 {
                LabeledContent("Apps open", value: "\(counts.running) of \(counts.apps)")
            }
            if counts.services > 0 {
                LabeledContent(
                    "Services accepting connections", value: "\(counts.responding) of \(counts.services)")
            }
            if counts.pending > 0 {
                Text("\(counts.pending) still pending.").font(.footnote).foregroundStyle(
                    HorizonStyle.secondaryText)
            }
            if counts.failed > 0 {
                Text("On the Mac, open Health and choose Checks.").font(.footnote).foregroundStyle(
                    HorizonStyle.secondaryText)
            }
        }.monospacedDigit().padding(16)
            .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 20))
    }
}

private struct CheckUpdates: View {
    let items: [SharedCheck]
    let work: WorkUpdates
    var body: some View {
        HorizonPanel {
            VStack(alignment: .leading, spacing: 12) {
                Text("Shared checks").font(.headline).accessibilityAddTraits(.isHeader)
                ForEach(items) { item in
                    Divider()
                    VStack(alignment: .leading, spacing: 4) {
                        Label(
                            item.label,
                            systemImage: item.state == .available
                                ? "checkmark.circle.fill"
                                : item.state == .checking ? "clock" : "exclamationmark.triangle.fill"
                        )
                        .font(.headline).foregroundStyle(
                            item.state == .missing ? HorizonStyle.warning : Color.primary)
                        Text(item.condition).font(.subheadline)
                        if let event = work.recovery(for: item) {
                            Label("Passed again at \(event.date, format: .dateTime.hour().minute().second())",
                                  systemImage: "checkmark.circle")
                                .font(.footnote).foregroundStyle(HorizonStyle.success).monospacedDigit()
                        }
                        if let since = work.firstMiss(item) {
                            Text("First seen in Monitor \(since, format: .dateTime.hour().minute().second())")
                                .font(.footnote).foregroundStyle(HorizonStyle.secondaryText).monospacedDigit()
                        }
                        if item.state != .available {
                            if let date = item.lastGood {
                                Text("Last passed \(date, format: .dateTime.month().day().hour().minute())")
                                    .foregroundStyle(HorizonStyle.secondaryText).font(.footnote)
                            } else {
                                Text("No passing result since launch").font(.footnote).foregroundStyle(
                                    HorizonStyle.secondaryText)
                            }
                        }
                    }.accessibilityElement(children: .combine)
                }
            }.padding(.vertical, 12)
        }
    }
}

/// Keep the chosen tab across transport recovery. No samples, dialogs,
/// keyboard input or pending actions carry into the next connection.
@MainActor final class MonitorPosition {
    nonisolated init() {}
    var section = MonitorSection.home
}
enum MonitorSection: Hashable { case home, health, activity, session }

struct MonitorView: View {
    let result: StatusResult
    let mac: String
    var position: MonitorPosition?
    var fallback = false
    var route = ""
    var historyID: String?
    var unlockSession: PrivateSession?
    var unlockPair: PairSecret?
    var openAfterUnlock: ((DesktopApproval?) -> Void)?
    @State private var showUnlock = false
    var canOpenDesktop = true
    private var displayRetry: Bool {
        result.live && canOpenDesktop && result.sample?.offersDisplayRetry == true
    }
    private var canAttemptDesktop: Bool {
        displayRetry || (canOpenDesktop && result.sample?.desktopHold == nil
            && (!result.live || result.sample?.desktopLocked != nil))
    }
    #if os(iOS)
        private var canObserveUnlock: Bool {
            MacUnlockHandoff.canObserve(
                live: result.live, permitted: canOpenDesktop && unlockSession != nil && unlockPair?.isStored == true,
                hasSample: result.sample != nil, hold: result.sample?.desktopHold)
        }
    #endif
    let connect: () -> Void
    let refresh: () -> Void
    let done: () -> Void
    @Environment(\.scenePhase) private var phase
    @State private var points = [ServerVitals]()
    @State private var alerts = MonitorAlerts()
    @State private var notices = [String]()
    @State private var noticeCount = 0
    private var accent: Color { HorizonStyle.action }
    @State private var expired: ContinuousClock.Instant?
    private var delayed: Bool {
        guard result.live, let stamp = result.observedAt else { return false }
        return stamp == expired || !MonitorEvidence.isLive(age: .now - stamp)
    }
    private var isCurrent: Bool { phase == .active && result.sample != nil && !delayed }

    @State private var hour = ReadingHistory()
    @State private var changes = MonitorTimeline()
    @State private var work = WorkUpdates()
    @State private var recovered = 0
    @State private var section = MonitorSection.home
    @State private var hasPresented = false
    @State private var path = [ServerTopic]()
    @State private var minute: MinuteReading?
    @State private var confirmEnd = false
    @Environment(\.dynamicTypeSize) private var monitorType

    var body: some View {
        // Keep the same tab, scroll position and unlock sheet while Face ID
        // temporarily resigns active. The privacy cover hides the content.
        Group {
            if phase != .active && !hasPresented {
                HorizonStyle.canvas.ignoresSafeArea()
            } else if result.sample == nil {
                NavigationStack {
                    unavailable.navigationTitle("Monitor").toolbar { doneButton }
                }
            } else if let sample = result.sample {
                GeometryReader { proxy in
                    let margin: CGFloat = proxy.size.width < 375 ? 16 : 20
                    #if os(iOS)
                        // One selection drives either the iPad detail column or
                        // the compact navigation path, never both at once.
                        let wide = proxy.size.width >= 840 && monitorType <= .xxLarge
                        TabView(selection: $section) {
                            Tab("Home", systemImage: "house", value: MonitorSection.home) {
                                // Each tab owns one stable navigation controller, even
                                // when UIKit builds its app-switcher snapshot.
                                NavigationStack(path: wide ? .constant([ServerTopic]()) : $path) {
                                    overview(sample, margin: margin, wide: wide)
                                }
                            }.badge(result.live && section != .home ? sample.attention.count : 0)
                            Tab("Health", systemImage: "waveform.path.ecg", value: MonitorSection.health) {
                                NavigationStack {
                                    health(sample, margin: margin).navigationTitle("Health")
                                }
                            }
                            Tab("Activity", systemImage: "clock.arrow.circlepath", value: MonitorSection.activity)
                            {
                                NavigationStack {
                                    activity(sample, margin: margin).navigationTitle("Activity")
                                }
                            }
                            Tab(
                                "Session", systemImage: "rectangle.connected.to.line.below",
                                value: MonitorSection.session
                            ) {
                                NavigationStack {
                                    sessionView(margin: margin).navigationTitle("Session")
                                }
                            }
                        }.tint(HorizonStyle.action)
                            .onAppear {
                                if result.live, let position { section = position.section }
                            }
                            .onChange(of: section) { _, selected in
                                if result.live { position?.section = selected }
                            }
                    #else
                        overview(sample, margin: 32)
                    #endif
                }
            }
        }.background(HorizonStyle.canvas)
            .onChange(of: phase, initial: true) { _, newPhase in
                if newPhase == .active { hasPresented = true }
            }
            .task(id: result.observedAt) {
                guard result.live, let stamp = result.observedAt else { return }
                do { try await Task.sleep(until: stamp + .seconds(10), clock: .continuous) }
                catch { return }
                guard !Task.isCancelled else { return }
                expired = stamp
            }
            .disabled(delayed)
            .accessibilityHidden(phase != .active || delayed)
            .overlay {
                if phase != .active {
                    #if os(iOS)
                        SessionPrivacyCover()
                    #else
                        ContentUnavailableView(
                            "Monitor hidden", systemImage: "lock",
                            description: Text("Return to the app to see Mac health.")
                        )
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(HorizonStyle.canvas)
                    #endif
                } else if delayed {
                    ContentUnavailableView {
                        Label("Waiting for your Mac", systemImage: "clock")
                    } description: {
                        Text("Last reading \(result.received.formatted(date: .abbreviated, time: .standard)). Monitoring will resume when a new reading arrives.")
                    } actions: {
                        Button("End Monitoring", action: done).buttonStyle(.bordered)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(HorizonStyle.canvas)
                }
            }
            .onChange(of: result.received, initial: true) { _, _ in
                guard let sample = result.sample else {
                    points.removeAll()
                    alerts = MonitorAlerts()
                    hour = ReadingHistory()
                    changes = MonitorTimeline()
                    work = WorkUpdates()
                    path = []
                    minute = nil
                    section = .home
                    notices.removeAll()
                    return
                }
                if result.live && phase == .active {
                    // The headline and the work detail handle routine changes.
                    // Only urgent thermal or power warnings should interrupt the owner.
                    let urgent = sample.warningKinds.filter(\.urgent).map(\.message)
                    let fresh = alerts.update(sample).filter { urgent.contains($0) }
                    if !fresh.isEmpty {
                        notices = fresh
                        noticeCount += 1
                    } else {
                        notices.removeAll { !sample.attention.contains($0) }
                    }
                }
                if result.live {
                    if phase == .active && points.last?.task != sample.task && sample.task?.needsReview == true
                        && !points.isEmpty && section != .home
                    {
                        noticeCount += 1
                        if let task = sample.task { AccessibilityNotification.Announcement(task.impact).post() }
                    }
                    let events = work.observe(sample, at: result.received)
                    if events.contains(where: \.recovered), phase == .active {
                        recovered += 1
                        if let last = work.latestRecovery {
                            AccessibilityNotification.Announcement(last.label + " passed its latest check.").post()
                        }
                    }
                    hour.record(
                        result.received, critical: sample.heat == 3, warning: sample.warningKinds.first?.title)
                    changes.observe(sample, at: result.received, newSession: points.isEmpty, liveDetails: true)
                }
                points.append(sample)
                if points.count > 60 { points.removeFirst(points.count - 60) }
            }
            #if os(iOS)
                .sheet(isPresented: $showUnlock) {
                    if let unlockSession, let historyID, let unlockPair, let openAfterUnlock {
                        MacUnlockSheet(mac: mac, session: unlockSession, tag: historyID, pair: unlockPair) {
                            approval in
                            // The sheet sees a fresh reading before the dashboard can redraw.
                            // Use that same session for the handoff, never an earlier row.
                            let latest = unlockSession.reading
                            guard MacUnlockHandoff.canOpen(
                                observing: canObserveUnlock && showUnlock, active: isCurrent,
                                samePair: unlockSession.pairedWith(unlockPair),
                                live: latest?.live == true && unlockSession.checkingStatus,
                                locked: latest?.sample.desktopLocked, held: latest?.sample.desktopHold != nil,
                                received: latest?.observedAt)
                            else { return false }
                            showUnlock = false
                            openAfterUnlock(approval)
                            return true
                        }
                    }
                }
                .onChange(of: canObserveUnlock) {
                    // A transient unknown lock state pauses confirmation, not the sheet.
                    if !canObserveUnlock { showUnlock = false }
                }
                .onChange(of: unlockSession.map(ObjectIdentifier.init)) { showUnlock = false }
            #endif
            .sensoryFeedback(.warning, trigger: noticeCount)
            .sensoryFeedback(.success, trigger: recovered)
            .alert(
                "Your Mac needs attention",
                isPresented: Binding(
                    get: { isCurrent && !notices.isEmpty },
                    set: { if !$0 { notices.removeAll() } }
                )
            ) {
                Button("Keep Monitoring", role: .cancel) {}
                #if os(iOS)
                    if let sample = result.sample {
                        let page = page(for: sample)
                        Button(page.focus == .health ? "Review health" : "Review checks") {
                            if isCurrent, let current = result.sample { review(self.page(for: current).focus) }
                        }
                    }
                #else
                    if canAttemptDesktop && result.sample?.desktopLocked != true { desktopButton }
                #endif
            } message: {
                Text(notices.joined(separator: "\n\n"))
            }
            .task(id: result.live) {
                guard !result.live else { return }
                do {
                    try await Task.sleep(for: .seconds(60))
                    done()
                } catch {}
            }
    }

    #if os(iOS)
        private func sessionView(margin: CGFloat) -> some View {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    MacIdentity(name: mac) {
                        HStack(spacing: 6) {
                            if result.live { StatusLight(tint: HorizonStyle.success, size: 7) }
                            Text(result.live ? "Monitoring" : "Last reading").font(.subheadline)
                        }
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Your screen is private").font(.title2.bold())
                            .accessibilityAddTraits(.isHeader)
                        Text(
                            result.live
                                ? "Switch apps or lock this device. Your session can wait up to five minutes."
                                : "This reading won’t update until you reconnect."
                        )
                        .foregroundStyle(HorizonStyle.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                    }
                    VStack(alignment: .leading, spacing: 16) {
                        Divider()
                        if !route.isEmpty || fallback {
                            LabeledContent {
                                Text(route.isEmpty ? "Encrypted fallback" : route).privacySensitive()
                            } label: {
                                Label("Connection", systemImage: "lock.shield")
                            }
                            .labeledContentStyle(VitalRowStyle())
                            Divider()
                        }
                        LabeledContent {
                            Text(result.received, format: .dateTime.hour().minute().second()).monospacedDigit()
                        } label: {
                            Label("Last reading", systemImage: "clock")
                        }
                        .labeledContentStyle(VitalRowStyle())
                        Divider()
                    }
                    if result.live {
                        Button(role: .destructive) {
                            confirmEnd = true
                        } label: {
                            Label("End monitoring…", systemImage: "stop.circle")
                                .frame(maxWidth: .infinity, minHeight: 34)
                        }
                        .buttonStyle(.bordered).tint(HorizonStyle.bad)
                        .confirmationDialog("End monitoring?", isPresented: $confirmEnd, titleVisibility: .visible)
                        {
                            Button("End monitoring", role: .destructive, action: done)
                            Button("Cancel", role: .cancel) {}
                        } message: {
                            Text("Live updates from \(mac) will stop. Your Mac will stay paired.")
                        }
                    } else {
                        Button("Close Monitor", action: done).buttonStyle(.bordered).controlSize(.large)
                    }
                }.frame(maxWidth: 580, alignment: .leading)
                    .padding(.horizontal, margin).padding(.vertical, 24)
                    .frame(maxWidth: .infinity)
            }.background(HorizonStyle.canvas)
        }
    #endif

    @ToolbarContentBuilder private var doneButton: some ToolbarContent {
        ToolbarItem(placement: .confirmationAction) {
            Button("Done", action: done).accessibilityHint("Closes Monitor.")
        }
    }

    private var monitorClose: (() -> Void)? {
        #if os(iOS)
            nil
        #else
            done
        #endif
    }

    private var canRequestUnlock: Bool {
        #if os(iOS)
            canObserveUnlock && result.sample?.desktopLocked == true && unlockSession?.macUnlockMode != nil
                && historyID != nil && openAfterUnlock != nil
        #else
            false
        #endif
    }

    private func page(for sample: ServerVitals) -> ServerPage {
        ServerPage.monitor(
            sample, at: result.received, live: result.live, canOpenDesktop: canAttemptDesktop,
            canRequestUnlock: canRequestUnlock)
    }

    private func review(_ topic: ServerTopic) {
        guard let sample = result.sample, page(for: sample).rows.contains(where: { $0.id == topic }) else {
            return
        }
        minute = nil
        if topic == .health {
            section = .health
        } else {
            section = .home
            path = [topic]
        }
    }

    private var healthDestination: (() -> Void)? {
        #if os(iOS)
            return { review(.health) }
        #else
            return nil
        #endif
    }

    private var desktopButton: some View {
        Button(displayRetry ? "Try waking display" : "Open Desktop", systemImage: "display") {
            guard isCurrent, canAttemptDesktop, result.sample?.desktopLocked != true else { return }
            connect()
        }.accessibilityHint("Opens a separate session with a new biometric check.")
    }

    private var refreshButton: some View {
        Button("Refresh", systemImage: "arrow.clockwise", action: refresh)
            .buttonStyle(.borderedProminent).accessibilityHint("Requests a new biometric check.")
    }

    #if os(iOS)
        @ViewBuilder private func phoneActions(_ page: ServerPage, desktop: Bool, needsReview: Bool) -> some View {
            let prompt =
                page.focus == .work && result.sample?.task == .waiting
                && result.live && (desktop || canRequestUnlock)
            if !result.live {
                refreshButton.foregroundStyle(HorizonStyle.primaryInk)
            } else if needsReview && !prompt {
                Button(
                    page.focus == .work
                        ? (result.sample?.task?.needsReview == true ? "View task" : "View checks")
                        : "Review health"
                ) { review(page.focus) }
                .buttonStyle(.borderedProminent).foregroundStyle(HorizonStyle.primaryInk)
            }
            if canRequestUnlock {
                let unlock = Button("Unlock Mac…", systemImage: "lock.open") {
                    if isCurrent && canRequestUnlock { showUnlock = true }
                }.accessibilityHint("Verify with Face ID or Touch ID. Enter your Mac password if it isn’t saved.")
                if needsReview && !prompt {
                    unlock.buttonStyle(.bordered)
                } else {
                    unlock.buttonStyle(.borderedProminent).foregroundStyle(HorizonStyle.primaryInk)
                }
            } else if desktop {
                if !result.live || (needsReview && !prompt) {
                    desktopButton.buttonStyle(.bordered)
                } else {
                    desktopButton.buttonStyle(.borderedProminent).foregroundStyle(HorizonStyle.primaryInk)
                }
            }
        }
    #endif

    @ViewBuilder private func overview(_ sample: ServerVitals, margin: CGFloat, wide: Bool = false) -> some View {
        let page = page(for: sample)
        ServerOverview(
            page: page, history: hour, margin: margin, close: monitorClose, hostName: mac,
            path: $path, openHealth: healthDestination, wide: wide
        ) {
            let desktop = canAttemptDesktop && sample.desktopLocked != true
            if result.live && canOpenDesktop, sample.desktopHold == nil, let backup = sample.desktopBackup {
                Label(
                    backup == .builtIn
                        ? "Your monitor is offline. The built-in display is ready as a backup."
                        : "Your monitor is offline. Phone Workspace is ready as a backup.",
                    systemImage: backup == .builtIn ? "laptopcomputer" : "iphone"
                )
                .font(DashboardText.small).foregroundStyle(HorizonStyle.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
            }
            if let hold = sample.desktopHold, result.live && canOpenDesktop,
                !page.explainsDisplay
            {
                VStack(alignment: .leading, spacing: 4) {
                    Label(hold.title, systemImage: "exclamationmark.triangle")
                        .font(.headline)
                    Text(displayRetry
                        ? "Trying again may light up the screen at home. Desktop opens only on an approved display. If it’s unplugged, reconnect it."
                        : hold == .display && canRequestUnlock ? ServerPage.missingUnlockDisplay : hold.action)
                        .foregroundStyle(HorizonStyle.secondaryText)
                }
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityElement(children: .combine)
            }
            let reviewing = wide && page.inspectedTopic(path.last) == page.focus
            let needsReview = !reviewing && (page.tone == .caution || page.tone == .critical)
            if !result.live {
                Text("Closes after a minute. Refresh for a new reading.")
                    .font(DashboardText.small).foregroundStyle(HorizonStyle.secondaryText)
            }
            #if os(iOS)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 12) { phoneActions(page, desktop: desktop, needsReview: needsReview) }
                        .fixedSize(horizontal: true, vertical: false)
                    VStack(alignment: .leading, spacing: 12) {
                        phoneActions(page, desktop: desktop, needsReview: needsReview)
                    }
                }.controlSize(.large).tint(HorizonStyle.action)
            #else
                if !result.live {
                    refreshButton.controlSize(.large)
                }
                if desktop {
                    if !result.live {
                        desktopButton.buttonStyle(.bordered).controlSize(.large)
                    } else {
                        desktopButton.buttonStyle(.borderedProminent).controlSize(.large)
                    }
                }
            #endif
            if result.live, let update = work.latestRecovery,
                sample.details?.contains(where: {
                    $0.id == update.label && $0.kind == update.kind && $0.state == .available
                }) == true
            {
                Label {
                    Text("\(update.label) passed again at \(update.date, format: .dateTime.hour().minute().second())")
                        .monospacedDigit().fixedSize(horizontal: false, vertical: true).privacySensitive()
                } icon: {
                    Image(systemName: "checkmark.circle").foregroundStyle(HorizonStyle.success)
                }.font(DashboardText.small)
            }
            if sample.desktopLocked == true && page.headline != "Your Mac is locked" {
                Label("Desktop locked", systemImage: "lock").font(DashboardText.small)
            }
        } details: { topic in
            switch topic {
            case .health:
                HealthOverview(data: sample, showBattery: sample.battery == nil, compact: false)
                AdditionalTemperatures(data: sample)
                if !sample.warnings.isEmpty { StatusAdvice(sample: sample, includeTask: false) }
            case .power:
                if sample.battery != nil {
                    BatterySummary(data: sample, levels: points.map(\.battery))
                } else if let watts = sample.watts {
                    LabeledContent(
                        "System power", value: watts.formatted(.number.precision(.fractionLength(1))) + " W")
                }
            case .network:
                NetworkHistory(points: points.isEmpty ? [sample] : points, compact: true)
            case .work:
                if let task = sample.task {
                    VStack(alignment: .leading, spacing: 4) {
                        if page.rows.first(where: { $0.id == .work })?.value != task.label {
                            Text(task.label).font(.headline)
                        }
                        Text(task.nextStep(locked: sample.desktopLocked == true))
                        if result.live, work.task == task, let since = work.taskObserved {
                            Text("First seen in Monitor at \(since, format: .dateTime.hour().minute().second())")
                                .monospacedDigit().font(DashboardText.small).foregroundStyle(
                                    HorizonStyle.secondaryText)
                        }
                    }
                }
                if result.live && !wide {
                    if sample.desktopLocked == false && canAttemptDesktop {
                        desktopButton.buttonStyle(.bordered).controlSize(.large)
                    } else if canRequestUnlock {
                        Button("Unlock Mac…", systemImage: "lock.open") {
                            if isCurrent && canRequestUnlock { showUnlock = true }
                        }.buttonStyle(.bordered).controlSize(.large)
                    }
                }
                #if os(iOS)
                    if result.live, sample.task?.canRemind == true, let historyID {
                        if let session = unlockSession, TaskAlerts.production != nil,
                            let offer = session.currentTaskAlert {
                            FollowThisTask(session: session, offer: offer).id(offer.id)
                        }
                        RemindAboutWork(id: historyID)
                    }
                #endif
                if let items = sample.details { CheckUpdates(items: items, work: work) }
                if let counts = sample.checks, counts.valid { ChecksSummary(counts: counts) }
            case .desktop: EmptyView()
            }
        } footer: {
            #if os(macOS)
                VStack(alignment: .leading, spacing: 8) {
                    if !route.isEmpty {
                        Label(route, systemImage: "lock.shield")
                    } else if fallback {
                        Label("Encrypted fallback", systemImage: "lock.shield")
                    }
                }.font(DashboardText.small).foregroundStyle(HorizonStyle.secondaryText)
            #endif
        }
    }

    private func health(_ sample: ServerVitals, margin: CGFloat) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                MacIdentity(name: mac) {
                    let label =
                        sample.warningKinds.first?.title
                        ?? (result.live ? "No current alerts" : "No alerts in this reading")
                    ReadingLabel(
                        text: label,
                        tone: sample.heat == 3 ? .critical : sample.warnings.isEmpty ? .good : .caution)
                    Text(
                        (result.live ? "Updated " : "Snapshot ")
                            + DashboardText.time(result.received, relativeTo: .now, seconds: true)
                    )
                    .monospacedDigit().font(.footnote).foregroundStyle(HorizonStyle.secondaryText)
                }
                if !sample.warnings.isEmpty { StatusAdvice(sample: sample, includeTask: false) }
                let entries = hour.completed(at: result.received)
                if result.live && !entries.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        MinuteHistory(entries: entries, now: result.received, selected: $minute)
                        Text("This session only. Dots mark missing or partial readings.")
                            .font(.footnote).foregroundStyle(HorizonStyle.secondaryText)
                    }
                }
                HealthOverview(data: sample, showBattery: sample.battery == nil)
                AdditionalTemperatures(data: sample)
                if sample.battery != nil {
                    Divider()
                    BatterySummary(data: sample, levels: points.map(\.battery), compact: true)
                }
                Divider()
                VStack(alignment: .leading, spacing: 12) {
                    Text("Network activity").font(.headline).accessibilityAddTraits(.isHeader)
                    NetworkHistory(points: points.isEmpty ? [sample] : points, compact: true)
                }
            }.frame(maxWidth: 580, alignment: .leading).padding(.horizontal, margin).padding(.vertical, 24)
                .frame(maxWidth: .infinity)
        }.background(HorizonStyle.canvas).privacySensitive()
    }

    private func activity(_ sample: ServerVitals, margin: CGFloat) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                MacIdentity(name: mac) {
                    Text(result.live ? "This session" : "Activity needs live monitoring.")
                        .font(DashboardText.small).foregroundStyle(HorizonStyle.secondaryText)
                }
                if result.live {
                    #if os(iOS)
                        let comparison = historyID.flatMap {
                            MonitorHistory.read($0).compare(with: sample, at: result.received)
                        }
                        if let comparison {
                            CheckInComparison(reading: comparison)
                            Divider()
                        }
                    #else
                        let comparison: MonitorTimeline.Comparison? = nil
                    #endif
                    if changes.events.isEmpty && comparison == nil {
                        ContentUnavailableView(
                            "No recent activity", systemImage: "clock.badge.checkmark",
                            description: Text("New alerts and recoveries will appear here.")
                        )
                        .frame(maxWidth: .infinity, minHeight: 200)
                    }
                    ForEach(changes.events) { change in
                        let destination: ServerTopic = change.showsWork ? .work : .health
                        if page(for: sample).rows.contains(where: { $0.id == destination }) {
                            Button {
                                review(destination)
                            } label: {
                                HStack(spacing: 12) {
                                    event(change)
                                    Spacer(minLength: 8)
                                    Image(systemName: "chevron.forward").font(.footnote).foregroundStyle(
                                        HorizonStyle.secondaryText)
                                }.frame(minHeight: 48).contentShape(Rectangle())
                            }.buttonStyle(.plain)
                                .accessibilityHint(
                                    destination == .work
                                        ? "Show current checks" : "Show current Mac health")
                        } else {
                            event(change)
                        }
                        Divider()
                    }
                    #if os(iOS)
                        if let historyID { TimelineDisclosure(id: historyID, received: result.received) }
                    #endif
                }
            }.frame(maxWidth: 580, alignment: .leading).padding(.horizontal, margin).padding(.vertical, 24)
                .frame(maxWidth: .infinity)
        }.background(HorizonStyle.canvas).privacySensitive()
    }

    private func event(_ change: MonitorTimeline.Change) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            ReadingLabel(
                text: change.title,
                tone: change.liveWarning == .criticalHeat ? .critical : change.needsReview ? .caution : .normal)
            ForEach(change.liveChecks, id: \.self) { update in
                Text(update).font(.subheadline).privacySensitive()
            }
            Text(DashboardText.time(change.at, relativeTo: .now, seconds: true)).font(.footnote)
                .foregroundStyle(HorizonStyle.secondaryText).monospacedDigit()
        }.multilineTextAlignment(.leading).accessibilityElement(children: .combine)
    }

    private var unavailable: some View {
        ScrollView {
            VStack(spacing: 16) {
                HorizonSymbol(
                    symbol: result.permissionNeeded ? "lock.shield" : "waveform.path.ecg", color: accent, size: 56)
                Text(result.unavailableTitle)
                    .font(.title2.bold())
                Text(
                    result.permissionNeeded
                        ? "On your Mac, choose Devices → Device Settings → Health & power. Turn on Monitor this Mac and save."
                        : result.discovery?.timeoutMessage
                            ?? "Keep your Mac awake with Horizon open. Check monitoring access in Devices → Device Settings."
                )
                .foregroundStyle(HorizonStyle.secondaryText).fixedSize(horizontal: false, vertical: true)
                if !result.permissionNeeded && !result.interrupted {
                    Text(
                        fallback
                            ? "Encrypted fallback couldn’t finish. Your pairing is saved."
                            : "Your pairing is saved. No desktop was opened."
                    ).font(.footnote).foregroundStyle(HorizonStyle.secondaryText)
                }
                Button("Try Monitor Again", action: refresh).buttonStyle(HorizonAction())
                Text("Your screen stays private.").font(.footnote).foregroundStyle(HorizonStyle.secondaryText)
            }.multilineTextAlignment(.center).frame(maxWidth: 370).padding(25).frame(maxWidth: .infinity)
        }.scrollBounceBehavior(.basedOnSize)
    }
}
