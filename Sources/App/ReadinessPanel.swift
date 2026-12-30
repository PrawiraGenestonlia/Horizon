#if os(macOS)
    import SwiftUI
    import HorizonKit
    import ServiceManagement

    struct ReadinessPanel: View {
        let devices: [TrustedDevice]
        let available: Set<String>
        let monitoring: Set<String>
        @State private var selection: String?
        let local: Bool
        let open: (ServerSection) -> Void
        private let energy = PluggedInAwake.shared
        private let watch = ServerWatch.shared
        @State private var screen = CGPreflightScreenCaptureAccess()
        @State private var inputReady = MacControlAccess.current == .ready
        @State private var showControlSetup = false
        @AppStorage("allowEncryptedFallback") private var fallback = true
        private var login: SMAppService.Status { energy.login }
        private var viewers: [TrustedDevice] { devices.filter(\.isViewer) }
        private var current: TrustedDevice? { viewers.first { $0.id == selection } ?? viewers.first }
        @ViewBuilder private func access(_ device: TrustedDevice, hold: ServerVitals.DesktopHold?) -> some View {
            let state = device.readiness(desktop: available, monitor: monitoring).state
            let active = state == .monitor || state == .desktop
            let live = active && monitoring.contains(device.peer)
            let locked = live && device.key.statusApproval.map(HealthSharing.whileLocked) == true
            let monitorAdvice =
                state == .paused
                ? "Connections are paused. Resume access in Devices."
                : state == .finishLocally
                    ? "Open Desktop once on this Wi-Fi to finish pairing."
                    : live
                        ? "Monitoring is available while unlocked. Review locked access in Devices."
                        : "Review monitoring access in Devices."
            row(
                "Monitor while locked",
                locked ? "Health checks can continue. Your screen stays private." : monitorAdvice, locked, .remote)
            Divider()
            let desktopReady = state == .desktop && hold == nil && screen && device.settings?.display != nil
            row("Desktop while unlocked", desktopAdvice(device, hold: hold, ready: desktopReady),
                desktopReady, .remote)
            if active && !device.healthOnly && device.symbol != "macbook" {
                let control = device.settings?.control == true && inputReady
                Divider()
                #if HORIZON_APP_STORE
                row("Keyboard and mouse",
                    !inputReady
                        ? "Check keyboard and mouse access on this Mac."
                        : device.settings?.control != true
                            ? "In Devices, open Device Settings and turn on Keyboard & mouse."
                            : "During sharing, use Connection → Advanced → Test Control to check clicks and typing.",
                    control && desktopReady, .remote)
                #else
                row(
                    "Keyboard and mouse after unlock",
                    !locked
                        ? "Allow Monitor while locked in Devices first."
                        : !control
                            ? "Check keyboard and mouse permission on this Mac and in Devices."
                            : "Test Monitor → Unlock Mac on your phone. You’ll need your Mac password and a compatible macOS lock screen.",
                    locked && control && state == .desktop, .remote)
                #endif
            }
            if InternetDiscovery.configured && active && device.symbol != "macbook" {
                let permitted = device.settings?.remote == true
                let hasBackup = permitted && fallback && FallbackOffer.canHost
                let issue = HomeServer.shared.discoveryIssues[device.peer]
                Divider()
                row(
                    "Backup connection on this Mac",
                    !permitted
                        ? "This pairing is local only. Review access in Devices."
                        : issue
                            ?? (hasBackup
                                ? "Encrypted backup is available on this Mac. Check the route in Advanced on your phone."
                                : fallback
                                    ? fallbackIssue
                                    : "Direct only. Some carriers block this route. Review Encrypted Fallback in Advanced."),
                    hasBackup && issue == nil, permitted ? .network : .remote)
            }
        }
        private var fallbackIssue: String {
            #if HORIZON_APP_STORE
                if StoreRegistration.shared.checking { return "Checking Encrypted Fallback…" }
                return StoreRegistration.shared.issue ?? "Encrypted Fallback is unavailable. Direct connections can still work."
            #else
                return FallbackOffer.enrollment.issue ?? "Only direct connections are available."
            #endif
        }
        private var power: String {
            if watch.latest?.vitals.plugged == false { return "On battery. Plug in to prevent idle sleep." }
            if energy.temporary { return "Temporary only. For overnight access, choose Keep awake on power." }
            if !energy.enabled { return "Normal sleep settings apply. Choose Keep awake on power for long tasks." }
            if energy.lid == .thermal { return "Cooling down. Wait before relying on closed-lid protection." }
            return energy.summary
        }
        private func desktopAdvice(_ device: TrustedDevice, hold: ServerVitals.DesktopHold?, ready: Bool) -> String {
            if device.healthOnly { return "Monitor only. Pair again here to add desktop access." }
            switch device.readiness(desktop: available, monitor: monitoring).state {
            case .paused: return "Desktop access is paused."
            case .finishLocally: return "Finish setup on this network first."
            default: break
            }
            if let hold { return hold.title + ". " + hold.action }
            guard screen else { return "Allow Screen Recording to reuse the saved display." }
            guard ready else { return "Check the screen and permissions in Devices." }
            guard let saved = device.settings?.display else { return "Choose a screen in Devices." }
            let selected = DisplayPicker.preferredDisplay(saved, backup: device.key.backupDisplay)
            if selected == ViewerSettings.phoneWorkspace {
                return "Phone Workspace is selected. Test it once without a monitor."
            }
            if selected != saved { return "The saved screen is missing. Your approved built-in display is available." }
            return "The saved display is connected. It can turn off while this Mac stays awake."
        }

        private func diagnosis(_ device: TrustedDevice, hold: ServerVitals.DesktopHold?) -> (String, ReadingTone) {
            let state = device.readiness(desktop: available, monitor: monitoring).state
            if state == .paused { return ("Resume this device in Devices.", .paused) }
            if state == .finishLocally { return ("Finish pairing on the same Wi-Fi.", .caution) }
            if let issue = HomeServer.shared.discoveryIssues[device.peer] { return (issue, .caution) }
            if let issue = hold {
                return (issue.title + ". " + issue.action, .caution)
            }
            if !device.healthOnly && device.settings?.display == nil {
                return ("Select a display in Devices to use Desktop without a prompt on this Mac.", .caution)
            }
            if !device.healthOnly && !screen {
                return ("Allow Screen Recording to share a saved display.", .caution)
            }
            if device.settings?.control == true && !inputReady {
                return ("Check keyboard and mouse permission on this Mac.", .caution)
            }
            if state != .desktop && state != .monitor {
                return ("Check the permissions for this device.", .caution)
            }
            if device.settings?.remote == true && !InternetDiscovery.configured {
                return (
                    "Away discovery isn’t configured on this Mac. Nearby connections can still work.", .caution
                )
            }
            #if HORIZON_APP_STORE
            if device.settings?.remote == true && fallback && !FallbackOffer.canHost {
                return (fallbackIssue, StoreRegistration.shared.checking ? .normal : .caution)
            }
            #else
            if device.settings?.remote == true && fallback, let issue = FallbackOffer.enrollment.issue {
                return (issue + " Direct connections can still work.", .caution)
            }
            #endif
            if !energy.active { return ("This Mac could go to sleep. Review Power & startup.", .normal) }
            return ("Local checks passed. Run Diagnostics on your phone to verify cellular access.", .good)
        }

        var body: some View {
            TimelineView(.periodic(from: .now, by: 3)) { _ in
                diagnosticRows(hold: current.flatMap { device in
                    guard !device.healthOnly else { return nil }
                    return DisplayPicker.desktopHold(
                        for: device.settings?.display, busy: false, backup: device.key.backupDisplay)
                })
            }
        }

        private func diagnosticRows(hold: ServerVitals.DesktopHold?) -> some View {
            VStack(alignment: .leading, spacing: 18) {
                Text("Diagnostics").font(DashboardText.title).accessibilityAddTraits(.isHeader)
                if let current {
                    let report = diagnosis(current, hold: hold)
                    ReadingLabel(text: report.0, tone: report.1)
                    if !current.healthOnly, !screen {
                        Button("Allow Screen Recording…") {
                            screen = CGRequestScreenCaptureAccess()
                            if !screen,
                                let url = URL(
                                    string:
                                        "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture"
                                )
                            {
                                NSWorkspace.shared.open(url)
                            }
                        }
                    } else if current.settings?.control == true && !inputReady {
                        Button("Allow keyboard and mouse…") { showControlSetup = true }
                    }
                }
                if let device = current {
                    if viewers.count > 1 {
                        Picker("Device", selection: Binding(get: { current?.id ?? "" }, set: { selection = $0 })) {
                            ForEach(viewers) { viewer in Text(viewer.title).tag(viewer.id) }
                        }.fixedSize(horizontal: false, vertical: true).privacySensitive()
                    } else {
                        HStack(spacing: 12) {
                            if device.symbol == "iphone" {
                                DevicePortrait(.phone).frame(width: 26)
                            } else {
                                Image(systemName: device.symbol).font(.title)
                            }
                            Text(device.title).font(DashboardText.section).privacySensitive()
                        }
                    }
                    access(device, hold: hold)
                } else {
                    row("Pair a device", "Choose Add Device in Devices to get started.", false, .remote)
                }
                Divider()
                row(
                    "Power", power,
                    energy.active && !energy.temporary && (!energy.closed || energy.lid == .active), .power)
                Text("Keep this Mac awake and signed in. System sleep pauses all connections.")
                    .foregroundStyle(HorizonStyle.secondaryText)
                DisclosureGroup("More checks") {
                    VStack(alignment: .leading, spacing: 0) {
                        row(
                            "Open at login",
                            login == .enabled
                                ? "Starts after you sign in. A restart still needs a local sign-in."
                                : login == .requiresApproval
                                    ? "Review Login Items in System Settings."
                                    : "Optional. Start Horizon automatically after sign-in.", login == .enabled,
                            .power
                        )
                        Divider()
                        if devices.contains(where: { $0.isViewer && !$0.healthOnly }) {
                            row(
                                "Screen Recording",
                                screen
                                    ? "Available for a saved display."
                                    : "Allow Screen Recording on the Mac to reuse a display.", screen, .remote)
                            Divider()
                        }
                        if let device = current, !device.healthOnly {
                            let workspace = DisplayPicker.supportsWorkspace &&
                                (device.settings?.usesWorkspace == true || device.key.backupDisplay == ViewerSettings.phoneWorkspace)
                            let builtIn = device.settings?.display.flatMap { DisplayPicker.builtInBackup(excluding: $0) }
                            let primaryPanel = device.settings?.display.map { DisplayPicker.isBuiltIn($0) } == true
                            let backupReady = builtIn != nil && builtIn == device.key.backupDisplay
                            if PluggedInAwake.shared.laptop && !PluggedInAwake.shared.offersLidControl {
                                let external = device.settings?.display.map { DisplayPicker.hasExternalDisplay(matching: $0) } == true
                                row("External display for closed lid",
                                    external
                                    ? "The approved external display is active. Keep power, keyboard and mouse connected. Test with the lid closed."
                                    : "Keep the lid open or choose an active external display in Devices. Connect power, a keyboard and a mouse.",
                                    external && screen && hold == nil && available.contains(device.peer), .remote)
                                Divider()
                            }
                            row("Without an external monitor",
                                workspace ? "Phone Workspace is selected. Test it before disconnecting the monitor."
                                : primaryPanel ? "The built-in display is selected. Keep the lid open."
                                : backupReady ? "The built-in display is approved as a backup for this device."
                                : device.canManageBackup && builtIn != nil ? "In Devices, approve the built-in display as a backup."
                                : DisplayPicker.supportsWorkspace ? "Choose Phone Workspace in Devices to use a virtual display."
                                : "Desktop needs a connected display in this edition. Monitor can still show health without one.",
                                (workspace || primaryPanel || backupReady) && hold == nil && screen
                                    && available.contains(device.peer), .remote)
                            Divider()
                        }
                        if !Watchlist.shared.items.isEmpty {
                            row(
                                "Checks", Watchlist.shared.headline,
                                Watchlist.shared.passing == Watchlist.shared.items.count, .tasks)
                            Divider()
                        }
                        row(
                            "Mac Health", watch.issues.first?.advice ?? watch.status,
                            watch.issues.isEmpty && watch.latest != nil, .status)
                    }
                }
                DisclosureGroup("Can my Mac wake up?") {
                    Text("For supported shared services, check Wake for network access in System Settings under Battery → Options or Energy. Horizon can’t wake a Mac from another network. Use Keep awake on power for long tasks. After a restart, sign in at the Mac first.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                if !local {
                    Label(
                        "New devices must pair on the same Wi-Fi or Ethernet network.", systemImage: "wifi.slash")
                }
            }.sheet(isPresented: $showControlSetup) { ControlSetup() }
                .task {
                    while !Task.isCancelled {
                        inputReady = MacControlAccess.current == .ready
                        screen = CGPreflightScreenCaptureAccess()
                        energy.updateServices()
                        try? await Task.sleep(for: .seconds(3))
                    }
                }
        }

        private func row(_ title: String, _ detail: String, _ ok: Bool, _ target: ServerSection) -> some View {
            Button {
                open(target)
            } label: {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: ok ? "checkmark.circle.fill" : "info.circle").foregroundStyle(
                        ok ? HorizonStyle.success : HorizonStyle.action
                    ).font(.title3)
                        .accessibilityLabel(ok ? "Ready" : "Review")
                    VStack(alignment: .leading, spacing: 4) {
                        Text(title).font(.headline)
                        Text(detail).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer()
                    Image(systemName: "chevron.right").foregroundStyle(.secondary).accessibilityHidden(true)
                }.padding(.vertical, 13).contentShape(Rectangle())
            }.buttonStyle(.plain).help("Open \(target.title)")
        }
    }
#endif
