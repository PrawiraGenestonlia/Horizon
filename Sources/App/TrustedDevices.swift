import CryptoKit
import Network
import SwiftUI

#if SWIFT_PACKAGE
    import HorizonKit
#endif

struct TrustedDevice: Identifiable, Sendable {
    let peer: String
    let key: PairSecret
    let settings: ViewerSettings?
    var isViewer: Bool { settings != nil }
    var healthOnly: Bool { settings?.monitorOnly ?? UserDefaults.standard.bool(forKey: "healthOnly." + id) }
    #if os(macOS)
        func readiness(desktop: Set<String>, monitor: Set<String>) -> ServerReadiness.Viewer {
            .init(
                enrolled: key.hasBiometricGrant, enabled: key.remoteAccessOn,
                healthOnly: healthOnly, desktop: desktop.contains(peer), monitor: monitor.contains(peer))
        }

        @MainActor var canManageBackup: Bool {
            guard !healthOnly, let settings, settings.fastConnect, settings.control, !settings.usesWorkspace,
                let primary = settings.display else { return false }
            if key.backupDisplay != nil { return true }
            return key.remoteAccessOn && (DisplayPicker.supportsWorkspace
                || DisplayPicker.builtInBackup(excluding: primary) != nil)
        }

        var canChooseWorkspace: Bool {
            !healthOnly && DisplayPicker.supportsWorkspace && settings?.remote == true
                && settings?.fastConnect == true
                && settings?.usesWorkspace == false && (!key.hasBiometricGrant || key.remoteAccessOn)
        }
    #endif
    var id: String { Self.tag(peer, host: isViewer) }
    static func tag(_ peer: String, host: Bool) -> String {
        let hash = SHA256.hash(data: Data(peer.utf8)).prefix(16).map { String(format: "%02x", $0) }.joined()
        return (host ? "viewer." : "mac.") + hash
    }
    var title: String {
        Self.name(peer: peer, settings: settings)
    }

    static func name(peer: String, settings: ViewerSettings?, current: String? = nil, fallback: String? = nil)
        -> String
    {
        let host = settings != nil
        let id = tag(peer, host: host)
        let local = settings?.name ?? UserDefaults.standard.string(forKey: "alias." + id)
        let learned = current ?? UserDefaults.standard.string(forKey: "peerName." + id)
        return DeviceLabel.display(
            custom: local, learned: learned, fallback: fallback ?? (host ? "Viewer" : "Mac"), legacyViewer: host)
    }
    var subtitle: String {
        if healthOnly { return "Monitor only · Screen private" }
        if let settings {
            if !settings.fastConnect { return "Compare codes each time" }
            return [
                settings.usesWorkspace
                    ? "Phone workspace" : settings.display == nil ? "Choose display" : "Saved display",
                settings.control ? "Control saved" : "View only", settings.sound ? "Audio" : nil,
            ]
            .compactMap { $0 }.joined(separator: " · ")
        }
        return key.acceptsRemote ? "Paired Mac" : "Same Wi-Fi needed"
    }
    var symbol: String {
        if !isViewer || title.localizedCaseInsensitiveContains("mac") { return "macbook" }
        if title.localizedCaseInsensitiveContains("ipad") { return "ipad" }
        return "iphone"
    }
    var favorite: Bool { UserDefaults.standard.bool(forKey: "favorite." + id) }
    @MainActor func forget() throws {
        let target = self
        if let (_, stored) = try PairSecret.restore(host: target.isViewer, peer: target.peer),
            !stored.matches(target.key)
        {
            throw CancellationError()
        }
        try PairSecret.remove(host: target.isViewer, peer: target.peer)
        #if os(macOS)
            if target.isViewer, let grant = target.key.statusApproval {
                HealthSharing.allow(grant, enabled: false)
                UserDefaults.standard.removeObject(forKey: PowerAction.preference(grant))
            }
        #endif
        TrustedDevice.clear(target.id)
    }
    static func clear(_ id: String) {
        for prefix in [
            "healthOnly.", "favorite.", "alias.", "peerName.", "direct.", "leading.", "top.", "fit.", "pixels.",
            "tools.",
            "framing.", "sequences.", "actionPins.", "serviceFollows.",
        ] {
            UserDefaults.standard.removeObject(forKey: prefix + id)
        }
        if id.hasPrefix("mac.") { _ = BiometricAccess.remove(id) }
        #if os(iOS)
            PhoneSummary.clear(id)
            MonitorHistory.cancel(id)
            Task { @MainActor in
                MonitorHistory.clear(id)
                CellularHistory.shared.remove(id)
            }
        #endif
        ActivityLog.clear(id)
    }
}

// Opt-in. Keep at most 30 local session summaries. Never persist content,
// display IDs, addresses, raw fingerprints, passphrases or key material here.
struct ActivityLog: Codable, Identifiable {
    var id = UUID()
    let tag: String
    let date: Date
    let seconds: Int
    let controlled: Bool
    let sound: Bool
    let voice: Bool
    var route: String? = nil
    static let setting = "localActivityHistory"
    private static let storage = "recentActivityV1"
    static var entries: [Self] {
        guard UserDefaults.standard.bool(forKey: setting),
            let data = UserDefaults.standard.data(forKey: storage)
        else { return [] }
        return (try? JSONDecoder().decode([Self].self, from: data)) ?? []
    }
    static func clear(_ tag: String? = nil) {
        guard let tag else {
            UserDefaults.standard.removeObject(forKey: storage)
            return
        }
        save(entries.filter { $0.tag != tag })
    }
    private static func save(_ items: [Self]) {
        UserDefaults.standard.set(try? JSONEncoder().encode(Array(items.prefix(30))), forKey: storage)
    }
    func record() {
        guard UserDefaults.standard.bool(forKey: Self.setting) else { return }
        Self.save([self] + Self.entries)
    }
}

#if os(macOS)
    struct BackupDisplaySheet: View {
        let device: TrustedDevice
        let save: (UUID?) throws -> Void
        @Environment(\.dismiss) private var dismiss
        @State private var choice: UUID?
        @State private var failure: String?
        @State private var panel: UUID?

        private var currentPanel: UUID? {
            device.settings?.display.flatMap { DisplayPicker.builtInBackup(excluding: $0) }
        }

        private func refreshPanel() {
            let updated = currentPanel
            guard panel != updated else { return }
            panel = updated
            if let choice, choice != updated && choice != ViewerSettings.phoneWorkspace {
                self.choice = device.key.backupDisplay
                failure = "The available displays changed. Review your backup before saving."
            }
        }

        init(device: TrustedDevice, save: @escaping (UUID?) throws -> Void) {
            self.device = device
            self.save = save
            _choice = State(initialValue: device.key.backupDisplay)
            _panel = State(initialValue: device.settings?.display.flatMap { DisplayPicker.builtInBackup(excluding: $0) })
        }

        var body: some View {
            VStack(alignment: .leading, spacing: 16) {
                Label("Backup display", systemImage: "display.2").font(.title2.bold())
                Text("If macOS can’t find your saved monitor, what can \(device.title) use instead?")
                Picker("Backup display", selection: $choice) {
                    Text("Only my saved display").tag(UUID?.none)
                    if device.key.remoteAccessOn {
                        if let panel { Text("Built-in display").tag(Optional(panel)) }
                        if DisplayPicker.supportsWorkspace {
                            Text("Phone Workspace").tag(Optional(ViewerSettings.phoneWorkspace))
                        }
                    }
                    if let previous = device.key.backupDisplay,
                        !device.key.remoteAccessOn || (previous != panel &&
                            (previous != ViewerSettings.phoneWorkspace || !DisplayPicker.supportsWorkspace)) {
                        Text("Previous backup unavailable").tag(Optional(previous)).disabled(true)
                    }
                }
                .labelsHidden().pickerStyle(.radioGroup)
                Group {
                    if choice == ViewerSettings.phoneWorkspace {
                        Text("Opens a virtual display without Mac audio. It shares your Mac account. Control applies across displays.")
                    } else if choice != nil {
                        Text("Shares the entire built-in screen, including open windows. Control applies across displays.")
                    } else if panel == nil && !DisplayPicker.supportsWorkspace {
                        Text("No backup display is available. Connect your saved display to use the desktop.")
                    } else {
                        Text("If the monitor disconnects, desktop access waits for it to return.")
                    }
                }
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                if HomeServer.shared.monitoringPeers[device.peer] != nil {
                    Text("Saving ends this Monitor session. Reconnect on the device to use the new setting.")
                        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                if let failure {
                    Label(failure, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(HorizonStyle.warning).fixedSize(horizontal: false, vertical: true)
                }
                Divider()
                HStack {
                    Spacer()
                    Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                    Button(choice == nil && device.key.backupDisplay != nil ? "Remove Backup" : "Allow Backup") {
                        if let choice, choice != ViewerSettings.phoneWorkspace && choice != currentPanel {
                            refreshPanel()
                            failure = "That display is no longer available. Review your backup before saving."
                            return
                        }
                        do {
                            try save(choice)
                            dismiss()
                        } catch {
                            failure = error is CocoaError ? "Reopen Devices and try again." : String(describing: error)
                        }
                    }.disabled(choice == device.key.backupDisplay)
                }
            }
            .padding(24).frame(width: 440).fixedSize(horizontal: false, vertical: true)
            .onAppear { refreshPanel() }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)) {
                _ in refreshPanel()
            }
        }
    }
#endif

struct HorizonBeacon: View {
    var symbol = "display"
    var body: some View {
        Image(systemName: symbol).font(.system(size: 44, weight: .regular))
            .foregroundStyle(HorizonStyle.text).padding(.vertical, 12).accessibilityHidden(true)
    }
}

struct TrustedCard: View {
    let device: TrustedDevice
    var featured = false
    var duplicateName = false
    var detected = false
    var searching = false
    var inputReady = true
    var monitoring = false
    var ready = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let primary: () -> Void
    let checkStatus: () -> Void
    let manage, forget, refresh: () -> Void
    @State private var editing = false
    var retry = false
    @State private var alias = ""
    @State private var removalFailed = false
    #if os(iOS)
        @Environment(\.verticalSizeClass) private var vertical
        private var expanded: Bool {
            featured && !textSize.isAccessibilitySize && vertical != .compact
        }
    #else
        private var expanded: Bool { false }
    #endif
    @Environment(\.dynamicTypeSize) private var textSize
    private var discoveryWarning: String? {
        #if os(macOS)
            device.isViewer ? HomeServer.shared.discoveryIssues[device.peer] : nil
        #else
            nil
        #endif
    }
    private var activeMonitor: Bool {
        #if os(macOS)
            device.isViewer && HomeServer.shared.monitoringPeers[device.peer] != nil
        #else
            false
        #endif
    }
    // Editing temporarily stops discovery. An empty set of listeners
    // during that time says nothing about the display or its permissions.
    @ViewBuilder private var viewerStatus: some View {
        #if os(macOS)
            if HomeServer.shared.editing {
                Label("Setup in progress", systemImage: "slider.horizontal.3")
            } else if discoveryWarning != nil {
                Label("Connection issue", systemImage: "exclamationmark.triangle")
                    .foregroundStyle(HorizonStyle.warning)
            } else if !device.key.hasBiometricGrant {
                Label("Setup incomplete", systemImage: "info.circle")
            } else if !device.key.remoteAccessOn {
                Label("Paused", systemImage: "pause.circle")
            } else if activeMonitor {
                Label("Monitoring", systemImage: "waveform.path.ecg").foregroundStyle(HorizonStyle.success)
            } else if device.healthOnly {
                if monitoring {
                    Label("Monitoring enabled", systemImage: "waveform.path.ecg")
                        .foregroundStyle(HorizonStyle.success)
                } else {
                    Label(device.key.statusApproval.map(HealthSharing.monitoring) == true
                        ? "Monitoring paused" : "Monitoring off", systemImage: "pause.circle")
                }
            } else if ready {
                Label("Ready to connect", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(HorizonStyle.success)
            } else {
                Label(monitoring ? "Monitoring only" : "Check display", systemImage: "display")
                    .help("Check the saved display and Screen Recording access on this Mac.")
            }
        #endif
    }

    private var settingsButton: some View {
        Button("Device Settings…", action: manage).buttonStyle(.bordered).controlSize(.large)
            .fixedSize().accessibilityLabel("Device settings for \(device.title)")
            .accessibilityIdentifier("device.settings")
    }

    @ViewBuilder private var viewerSetup: some View {
        if let discoveryWarning {
            Text(discoveryWarning).foregroundStyle(HorizonStyle.warning)
                .fixedSize(horizontal: false, vertical: true)
        }
        if !device.key.hasBiometricGrant {
            if device.healthOnly {
                Text("Monitor setup is incomplete. Forget this device and pair again.")
            } else if ready {
                Text("On the same Wi-Fi, open the desktop on \(device.title) and verify your identity.")
            } else {
                let finishing = device.settings?.fastConnect == true && device.settings?.display != nil
                if finishing {
                    Text("To reconnect automatically, share the saved display once on the same Wi-Fi.")
                }
                Button(action: primary) {
                    Label(finishing ? "Finish Setup" : "Choose What to Share…", systemImage: "display")
                }.buttonStyle(HorizonAction())
            }
        }
    }

    private var desktopButton: some View {
        Button(action: primary) {
            Label(retry ? "Try Again" : "Connect", systemImage: retry ? "arrow.clockwise" : "display")
                .padding(.vertical, textSize.isAccessibilitySize ? 10 : 0)
                .frame(maxWidth: .infinity, minHeight: 44)
        }.buttonStyle(HorizonAction())
            .accessibilityLabel(retry ? "Try connecting to \(device.title) again" : "Connect to \(device.title)")
    }

    @ViewBuilder private var summary: some View {
        if !device.isViewer {
            Label {
                Text(
                    detected
                        ? (device.healthOnly ? "Nearby · Monitor only" : "Seen nearby")
                        : searching && !device.healthOnly ? "Looking nearby…" : device.subtitle)
            } icon: {
                if detected || searching && !device.healthOnly {
                    Image(systemName: detected ? "checkmark.circle" : "magnifyingglass")
                } else {
                    Image(systemName: "lock.fill")
                }
            }
            .font(.subheadline.weight(.medium))
            .foregroundStyle(detected ? HorizonStyle.success : HorizonStyle.secondaryText)
            .contentTransition(reduceMotion ? .identity : .opacity)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: detected)
        }
        if !inputReady && device.settings?.control == true {
            Text("Keyboard and mouse unavailable")
                .font(.callout).foregroundStyle(HorizonStyle.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        } else if device.isViewer {
            #if os(macOS)
                if device.key.hasBiometricGrant && device.key.remoteAccessOn {
                    let monitoring = device.key.statusApproval.map(HealthSharing.monitoring) == true
                    let control = device.settings?.control == true
                    Text(
                        device.healthOnly
                            ? "Monitor only · Screen private"
                            : monitoring
                                ? (control ? "Monitor and control" : "Monitor and view screen")
                                : (control ? "Screen control" : "View screen only")
                    )
                    .font(.callout).foregroundStyle(HorizonStyle.secondaryText)
                    if let alternate = device.key.backupDisplay {
                        Text(alternate == ViewerSettings.phoneWorkspace
                            ? "Backup · Phone Workspace" : "Backup · Built-in display")
                            .font(.callout).foregroundStyle(HorizonStyle.secondaryText)
                    }
                } else if !device.key.hasBiometricGrant {
                    Text(device.subtitle).font(.callout).foregroundStyle(HorizonStyle.secondaryText)
                }
            #else
                Text(device.subtitle).font(.callout).foregroundStyle(HorizonStyle.secondaryText)
            #endif
        }
        if !device.isViewer, let last = ActivityLog.entries.first(where: { $0.tag == device.id }) {
            Text("Last used \(last.date, format: .relative(presentation: .named))").font(.caption).foregroundStyle(
                .secondary)
        }
    }
    @ViewBuilder private var deviceName: some View {
        let name = Text(device.title)
        if expanded {
            ViewThatFits(in: .horizontal) {
                name.font(.title.bold()).fixedSize()
                name.font(.title2.bold()).fixedSize(horizontal: false, vertical: true)
            }
        } else {
            name.font(.title3.bold()).fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder private var options: some View {
        Button("Rename Mac…", systemImage: "pencil") {
            alias = device.title
            editing = true
        }
        Button(
            device.favorite ? "Remove Favorite" : "Add Favorite",
            systemImage: device.favorite ? "star.slash" : "star"
        ) {
            UserDefaults.standard.set(!device.favorite, forKey: "favorite." + device.id)
            refresh()
        }
        Divider()
        #if os(iOS)
            if MacLoginKeychain.hasSaved(device.id) {
                Button("Remove Saved Password", systemImage: "key.slash", role: .destructive) {
                    removalFailed = !MacLoginKeychain.remove(device.id)
                    refresh()
                }
            }
            Button("Remove Biometric Access", systemImage: "lock.slash", role: .destructive) {
                removalFailed = !BiometricAccess.remove(device.id)
                if !removalFailed {
                    CellularHistory.shared.remove(device.id)
                    PhoneSummary.clear(device.id)
                    MonitorHistory.cancel(device.id)
                    MonitorHistory.clear(device.id)
                }
                refresh()
            }
        #endif
        Button("Forget Mac…", systemImage: "trash", role: .destructive, action: forget)
    }

    private var optionsMenu: some View {
        Menu {
            options
        } label: {
            Image(systemName: "ellipsis.circle").font(.title3).foregroundStyle(HorizonStyle.secondaryText)
                .frame(width: DashboardText.target, height: DashboardText.target)
                .contentShape(Rectangle())
        }.menuIndicator(.hidden).buttonStyle(.plain).accessibilityLabel("Options for \(device.title)")
            #if os(macOS)
                .menuStyle(.borderlessButton).fixedSize()
            #endif
    }

    #if os(iOS)
        private var phoneHome: some View {
            VStack(spacing: 24) {
                if vertical != .compact && !textSize.isAccessibilitySize {
                    DevicePortrait(mac: device.title, reveal: true)
                        .frame(maxWidth: 248)
                }
                VStack(spacing: 5) {
                    Menu {
                        options
                    } label: {
                        HStack(spacing: 8) {
                            if device.favorite {
                                Image(systemName: "star.fill").font(.headline).foregroundStyle(
                                    HorizonStyle.warning
                                )
                                .accessibilityLabel("Favorite")
                            }
                            deviceName.foregroundStyle(HorizonStyle.text)
                            Image(systemName: "chevron.down.circle.fill").symbolRenderingMode(.hierarchical)
                                .foregroundStyle(HorizonStyle.secondaryText).font(.title3)
                        }.frame(minHeight: 44).contentShape(Rectangle())
                    }
                    .menuIndicator(.hidden)
                    .accessibilityLabel(device.title + ", Mac options")
                    .accessibilityAddTraits(.isHeader)
                    summary
                }.multilineTextAlignment(.center).privacySensitive()
                phoneActions
                LastHealth(id: device.id)
            }.frame(maxWidth: .infinity)
        }

        @ViewBuilder private var phoneActions: some View {
            let stacked = textSize.isAccessibilitySize || featured
            let layout = stacked ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 10))
            layout {
                Button(action: checkStatus) {
                    actionLabel(
                        "Monitor", detail: "Check health privately", symbol: "waveform.path.ecg", main: true)
                }.buttonStyle(DeviceActionStyle(primary: true))
                    .accessibilityHint("Check your Mac without sharing its screen.")
                if !device.healthOnly {
                    Button(action: primary) {
                        actionLabel(
                            retry ? "Retry Desktop" : "Open Desktop",
                            detail: "View your Mac’s screen", symbol: "display", main: false)
                    }.buttonStyle(DeviceActionStyle(primary: false))
                }
            }
        }

        @ViewBuilder private func actionLabel(_ name: String, detail: String, symbol: String, main: Bool)
            -> some View
        {
            if featured {
                HStack(spacing: 14) {
                    if !textSize.isAccessibilitySize {
                        Image(systemName: symbol).font(.title2.weight(.medium)).frame(width: 30)
                            .foregroundStyle(main ? HorizonStyle.primaryInk : HorizonStyle.action)
                            .accessibilityHidden(true)
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        Text(name).font(.headline).fixedSize(horizontal: false, vertical: true)
                        Text(detail).font(.subheadline).fixedSize(horizontal: false, vertical: true)
                            .foregroundStyle(main ? HorizonStyle.primaryInk : HorizonStyle.secondaryText)
                    }
                    Spacer(minLength: 0)
                    if !textSize.isAccessibilitySize {
                        Image(systemName: "arrow.forward").font(.body.weight(.semibold)).accessibilityHidden(true)
                    }
                }.padding(.horizontal, 18).padding(.vertical, 15)
            } else {
                Text(name).font(.subheadline.weight(.semibold)).padding(8)
            }
        }
    #endif

    @ViewBuilder private var contents: some View {
        #if os(iOS)
            if featured && !device.isViewer { phoneHome } else { deviceRow }
        #else
            deviceRow
        #endif
    }

    @ViewBuilder private var deviceRow: some View {
        if device.isViewer {
            VStack(alignment: .leading, spacing: 12) {
                // Reserve the same columns for every status, including when
                // the sheet is open. Only the available width changes layout.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 16) {
                        deviceIdentity.frame(minWidth: 196, maxWidth: .infinity, alignment: .leading)
                        viewerStatus.frame(width: 168, alignment: .leading)
                        settingsButton
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        deviceIdentity
                        HStack {
                            viewerStatus
                            Spacer(minLength: 8)
                            settingsButton
                        }
                    }
                }.font(.body.weight(.medium))
                if textSize.isAccessibilitySize { summary }
                viewerSetup.font(.callout).foregroundStyle(HorizonStyle.secondaryText)
            }
            .padding(.vertical, 16)
            .accessibilityElement(children: .contain)
        } else {
            stackedRow
        }
    }

    private var deviceIdentity: some View {
        HStack(alignment: .center, spacing: 12) {
            if !textSize.isAccessibilitySize && !expanded {
                if device.isViewer && device.symbol != "iphone" {
                    Image(systemName: device.symbol).font(.title2).frame(width: 36, height: 52)
                        .accessibilityHidden(true)
                } else if device.isViewer {
                    DevicePortrait(.phone).frame(width: 26).padding(.horizontal, 5)
                } else {
                    DevicePortrait(mac: device.title).frame(width: 64)
                }
            }
            VStack(alignment: .leading, spacing: expanded ? 8 : 4) {
                if duplicateName {
                    Text("Same name · ID ending " + String(device.peer.suffix(6))).font(
                        .caption.monospacedDigit())
                    Button("Give a unique name…") {
                        if device.isViewer {
                            manage()
                        } else {
                            alias = device.title
                            editing = true
                        }
                    }.buttonStyle(.borderless)
                }
                HStack {
                    deviceName.foregroundStyle(HorizonStyle.text)
                    if device.favorite {
                        Image(systemName: "star.fill").foregroundStyle(HorizonStyle.warning)
                            .accessibilityLabel(
                                "Favorite")
                    }
                }
                if !textSize.isAccessibilitySize { summary }
            }
            .multilineTextAlignment(.leading)
            .accessibilityElement(children: duplicateName ? .contain : .combine)
        }
    }

    private var stackedRow: some View {
        VStack(alignment: .leading, spacing: expanded ? 20 : 12) {
            HStack(spacing: 12) {
                deviceIdentity
                Spacer(minLength: 0)
                optionsMenu
            }
            if textSize.isAccessibilitySize { summary }
            #if os(iOS)
                LastHealth(id: device.id)
                phoneActions
            #else
                Button("Monitor", systemImage: "house", action: checkStatus).controlSize(.large)
                    .buttonStyle(.borderedProminent)
                if !device.healthOnly { desktopButton }
            #endif
        }.padding(.vertical, expanded ? 0 : 15)
    }

    var body: some View {
        contents
            .alert("Unlock your device and retry removing biometric access.", isPresented: $removalFailed) {
                Button("OK") {}
            }
            .contextMenu {
                if device.isViewer {
                    Button("Device Settings…", systemImage: "slider.horizontal.3", action: manage)
                } else {
                    Button("Rename Mac…", systemImage: "pencil") {
                        alias = device.title
                        editing = true
                    }
                }
                Button(device.favorite ? "Remove Favorite" : "Add Favorite", systemImage: "star") {
                    UserDefaults.standard.set(!device.favorite, forKey: "favorite." + device.id)
                    refresh()
                }
            }
            .alert("Rename Mac", isPresented: $editing) {
                TextField("Mac name", text: $alias)
                Button("Cancel", role: .cancel) {}
                Button("Save") {
                    UserDefaults.standard.set(
                        DeviceLabel.clean(alias),
                        forKey: "alias." + device.id)
                    refresh()
                }
            }
    }
}

#if os(iOS)
    private struct DeviceActionStyle: ButtonStyle {
        let primary: Bool
        @Environment(\.accessibilityReduceMotion) private var reduced
        @Environment(\.colorSchemeContrast) private var contrast

        func makeBody(configuration: Configuration) -> some View {
            let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
            configuration.label
                .multilineTextAlignment(.leading)
                .foregroundStyle(primary ? HorizonStyle.primaryInk : HorizonStyle.text)
                .frame(maxWidth: .infinity, minHeight: 48)
                .background(primary ? HorizonStyle.primaryFill : HorizonStyle.panel, in: shape)
                .overlay { if contrast == .increased { shape.strokeBorder(HorizonStyle.text) } }
                .contentShape(shape)
                .brightness(configuration.isPressed ? -0.08 : 0)
                .scaleEffect(configuration.isPressed && !reduced ? 0.985 : 1)
                .animation(reduced ? nil : .smooth(duration: 0.15), value: configuration.isPressed)
        }
    }

    struct CellularCheck: View {
        let device: TrustedDevice
        let monitor, desktop: () -> Void
        @State private var usingCell = false
        @State private var manual = false
        @Environment(\.dismiss) private var dismiss
        @State private var running = true
        @State private var result: String?
        @State private var reached = false
        @State private var step = DiscoveryStep.checking

        var body: some View {
            NavigationStack {
                ScrollView {
                    VStack(spacing: 20) {
                        MacIdentity(name: device.title) { EmptyView() }
                        if running {
                            ConnectionSweep()
                            Text(step.message)
                        } else {
                            Text(
                                result ?? "No recent result."
                            )
                            if let last = CellularHistory.shared.results[device.id] {
                                ReadingLabel(
                                    text: last.success ? "Direct connection available" : "No direct connection",
                                    tone: last.success ? .good : .caution)
                                Text(last.date, format: .dateTime.month().day().hour().minute()).font(.caption)
                            }
                            if !reached {
                                Text(
                                    FallbackOffer.enabled
                                        ? "This test only checks the direct route. Monitor can also try encrypted fallback."
                                        : "This test only checks the direct route. Encrypted fallback is off on this iPhone."
                                ).font(.callout).foregroundStyle(.secondary)
                            }
                            Button("Check again") {
                                reached = false
                                step = .checking
                                running = true
                            }.buttonStyle(HorizonAction()).disabled(CellularHistory.shared.busy != nil)
                            DisclosureGroup(
                                device.healthOnly ? "Test Monitor" : "Test Monitor and Desktop",
                                isExpanded: $manual
                            ) {
                                AwayChecklist(
                                    device: device, usingCell: usingCell, monitor: monitor, desktop: desktop
                                )
                                .padding(.top, 12)
                            }.multilineTextAlignment(.leading)
                            Divider()
                            CellularTestPreference()
                        }
                    }
                    .padding(.horizontal, 20).padding(.vertical, 16).multilineTextAlignment(.center)
                }.background(HorizonStyle.canvas.ignoresSafeArea()).tint(HorizonStyle.action)
                    .task {
                        let path = NWPathMonitor()
                        path.start(queue: DispatchQueue(label: "Horizon.test.route"))
                        defer { path.cancel() }
                        while !Task.isCancelled {
                            let current = path.currentPath
                            usingCell =
                                current.status == .satisfied && current.usesInterfaceType(.cellular)
                                && !current.usesInterfaceType(.wifi) && !current.usesInterfaceType(.wiredEthernet)
                            try? await Task.sleep(for: .milliseconds(500))
                        }
                    }
                    .navigationTitle("Diagnostics")
                    .navigationBarTitleDisplayMode(
                        .inline
                    )
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button(running ? "Cancel" : "Done") { dismiss() }
                        }
                    }
                    .task(id: running) {
                        guard running else { return }
                        defer { running = false }
                        guard CellularHistory.shared.begin(device.id) else {
                            result = "Another check is running. Try again in a moment."
                            return
                        }
                        defer { CellularHistory.shared.finish() }
                        do {
                            try await InternetDiscovery.checkCellular(pair: device.key) { status in
                                Task { @MainActor in step = status }
                            }
                            try Task.checkCancellation()
                            reached = true
                            CellularHistory.shared.record(true, for: device.id)
                            result =
                                "Your Mac replied directly over cellular. No desktop or microphone was opened."
                        } catch {
                            guard !Task.isCancelled else { return }
                            CellularHistory.shared.record(false, for: device.id)
                            // Show the real connection test separately from
                            // the direct-only probe. It requires a user gesture.
                            manual = usingCell && FallbackOffer.enabled
                            result = InternetDiscovery.explanation(error)
                        }
                    }
            }
        }
    }
#endif
