#if os(macOS)
    import SwiftUI
    import HorizonKit

    struct HomeOverview: View {
        let devices: [TrustedDevice]
        let available: Set<String>
        let monitoring: Set<String>
        let hosting: DashboardHosting?
        let status: (ServerHealth.Pane) -> Void
        let tasks: (HomeChecksPanel.Page) -> Void
        let remote: () -> Void
        let powerSettings: () -> Void
        private let watch = ServerWatch.shared
        private let energy = PluggedInAwake.shared
        let margin: CGFloat
        let history: ReadingHistory
        private var powerSummary: String {
            if !energy.enabled { return "Keep awake is off" }
            if energy.temporary || energy.away { return energy.summary + " · " + energy.durationLabel }
            return energy.summary
        }
        private var viewers: [TrustedDevice] { devices.filter(\.isViewer) }
        private var data: ServerVitals? { watch.latest?.vitals }
        private func state(_ device: TrustedDevice) -> ServerReadiness.Viewer {
            device.readiness(desktop: available, monitor: monitoring)
        }

        @State private var path = [ServerTopic]()
        private var availability: DeviceAvailability { DeviceAvailability(viewers.map(state)) }
        private var readinessState: ServerReadiness { .summary(viewers.map(state)) }
        private var listening: Bool { readinessState == .desktop || readinessState == .monitor }
        private var savedHosts: [TrustedDevice] { devices.filter { !$0.isViewer } }
        private var viewing: Bool { viewers.isEmpty && !savedHosts.isEmpty }
        private var name: String {
            #if DEBUG && HORIZON_APP_STORE
                if CommandLine.arguments.contains("--store-test") { return "MacBook Pro" }
            #endif
            return LocalDevice.computerName
        }
        private var headline: String {
            if HomeServer.shared.discoveryWarning != nil { return "Trouble reaching this Mac" }
            if HomeServer.shared.monitoringLabel != nil { return "Monitoring active" }
            if availability.mixed { return availability.headline }
            return switch readinessState {
            case .unpaired:
                viewing ? (savedHosts.count == 1 ? savedHosts[0].title : "My Macs") : "Pair your first device"
            case .paused: "Connections paused"
            case .desktop: "Ready to connect"
            case .monitor: "Monitoring enabled"
            case .finishLocally:
                "Finish pairing on \(viewers.first(where: { state($0).state == .finishLocally })?.title ?? "your device")"
            case .review: "Check device access"
            }
        }
        private var instruction: String {
            if let warning = HomeServer.shared.discoveryWarning { return warning }
            if let name = HomeServer.shared.monitoringLabel {
                return "\(name) · Sharing Mac health only. Your screen stays private."
            }
            if availability.mixed { return availability.detail }
            switch readinessState {
            case .unpaired:
                if viewing { return "Connect to a paired Mac or show a code to share this one." }
                return "Show a code here. On your phone, open Horizon on the same Wi-Fi and tap Scan Mac Code."
            case .desktop:
                if let device = viewers.first(where: { state($0).state == .desktop }), viewers.count == 1 {
                    if monitoring.contains(device.peer)
                        && device.key.statusApproval.map(HealthSharing.whileLocked) == true
                    {
                        #if !HORIZON_APP_STORE
                            if device.settings?.control == true && device.symbol != "macbook" {
                                return
                                    "Open Desktop on your phone. If this Mac locks, choose Unlock Mac in Monitor."
                            }
                        #endif
                        return
                            "Monitor works while this Mac is locked. Unlock it to open the desktop."
                    }
                    if device.settings?.usesWorkspace == true {
                        return "Open Desktop on \(device.title). Your phone has its own display."
                    }
                    return
                        "Open Desktop on \(device.title). The display can sleep. Locking the Mac pauses control."
                }
                return "Choose Open Desktop on your paired device. Keep this Mac awake and unlocked."
            case .monitor:
                return "Choose Monitor on your paired device to check Mac health. Your screen stays private."
            case .finishLocally:
                return "On the same Wi-Fi, tap Open Desktop on that device and verify your identity."
            case .paused: return "Resume a device when you want it to connect again."
            case .review: return "Review your saved display and permissions to finish setup."
            }
        }

        private let checks = Watchlist.shared
        private let task = TaskWatch.shared
        private var hasProblems: Bool {
            !checks.missing.isEmpty || task.status?.needsReview == true
        }
        private var priority: OverviewPriority {
            OverviewPriority.first(
                urgent: watch.issues.contains { [.criticalHeat, .highHeat, .battery].contains($0) },
                hasHealthWarning: !watch.issues.isEmpty, task: task.status, failedCheck: !checks.missing.isEmpty)
        }
        private var condition: (headline: String, advice: String, focus: ServerTopic, tone: ReadingTone) {
            if priority == .health, let issue = watch.issues.first {
                return (issue.label, issue.advice, .health, issue == .criticalHeat ? .critical : .caution)
            }
            if priority == .task, let result = task.status {
                let hint = watch.issues.first?.advice ?? result.nextStep(locked: false)
                return (
                    result.impact, hint, .work,
                    result.needsReview ? .caution : result == .finished ? .good : .normal
                )
            }
            if priority == .check, let first = checks.missing.first {
                return ("\(first.name) needs attention", first.status(at: checks.now), .work, .caution)
            }
            if hosting == nil {
                if data?.networkAvailable == false {
                    return ("This Mac is offline", "You can still check its health and apps here.", .network, .caution)
                }
                return (
                    data == nil ? "Checking this Mac…" : "Monitoring this Mac",
                    "Health and app checks run locally. Your screen stays private.", .health, .normal
                )
            }
            return (headline, instruction, .desktop, accessTone)
        }
        private var accessTone: ReadingTone {
            if HomeServer.shared.discoveryWarning != nil { return .caution }
            if availability.mixed && availability.ready < availability.total { return .caution }
            return switch readinessState {
            case .desktop, .monitor: .good
            case .finishLocally, .review: .caution
            case .paused: .paused
            case .unpaired: .normal
            }
        }
        private var page: ServerPage {
            let current = condition
            let measured = watch.latest?.measured
            let health = watch.issues.first?.label ?? (data == nil ? "Checking…" : "No alerts")
            var rows: [ServerLine] = [
                .init(
                    id: .health, title: "Mac health", value: health,
                    tone: measured == nil
                        ? .waiting
                        : watch.issues.isEmpty
                            ? .good : watch.issues.first == .criticalHeat ? .critical : .caution,
                    note: watch.issues.first?.advice
                        ?? (data == nil
                            ? "Waiting for the first reading."
                            : "Thermal state · \(data?.heatLabel ?? "Unknown")"),
                    time: measured, supporting: data.flatMap { ServerLine.utilization($0) }),
                .init(
                    id: .network, title: "Network",
                    value: data?.networkAvailable == false ? "Offline" : watch.latest?.path ?? "Checking…",
                    tone: data?.networkAvailable == false
                        ? .caution : data?.networkAvailable == true ? .good : .unknown,
                    note: "Current traffic across this Mac’s network interfaces.", time: measured,
                    supporting: data.flatMap { ServerLine.traffic($0) }),
                .init(
                    id: .power, title: "Power & startup",
                    value: energy.active ? "Keeping awake" : energy.enabled ? "Waiting for power" : "Normal sleep",
                    tone: energy.active ? .good : .normal, note: powerSummary, time: measured,
                    supporting: data.flatMap { reading in
                        reading.battery.map { "Battery \($0)% · \(reading.powerSourceLabel)" }
                            ?? reading.watts.map { VitalText.measurement($0, "W") }
                    }),
            ]
            let tracking = task.watching || task.status != nil
            if let title = OptionalChecks.heading(hasChecks: !checks.items.isEmpty, tracking: tracking) {
                let showTask = tracking && (checks.missing.isEmpty || task.status?.needsReview == true)
                let updated = showTask ? task.ended : checks.lastCheck
                rows.append(
                    .init(
                        id: .work, title: title, value: showTask ? task.label : checks.headline,
                        tone: hasProblems
                            ? .caution
                            : showTask
                                ? (task.status == .finished ? .good : .normal)
                                : checks.passing == checks.items.count ? .good : .waiting,
                        note: "", time: updated,
                        supporting: updated.map { "Updated " + DashboardText.time($0, relativeTo: .now) }))
            }
            let state =
                current.focus != .desktop
                ? (current.tone == .caution || current.tone == .critical
                    ? "Needs attention" : current.focus == .work ? "Task status" : "This Mac")
                : availability.mixed
                    ? "Device access"
                    : accessTone == .caution ? "Check access" : accessTone == .paused ? "Paused" : "This Mac"
            return ServerPage(
                title: "Overview", headline: current.headline, guidance: current.advice, state: state,
                tone: current.tone, date: measured, rows: rows, focus: current.focus)
        }

        var body: some View {
            if let hosting, devices.isEmpty && !hasProblems && watch.issues.isEmpty {
                welcome(hosting)
            } else {
                overview
            }
        }

        private func welcome(_ hosting: DashboardHosting) -> some View {
            HorizonScroll {
                VStack(spacing: 0) {
                    DevicePortrait(.pair, reveal: true).frame(maxWidth: 296)
                    Text("Pair your first device").font(DashboardText.impact).padding(.top, 24)
                        .accessibilityAddTraits(.isHeader)
                    Text(
                        "Choose Show Code, then tap Scan Mac Code on your iPhone or iPad. Keep both devices on the same Wi‑Fi."
                    )
                    .font(.system(size: 14)).lineSpacing(2).frame(maxWidth: 364)
                    .foregroundStyle(HorizonStyle.secondaryText).padding(.top, 10)
                    Button("Show Code", systemImage: "qrcode", action: hosting.pair)
                        .buttonStyle(HorizonAction()).frame(maxWidth: 224)
                        .accessibilityIdentifier("home.showCode").padding(.top, 24)
                    Button("Connect to another Mac", systemImage: "laptopcomputer", action: hosting.scan)
                        .horizonLink().frame(minHeight: 32).padding(.top, 8)
                    Button("View Mac health", systemImage: "waveform.path.ecg") { status(.status) }.horizonLink()
                        .frame(minHeight: 30)
                    if checks.items.isEmpty {
                        AddAppCheckButton { _ in tasks(.list) }
                    } else {
                        Button("View checks", systemImage: "checklist") { tasks(.list) }.horizonLink()
                            .frame(minHeight: 30)
                    }
                    Label("You decide what to share.", systemImage: "lock")
                        .foregroundStyle(HorizonStyle.secondaryText).font(DashboardText.small).padding(.top, 24)
                }.foregroundStyle(HorizonStyle.text)
                    .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                    .padding(32).frame(maxWidth: .infinity)
            }.defaultScrollAnchor(.center, for: .alignment).scrollBounceBehavior(.basedOnSize)
                .background(HorizonStyle.canvas)
        }

        private var overview: some View {
            ServerOverview(
                page: page, history: history, margin: margin, localMac: name, path: $path
            ) {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 16) { primaryActions }.fixedSize()
                    VStack(alignment: .leading, spacing: 12) { primaryActions }
                }
                if hosting != nil, checks.items.count < HomeCheck.limit {
                    AddAppCheckButton { _ in tasks(.list) }
                }
                if let hosting, let viewer = viewers.first, viewers.count == 1,
                    viewer.canManageBackup || viewer.canChooseWorkspace, let saved = viewer.settings?.display,
                    displayName(saved) == nil,
                    DisplayPicker.preferredDisplay(saved, backup: viewer.key.backupDisplay) == saved
                {
                    Label("Saved display unavailable", systemImage: "exclamationmark.triangle")
                        .foregroundStyle(HorizonStyle.warning)
                    Button(viewer.canManageBackup ? "Backup Display…" : "Use Phone Workspace…") {
                        hosting.configureDisplay(viewer)
                    }
                }
            } details: { topic in
                detail(topic)
            } footer: {
                if listening {
                    HStack {
                        Label("Screen private", systemImage: "lock")
                            .foregroundStyle(HorizonStyle.secondaryText)
                        Spacer()
                        Button("Run in menu bar", systemImage: "menubar.rectangle") { NSApp.hide(nil) }
                            .horizonLink().frame(minHeight: 28)
                    }.font(DashboardText.small)
                }
            }
        }
        @ViewBuilder private var primaryActions: some View {
            overviewActions
            if hosting == nil, checks.items.count < HomeCheck.limit {
                AddAppCheckButton { _ in tasks(.list) }
            }
        }

        @ViewBuilder private var overviewActions: some View {
            if hasProblems || !watch.issues.isEmpty {
                Button(priority == .task ? "View task" : priority == .check ? "Review checks" : "Review health") {
                    if priority == .health { status(.alerts) } else { tasks(priority == .task ? .tasks : .list) }
                }.buttonStyle(.borderedProminent).controlSize(.large)
                if let hosting {
                    if viewers.isEmpty {
                        Button("Show Code", action: hosting.pair).horizonLink()
                    } else if !listening {
                        Button("Review devices", action: remote).horizonLink()
                    }
                }
            } else if let hosting {
                connectionActions(hosting)
            } else {
                Button("View health", systemImage: "waveform.path.ecg") { status(.status) }
                    .buttonStyle(.bordered).controlSize(.large)
            }
        }

        @ViewBuilder private func connectionActions(_ hosting: DashboardHosting) -> some View {
            if viewing {
                Button(savedHosts.count > 1 ? "Choose Mac" : savedHosts[0].healthOnly ? "Monitor" : "Connect") {
                    if savedHosts.count == 1 { hosting.connectHost(savedHosts[0]) } else { remote() }
                }.buttonStyle(.borderedProminent).controlSize(.large)
                Button("Show Code", systemImage: "qrcode", action: hosting.pair).horizonLink()
            } else if viewers.isEmpty {
                Button("Show Code", systemImage: "qrcode", action: hosting.pair)
                    .buttonStyle(.borderedProminent).controlSize(.large).accessibilityIdentifier("home.showCode")
                Button("Connect to another Mac", systemImage: "laptopcomputer", action: hosting.scan)
                    .horizonLink().frame(minHeight: 28).help("Scan Mac Code")
            } else if availability.mixed || !listening {
                Button("Review devices", action: remote).buttonStyle(.borderedProminent).controlSize(.large)
            }
        }

        @ViewBuilder private func detail(_ topic: ServerTopic) -> some View {
            switch topic {
            case .desktop:
                if hosting != nil { Button("Manage devices", action: remote) }
            case .power:
                if let data {
                    if let battery = data.battery {
                        LabeledContent("Battery", value: "\(battery)% · \(data.powerSourceLabel)")
                    }
                    if let watts = data.watts {
                        LabeledContent(
                            "System power", value: watts.formatted(.number.precision(.fractionLength(1))) + " W")
                    }
                }
                Button("Power & startup…", action: powerSettings).controlSize(.large).accessibilityIdentifier(
                    "home.power")
            case .health:
                if let data {
                    HealthOverview(data: data, summaryOnly: true)
                        .frame(maxWidth: 580)
                        .frame(maxWidth: .infinity)
                }
                Button("All health readings", systemImage: "chart.xyaxis.line") { status(.status) }
                    .controlSize(.large)
            case .network:
                if !watch.history.isEmpty {
                    NetworkHistory(points: watch.history, compact: true)
                }
                Button("Network activity") { status(.network) }.controlSize(.large)
            case .work:
                if let result = task.status {
                    VStack(alignment: .leading, spacing: 8) {
                        if let name = task.localName {
                            Text(name).fontWeight(.semibold).privacySensitive()
                        }
                        if let started = task.started {
                            Text("Tracking since " + DashboardText.time(started, relativeTo: .now))
                                .monospacedDigit()
                        }
                        Label(
                            task.sharing ? "Task status included in Monitor" : "Task status only on this Mac",
                            systemImage: task.sharing ? "waveform.path.ecg" : "lock"
                        )
                        .foregroundStyle(HorizonStyle.secondaryText)
                        if priority != .task || !hasProblems {
                            Text(result.nextStep(locked: false))
                            Button("View task") { tasks(.tasks) }.controlSize(.large)
                        }
                    }
                }
                ForEach(checks.items) { item in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(item.name).fontWeight(.semibold)
                        Text(item.status(at: checks.now)).foregroundStyle(HorizonStyle.secondaryText)
                    }
                }
                if !checks.items.isEmpty { Button("Manage checks") { tasks(.list) }.controlSize(.large) }
                if task.status == nil && task.watching {
                    Button("View task") { tasks(.tasks) }.horizonLink().frame(minHeight: 28)
                }
            }
        }
    }

    struct VitalTrend: View {
        let values: [Int?]
        let tint: Color
        var body: some View {
            Canvas { context, size in
                var line = Path()
                var continuing = false
                var fill = Path()
                var first: CGPoint?
                var last: CGPoint?
                func closeSegment() {
                    guard let first, let last else { return }
                    fill.addLine(to: CGPoint(x: last.x, y: size.height))
                    fill.addLine(to: CGPoint(x: first.x, y: size.height))
                    fill.closeSubpath()
                }
                let step = (size.width - 6) / CGFloat(max(10, values.count - 1))
                for (index, reading) in values.enumerated() {
                    guard let reading else {
                        if continuing { closeSegment() }
                        continuing = false
                        first = nil
                        last = nil
                        continue
                    }
                    let x = size.width - 3 - CGFloat(values.count - 1 - index) * step
                    let y = size.height - 3 - (size.height - 6) * CGFloat(min(100, max(0, reading))) / 100
                    let point = CGPoint(x: x, y: y)
                    if continuing {
                        line.addLine(to: point)
                        fill.addLine(to: point)
                    } else {
                        first = point
                        fill.move(to: point)
                        line.move(to: point)
                        context.fill(
                            Path(ellipseIn: CGRect(x: x - 1.5, y: y - 1.5, width: 3, height: 3)),
                            with: .color(tint))
                    }
                    last = point
                    continuing = true
                }
                closeSegment()
                context.fill(
                    fill,
                    with: .linearGradient(
                        Gradient(colors: [tint.opacity(0.33), tint.opacity(0.025)]),
                        startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
                if let last {
                    context.fill(
                        Path(ellipseIn: CGRect(x: last.x - 2.5, y: last.y - 2.5, width: 5, height: 5)),
                        with: .color(tint))
                }
                context.stroke(
                    line, with: .color(tint), style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round)
                )
            }
        }
    }
#endif
