import SwiftUI
import os

#if SWIFT_PACKAGE
    import HorizonKit
#endif

@main
struct HorizonApp: App {
    #if os(macOS)
        @NSApplicationDelegateAdaptor(HostApplication.self) private var host
        @AppStorage("menuReading") private var menuReading = "Off"
        private var macName: String {
            Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "Horizon"
        }
        private var isTestHost: Bool {
            #if HORIZON_APP_STORE && DEBUG
                CommandLine.arguments.contains("--store-test")
            #else
                false
            #endif
        }
    #elseif os(iOS)
        @UIApplicationDelegateAdaptor(PhoneApplication.self) private var phone
    #endif
    var body: some SwiftUI.Scene {
        #if os(macOS)
            Window(Text(verbatim: macName), id: "main") {
                #if HORIZON_APP_STORE
                    StoreDashboard().horizonTheme().modifier(HorizonArrival()).toolbar(removing: .title)
                        .background(DashboardCloseGuard())
                #else
                    Home().horizonTheme().modifier(HorizonArrival()).toolbar(removing: .title).background(
                        DashboardCloseGuard())
                #endif
            }
            .defaultSize(width: 1120, height: 724)
            .defaultLaunchBehavior(isTestHost ? .suppressed : .presented)
            .commands {
                DashboardCommands()
                #if HORIZON_APP_STORE
                    CommandGroup(after: .appInfo) {
                        Button("App Updates…") { StoreActions.showUpdates() }
                        Divider()
                        if MacSubscription.shared.checkingRenewal {
                            Text("Checking renewal…")
                        } else if let active = MacSubscription.shared.access {
                            Text(StoreActions.periodLabel(active))
                        }
                        Button("Manage Subscription…") { StoreActions.manage() }
                        Button(MacSubscription.shared.restoreTitle) {
                            Task { await MacSubscription.shared.restore() }
                        }
                        .disabled(MacSubscription.shared.restoreDisabled)
                    }
                #endif
                #if HORIZON_UPDATES
                    CommandGroup(after: .appInfo) {
                        Button("Check for Updates…") { MacUpdates.shared.check() }
                            .disabled(!MacUpdates.shared.canCheck)
                        Toggle(
                            "Update Automatically",
                            isOn: Binding(
                                get: { MacUpdates.shared.automatic },
                                set: { MacUpdates.shared.automatic = $0 }))
                    }
                #endif
            }
        #else
            WindowGroup("Horizon") {
                #if targetEnvironment(simulator)
                    if CommandLine.arguments.contains("--store-test") {
                        Color.clear
                    } else {
                        Home().horizonTheme().modifier(HorizonArrival())
                    }
                #else
                    Home().horizonTheme().modifier(HorizonArrival())
                #endif
            }
        #endif
        #if os(macOS)
            Window("Mac Health", id: "server-health") { ServerHealth().horizonTheme().toolbar(removing: .title) }
                .defaultSize(width: 510, height: 690)
                .defaultLaunchBehavior(.suppressed)
                .restorationBehavior(.disabled)
            MenuBarExtra(isInserted: .constant(!isTestHost)) {
                HostPanel().horizonTheme()
            } label: {
                if HostStatus.shared.monitoring
                    || (HostStatus.shared.session == nil && !HomeServer.shared.monitoringPeers.isEmpty)
                {
                    Image(systemName: "waveform.path.ecg").accessibilityLabel("Read-only monitoring")
                } else if HostStatus.shared.session != nil {
                    Image(systemName: "rectangle.inset.filled.and.person.filled").accessibilityLabel(
                        "Sharing session")
                } else if !ServerWatch.shared.issues.isEmpty {
                    Image(systemName: "exclamationmark.triangle.fill").accessibilityLabel(
                        ServerWatch.shared.status)
                } else if TaskWatch.shared.status?.needsReview == true {
                    Image(systemName: "exclamationmark.triangle.fill").accessibilityLabel(TaskWatch.shared.label)
                } else if !Watchlist.shared.missing.isEmpty {
                    Image(systemName: "exclamationmark.triangle.fill").accessibilityLabel(
                        Watchlist.shared.headline)
                } else if menuReading != "Off", let metrics = ServerWatch.shared.latest?.vitals {
                    switch menuReading {
                    case "Summary": Text(metrics.menuSummary).monospacedDigit()
                    case "CPU": Text("CPU " + VitalText.percent(metrics.cpu))
                    case "Battery":
                        if let level = metrics.battery {
                            Text("\(level)%").accessibilityLabel("Battery \(level) percent")
                        } else {
                            Image(nsImage: BrandMark.menuIcon).accessibilityLabel(Text(verbatim: macName))
                        }
                    case "Temperature": Text(metrics.cpuC.map { "\($0)°C" } ?? metrics.heatLabel)
                    default:
                        Text("↓ " + VitalText.speed(metrics.download) + "  ↑ " + VitalText.speed(metrics.upload))
                    }
                } else if HostStatus.shared.standbyOn || HostStatus.shared.readyCount > 0 {
                    Image(nsImage: BrandMark.menuIcon).accessibilityLabel("Ready for trusted devices")
                } else {
                    Image(nsImage: BrandMark.menuIcon).accessibilityLabel(Text(verbatim: macName))
                }
            }.menuBarExtraStyle(.window)
        #endif
    }
}

struct Home: View {
    private static let keychainIssue = "Couldn’t open trusted devices. Unlock Keychain and try again."
    @Environment(\.scenePhase) private var phase
    @State private var live = CommandLine.arguments.contains("--demo")
    #if os(macOS)
        private let server = HomeServer.shared
        private var issue: String? {
            get { server.issue }
            nonmutating set { server.issue = newValue }
        }
        private var flow: ConnectionFlow<Request> {
            get { server.flow }
            nonmutating set { server.flow = newValue }
        }
        private var armedInSession: Request? {
            get { server.armedInSession }
            nonmutating set { server.armedInSession = newValue }
        }
        private var devices: [TrustedDevice] { server.devices }
        private var viewerIdentity: DeviceIdentity? { server.identity }
        private var loaded: Bool { server.loaded }
        private var standbyRequest: Request? { server.standbyRequest }
        private var suspension: StandbySuspension { server.suspension }
        private var editing: Bool {
            pairing != nil || live || setupControl || editSaved || confirmForget || confirmWorkspace || editBackup
        }
        private func reload() { server.reload() }
    #else
        @State private var issue: String?
        @State private var flow = ConnectionFlow<Request>.idle
        @State private var armedInSession: Request?
        @State private var devices: [TrustedDevice] = []
        @State private var loaded = false
        @State private var viewerIdentity: DeviceIdentity?
        @State private var refresh = 0
        private func reload() { refresh += 1 }
    #endif
    #if os(iOS)
        @State private var viewerMemory = ViewerMemory()
        @State private var reminder: ReminderReview?
        @State private var requestedMonitor: TrustedDevice?

        private var canShowReminder: Bool {
            flow.current == nil && flow.recovery == nil && pairing == nil && !live && !editSaved && !confirmForget
        }

        private func receiveReminder() {
            let inbox = ReminderInbox.shared
            guard let item = inbox.pending else { return }
            guard canShowReminder, ContinuousClock.now - item.opened < .seconds(30) else {
                inbox.pending = nil
                return
            }
            guard phase == .active, loaded else { return }
            inbox.pending = nil
            reminder = item
        }

        private func openRequestedMonitor() {
            guard let target = requestedMonitor else { return }
            requestedMonitor = nil
            guard canShowReminder, phase == .active, loaded else { return }
            guard !target.isViewer, let (_, saved) = try? PairSecret.restore(host: false, peer: target.peer),
                saved.matches(target.key), devices.contains(where: { $0.id == target.id && $0.key.matches(saved) })
            else {
                issue = "This pairing changed. Choose your Mac again."
                reload()
                return
            }
            let current = TrustedDevice(peer: target.peer, key: saved, settings: nil)
            selected = current
            connectViewer(current, statusOnly: true)
        }

        // Never persist an intent or reuse it after another connection.
        private func handleShortcut() {
            guard let date = ShortcutLaunch.shared.request else { return }
            guard canShowReminder, reminder == nil, requestedMonitor == nil, ReminderInbox.shared.pending == nil
            else {
                ShortcutLaunch.shared.request = nil
                return
            }
            guard loaded, phase == .active else { return }
            ShortcutLaunch.shared.request = nil
            guard ContinuousClock.now - date < .seconds(10) else { return }
            let favorites = devices.filter(\.favorite)
            let candidates = devices.count == 1 ? devices : favorites
            guard candidates.count == 1, let target = candidates.first else {
                issue =
                    devices.isEmpty
                    ? "Pair your Mac first." : "Choose one favorite Mac to use this shortcut."
                return
            }
            guard !target.isViewer, let (_, current) = try? PairSecret.restore(host: false, peer: target.peer),
                current.matches(target.key)
            else { return }
            selected = target
            connectViewer(target, statusOnly: ShortcutLaunch.shared.monitoring)
        }
    #endif
    private static let recoveryLog = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "org.example.Horizon", category: "Recovery")
    private var mayRecover: Bool {
        #if os(iOS)
            phase == .active
        #else
            standbyRequest == nil || !suspension.paused
        #endif
    }
    @State private var selected: TrustedDevice?
    @State private var editSaved = false
    private var viewerID: String { selected?.peer ?? "" }
    private var hostPrefs: ViewerSettings? { selected?.settings }
    private var hostName: String? { selected?.title }
    @State private var setupControl = false
    @State private var confirmWorkspace = false
    @State private var editBackup = false
    @State private var pairing: PairRole?
    @State private var chooseSource = false
    @State private var tested = false
    private func forgetDevice(_ target: TrustedDevice) throws { try target.forget() }
    @State private var confirmForget = false

    private func connectViewer(
        _ device: TrustedDevice, statusOnly: Bool = false, afterFallback: Bool = false,
        approval: DesktopApproval? = nil, handoff: Bool = false
    ) {
        guard !device.isViewer else { return }
        let measure = !handoff && (statusOnly || device.healthOnly) ? MonitorOpening() : nil
        let pin = device.peer
        let key = device.key
        guard let viewerIdentity, viewerIdentity.fingerprint != pin else {
            issue = "Unable to open the saved identity. Unlock your device and try again."
            return
        }
        guard let address = Nearby.pairingAddresses.first ?? (key.acceptsRemote ? key.privateAddress : nil) else {
            issue = "Join your Mac’s Wi-Fi, then choose Connect."
            return
        }
        issue = nil
        flow = .session(
            Request(
                device: viewerIdentity, pin: pin, address: address, host: false,
                secret: key, macInitiates: true,
                searchDeadline: RecoveryPlan.viewerDeadline(
                    internet: InternetDiscovery.canFindHost(key), fallback: FallbackOffer.enabled,
                    routed: key.acceptsRemote && key.lastRoute != nil),
                statusOnly: statusOnly || device.healthOnly, afterFallback: afterFallback,
                approval: statusOnly || device.healthOnly ? nil : approval,
                monitorOpening: measure))
    }
    #if os(macOS)
        private func toggleAvailability(_ device: TrustedDevice) {
            guard device.isViewer, let owner = viewerIdentity?.fingerprint, StandbyAccess.unlocked else {
                issue = "Unlock this Mac to change device settings."
                return
            }
            do {
                if let gate = RemoteStandby.restore(device.key, owner: owner) {
                    try gate.turnOff()
                } else {
                    _ = try RemoteStandby.enable(device.key, owner: owner)
                }
                issue = nil
            } catch { issue = "Couldn’t update this device. Check Keychain and try again." }
            reload()
        }
    #endif
    private var monitorsForDashboard: Set<String> {
        #if os(macOS)
            return server.monitors.union(server.monitoringPeers.keys)
        #else
            []
        #endif
    }
    private var availablePeersForDashboard: Set<String> {
        #if os(macOS)
            server.desktops
        #else
            []
        #endif
    }
    private func perform(_ device: TrustedDevice, _ action: StartScreen.Action) {
        selected = device
        switch action {
        case .checkStatus: connectViewer(device, statusOnly: true)
        case .start, .chooseSource:
            chooseSource = action == .chooseSource
            if device.isViewer { pairing = .host } else { connectViewer(device) }
        case .manage: editSaved = true
        case .workspace: confirmWorkspace = true
        case .backup: editBackup = true
        case .availability:
            #if os(macOS)
                toggleAvailability(device)
            #endif
        case .forget: confirmForget = true
        case .refresh: reload()
        }
    }

    #if os(macOS)
        @State private var nextDeviceAction: StartScreen.Action?

        // Wait for the settings sheet to finish dismissing before presenting
        // a display picker or pairing sheet on the same window.
        private func finishDeviceSettings() {
            defer { nextDeviceAction = nil }
            guard let nextDeviceAction, let selected,
                let current = devices.first(where: { $0.id == selected.id && $0.key.matches(selected.key) })
            else { return }
            perform(current, nextDeviceAction)
        }
    #endif

    private func resumeViewer(
        _ request: Request, statusOnly: Bool, afterFallback: Bool, approval: DesktopApproval?
    ) {
        guard request.statusOnly || statusOnly || request.secret.isStored, !request.host,
            flow.finish(from: request)
        else { return }
        guard let saved = try? PairSecret.restore(host: false, peer: request.pin),
            saved.0 == request.pin, !request.secret.isStored || saved.1.matches(request.secret)
        else {
            issue = "Pair this Mac again to connect."
            return
        }
        // On the very first pairing the dashboard has not yet reloaded any identities.
        #if os(iOS)
            if viewerIdentity == nil { viewerIdentity = request.device }
        #endif
        connectViewer(
            TrustedDevice(peer: saved.0, key: saved.1, settings: nil), statusOnly: statusOnly,
            afterFallback: afterFallback && request.statusOnly != statusOnly, approval: approval, handoff: true)

    }

    var body: some View {
        // Keep one lifecycle owner across Home, pairing and recovery. A Group
        // forwards our scene modifiers into the changing navigation hierarchy.
        ZStack {
            if let request = flow.current {
                Connected(
                    request: request,
                    armedInSession: Binding(get: { armedInSession }, set: { armedInSession = $0 }),
                    scanAgain: {
                        guard !request.host, flow.finish(from: request) else { return }
                        issue = nil
                        pairing = .rescan
                    },
                    resumeFromStatus: { resumeViewer(request, statusOnly: $0, afterFallback: $1, approval: $2) },
                    recover: { value in
                        // A stored approval always comes back through the dashboard.
                        // Reload the current key and require a fresh biometric challenge.
                        if value.host, value.standby?.saved == true {
                            guard flow.finish(from: request) else { return }
                            value.standby?.cancel()
                            armedInSession = nil
                            issue = nil
                            return
                        }
                        if flow.interrupt(from: request, retry: value) {
                            armedInSession = nil
                            Self.recoveryLog.notice("Transport interrupted. Scheduling rediscovery.")
                        }
                    }
                ) { error in
                    guard flow.finish(from: request) else { return }
                    // Disconnect ends the stream. A saved grant is reloaded
                    // from Keychain on the dashboard, never from a stale task.
                    armedInSession?.standby?.cancel()
                    armedInSession = nil
                    request.standby?.cancel()
                    issue = error
                }
                #if os(iOS)
                    .environment(viewerMemory)
                    .modifier(ViewerMount(presentation: request.presentation))
                #endif
                .id(request.id)
            } else if let recovering = flow.recovery {
                if mayRecover {
                    RecoverConnection(
                        previous: recovering
                    ) { result, error in
                        guard recovering.statusOnly == (result?.statusOnly ?? recovering.statusOnly) else {
                            if flow.resume(from: recovering, next: nil) { issue = "Status check ended." }
                            return
                        }
                        guard flow.resume(from: recovering, next: result) else { return }
                        if result != nil {
                            Self.recoveryLog.notice("Retrying connection. Peer verification required.")
                        } else {
                            #if os(macOS)
                                if let gate = recovering.standby {
                                    server.disable(gate, message: error)
                                    return
                                }
                            #endif
                            recovering.standby?.cancel()
                            Self.recoveryLog.notice("Recovery ended without a new connection.")
                        }
                        issue = error
                    }.id(recovering.id)
                } else {
                    #if os(macOS)
                        RecoveryStatus(request: recovering, verifying: false, paused: true) {
                            server.endStandby(message: nil)
                        }
                    #else
                        SessionPrivacyCover()
                    #endif
                }
            } else if live {
                Session { error in
                    issue = error
                    live = false
                }
            } else {
                StartScreen(
                    devices: devices, availablePeers: availablePeersForDashboard, monitoring: monitorsForDashboard,
                    issue: issue,
                    retryID: (issue?.contains("ended the session") == false && issue != "Sharing stopped.")
                        ? selected?.id : nil,
                    share: {
                        selected = nil
                        pairing = .newViewer
                    },
                    connect: {
                        selected = nil
                        pairing = .viewer
                    }, manual: { pairing = .manual },
                    setup: { setupControl = true },
                    demo: {
                        issue = nil
                        live = true
                    },
                    action: perform
                )
                #if os(iOS)
                    .onAppear { viewerMemory.clear() }
                #endif
                .opacity(loaded ? 1 : 0).disabled(!loaded)
                .overlay {
                    if !loaded { ProgressView("Getting ready…").controlSize(.small) }
                }
                #if os(macOS)
                    .sheet(isPresented: $setupControl) { ControlSetup() }
                    .sheet(isPresented: $editBackup) {
                        if let selected {
                            BackupDisplaySheet(device: selected) { backup in
                                guard let owner = viewerIdentity?.fingerprint else {
                                    throw CocoaError(.userCancelled)
                                }
                                try selected.key.setBackupDisplay(backup, owner: owner)
                                server.endMonitoring(selected.peer)
                                reload()
                            }
                        }
                    }
                    .alert("Use Phone Workspace for this device?", isPresented: $confirmWorkspace) {
                        Button("Use Phone Workspace") {
                            guard let selected, let owner = viewerIdentity?.fingerprint,
                                StandbyAccess.unlocked
                            else { return }
                            do {
                                try selected.key.chooseWorkspace(owner: owner)
                                issue = nil
                                reload()
                            } catch {
                                issue = String(describing: error)
                                if !CGPreflightScreenCaptureAccess() { _ = CGRequestScreenCaptureAccess() }
                            }
                        }
                        Button("Cancel", role: .cancel) {}
                    } message: {
                        Text(
                            "Your phone will use a new virtual display instead of your saved screen. This Mac must be awake and unlocked. Control still applies across the Mac. Audio starts off. Reconnect once on the same Wi-Fi, then review monitoring permissions in Devices."
                        )
                    }
                    .sheet(isPresented: $editSaved, onDismiss: finishDeviceSettings) {
                        if let saved = hostPrefs, let viewer = selected {
                            RememberViewer(
                                device: hostName ?? "Viewer", fingerprint: viewerID, saved: true,
                                display: saved.display, desktop: !saved.monitorOnly,
                                hasBiometricGrant: selected?.key.hasBiometricGrant == true,
                                hasBackup: selected?.key.backupDisplay != nil,
                                approval: selected?.key.statusApproval,
                                enabled: viewer.key.remoteAccessOn,
                                managed: viewer, perform: { nextDeviceAction = $0 },
                                save: { value in
                                    do {
                                        try PairSecret.editSavedViewer(peer: viewerID, preferences: value)
                                        return true
                                    } catch { return false }
                                },
                                remove: {
                                    do {
                                        guard let selected else { return false }
                                        try forgetDevice(selected)
                                        reload()
                                        return true
                                    } catch { return false }
                                }, draft: saved)
                        }
                    }
                #endif
                .confirmationDialog(
                    selected?.isViewer == true
                        ? "Revoke access for \(selected?.title ?? "this device")?"
                        : "Forget \(selected?.title ?? "this Mac") on this device?", isPresented: $confirmForget,
                    titleVisibility: .visible
                ) {
                    Button(selected?.isViewer == true ? "Revoke Access" : "Forget Mac", role: .destructive) {
                        do {
                            guard let selected else { return }
                            try forgetDevice(selected)
                            issue = nil
                            reload()
                        } catch { issue = "Couldn’t remove access. Unlock Keychain and check Devices again." }
                    }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text(
                        selected?.isViewer == true
                            ? "This ends access to this Mac, even if the device is missing. It must pair again in person."
                            : "To reconnect, pair again on the same network.")
                }
                #if os(iOS)
                    .task(id: refresh) {
                        do {
                            let (list, identity) = try await Task.detached(priority: .userInitiated) {
                                let computers = try PairSecret.devices(host: false)
                                let result = computers.map { TrustedDevice(peer: $0.0, key: $0.1, settings: nil) }
                                let identity = computers.isEmpty ? nil : try DeviceIdentity.local()
                                return (
                                    result.sorted { a, b in
                                        if a.favorite != b.favorite { return a.favorite }
                                        return a.title.localizedStandardCompare(b.title) == .orderedAscending
                                    }, identity
                                )
                            }.value
                            try Task.checkCancellation()
                            if issue == Self.keychainIssue { issue = nil }
                            viewerIdentity = identity
                            devices = list
                            if let active = selected, !list.contains(where: { $0.id == active.id }) {
                                selected = nil
                            }
                            loaded = true
                        } catch is CancellationError { return } catch {
                            guard !Task.isCancelled else { return }
                            issue = Self.keychainIssue
                            devices = []
                        }
                        loaded = true
                    }
                #endif
                .sheet(item: $pairing, onDismiss: { if flow.current == nil { reload() } }) { role in
                    PairSheet(role: role, selectedPeer: selected?.peer) { value in
                        guard role == pairing else { return }
                        pairing = nil
                        issue = nil
                        var request = value
                        request.chooseSource = role == .host && chooseSource
                        chooseSource = false
                        flow = .session(request)
                    }
                }
            }
        }
        #if targetEnvironment(simulator)
            .task {
                // Test-only public pin exchange through this simulator's temporary directory.
                guard !tested, CommandLine.arguments.contains("--tls-probe") else { return }
                tested = true
                do {
                    let device = try DeviceIdentity.temporary()
                    let tmp = FileManager.default.temporaryDirectory
                    let phrase = PairSecret()
                    try phrase.phrase.write(
                        to: tmp.appending(path: "test.phrase"), atomically: true, encoding: .utf8)
                    try device.fingerprint.write(
                        to: tmp.appending(path: "client.pin"), atomically: true, encoding: .utf8)
                    for _ in 0..<150 {
                        try await Task.sleep(for: .milliseconds(100))
                        if let pin = try? String(contentsOf: tmp.appending(path: "host.pin"), encoding: .utf8) {
                            flow = .session(
                                Request(
                                    device: device, pin: pin, address: "127.0.0.1", host: false, secret: phrase,
                                    macInitiates: CommandLine.arguments.contains("--mac-initiates")))
                            return
                        }
                    }
                    issue = "Probe timed out."
                } catch { issue = String(describing: error) }
            }
        #endif
        #if os(macOS)
            .frame(
                minWidth: 560, minHeight: 400
            )
            .task(id: standbyRequest?.standby?.id) {
                if let gate = standbyRequest?.standby { await server.monitorStandby(gate) }
            }
            .onAppear { server.start() }
            .onChange(of: editing, initial: true) { server.editing = editing }
            .onChange(of: devices.map(\.id)) {
                if let selected, !devices.contains(where: { $0.id == selected.id }) { self.selected = nil }
            }
            .onChange(of: standbyRequest?.standby?.id, initial: true) {
                HostStatus.shared.standbyOn = standbyRequest?.standby != nil
                HostStatus.shared.waitingFor = standbyRequest.map {
                    TrustedDevice.name(peer: $0.pin, settings: $0.secret.settings(for: $0.device.fingerprint))
                }
                HostStatus.shared.stopAccess = standbyRequest == nil ? nil : { server.endStandby(message: nil) }
            }
            .modifier(MonitoringToolbar(includeSession: flow.current == nil))
        #else
            .privacySensitive()
            .overlay { if phase == .background && flow.current != nil { SessionPrivacyCover() } }
            .onChange(of: ShortcutLaunch.shared.request, initial: true) { handleShortcut() }
            .onChange(of: ReminderInbox.shared.pending?.id, initial: true) { receiveReminder() }
            .sheet(item: $reminder, onDismiss: openRequestedMonitor) { item in
                ReminderSheet(review: item, devices: devices) { device in
                    guard item.target.includes(device.id), reminder?.id == item.id else { return }
                    requestedMonitor = device
                    reminder = nil
                }
            }
            .onChange(of: loaded) {
                receiveReminder()
                handleShortcut()
            }
            .onChange(of: phase) { _, new in
                if new == .active {
                    if issue == Self.keychainIssue, flow.current == nil, flow.recovery == nil, pairing == nil {
                        reload()
                    } else {
                        receiveReminder()
                        handleShortcut()
                    }
                }
                if new == .background {
                    requestedMonitor = nil
                    reminder = nil
                    live = false
                    if pairing != .rescan && pairing != .viewer { pairing = nil }
                    // The viewer owns PiP and suspension. Only discard an
                    // unsaved retry here, never a running session.
                    if flow.recovery?.secret.isStored == false { flow = .idle }
                }
            }
        #endif
    }
}

#if os(iOS)
    struct SessionPrivacyCover: View {
        @Environment(\.scenePhase) private var phase
        var body: some View {
            ZStack {
                HorizonStyle.canvas.ignoresSafeArea()
                VStack(spacing: 16) {
                    BrandMark(size: 68)
                    if phase != .active {
                        Label("Session private", systemImage: "lock")
                            .font(.headline).foregroundStyle(HorizonStyle.secondaryText)
                    }
                }
            }.allowsHitTesting(false)
        }
    }

    /// SwiftUI can mount a second copy of a request during the app switch.
    /// Keep its entire lifecycle inert, including audio and suspension handlers.
    private struct ViewerMount: ViewModifier {
        let presentation: ViewerPresentation
        @Environment(\.scenePhase) private var phase
        @State private var ownsSession = false

        func body(content: Content) -> some View {
            ZStack {
                if ownsSession {
                    content
                } else {
                    SessionPrivacyCover()
                }
            }
            .task(id: phase) {
                guard !ownsSession else { return }
                // Let a transient snapshot disappear before a cold launch starts.
                await Task.yield()
                guard !Task.isCancelled else { return }
                ownsSession = presentation.begin(foreground: phase == .active)
            }
        }
    }
#endif

struct Session: View {
    let close: (String?) -> Void
    @State private var output = Surface()
    @State private var original = Surface()
    @State private var engine: Pipeline?
    @State private var fullDemo = false
    @State private var speed = 2
    @State private var compare = CommandLine.arguments.contains("--compare")
    @State private var details = CommandLine.arguments.contains("--stats")
    @State private var status = "Preparing H.264…"
    @State private var level = 0.0
    @State private var ready = false
    @State private var presented = 0
    @State private var zoom = 1.0
    @State private var pan = CGSize.zero
    var body: some View {
        VStack(spacing: 0) {
            if !fullDemo {
                HStack {
                    Label("Local Demo", systemImage: "desktopcomputer").font(.headline)
                    Spacer()
                    #if os(iOS)
                        Button {
                            fullDemo = true
                        } label: {
                            Image(systemName: "arrow.up.left.and.arrow.down.right").frame(width: 44, height: 44)
                        }.accessibilityLabel("Full screen")
                    #endif
                    Image(systemName: "mic.slash.fill").accessibilityLabel("Microphone off")
                    Button("Disconnect", systemImage: "xmark.circle.fill") {
                        engine?.stop()
                        close(nil)
                    }
                    .keyboardShortcut(.escape, modifiers: [])
                }.padding(.horizontal).frame(minHeight: 48)
            }
            if let output, let original {
                GeometryReader { geo in
                    let layout =
                        geo.size.width > geo.size.height
                        ? AnyLayout(HStackLayout(spacing: 2)) : AnyLayout(VStackLayout(spacing: 2))
                    layout {
                        if compare { panel(original, "Source") }
                        panel(output, "Decoded")
                    }
                    .overlay {
                        if !ready {
                            ProgressView("Starting decoder…").padding().background(
                                .regularMaterial, in: .rect(cornerRadius: 14))
                        }
                    }
                }.background(.black)
            }
            if !fullDemo {
                if details {
                    Text(status).font(.caption.monospacedDigit()).padding(8).textSelection(.enabled)
                }
                HStack(spacing: 16) {
                    Menu {
                        Picker("Scroll speed", selection: $speed) {
                            Text("Still").tag(0)
                            Text("Slow").tag(1)
                            Text("Normal").tag(2)
                            Text("Fast").tag(8)
                        }
                    } label: {
                        Label("Scroll", systemImage: "arrow.up.arrow.down")
                    }
                    Toggle(isOn: $compare) { Label("Compare", systemImage: "rectangle.split.2x1") }.toggleStyle(
                        .button)
                    Button {
                        zoom = zoom == 1 ? 2 : 1
                        pan = .zero
                    } label: {
                        Label(
                            zoom == 1 ? "Zoom" : "Fit",
                            systemImage: zoom == 1 ? "plus.magnifyingglass" : "arrow.down.right.and.arrow.up.left")
                    }
                    Toggle(isOn: $details) { Label("Statistics", systemImage: "chart.xyaxis.line") }.toggleStyle(
                        .button)
                    Spacer(minLength: 0)
                    Image(systemName: "waveform").accessibilityHidden(true)
                    ProgressView(value: min(1, level * 5)).frame(maxWidth: 94).accessibilityLabel(
                        "Synthetic tone level")
                }
                #if os(iOS)
                    .labelStyle(.iconOnly).controlSize(.large)
                #endif
                .padding(.horizontal).frame(minHeight: 54)
            }
        }
        #if os(iOS)
            .ignoresSafeArea(.container, edges: fullDemo ? .all : [])
            .overlay(alignment: .bottomTrailing) {
                if fullDemo {
                    Button {
                        fullDemo = false
                    } label: {
                        Image(systemName: "arrow.down.right.and.arrow.up.left").frame(width: 44, height: 44)
                        .background(.regularMaterial, in: Circle())
                    }.accessibilityLabel("Exit full screen").padding()
                }
            }
            .statusBarHidden(fullDemo).persistentSystemOverlays(fullDemo ? .hidden : .automatic)
        #endif
        .task { await run() }
        .onChange(of: speed) { _, value in engine?.setSpeed(value) }
        .onDisappear { engine?.stop() }
    }

    func panel(_ surface: Surface, _ label: String) -> some View {
        DesktopCanvas(surface: surface, label: label, compare: compare, zoom: $zoom, pan: $pan)
    }
    func run() async {
        guard let output, let original else {
            close("Metal unavailable")
            return
        }
        do {
            let pipe = try Pipeline(source: { original.show($0) }, sink: { output.show($0) })
            engine = pipe
            defer { pipe.stop() }
            let start = ContinuousClock.now
            var lines: [String] = []
            var second = 0
            while !Task.isCancelled {
                try await Task.sleep(for: .milliseconds(250))
                let s = pipe.stats
                if let failure = s.failure {
                    close(failure)
                    return
                }
                level = s.level
                ready = s.submitted > 0
                presented = output.metrics.withLock { $0.count }
                status =
                    "\(s.encoder)   ·   \(s.decoded) decoded   ·   \(s.submitted) submitted   ·   \(s.skipped) skipped"
                #if os(macOS)
                    if CommandLine.arguments.contains("--benchmark") {
                        let elapsed = Int(start.duration(to: .now).components.seconds)
                        if elapsed > second {
                            second = elapsed
                            var info = mach_task_basic_info()
                            var count = mach_msg_type_number_t(MemoryLayout.size(ofValue: info) / 4)
                            _ = withUnsafeMutablePointer(to: &info) { p in
                                p.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                                    task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &count)
                                }
                            }
                            let visible = NSApp.windows.contains {
                                $0.isVisible && $0.occlusionState.contains(.visible)
                            }
                            lines.append(
                                "t=\(second) decoded=\(s.decoded) displayed=\(presented) rssMiB=\(info.resident_size/1_048_576) visible=\(visible) cpuSeconds=\(Double(clock())/Double(CLOCKS_PER_SEC))"
                            )
                        }
                        if elapsed >= 60 {
                            pipe.stop()
                            lines.append(s.summary)
                            lines.append(output.metrics.withLock { $0.report })
                            print(lines.joined(separator: "\n"))
                            fflush(nil)
                            NSApp.terminate(nil)
                            return
                        }
                    }
                #endif
            }
        } catch is CancellationError {} catch { close(String(describing: error)) }
    }
}

struct DesktopCanvas: View {
    let surface: Surface
    let label: String
    let compare: Bool
    var videoSize: StreamQuality = .hd
    @Binding var zoom: Double
    @Binding var pan: CGSize
    @GestureState private var scale = 1.0
    @GestureState private var offset = CGSize.zero
    @State private var touch: CGPoint?

    var body: some View {
        GeometryReader { geo in
            let viewport = Viewport(
                size: geo.size, zoom: zoom * scale,
                pan: CGSize(width: pan.width + offset.width, height: pan.height + offset.height), source: videoSize
            )
            let rect = viewport.videoFrame
            ZStack(alignment: .topLeading) {
                CanvasView(surface: surface).frame(width: rect.width, height: rect.height)
                    .position(x: rect.midX, y: rect.midY).accessibilityLabel(label + " desktop")
                if compare {
                    Text(label).font(.caption).padding(6).background(.black.opacity(0.75)).foregroundStyle(.white)
                }
                if let touch {
                    Circle().stroke(HorizonStyle.pointer, lineWidth: 3).shadow(color: .black, radius: 2).frame(
                        width: 24, height: 24
                    ).position(
                        touch)
                }
            }.frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
                .clipped().contentShape(Rectangle())
                .gesture(
                    MagnifyGesture().updating($scale) { value, state, _ in state = value.magnification }
                        .onEnded {
                            zoom = min(5, max(1, zoom * $0.magnification))
                            if zoom == 1 { pan = .zero }
                        }
                )
                .simultaneousGesture(
                    DragGesture(minimumDistance: 0)
                        .updating($offset) { value, state, _ in if zoom > 1 { state = value.translation } }
                        .onChanged { value in
                            if viewport.pixel(value.location, dragging: touch != nil) != nil {
                                touch = value.location
                            }
                        }.onEnded { value in
                            touch = nil
                            if zoom > 1 {
                                pan = CGSize(
                                    width: rect.midX - geo.size.width / 2, height: rect.midY - geo.size.height / 2)
                            }
                        }
                )
                .onAppear { surface.visible.withLock { $0 = true } }
                .onDisappear { surface.visible.withLock { $0 = false } }
        }
    }

}
