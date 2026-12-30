#if os(macOS)
    import SwiftUI
    import HorizonKit

    /// Keep the status with the window controls, outside the split view's content insets.
    struct MonitoringToolbar: ViewModifier {
        let includeSession: Bool
        @State private var compact = false

        func body(content: Content) -> some View {
            let status = HostStatus.shared
            let session = includeSession && status.monitoring ? status.session : nil
            let peerLabel = HomeServer.shared.monitoringLabel
            let name = peerLabel ?? (session == nil ? nil : status.name)
            content
                .onGeometryChange(for: Bool.self) { $0.size.width < 760 } action: { compact = $0 }
                .toolbar {
                    if let name {
                        ToolbarItem(placement: .principal) {
                            Label {
                                Text(compact ? "Monitoring" : "Monitoring · \(name)")
                                    .lineLimit(1).truncationMode(.middle)
                            } icon: {
                                Image(systemName: "waveform.path.ecg").foregroundStyle(HorizonStyle.action)
                            }
                            .labelStyle(.titleAndIcon).font(.callout.weight(.medium))
                            .frame(maxWidth: 240).fixedSize().padding(.horizontal, 8)
                            .privacySensitive().accessibilityLabel("Monitoring · \(name)")
                            .help(peerLabel == nil ? "Monitoring · \(name) · Screen private" : "Monitoring · \(name)")
                        }.sharedBackgroundVisibility(.hidden)
                        ToolbarItem(placement: .primaryAction) {
                            if peerLabel != nil {
                                EndMonitoringControl()
                            } else if let session {
                                Button("End Monitoring", role: .destructive) { session.stop() }
                            }
                        }
                    }
                }
        }
    }

    private struct EndMonitoringControl: View {
        private let server = HomeServer.shared
        var body: some View {
            if server.monitoringPeers.count == 1, let pin = server.monitoringPeers.keys.first {
                Button("End Monitoring", role: .destructive) { server.endMonitoring(pin) }
            } else {
                Menu("End Monitoring") {
                    ForEach(server.monitoringPeers.keys.sorted(), id: \.self) { pin in
                        if let name = server.monitoringPeers[pin] {
                            Button("\(name) · \(pin.suffix(4))", role: .destructive) {
                                server.endMonitoring(pin)
                            }
                        }
                    }
                    Divider()
                    Button("End All Monitoring", role: .destructive) { server.endMonitoring() }
                }.fixedSize()
            }
        }
    }

    private struct ActiveMonitoringControls: View {
        var body: some View {
            if let label = HomeServer.shared.monitoringLabel {
                HStack(spacing: 8) {
                    Label("Monitoring · \(label)", systemImage: "waveform.path.ecg")
                        .font(.callout.weight(.medium)).privacySensitive().lineLimit(2)
                    Spacer(minLength: 0)
                    EndMonitoringControl()
                }
            }
        }
    }

    struct HostPanel: View {
        private enum Page { case home, energy, power }

        @AppStorage("menuReading") private var menuReading = "Off"
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @Environment(\.openWindow) private var openWindow
        @State private var page = Page.home
        @State private var contentHeight: CGFloat = 480
        private let status = HostStatus.shared
        private let watch = ServerWatch.shared
        private let power = PluggedInAwake.shared

        private var accessTitle: String {
            let server = HomeServer.shared
            if server.discoveryWarning != nil { return "Connection issue" }
            if !server.monitoringPeers.isEmpty { return "Monitoring active" }
            let devices = DeviceAvailability(
                server.devices.filter(\.isViewer).map {
                    $0.readiness(desktop: server.desktops, monitor: server.monitors)
                })
            if devices.mixed { return devices.headline }
            if status.readiness == .monitor { return "Monitoring enabled" }
            if status.accessPaused { return "Connections paused" }
            if status.readiness == .finishLocally { return "Finish pairing on Wi-Fi" }
            return "Ready to connect"
        }

        // Reserve space for the session controls even on smaller displays.
        private var scrollLimit: CGFloat {
            let available = NSScreen.main?.visibleFrame.height ?? 720
            let controls: CGFloat = HomeServer.shared.monitoringPeers.isEmpty ? 0 : 52
            let warning: CGFloat = HomeServer.shared.discoveryWarning == nil ? 0 : 82
            return max(96, min(600, available - (status.session == nil ? 192 : 304) - controls - warning))
        }

        var body: some View {
            VStack(alignment: .leading, spacing: 11) {
                header
                if page == .home {
                    if let issue = leadingIssue {
                        Button {
                            HealthNavigation.show(.alerts, using: openWindow)
                        } label: {
                            Label(
                                issue.label,
                                systemImage: issue == .criticalHeat ? "xmark.circle" : "exclamationmark.triangle"
                            )
                            .foregroundStyle(issue == .criticalHeat ? HorizonStyle.bad : HorizonStyle.warning)
                            .frame(maxWidth: .infinity, minHeight: 28, alignment: .leading).contentShape(
                                Rectangle())
                        }.buttonStyle(.plain).help("Show health alerts")
                    } else if workNeedsAttention {
                        taskShortcut
                    }
                }
                if let session = status.session { sessionControls(session) }
                ActiveMonitoringControls()
                if let issue = HomeServer.shared.discoveryWarning {
                    Label(issue, systemImage: "exclamationmark.triangle")
                        .font(.callout).foregroundStyle(HorizonStyle.warning)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if status.standbyOn {
                    Button(
                        status.session == nil
                            ? "Pause Connections"
                            : status.monitoring
                                ? "End Monitoring & Pause Connections" : "Stop Sharing & Pause Connections",
                        role: .destructive
                    ) { status.stopAccess?() }.controlSize(.small)
                }
                HorizonScroll {
                    pages.frame(maxWidth: .infinity, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .onGeometryChange(for: CGFloat.self) {
                            ceil($0.size.height)
                        } action: {
                            contentHeight = $0
                        }
                }.id(page).scrollBounceBehavior(.basedOnSize)
                    // Sensor availability, expanding temperatures and a live
                    // graph must not move the footer under the pointer.
                    .frame(height: min(page == .home ? 460 : contentHeight, scrollLimit))
                Divider()
                HStack {
                    Button("Open Horizon") {
                        NSApp.unhide(nil)
                        NSApp.activate()
                        openWindow(id: "main")
                    }
                    Spacer()
                    Menu("Menu bar", systemImage: "menubar.rectangle") {
                        Picker("Show in menu bar", selection: $menuReading) {
                            Text("Icon only").tag("Off")
                            Text("CPU, GPU & Memory").tag("Summary")
                            Text("CPU").tag("CPU")
                            Text("Temperature").tag("Temperature")
                            Text("Network").tag("Network")
                            if watch.latest?.vitals.battery != nil || menuReading == "Battery" {
                                Text("Battery").tag("Battery")
                            }
                        }.pickerStyle(.inline)
                    }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                        .help("Choose what appears in the menu bar")
                    Button("Quit") { NSApp.terminate(nil) }
                }
            }.padding(14).frame(width: 356, alignment: .leading).background(HorizonStyle.canvas)
                .animation(reduceMotion ? nil : .smooth(duration: 0.2), value: page)
                .onAppear {
                    page = menuReading == "Battery" && status.session == nil ? .energy : .home
                }
                .onChange(of: status.session != nil) { page = .home }
        }

        @ViewBuilder private var header: some View {
            if page == .home {
                HStack(spacing: 10) {
                    BrandMark(size: 36)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            if status.session != nil { StatusLight(tint: HorizonStyle.success, size: 6) }
                            Text(status.session == nil ? "Home server" : "Current session").font(.headline)
                        }
                        if status.session == nil {
                            Text(
                                status.standbyOn || status.readyCount > 0
                                    || !HomeServer.shared.monitoringPeers.isEmpty ? accessTitle : "Sharing is off"
                            )
                            .font(.callout).foregroundStyle(.secondary)
                            .help("Your display is private.")
                            if let name = status.waitingFor {
                                Text(name).font(.caption).lineLimit(1).privacySensitive()
                            }
                        } else {
                            Text(status.started, style: .timer).monospacedDigit().foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    Button {
                        page = .power
                    } label: {
                        Label("Power", systemImage: "powerplug.fill")
                            .foregroundStyle(power.active ? HorizonStyle.success : Color.primary)
                    }.help("Power & Startup · " + power.summary).accessibilityValue(power.summary)
                }
                if power.closed {
                    Button {
                        page = .power
                    } label: {
                        Label(
                            power.active && power.lid == .active
                                ? "Sleep disabled · Turn off before packing" : power.summary,
                            systemImage: "exclamationmark.triangle.fill"
                        )
                        .font(.callout).foregroundStyle(HorizonStyle.warning)
                    }.buttonStyle(.plain)
                }
            } else {
                HStack {
                    Button {
                        page = .home
                    } label: {
                        Label("Home server", systemImage: "chevron.left").fontWeight(.medium)
                    }.buttonStyle(.plain).foregroundStyle(HorizonStyle.action)
                    Spacer()
                    if page == .energy {
                        Text(watch.latest?.vitals.battery == nil ? "Energy" : "Battery").font(.headline)
                    }
                }
                Divider()
            }
        }

        private func sessionControls(_ session: PrivateSession) -> some View {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(status.name).font(.headline).lineLimit(1).privacySensitive()
                    Spacer(minLength: 4)
                    Button(status.monitoring ? "End Monitoring" : "Stop Sharing", role: .destructive) {
                        session.stop()
                    }.buttonStyle(.borderedProminent).tint(.red).fixedSize()
                }
                if status.monitoring {
                    Label("Read-only monitoring · Screen private", systemImage: "waveform.path.ecg")
                } else {
                    HStack {
                        Label(
                            status.desktop ? status.screenName ?? "Sharing display" : "Display off",
                            systemImage: "display"
                        ).lineLimit(1)
                        Spacer()
                        if status.control {
                            Button("Revoke Control") { status.revoke?() }.controlSize(.small)
                        }
                    }
                    Text(
                        status.control
                            ? (status.desktop ? "Keyboard and mouse allowed" : "Waiting for display")
                            : "Remote control off")
                    Text(
                        (status.sound ? "Mac audio shared" : "Mac audio off") + " · "
                            + (status.voice ? "Voice input allowed" : "Voice input off")
                    )
                    .foregroundStyle(.secondary)
                }
            }.font(.callout)
        }

        @ViewBuilder private var pages: some View {
            switch page {
            case .home:
                VStack(alignment: .leading, spacing: 10) {
                    if let reading = watch.latest {
                        overview(reading)
                    } else {
                        Text("Checking your Mac…").foregroundStyle(.secondary)
                    }
                    if !workNeedsAttention || leadingIssue != nil { taskShortcut }
                }
            case .energy:
                if let reading = watch.latest {
                    MacEnergyPanel(reading: reading)
                } else {
                    Text("Checking energy use…").foregroundStyle(.secondary)
                }
            case .power:
                PowerControls(compact: true)
            }
        }

        @ViewBuilder private func overview(_ reading: ServerReading) -> some View {
            readingSection {
                heading(
                    "Mac health", detail: reading.measured.formatted(date: .omitted, time: .standard),
                    pane: .status)
                HealthOverview(data: reading.vitals, compact: true, energyAction: { page = .energy })
                AdditionalTemperatures(data: reading.vitals)
            }
            readingSection {
                heading("Network activity", detail: reading.path, pane: .network)
                NetworkHistory(points: Array(watch.history.suffix(60)), compact: true)
            }
        }

        @ViewBuilder private func readingSection<Content: View>(@ViewBuilder content: () -> Content) -> some View {
            Divider()
            VStack(alignment: .leading, spacing: 10, content: content)
                .padding(.horizontal, 4).padding(.vertical, 6)
        }

        private func heading(_ title: String, detail: String?, pane: ServerHealth.Pane) -> some View {
            Button {
                HealthNavigation.show(pane, using: openWindow)
            } label: {
                HStack {
                    Text(title).font(.headline)
                    Spacer()
                    if let detail {
                        Text(detail).monospacedDigit().font(.caption).foregroundStyle(.secondary)
                    }
                    Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.secondary)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).help("Open \(title.lowercased())")
        }

        private var leadingIssue: HealthIssue? {
            if let urgent = watch.issues.first(where: { [.criticalHeat, .highHeat, .battery].contains($0) }) {
                return urgent
            }
            return workNeedsAttention ? nil : watch.issues.first
        }

        private var workNeedsAttention: Bool {
            TaskWatch.shared.status?.needsReview == true || !Watchlist.shared.missing.isEmpty
        }

        @ViewBuilder private var taskShortcut: some View {
            let needsTask = TaskWatch.shared.status?.needsReview == true
            let list = Watchlist.shared
            if !list.items.isEmpty || TaskWatch.shared.watching || TaskWatch.shared.status != nil {
                Button {
                    if status.session != nil {
                        HealthNavigation.show(.tasks, using: openWindow)
                        return
                    }
                    list.openChecks = true
                    NSApp.unhide(nil)
                    NSApp.activate()
                    openWindow(id: "main")
                } label: {
                    HStack {
                        Image(
                            systemName: !needsTask && list.missing.isEmpty
                                ? "square.stack.3d.up" : "exclamationmark.triangle.fill"
                        )
                        .foregroundStyle(
                            !needsTask && list.missing.isEmpty ? HorizonStyle.action : HorizonStyle.warning
                        )
                        Text(list.items.isEmpty ? "Tracked task" : "Checks").font(.headline)
                        Spacer()
                        Text(
                            needsTask || list.items.isEmpty
                                ? TaskWatch.shared.label : "\(list.passing) of \(list.items.count) up"
                        ).foregroundStyle(.secondary)
                            .monospacedDigit()
                        Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain)
                    .accessibilityValue(
                        needsTask || list.items.isEmpty ? TaskWatch.shared.label : list.headline)
            }
        }
    }
#endif
