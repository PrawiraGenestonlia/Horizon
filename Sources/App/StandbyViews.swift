import SwiftUI

#if SWIFT_PACKAGE
    import HorizonKit
#endif

// Keep the same view while discovery, authentication and display setup advance.
// A saved Mac can still require manual confirmation. Show those digits only
// on request, so a quick approval never briefly exposes them.
struct SavedConnectionProgress: View {
    let deadline: ContinuousClock.Instant?
    let code: String?
    let displayPending: Bool
    let hint: String?
    let cancel: () -> Void
    @State private var showCode = false
    @State private var needsHelp = false

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                HorizonSymbol(symbol: "display", size: 64)
                Text("Connecting to your Mac").font(.title2.bold())
                ProgressView().controlSize(.regular)
                VStack(spacing: 8) {
                    if let hint {
                        Text(hint).foregroundStyle(.orange)
                    } else if needsHelp && displayPending {
                        Text("Choose a display on your Mac if prompted.")
                    } else if needsHelp, let code {
                        if showCode {
                            Text(String(code.prefix(3)) + " " + String(code.suffix(3)))
                                .font(.largeTitle.bold().monospacedDigit()).foregroundStyle(.primary)
                                .privacySensitive().accessibilityLabel(
                                    code.map(String.init).joined(separator: " "))
                            Text("Approve on the Mac only if the numbers match.")
                        } else {
                            Button("Compare Codes", systemImage: "number.square") { showCode = true }
                                .frame(minHeight: 44)
                        }
                    } else if needsHelp, let deadline {
                        SearchCountdown(end: deadline)
                        Text("Check that Horizon is sharing or in standby on your Mac.")
                    }
                }.font(.callout).foregroundStyle(.secondary).frame(minHeight: 54)
                Button("Cancel", role: .cancel, action: cancel).frame(minHeight: 44)
                    .keyboardShortcut(.escape, modifiers: [])
            }
            .multilineTextAlignment(.center).frame(maxWidth: 345).padding(24).frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize).defaultScrollAnchor(.center, for: .alignment)
        .background(HorizonBackdrop().ignoresSafeArea())
        .task {
            try? await Task.sleep(for: .seconds(2))
            if !Task.isCancelled { needsHelp = true }
        }
    }
}

struct SearchCountdown: View {
    let end: ContinuousClock.Instant
    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { _ in
            let left = ContinuousClock.now.duration(to: end)
            let seconds = max(0, left.components.seconds + (left.components.attoseconds > 0 ? 1 : 0))
            Label("Searching · \(seconds)s left", systemImage: "antenna.radiowaves.left.and.right")
                .font(.subheadline.weight(.medium)).monospacedDigit()
                .padding(.horizontal, 14).padding(.vertical, 8)
                .background(.thinMaterial, in: Capsule())
        }
    }
}

struct RecoveryStatus: View {
    let request: Request
    let verifying: Bool
    var paused = false
    let cancel: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var headline: String {
        if request.scanDeadline != nil { return "Waiting for Wi-Fi" }
        if paused { return "Standby paused" }
        if request.standby?.whileOpen == true { return "Ready to connect" }
        if let gate = request.standby { return gate.automatic ? "Auto standby" : "Remote standby" }
        return "Reconnecting"
    }
    private var detail: String {
        if paused { return "Standby resumes when this Mac is awake and unlocked. Your screen is private." }
        if let standby = request.standby {
            if verifying { return "Verifying the paired viewer. Enter the passphrase on that device." }
            if standby.whileOpen {
                let name = request.secret.settings(for: request.device.fingerprint).name
                let viewer = name.isEmpty ? "your paired device" : name
                let route =
                    standby.localOnly
                    ? "Join the same Wi-Fi."
                    : standby.useSavedRoute ? "Nearby or on the saved private route." : "Keep Wi-Fi on nearby."
                return "On \(viewer), tap Connect and enter your master passphrase. \(route)"
            }
            return standby.useSavedRoute
                ? "Waiting nearby and checking the saved private route. Your screen is private."
                : "Waiting for your paired device nearby. Your screen is private."
        }
        if verifying { return "Verifying your saved connection…" }
        if !request.host, request.searchDeadline != nil {
            return "Checking for your Mac again on the current network."
        }
        if !request.host, request.remoteEnabled {
            return
                "Keep Wi-Fi on. If your Mac is on Horizon’s home screen, choose Start Sharing or Remote Standby there."
        }
        if request.remoteEnabled {
            return "Keep Wi-Fi on and Horizon open. Nearby devices can reconnect without joining the same Wi-Fi."
        }
        return "Keep Horizon open on both devices and join the same Wi-Fi."
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                PairedDisplays().frame(maxWidth: 238)
                HStack(spacing: 10) {
                    Image(
                        systemName: request.standby == nil
                            ? "antenna.radiowaves.left.and.right" : "lock.shield.fill"
                    )
                    .font(.title).foregroundStyle(.tint)
                    .symbolEffect(.pulse, isActive: !reduceMotion && request.standby == nil)
                    .accessibilityHidden(true)
                    Text(headline).font(.largeTitle.bold())
                }
                Text(detail).foregroundStyle(.secondary)
                if request.standby?.whileOpen == true {
                    Label("While Horizon is open", systemImage: "lock.shield")
                        .font(.headline).foregroundStyle(.secondary)
                    Text("No screen is shared until your device verifies the passphrase.")
                        .font(.callout).foregroundStyle(.secondary)
                } else if let end = request.scanDeadline ?? request.searchDeadline ?? request.recoveryDeadline {
                    TimelineView(.periodic(from: .now, by: 1)) { _ in
                        let seconds = max(0, Int(ContinuousClock.now.duration(to: end).components.seconds))
                        Text(
                            Duration.seconds(seconds).formatted(
                                .time(
                                    pattern: seconds >= 3600
                                        ? .hourMinuteSecond : .minuteSecond)) + " remaining"
                        )
                        .monospacedDigit().font(.headline).padding(.horizontal, 14)
                        .frame(minHeight: 36).background(.thinMaterial, in: Capsule())
                    }
                }
                Button(request.standby == nil ? "Cancel" : "End Standby", role: .cancel, action: cancel)
                    .keyboardShortcut(.escape, modifiers: []).controlSize(.large)
            }.frame(maxWidth: 380).padding(24).frame(maxWidth: .infinity)
        }.defaultScrollAnchor(.center, for: .alignment).multilineTextAlignment(.center)
            .scrollBounceBehavior(.basedOnSize).background(HorizonBackdrop().ignoresSafeArea())
    }
}

struct StandbyPassphrase: View {
    let attempts: Int
    let submit: (String) -> Void
    let cancel: () -> Void
    @State private var entry = ""
    @FocusState private var focused: Bool
    @State private var sent = false
    private var checking: Bool { attempts < 1 || sent }
    private func send() {
        guard !checking, !entry.isEmpty, entry.utf8.count <= 256 else { return }
        sent = true
        submit(entry)
        entry = ""
    }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HorizonSymbol(symbol: "key.fill", size: 56).horizonEntrance()
                Text("Remote access").font(.largeTitle.bold())
                Text(
                    "Enter the passphrase you set on your Mac. Auto standby uses the same master passphrase after a drop."
                )
                .foregroundStyle(.secondary)
                SecureField("Remote passphrase", text: $entry)
                    .textFieldStyle(.roundedBorder).controlSize(.large).focused($focused)
                    .disabled(checking).onSubmit(send).privacySensitive()
                    #if os(iOS)
                        .textInputAutocapitalization(.never).autocorrectionDisabled().submitLabel(.go)
                    #endif
                if attempts == 1 || attempts == 2 {
                    Text(attempts == 1 ? "One attempt left." : "Passphrase didn’t match. Two attempts left.")
                        .foregroundStyle(.orange)
                }
                Button(action: send) {
                    Text(checking ? "Verifying…" : "Connect").frame(maxWidth: .infinity)
                }.buttonStyle(HorizonAction())
                    .disabled(checking || entry.isEmpty || entry.utf8.count > 256)
                Button("Cancel", role: .cancel, action: cancel).frame(maxWidth: .infinity, minHeight: 44)
                    .controlSize(.large)
            }.frame(maxWidth: 370).padding(24).frame(maxWidth: .infinity)
        }.defaultScrollAnchor(.center, for: .alignment)
            .background(HorizonBackdrop().ignoresSafeArea())
            .onAppear { focused = true }
            .onChange(of: attempts) {
                if attempts > 0 {
                    sent = false
                    focused = true
                }
            }
            .onDisappear { entry = "" }
    }
}

#if os(macOS)
    enum StandbyAccess {
        static var ready: Bool { unlocked && CGPreflightScreenCaptureAccess() }
        static var unlocked: Bool {
            guard let state = CGSessionCopyCurrentDictionary() as? [String: Any],
                state[kCGSessionOnConsoleKey as String] as? Bool == true,
                state[kCGSessionLoginDoneKey as String] as? Bool == true,
                let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier,
                front != "com.apple.loginwindow", front != "com.apple.ScreenSaver.Engine",
                CGDisplayIsAsleep(CGMainDisplayID()) == 0
            else { return false }
            return true
        }
    }

    struct StandbySetup: View {
        @Environment(\.dismiss) private var dismiss
        let name: String
        let settings: ViewerSettings
        let route: String?
        var whileSharing = false
        let start: (Request) -> Void
        @State private var automatic = false
        private var returnsOnLoss: Bool { hours == nil || whileSharing || automatic }
        @State private var capture = CGPreflightScreenCaptureAccess()
        @State private var phrase = ""
        @State private var confirm = ""
        @State private var hours: Int?
        @State private var useRoute = false
        @State private var busy = false
        @State private var error: String?
        @State private var worker: Task<Void, Never>?

        private var permitted: Bool {
            settings.fastConnect && settings.display != nil && capture
        }
        private enum Field { case phrase, confirm }
        @FocusState private var focus: Field?
        @State private var attempted = false
        private var validation: RemoteStandby.Validation {
            RemoteStandby.validation(phrase, confirmation: confirm)
        }
        private var feedback: String {
            switch validation {
            case .empty: "Use at least 15 characters, including 6 different characters."
            case .tooShort(let missing):
                missing == 1 ? "Add 1 more character to reach 15." : "Add \(missing) more characters to reach 15."
            case .tooLong: "Shorten your passphrase to 256 bytes or fewer."
            case .tooSimilar: "Use at least 6 different characters."
            case .confirm: "Type the same passphrase in the second field."
            case .mismatch: "The passphrases don’t match. Check the second field."
            case .ready: "Passphrases match. Ready to start."
            }
        }
        private var warning: Bool {
            attempted || (!phrase.isEmpty && validation != .confirm && validation != .ready)
        }
        private var accessSummary: String {
            let input = settings.control && MacControlAccess.current == .ready ? "Keyboard and mouse" : "View only"
            return ["Saved display", input, settings.sound ? "Mac audio" : "Audio off"].joined(separator: "  ·  ")
        }
        var body: some View {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    HorizonSymbol(symbol: "lock.shield.fill", size: 40)
                    Text(whileSharing ? "Auto standby" : "Remote standby").font(.title.bold())
                }
                Text(
                    hours == nil
                        ? "Let \(name) reconnect with your master passphrase, even days later. Sleep and lock pause access until this Mac is awake and unlocked."
                        : whileSharing
                            ? "If the connection drops, \(name) can reconnect with your master passphrase. Stop Sharing ends access."
                            : "Let \(name) connect with a passphrase. Locking or sleeping this Mac ends timed standby."
                )
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Divider()
                if !settings.fastConnect {
                    Label(
                        "Pair on the same network and turn on quick connect in Manage Access first.",
                        systemImage: "exclamationmark.triangle"
                    )
                    .fixedSize(horizontal: false, vertical: true)
                } else if settings.display == nil {
                    Text("Start Sharing, select a display, then save that display in Viewer Settings.")
                        .fixedSize(horizontal: false, vertical: true)
                } else if !capture {
                    Text("Allow Screen Recording so Horizon can open only your previously selected display.")
                        .fixedSize(horizontal: false, vertical: true)
                    Button("Request Screen Recording…") { capture = CGRequestScreenCaptureAccess() }
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 12) {
                            Label(accessSummary, systemImage: "display").font(.headline)
                            HStack {
                                Text("Availability").font(.headline)
                                Spacer()
                                Picker("Availability", selection: $hours) {
                                    Text("While Horizon is open").tag(nil as Int?)
                                    Divider()
                                    ForEach(RemoteStandby.durations, id: \.self) { value in
                                        if value == 1 {
                                            Text("1 hour").tag(Optional(value))
                                        } else if value <= 24 {
                                            Text("\(value) hours").tag(Optional(value))
                                        } else {
                                            Text("\(value / 24) days").tag(Optional(value))
                                        }
                                    }
                                }.labelsHidden().pickerStyle(.menu).frame(width: 200)
                            }
                            if hours == nil {
                                Text(
                                    "No time limit. Leave Horizon open or minimized. End Standby, Stop Sharing or quitting Horizon turns it off."
                                )
                                .font(.callout).foregroundStyle(.secondary).fixedSize(
                                    horizontal: false, vertical: true)
                            } else if !whileSharing {
                                HStack {
                                    Text("Auto standby").font(.headline)
                                    Spacer()
                                    Toggle("Auto standby", isOn: $automatic).labelsHidden().toggleStyle(.switch)
                                }
                                Text(
                                    automatic
                                        ? "After a drop, reconnect with the same passphrase. Stop Sharing or Disconnect & End Standby ends access."
                                        : "Turn on to wait for your device again after a connection drops."
                                )
                                .font(.callout).foregroundStyle(.secondary).fixedSize(
                                    horizontal: false, vertical: true)
                            } else {
                                Text("The timer also limits this session. Locking or sleeping ends access.")
                                    .font(.callout).foregroundStyle(.secondary).fixedSize(
                                        horizontal: false, vertical: true)
                            }
                            if !settings.remote {
                                Label(
                                    "Your paired device must be on the same local network.",
                                    systemImage: "wifi"
                                )
                                .foregroundStyle(.secondary)
                            } else if let route {
                                Toggle("Check the saved private route", isOn: $useRoute)
                                Text(
                                    "Checks \(route) every 20 seconds. Only enable this for your viewer’s current address."
                                )
                                .foregroundStyle(.secondary).font(.callout).privacySensitive()
                            } else {
                                Label(
                                    "Nearby only. Mobile data alone can’t reach your home network.",
                                    systemImage: "wifi"
                                ).foregroundStyle(.secondary)
                            }
                            Divider()
                            VStack(alignment: .leading, spacing: 8) {
                                Text(returnsOnLoss ? "Master passphrase" : "Remote passphrase").font(.headline)
                                SecureField("At least 15 characters", text: $phrase)
                                    .focused($focus, equals: .phrase)
                                    .accessibilityLabel("New Horizon passphrase")
                                    .onSubmit { focus = .confirm }
                                SecureField("Confirm passphrase", text: $confirm)
                                    .focused($focus, equals: .confirm)
                                    .onSubmit(enable)
                            }.controlSize(.large).privacySensitive()
                            Text("Use a unique phrase. Three failed attempts end standby.")
                                .foregroundStyle(.secondary).font(.callout)
                        }.fixedSize(horizontal: false, vertical: true)
                            .padding(.horizontal, 5).padding(.vertical, 4)
                            .frame(maxWidth: .infinity, alignment: .leading).disabled(busy)
                    }.scrollBounceBehavior(.basedOnSize).frame(
                        height: (whileSharing ? 290 : 338) + (route == nil ? 0 : 32))
                    if !busy {
                        Label(
                            error ?? feedback,
                            systemImage: error != nil
                                ? "exclamationmark.triangle.fill"
                                : validation == .ready
                                    ? "checkmark.circle.fill"
                                    : warning ? "exclamationmark.circle.fill" : "info.circle"
                        )
                        .foregroundStyle(
                            error != nil
                                ? Color.orange
                                : validation == .ready
                                    ? .green
                                    : warning ? .orange : .secondary
                        )
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityElement(children: .combine)
                    } else {
                        ProgressView("Preparing standby…").controlSize(.small)
                    }
                }
                Divider()
                HStack {
                    Spacer()
                    Button("Cancel", role: .cancel) {
                        worker?.cancel()
                        dismiss()
                    }.keyboardShortcut(.cancelAction)
                    if permitted {
                        Button(
                            busy ? "Preparing…" : whileSharing ? "Enable Auto Standby" : "Start Standby",
                            action: enable
                        )
                        .buttonStyle(.borderedProminent)
                        .disabled(busy)
                        .keyboardShortcut(.defaultAction)
                    }
                }.controlSize(.large)
            }.padding(22).frame(width: 500).textFieldStyle(.roundedBorder)
                .background(HorizonBackdrop().opacity(0.66))
                .onChange(of: phrase) {
                    error = nil
                    attempted = false
                }
                .onChange(of: confirm) {
                    error = nil
                    attempted = false
                }
                .onDisappear {
                    worker?.cancel()
                    phrase = ""
                    confirm = ""
                }
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) {
                    _ in capture = CGPreflightScreenCaptureAccess()
                }
        }

        private func enable() {
            guard !busy, permitted, let display = settings.display else { return }
            guard validation == .ready else {
                attempted = true
                focus = validation == .confirm || validation == .mismatch ? .confirm : .phrase
                return
            }
            busy = true
            error = nil
            let password = phrase
            let duration = hours
            let routeEnabled = useRoute
            let auto = returnsOnLoss
            worker = Task {
                defer { busy = false }
                do {
                    let device = try DeviceIdentity.local()
                    guard let (pin, secret) = try PairSecret.restore(host: true),
                        secret.settings(for: device.fingerprint) == settings, secret.lastRoute == route,
                        StandbyAccess.ready
                    else {
                        error = "Check your saved display and device permissions, then try again."
                        return
                    }
                    let localOnly = !settings.remote
                    let gate = try await Task.detached(priority: .userInitiated) {
                        try RemoteStandby(
                            passphrase: password, peer: pin, pairing: secret, display: display,
                            hours: duration, useSavedRoute: routeEnabled, automatic: auto, localOnly: localOnly)
                    }.value
                    guard !Task.isCancelled, StandbyAccess.ready else {
                        gate.cancel()
                        if !Task.isCancelled { error = "Check Screen Recording and keep this Mac unlocked." }
                        return
                    }
                    let request = Request(
                        device: device, pin: pin, address: secret.privateAddress ?? "",
                        host: true, secret: secret, macInitiates: true,
                        recoveryDeadline: gate.expires ?? RecoveryPlan.deadline(remote: true),
                        standby: gate)
                    start(request)
                    dismiss()
                } catch { self.error = "Couldn’t start standby. Check the saved viewer and try again." }
            }
        }
    }
#endif
