#if os(macOS)
    import SwiftUI
    import HorizonKit

    /// The auxiliary window is independent of the sharing view and its connection task.
    /// Dashboard navigation has its own selection, even when both windows are visible.
    @MainActor @Observable final class HealthNavigation {
        static let window = HealthNavigation(.status)
        var pane: ServerHealth.Pane
        init(_ pane: ServerHealth.Pane) { self.pane = pane }

        static func show(_ target: ServerHealth.Pane, using openWindow: OpenWindowAction) {
            window.pane = target
            NSApp.unhide(nil)
            NSApp.activate()
            openWindow(id: "server-health")
        }
    }

    struct ServerHealth: View {
        enum Pane: String, CaseIterable {
            case status = "Overview"
            case network = "Network"
            case tasks = "Checks"
            case history = "Trends"
            case alerts = "Alerts"
        }
        @State private var navigation: HealthNavigation
        @State private var hardware = false
        @State private var showEnergy = false
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @State private var window = 6
        let embedded: Bool
        private let managedChecks: HomeChecksPanel?
        private let separateChecks: Bool

        // The full dashboard manages sharing. Local windows can still add
        // an app check without changing a paired device's grants.
        init(dashboard: HealthNavigation, checks: HomeChecksPanel) {
            _navigation = State(initialValue: dashboard)
            embedded = true
            managedChecks = checks
            separateChecks = false
        }

        init(pane: Pane = .status, embedded: Bool = false, separateChecks: Bool = false) {
            _navigation = State(initialValue: embedded ? HealthNavigation(pane) : HealthNavigation.window)
            self.embedded = embedded
            managedChecks = nil
            self.separateChecks = separateChecks
        }
        private let watch = ServerWatch.shared
        var body: some View {
            @Bindable var navigation = navigation
            let pane = navigation.pane
            let flagged = Watchlist.shared.missing.count + (TaskWatch.shared.status?.needsReview == true ? 1 : 0)
            let showCheckWarning = flagged > 0 && watch.issues.isEmpty && !separateChecks
            let checkMessage = flagged == 1 ? "1 check needs attention" : "\(flagged) checks need attention"
            VStack(spacing: 16) {
                HStack(spacing: 12) {
                    Text(embedded ? "Health" : "Mac Health").font(DashboardText.title)
                        .accessibilityAddTraits(.isHeader)
                    Spacer()
                    let warning = !watch.issues.isEmpty || showCheckWarning
                    let icon =
                        warning
                        ? "exclamationmark.triangle.fill"
                        : watch.latest == nil ? "clock" : "checkmark.circle"
                    Label(showCheckWarning ? checkMessage : watch.status, systemImage: icon)
                        .font(.callout.weight(.medium))
                        .foregroundStyle(warning ? HorizonStyle.warning : HorizonStyle.secondaryText)
                        .lineLimit(2)
                }
                Picker("Section", selection: $navigation.pane) {
                    ForEach(Pane.allCases.filter { !separateChecks || $0 != .tasks }, id: \.self) {
                        Text($0 == .tasks && flagged > 0 ? "Checks (\(flagged))" : $0.rawValue).tag($0)
                    }
                }.pickerStyle(.segmented).labelsHidden()
                if pane == .tasks, let managedChecks {
                    ScrollViewReader { proxy in
                        HorizonScroll {
                            managedChecks.padding(.vertical, 8).padding(.horizontal, 4)
                        }
                        .task(id: managedChecks.focusedCheck) {
                            guard let id = managedChecks.focusedCheck else { return }
                            await Task.yield()
                            if !Task.isCancelled { proxy.scrollTo(id, anchor: .center) }
                        }
                    }
                } else {
                    HorizonScroll {
                        VStack(alignment: .leading, spacing: 14) {
                            if pane == .tasks {
                                WorkStatus()
                            } else if pane == .history {
                                HistoryView()
                            } else if pane == .alerts {
                                AlertSettings()
                            } else if let reading = watch.latest {
                                if pane == .status {
                                    overview(reading)
                                } else {
                                    HealthBlock("Wi-Fi and Ethernet") {
                                        Picker("Network history", selection: $window) {
                                            ForEach([1, 3, 6], id: \.self) { Text("\($0) min").tag($0) }
                                        }.pickerStyle(.segmented)
                                        let samples = Array(watch.history.suffix(window * 20))
                                        NetworkHistory(points: samples)
                                        Text("\(samples.count) samples · About 3 seconds apart")
                                            .font(.caption).foregroundStyle(HorizonStyle.secondaryText)
                                        Text("Peaks include all apps on this Mac for the selected period.")
                                            .font(.callout).foregroundStyle(HorizonStyle.secondaryText)
                                    }
                                    Divider()
                                    NetworkDetails()
                                }
                            } else {
                                ProgressView("Collecting first sample…")
                            }
                        }.frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 4).padding(.vertical, 8)
                    }.id(pane)
                }
            }.labeledContentStyle(VitalRowStyle()).padding(embedded ? 0 : 20).frame(
                minWidth: embedded ? 0 : 440, idealWidth: embedded ? nil : 510,
                minHeight: embedded ? 0 : 480, idealHeight: embedded ? nil : 690,
                maxHeight: .infinity, alignment: .top
            )
            .onAppear { watch.start() }
            .privacySensitive()
        }

        @ViewBuilder private func overview(_ r: ServerReading) -> some View {
            let data = r.vitals
            if let issue = watch.issues.first {
                Button {
                    navigation.pane = .alerts
                } label: {
                    Label(issue.advice, systemImage: "exclamationmark.triangle.fill").foregroundStyle(
                        HorizonStyle.warning)
                }.buttonStyle(.plain)
            }
            Group {
                VStack(alignment: .leading, spacing: 2) {
                    HealthOverview(data: data, summaryOnly: true).padding(.vertical, 8)
                    Divider().padding(.vertical, 6)
                    Button {
                        withAnimation(reduceMotion ? nil : .smooth(duration: 0.2)) { showEnergy.toggle() }
                    } label: {
                        healthRow(
                            data.battery == nil ? "Energy" : "Battery",
                            symbol: data.battery == nil ? "bolt" : "battery.100percent",
                            summary: data.battery.map { "\($0)% · " + data.powerSourceLabel }
                                ?? data.watts.map { VitalText.measurement($0, "W") } ?? "App activity",
                            disclosure: showEnergy)
                    }.buttonStyle(DashboardRowStyle()).help("Show battery health and recent app energy")
                        .accessibilityValue(showEnergy ? "Expanded" : "Collapsed")
                    if showEnergy {
                        MacEnergyPanel(reading: r).padding(.horizontal, 4).padding(.vertical, 8)
                        Divider()
                    }
                    if let free = r.freeDisk, let total = r.totalDisk {
                        healthRow(
                            "Storage", symbol: "internaldrive", summary: format(free) + " free of " + format(total)
                        )
                    }
                    healthRow("Temperature", symbol: "thermometer.medium", summary: data.heatLabel)
                    Button {
                        navigation.pane = .network
                    } label: {
                        healthRow("Network", symbol: "network", summary: r.path ?? "Checking…", disclosure: false)
                    }.buttonStyle(DashboardRowStyle())
                    if !separateChecks {
                        if Watchlist.shared.items.isEmpty {
                            AddAppCheckButton(placement: .row)
                        } else {
                            Button {
                                navigation.pane = .tasks
                            } label: {
                                healthRow(
                                    "Checks", symbol: "checklist", summary: Watchlist.shared.headline,
                                    disclosure: false)
                            }.buttonStyle(DashboardRowStyle())
                        }
                    }
                }
            }
            Divider()
            DisclosureGroup("Hardware details", isExpanded: $hardware) {
                detailBlocks(r).padding(.top, 8)
            }.font(.body.weight(.medium)).padding(.horizontal, DashboardRowStyle.inset)
        }
        private func healthRow(_ title: String, symbol: String, summary: String, disclosure: Bool? = nil)
            -> some View
        {
            HStack(spacing: 10) {
                Image(systemName: symbol).foregroundStyle(HorizonStyle.secondaryText)
                    .frame(width: 20).accessibilityHidden(true)
                Text(title).foregroundStyle(HorizonStyle.text)
                Spacer(minLength: 2)
                Text(summary).fontWeight(.medium).monospacedDigit().foregroundStyle(HorizonStyle.secondaryText)
                    .multilineTextAlignment(.trailing).fixedSize(horizontal: false, vertical: true)
                Image(systemName: "chevron.right").font(.caption.bold()).frame(width: 10)
                    .foregroundStyle(HorizonStyle.secondaryText).rotationEffect(
                        .degrees(disclosure == true ? 90 : 0)
                    )
                    .opacity(disclosure == nil ? 0 : 1).accessibilityHidden(true)
            }.frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
                .padding(.horizontal, disclosure == nil ? DashboardRowStyle.inset : 0)
                .contentShape(Rectangle()).accessibilityElement(children: .combine)
        }
        @ViewBuilder private func detailBlocks(_ r: ServerReading) -> some View {
            let data = r.vitals
            HealthBlock("System") {
                HealthOverview(data: data).details
                LabeledContent("Monitoring started") {
                    Text(watch.started, format: .dateTime.month().day().hour().minute())
                }
                if let gap = watch.lastGap {
                    LabeledContent("Last gap in readings") {
                        Text(gap.start..<gap.end, format: .interval.month().day().hour().minute().second())
                    }
                }
                if !Watchlist.shared.items.isEmpty {
                    LabeledContent("Saved checks", value: Watchlist.shared.headline)
                }
                if let used = r.memoryUsed, let total = r.totalMemory {
                    LabeledContent("Memory in use", value: ram(used) + " of " + ram(total))
                }
            }
            let rows: [(String, Int?)] = [
                ("CPU", data.cpuC), ("Graphics", data.gpuC), ("Battery", data.batteryC), ("SSD", data.ssdC),
                ("Palm rest", data.palmC), ("Wi-Fi", data.wifiC),
            ]
            if rows.contains(where: { $0.1 != nil }) {
                Divider()
                HealthBlock("Temperature") {
                    ForEach(rows.indices, id: \.self) { index in
                        if let temp = rows[index].1 {
                            HStack {
                                Text(rows[index].0).frame(width: 84, alignment: .leading)
                                ProgressView(value: Double(temp), total: 125).tint(HorizonStyle.temperature)
                                    .animation(reduceMotion ? nil : .smooth(duration: 0.64), value: temp)
                                    .accessibilityHidden(true)
                                Text("\(temp)°C").monospacedDigit().frame(width: 58, alignment: .trailing)
                            }
                        }
                    }
                    if let peak = data.fanPercent { LabeledContent("Fastest fan", value: "\(peak)% of maximum") }
                    Text(
                        "Available sensors vary by Mac. CPU and graphics show the hottest sampled sensor in each group. Heat alerts use macOS thermal pressure."
                    ).font(.callout).foregroundStyle(.secondary)
                }
            }
        }
        private func ram(_ n: Int64) -> String {
            (Double(n) / 1_073_741_824).formatted(.number.precision(.fractionLength(0...1))) + " GiB"
        }
        private func format(_ n: Int64) -> String {
            ByteCountFormatter.string(fromByteCount: n, countStyle: .file)
        }
    }

    /// Never offer launch, restart or sharing changes in the status window.
    struct WorkStatus: View {
        private let task = TaskWatch.shared
        private let checks = Watchlist.shared
        @State private var removing: HomeCheck?

        var body: some View {
            HStack {
                Text(checks.items.isEmpty ? "App checks" : checks.headline)
                    .font(DashboardText.section).accessibilityAddTraits(.isHeader)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                AddAppCheckButton(placement: .prominent)
            }
            if checks.items.isEmpty {
                Text("Choose an app to see whether it’s running on this Mac.")
                    .foregroundStyle(HorizonStyle.secondaryText)
            } else {
                checkList
            }
            if task.watching || task.status != nil {
                Divider()
                HealthBlock("One-time task") {
                    let warning = task.status?.needsReview == true
                    Label(task.label, systemImage: warning ? "exclamationmark.triangle.fill" : "terminal")
                        .font(.title3.weight(.semibold)).foregroundStyle(warning ? HorizonStyle.warning : .primary)
                    TaskLabel().foregroundStyle(.secondary)
                    if task.status == .waiting {
                        Text("Open the original window on this Mac to continue.").font(.callout)
                    }
                }
            }
        }

        private var checkList: some View {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(checks.items) { item in
                    if item.id != checks.items.first?.id { Divider().padding(.leading, 30) }
                    let state = item.current(at: checks.now)
                    HStack(spacing: 10) {
                        Image(systemName: item.symbol).frame(width: 20).foregroundStyle(.secondary)
                        Text(item.name).lineLimit(2).truncationMode(.middle)
                        Spacer(minLength: 4)
                        Text(item.status(at: checks.now))
                            .foregroundStyle(state == .missing ? HorizonStyle.warning : .secondary).fixedSize()
                        if item.isApp {
                            Menu {
                                Button("Remove Check…", role: .destructive) { removing = item }
                            } label: {
                                Image(systemName: "ellipsis.circle").frame(width: 28, height: 28)
                            }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                                .accessibilityLabel("Options for \(item.name)")
                        }
                    }.frame(minHeight: 32)
                    if state == .missing {
                        Text(item.guidance).font(.callout).foregroundStyle(.secondary)
                    }
                }
                if let date = checks.lastCheck {
                    Text("Checked at \(date, format: .dateTime.hour().minute().second())")
                        .font(.caption).foregroundStyle(.secondary)
                }
                if checks.items.count >= HomeCheck.limit {
                    Text("All \(HomeCheck.limit) checks are in use. Remove one to add another.").foregroundStyle(
                        .secondary)
                }
            }
            .removeCheckAlert($removing)
        }
    }

    struct HealthBlock<Content: View>: View {
        let title: String
        @ViewBuilder let content: Content
        init(_ title: String, @ViewBuilder content: () -> Content) {
            self.title = title
            self.content = content()
        }
        var body: some View {
            VStack(alignment: .leading, spacing: 12) {
                Text(title).font(DashboardText.section).foregroundStyle(HorizonStyle.text)
                    .accessibilityAddTraits(.isHeader)
                content
            }.frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 4)
        }
    }

    private struct NetworkDetails: View {
        @State private var reveal = false
        @State private var local = [String]()
        @State private var external: String?
        @State private var apps = [AppTraffic]()
        @State private var message = "Measuring…"
        @Environment(\.appearsActive) private var active
        var body: some View {
            HealthBlock("Private details") {
                Text(
                    "Anyone viewing this screen can see these addresses and apps. They hide when you switch windows."
                ).foregroundStyle(HorizonStyle.secondaryText)
                Button(
                    reveal ? "Hide Details" : "Show Addresses & Apps", systemImage: reveal ? "eye.slash" : "eye"
                ) {
                    if reveal { clear() } else { reveal = true }
                }
                if reveal && active {
                    Divider()
                    Text("Local addresses").fontWeight(.medium)
                    Text(local.isEmpty ? "None available" : local.joined(separator: "\n")).textSelection(.enabled)
                        .monospaced()
                    Text("Public address seen during discovery").fontWeight(.medium)
                    Text(external ?? "No recent result. This view makes no external lookup.").textSelection(
                        .enabled)
                    Divider()
                    HStack {
                        Text("Process").fontWeight(.medium)
                        Spacer()
                        Text("↑ Upload").foregroundStyle(HorizonStyle.upload).frame(
                            width: 90, alignment: .trailing)
                        Text("↓ Download").foregroundStyle(HorizonStyle.download).frame(
                            width: 96, alignment: .trailing)
                    }
                    if apps.isEmpty { Text(message).foregroundStyle(.secondary) }
                    ForEach(apps) { item in
                        HStack {
                            Text(item.name).lineLimit(1).truncationMode(.middle)
                            Spacer()
                            Text(VitalText.speed(item.up)).frame(width: 90, alignment: .trailing)
                            Text(VitalText.speed(item.down)).frame(width: 96, alignment: .trailing)
                        }.monospacedDigit().font(.callout)
                    }
                    Text(
                        "Top active processes. Local and virtual connections can make these rates differ from physical interface totals."
                    ).font(.caption).foregroundStyle(.secondary)
                }
            }
            .onChange(of: active) { if !active { clear() } }
            .onDisappear { clear() }
            .task(id: reveal) {
                guard reveal && active else { return }
                let reader = ProcessTraffic()
                var first = true
                while !Task.isCancelled && reveal && active {
                    local = ServerNetwork.localAddresses()
                    external = ServerNetwork.recentPublicAddress
                    let result = await reader.sample()
                    guard !Task.isCancelled && reveal && active else { return }
                    apps = result ?? []
                    message =
                        result == nil
                        ? "Process totals unavailable."
                        : first ? "Measuring…" : "No active processes in this interval."
                    first = false
                    try? await Task.sleep(for: .seconds(3))
                }
            }
        }
        private func clear() {
            reveal = false
            local = []
            external = nil
            apps = []
            message = "Measuring…"
        }
    }

    private struct AlertSettings: View {
        private let watch = ServerWatch.shared
        var body: some View {
            if !watch.issues.isEmpty {
                HealthBlock("Needs attention") {
                    ForEach(watch.issues) { issue in
                        VStack(alignment: .leading, spacing: 3) {
                            Label(issue.label, systemImage: "exclamationmark.triangle.fill").foregroundStyle(
                                HorizonStyle.warning)
                            Text(issue.advice)
                        }
                    }
                }
                Divider()
            }
            HealthBlock("Notifications") {
                LabeledContent("Alerts on this Mac", value: watch.notifications ? "On" : "Off")
                PanelButton(topic: .health, title: "Alerts & Sharing…")
                DisclosureGroup("When alerts appear") {
                    LabeledContent("Power loss or low battery", value: "10 seconds")
                    LabeledContent("Heat, memory pressure or low storage", value: "30 seconds")
                    LabeledContent("Network unavailable", value: "1 minute")
                    LabeledContent("CPU at 95% or more", value: "2 minutes")
                    Text("Critical heat alerts appear immediately.").foregroundStyle(.secondary)
                }
            }.task { await watch.refreshPermission() }
            Divider()
            HealthBlock("Recent alerts") {
                if watch.events.isEmpty {
                    Text("No recent alerts.").foregroundStyle(HorizonStyle.secondaryText)
                } else {
                    Button("Clear History") { watch.clearEvents() }.help("Active alerts stay visible")
                }
                ForEach(watch.events) { event in
                    HStack {
                        Label(
                            event.resolved ? "Cleared · " + event.issue.label : event.issue.label,
                            systemImage: event.resolved ? "checkmark.circle" : "exclamationmark.triangle")
                        Spacer()
                        Text(event.time, format: .dateTime.day().month().hour().minute()).foregroundStyle(
                            .secondary)
                    }
                }
            }
        }
    }
#endif
