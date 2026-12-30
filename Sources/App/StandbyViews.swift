import SwiftUI

#if SWIFT_PACKAGE
    import HorizonKit
#endif

// One destination stays in view as the saved session advances. Keep the
// verification code offscreen unless the Mac is still waiting after two seconds.
struct SavedConnectionProgress: View {
    let macName: String
    let deadline: ContinuousClock.Instant?
    let code: String?
    let verifying: Bool
    let displayPending: Bool
    let hint: String?
    var discovery: DiscoveryStep?
    var monitor = false
    let cancel: () -> Void
    @State private var stableCode: String?
    @State private var waitingForDisplay = false
    @State private var slowSearch = false

    private var compare: Bool { !displayPending && code != nil && code == stableCode }
    private var searching: Bool { !verifying && !displayPending && !compare }
    private var status: String {
        if displayPending { return waitingForDisplay ? "Waiting for the display…" : "Opening desktop…" }
        if compare { return "Compare the code on your Mac" }
        if verifying { return "Verifying your Mac…" }
        if discovery?.failure != nil { return "Checking nearby…" }
        if case .retry(let status) = discovery { return status }
        if discovery == .retryingLink { return "Reconnecting…" }
        if discovery?.foundMac == true { return "Securing connection…" }
        if discovery == nil, let hint { return hint }
        if slowSearch { return "Waiting for your Mac…" }
        return "Connecting…"
    }

    var body: some View {
        ConnectionScene(
            name: macName, status: status, active: !compare && !waitingForDisplay,
            searchEnd: searching ? deadline : nil, monitor: monitor, discovery: discovery, cancel: cancel
        ) {
            if compare, let code {
                Text(String(code.prefix(3)) + " " + String(code.suffix(3)))
                    .font(.largeTitle.bold().monospacedDigit())
                    .privacySensitive().accessibilityLabel(code.map(String.init).joined(separator: " "))
                Text("Approve only if the numbers match.")
            } else if slowSearch && searching && discovery?.foundMac != true && discovery?.failure == nil {
                Text(
                    monitor
                        ? "Monitor works while your Mac is awake, even with the screen locked."
                        : "The display can sleep. If your Mac is locked, use Monitor or unlock the Mac to control it."
                )
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            } else if monitor {
                Label("Monitor only · Screen private", systemImage: "lock.fill").foregroundStyle(.secondary)
            }
        }
        .task(id: code) {
            stableCode = nil
            guard let code else { return }
            try? await Task.sleep(for: .seconds(2))
            if !Task.isCancelled { stableCode = code }
        }
        .task(id: displayPending) {
            waitingForDisplay = false
            guard displayPending else { return }
            try? await Task.sleep(for: .seconds(2))
            if !Task.isCancelled { waitingForDisplay = true }
        }
        .task {
            try? await Task.sleep(for: .seconds(8))
            if !Task.isCancelled { slowSearch = true }
        }
    }
}

private struct ConnectionScene<Detail: View>: View {
    let name: String
    let status: String
    var active = true
    var searchEnd: ContinuousClock.Instant?
    var monitor = false
    var discovery: DiscoveryStep?
    let cancel: () -> Void
    @ViewBuilder let detail: Detail
    @State private var showingHelp = false
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.dynamicTypeSize) private var textSize
    #if os(iOS)
        @Environment(\.verticalSizeClass) private var heightClass
    #endif

    @Environment(\.colorSchemeContrast) private var contrast
    private var palette: HorizonStyle {
        HorizonStyle(dark: scheme == .dark, increasedContrast: contrast == .increased)
    }
    private var compact: Bool {
        #if os(iOS)
            textSize.isAccessibilitySize || heightClass == .compact
        #else
            textSize.isAccessibilitySize
        #endif
    }
    private var title: String {
        // Keep the product suffix together when a long name wraps.
        guard !textSize.isAccessibilitySize,
            let model = ["MacBook Pro", "MacBook Air", "Mac mini", "Mac Studio", "Mac Pro"].first(where: {
                name.hasSuffix($0)
            })
        else { return name }
        return String(name.dropLast(model.count)) + model.replacingOccurrences(of: " ", with: "\u{a0}")
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                if let searchEnd {
                    Button {
                        showingHelp = true
                    } label: {
                        Image(systemName: "questionmark").font(.system(size: 18, weight: .semibold))
                            .frame(width: 44, height: 44).contentShape(Circle())
                    }
                    .buttonStyle(.plain).horizonGlass(interactive: true)
                    .accessibilityLabel("Connection Help").help("Connection Help")
                    .sheet(isPresented: $showingHelp) {
                        RouteGuide(paired: true, state: .searching, deadline: searchEnd, monitor: monitor,
                            milestone: discovery.map(SupportSummary.Milestone.init))
                    }
                }
            }
            .frame(height: 44).padding(.horizontal, 22).padding(.top, 10)
            ScrollView {
                VStack(spacing: 0) {
                    if !compact {
                        DevicePortrait(mac: name, reveal: true).frame(maxWidth: 240)
                            .padding(.bottom, 24)
                    }
                    Text(title)
                        .font(.title.bold())
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader).privacySensitive()
                        .padding(.horizontal, 22)
                    HStack(spacing: 10) {
                        if active && compact { ProgressView().controlSize(.small).accessibilityHidden(true) }
                        Text(status)
                            .contentTransition(reduced ? .identity : .opacity)
                            .animation(reduced ? nil : .easeOut(duration: 0.14), value: status)
                    }
                    .font(.body.weight(.medium))
                    .foregroundStyle(palette.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 22).padding(.top, 12)

                    if !compact {
                        if active {
                            ConnectionSweep().padding(.top, 16)
                        } else {
                            Color.clear.frame(height: 32).accessibilityHidden(true)
                        }
                    }
                    VStack(spacing: 12) { detail }
                        .font(.callout).fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 24).padding(.top, 14)
                }
                .padding(.vertical, compact ? 6 : 28)
                .frame(maxWidth: 460).frame(maxWidth: .infinity)
            }
            .defaultScrollAnchor(.center, for: .alignment)
            .scrollBounceBehavior(.basedOnSize)
            Button(role: .cancel, action: cancel) {
                Text("Cancel").font(.body.weight(.semibold)).padding(.horizontal, 32).padding(.vertical, 5)
                    .frame(minWidth: 146, minHeight: 50).contentShape(Capsule())
            }
            .buttonStyle(.plain).horizonGlass(interactive: true)
            .keyboardShortcut(.escape, modifiers: [])
            .padding(.top, 8).padding(.bottom, compact ? 10 : 30)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .multilineTextAlignment(.center)
        .foregroundStyle(palette.ink, palette.secondary)
        .background(palette.background.ignoresSafeArea())
    }
}

struct SearchCountdown: View {
    let end: ContinuousClock.Instant
    var matched = false
    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { _ in
            let left = ContinuousClock.now.duration(to: end)
            let seconds = max(0, left.components.seconds + (left.components.attoseconds > 0 ? 1 : 0))
            Label(
                matched ? "\(seconds)s remaining" : "Searching · \(seconds)s left",
                systemImage: matched ? "clock" : "antenna.radiowaves.left.and.right"
            )
            .font(.subheadline.weight(.medium)).monospacedDigit()
            .padding(.horizontal, 14).padding(.vertical, 8)
            .background(.thinMaterial, in: Capsule())
        }
    }
}

struct RecoveryStatus: View {
    let request: Request
    let verifying: Bool
    var discoveryStatus: String?
    var paused = false
    var replace: (() -> Void)? = nil
    var manage: (() -> Void)? = nil
    let cancel: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var headline: String {
        if request.scanDeadline != nil { return "Waiting for Wi-Fi" }
        if paused { return "Access paused" }
        if request.standby != nil { return "Connecting securely" }
        return "Reconnecting"
    }
    private var detail: String {
        if paused {
            return "Keep the saved display connected and unlock this Mac to resume. Your screen is private."
        }
        if let standby = request.standby {
            if verifying { return "Finish unlocking on your paired device." }
            if discoveryStatus != nil { return "Waiting for a secure connection." }
            let viewer = TrustedDevice.name(
                peer: request.pin, settings: request.secret.settings(for: request.device.fingerprint),
                fallback: "your paired device")
            return standby.localOnly
                ? "Join the same Wi-Fi and tap Connect on \(viewer)."
                : "Tap Connect on \(viewer) to start sharing."
        }
        if verifying { return "Checking the connection and waiting for the display. Input is paused." }
        if !request.host, request.searchDeadline != nil {
            return "Checking for your Mac again on the current network."
        }
        if request.remoteEnabled { return "Keep your Mac awake and signed in. If it’s locked, open Monitor." }
        return "Keep the app open on both devices and join the same Wi-Fi."
    }

    var body: some View {
        if !request.host, request.secret.isStored, request.scanDeadline == nil, !paused {
            ConnectionScene(
                name: TrustedDevice(peer: request.pin, key: request.secret, settings: nil).title,
                status: verifying ? "Verifying your Mac…" : "Reconnecting…",
                searchEnd: request.searchDeadline ?? request.recoveryDeadline,
                monitor: request.statusOnly, cancel: cancel
            ) {
                Label(
                    request.statusOnly ? "Monitor only · Screen private" : "Control paused",
                    systemImage: request.statusOnly ? "lock.fill" : "hand.raised"
                )
                .foregroundStyle(.secondary)
                if request.searchDeadline == nil && request.recoveryDeadline == nil {
                    ConnectionHelp(paired: true, state: .reconnecting)
                        .foregroundStyle(.tint).frame(minHeight: 44)
                }
            }
        } else {
            hostOrPairing
        }
    }

    private var hostOrPairing: some View {
        ScrollView {
            VStack(spacing: 16) {
                if request.standby != nil && !verifying {
                    HorizonBeacon(symbol: "lock.display")
                } else {
                    PairingSignal(stage: verifying ? .verifying : .finding, active: !paused)
                }
                HStack(spacing: 10) {
                    Text(headline).font(.largeTitle.bold())
                }
                Text(detail).foregroundStyle(.secondary)
                #if os(macOS)
                    if let replace, paused, request.standby?.saved == true,
                        displayName(request.preferredDisplay) == nil,
                        StandbyAccess.unlocked
                    {
                        Button("Turn Off Access & Choose Display…", action: replace).horizonProminent()
                    }
                #endif
                if request.standby?.localOnly == false, !verifying, !paused {
                    if let discoveryStatus {
                        Label(discoveryStatus, systemImage: "network")
                            .font(.callout).fixedSize(horizontal: false, vertical: true).frame(maxWidth: 410)
                    }
                }
                if request.standby == nil && request.scanDeadline == nil {
                    VStack(alignment: .leading, spacing: 8) {
                        Label("Input paused", systemImage: "hand.raised")
                        Label(
                            verifying
                                ? "Verifying device"
                                : discoveryStatus ?? "Looking for your device…",
                            systemImage: "antenna.radiowaves.left.and.right")
                        ConnectionHelp(paired: request.secret.isStored, state: .reconnecting)
                            .foregroundStyle(.tint).frame(minHeight: 40)
                    }.font(.callout).multilineTextAlignment(.leading)
                }
                if request.standby?.whileOpen == true {
                    Label("Your screen is private", systemImage: "checkmark.circle.fill")
                        .font(.headline).foregroundStyle(.secondary)
                    Text(
                        "Locking pauses Desktop. Sleep pauses all connections."
                    )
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
                if let manage, request.standby?.saved == true {
                    Button("Device Settings…", systemImage: "slider.horizontal.3", action: manage)
                        .horizonProminent().controlSize(.large)
                }
                #if os(macOS)
                    if request.standby != nil {
                        Button("Minimize and Keep Waiting", systemImage: "minus.rectangle") {
                            NSApp.keyWindow?.miniaturize(nil)
                        }.controlSize(.large)
                    }
                #endif
                if request.standby == nil {
                    Button("Cancel", role: .cancel, action: cancel)
                        .keyboardShortcut(.escape, modifiers: []).controlSize(.large)
                } else {
                    Button("Pause Connections", role: .destructive, action: cancel)
                        .controlSize(.large)
                }
            }.padding(24).frame(maxWidth: 390)
                .background(HorizonStyle.panel, in: .rect(cornerRadius: 12))
                .padding(16).frame(maxWidth: .infinity)
        }.defaultScrollAnchor(.center, for: .alignment).multilineTextAlignment(.center)
            .scrollBounceBehavior(.basedOnSize).background(HorizonBackdrop().ignoresSafeArea())
    }
}

struct BiometricUnlock: View {
    let attempts: Int
    let macName: String?
    let session: PrivateSession
    let tag: String?
    var approval: DesktopApproval?
    var pair: PairSecret?
    let cancel: () -> Void
    @State private var retry = 0
    @State private var failed = false
    @State private var rejected = false

    private var status: String {
        if attempts < 0 { return session.checkingStatus ? "Opening Monitor…" : "Connecting…" }
        if rejected { return "Pair again on the same Wi-Fi" }
        if failed { return "Verification needed" }
        return "Verifying your identity…"
    }

    var body: some View {
        ConnectionScene(
            name: macName ?? "Your Mac", status: status,
            active: attempts < 0 || (!failed && !rejected), cancel: cancel
        ) {
            if attempts >= 0 && rejected {
                Text("This device’s key changed.").foregroundStyle(.secondary)
            } else if attempts >= 0 && failed {
                Text(
                    "Use Face ID or Touch ID. If your saved face or fingerprints changed, pair again on the same Wi-Fi."
                )
                Button("Try Again") { retry += 1 }.horizonProminent().controlSize(.large)
            } else if session.checkingStatus {
                Label("Monitor only · Screen private", systemImage: "lock.fill").foregroundStyle(.secondary)
            }
        }
        .onChange(of: attempts) { old, updated in
            if updated > 0 && (old < 0 || updated < old) { rejected = true }
        }.task(id: retry) {
            guard attempts > 0, let tag, let challenge = session.unlockChallenge else {
                failed = true
                return
            }
            failed = false
            do {
                let key = session.needsBindingKey ? try BiometricAccess.prepare(tag) : nil
                let signature: Data
                if retry == 0, let approval, let pair, !session.checkingStatus, key == nil,
                    let proof = try? await approval.desktopProof(challenge, tag: tag, pair: pair)
                {
                    signature = proof
                } else {
                    try Task.checkCancellation()
                    signature = try await BiometricAccess.sign(
                        challenge, tag: tag, statusOnly: session.checkingStatus)
                }
                try Task.checkCancellation()
                session.submitSignature(signature, challenge: challenge, bindingKey: key)
            } catch { failed = true }
        }
    }
}

#if os(macOS)
    enum StandbyAccess {
        static var ready: Bool { unlocked && CGPreflightScreenCaptureAccess() }
        static var unlocked: Bool { HostConsole.access == .desktop }
    }

#endif
