import SwiftUI

#if SWIFT_PACKAGE
    import HorizonKit
#endif

struct Request: Identifiable {
    let device: DeviceIdentity
    let pin, address: String
    let host: Bool
    let secret: PairSecret
    var macInitiates = false
    var port: UInt16 = 49183
    let id = UUID()
    #if os(iOS)
        let presentation = ViewerPresentation()
    #endif
    var routed = false
    var recoveryDeadline: ContinuousClock.Instant?
    var searchDeadline: ContinuousClock.Instant?
    var scanDeadline: ContinuousClock.Instant?
    var replacingMac: PairSecret?
    var nearby: NearbyService?
    var standby: RemoteStandby?
    var nextRouteCheck: ContinuousClock.Instant?
    var directPath: DirectPath?
    var fallback: FallbackOffer?
    var chooseSource = false
    var firstBinding = false
    var statusOnly = false
    // Only carried across an authenticated Monitor/Desktop handoff.
    var afterFallback = false
    var lastMonitorRetry: ContinuousClock.Instant?
    var approval: DesktopApproval?
    var monitorPosition = MonitorPosition()
    var monitorOpening: MonitorOpening?
    #if os(macOS)
        // A handoff accepted during lock cannot become a desktop session on unlock.
        var restrictToMonitor = false
        // The app service already authenticated this desktop. Adopt it exactly once.
        var requiresHandoff = false
        @MainActor var preferredDisplay: UUID? {
            guard let primary = secret.settings(for: device.fingerprint).display else { return nil }
            return standby?.pinnedDisplay
                ?? DisplayPicker.preferredDisplay(primary, backup: standby?.backupDisplay)
        }
        @MainActor var desktopReady: Bool {
            guard !restrictToMonitor, StandbyAccess.ready,
                let saved = preferredDisplay else { return false }
            if saved == ViewerSettings.phoneWorkspace { return DisplayPicker.supportsWorkspace }
            return DisplayPicker.savedDisplayLabel(saved) != nil
        }
        @MainActor var monitorReady: Bool {
            standby?.saved == true && !firstBinding && secret.remoteAccessOn
                && secret.statusApproval.map { HealthSharing.permitted($0, access: HostConsole.access) } == true
        }
        // Do not show an absent display as ready in the dashboard. Only
        // allow a known, approved device to request the usual desktop check.
        @MainActor var canAttemptDesktop: Bool {
            if desktopReady { return true }
            guard !restrictToMonitor, monitorReady, StandbyAccess.ready,
                !secret.settings(for: device.fingerprint).monitorOnly, let display = preferredDisplay
            else { return false }
            return DisplayPicker.mayTryDisplayWake(for: display, backup: standby?.backupDisplay)
        }
        @MainActor var canAnswer: Bool { desktopReady || monitorReady }
    #endif
    var remoteEnabled: Bool {
        host ? secret.settings(for: device.fingerprint).remote : secret.acceptsRemote
    }
}

enum PairRole: String, Identifiable {
    case host, newViewer, viewer, manual, rescan
    var id: Self { self }
}

struct PairSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    let role: PairRole
    let selectedPeer: String?
    let connect: (Request) -> Void
    private var host: Bool { role == .host || role == .newViewer }
    @State private var device: DeviceIdentity?
    @State private var saved: (String, PairSecret)?
    @State private var generated = PairSecret()
    @State private var manual = false
    @State private var phrase = ""
    @State private var pin = ""
    @State private var address = ""
    @State private var port = ""
    @State private var issue: String?
    @State private var networkIssue: String?
    @State private var confirmForget = false
    @State private var optical = OpticalCode()
    @State private var pending: Request?
    @State private var remaining = 30

    @State private var finished = false
    @State private var seconds = 0
    @State private var attempt = UUID()
    @State private var scannerID = UUID()
    private var credential: PairSecret { saved?.1 ?? (manual ? generated : optical.secret) }
    private var normalized: String { pin.filter { !$0.isWhitespace }.uppercased() }

    private func start(
        _ local: DeviceIdentity, peer: String, secret: PairSecret, endpoint: String, port: UInt16 = 49183,
        nearby: NearbyService? = nil
    ) {
        guard !finished, !Task.isCancelled else { return }
        if host && secret.isStored && saved?.0 != peer {
            issue = "The viewer changed. Select the intended device and try again."
            return
        }
        guard peer != local.fingerprint, peer.count == 64, peer.allSatisfy(\.isHexDigit) else {
            issue = "Check the other device’s fingerprint."
            return
        }
        guard endpoint != "127.0.0.1" else {
            issue = "Choose another device."
            return
        }
        var value = Request(
            device: local, pin: peer, address: endpoint, host: host, secret: secret, macInitiates: true,
            port: port, nearby: nearby)
        if !host && !secret.isStored {
            do {
                if let (_, previous) = try PairSecret.restore(host: false, peer: peer) {
                    guard previous.canRescan(peer: peer) else {
                        issue = "Check this Mac’s pairing."
                        return
                    }
                    value.replacingMac = previous
                }
            } catch {
                issue = "Couldn’t check saved Macs. Unlock this device and try again."
                return
            }
            value.scanDeadline = .now.advanced(by: .seconds(manual || role == .manual ? 90 : 38))
        }
        if !host && endpoint.isEmpty {
            pending = value
            return
        }
        guard !endpoint.isEmpty, !host || nearby != nil || Nearby.local(endpoint) else {
            issue =
                "Join the same Wi-Fi on both devices to pair."
            return
        }
        finished = true
        connect(value)
        dismiss()
    }

    private func waitForAddress(_ value: Request) async {
        let deadline = value.searchDeadline ?? .now.advanced(by: .seconds(30))
        while !Task.isCancelled && !finished && ContinuousClock.now < deadline {
            if let ip = Nearby.pairingAddresses.first {
                guard !finished && !Task.isCancelled else { return }
                finished = true
                connect(
                    Request(
                        device: value.device, pin: value.pin, address: ip, host: false, secret: value.secret,
                        macInitiates: true, searchDeadline: value.searchDeadline, scanDeadline: value.scanDeadline,
                        replacingMac: value.replacingMac))
                dismiss()
                return
            }
            try? await Task.sleep(for: .milliseconds(300))
        }
        if !Task.isCancelled && !finished {
            pending = nil
            issue =
                "No local address yet. Join the Mac’s Wi-Fi, check Local Network access for Horizon, then try again."
        }
    }

    private func scanned(_ value: String) {
        guard !host, let device else { return }
        do {
            let code = try Invitation(scanned: value, expectMac: true)
            guard code.macInitiates, let credential = code.phrase else {
                issue = "Choose Show Code on the Mac and scan the new code."
                return
            }
            start(
                device, peer: code.pin, secret: try PairSecret(phrase: credential),
                endpoint: Nearby.pairingAddresses.first ?? "")
        } catch { issue = "Choose Show Code on the Mac and hold steady for both parts." }
    }

    @ViewBuilder private func hostView(_ local: DeviceIdentity) -> some View {
        if saved == nil {
            Text(manual ? "Pair manually" : LocalDevice.name).font(.title.bold()).lineLimit(2).minimumScaleFactor(
                0.75
            ).privacySensitive()
            if !manual {
                Text(
                    "Use Scan Mac Code on your phone or Connect to another Mac on the same Wi‑Fi."
                )
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                if phase == .active {
                    MovingCode(code: optical, pin: local.fingerprint)
                } else {
                    Label("Code hidden", systemImage: "eye.slash").frame(height: 282)
                }
                Label("New code in \(remaining)s", systemImage: "timer").monospacedDigit().foregroundStyle(
                    HorizonStyle.secondaryText)
                Text("Hold steady until both devices show six digits. Keep this code private.").font(.callout)
                    .foregroundStyle(.secondary)
            }
        } else {
            HorizonBeacon(symbol: "iphone.and.arrow.forward")
            let prefs = saved?.1.settings(for: local.fingerprint) ?? ViewerSettings()
            if let saved {
                Text(
                    "Ready for "
                        + TrustedDevice.name(peer: saved.0, settings: prefs, fallback: "your paired device")
                )
                .font(.title2.bold()).privacySensitive()
            }
            if prefs.fastConnect {
                Label(
                    prefs.control ? "Saved preference · Control" : "Saved preference · View only",
                    systemImage: "lock.fill")
                if prefs.display != nil {
                    #if os(macOS)
                        if let title = displayName(prefs.display), CGPreflightScreenCaptureAccess() {
                            Text("You’ll share " + title + " after verification.").foregroundStyle(
                                .secondary)
                        } else {
                            Label(
                                "The saved display can’t reopen automatically. Choose a display after connecting.",
                                systemImage: "display"
                            ).foregroundStyle(HorizonStyle.warning)
                        }
                    #endif
                }
            }
            if prefs.remote {
                Text(
                    "Tap Connect on your paired device."
                ).foregroundStyle(.secondary)
            } else {
                Text("On the same network, choose Connect on the viewer.").foregroundStyle(
                    .secondary)
            }
        }
        if !manual {
            PairingSignal(stage: .finding, compact: true, active: issue == nil)
            Text(saved == nil ? "Waiting for a scan…" : "Looking for your device…").font(.callout).foregroundStyle(
                .secondary)
        }
        if let networkIssue {
            Text(networkIssue).foregroundStyle(HorizonStyle.warning)
        } else if seconds >= 15 {
            Text(
                saved?.1.settings(for: local.fingerprint).remote == true
                    ? "Keep both devices on the same Wi-Fi. Tap Connect on your other device."
                    : "Keep the app open on both devices. Check Wi-Fi and Local Network access."
            )
            .font(.callout).foregroundStyle(.secondary)
        }
        if saved == nil {
            DisclosureGroup("Advanced", isExpanded: $manual) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Mac fingerprint").font(.caption)
                    Text(local.fingerprint).font(.caption.monospaced()).textSelection(.enabled)
                    Text("One-time pairing phrase · Keep private").font(.caption)
                    if phase == .active {
                        Text(generated.phrase).font(.caption.monospaced()).privacySensitive()
                    }
                    TextField("Viewer fingerprint", text: $pin)
                    Text("Use the local address and port shown under Advanced on the other device.").font(
                        .callout)
                    TextField("Viewer’s local address", text: $address)
                    TextField("Port", text: $port)
                    Button("Use Address") {
                        if let selected = UInt16(port), selected >= 1024 {
                            start(
                                local, peer: normalized, secret: credential, endpoint: address,
                                port: selected)
                        }
                    }.disabled(address.isEmpty || UInt16(port) ?? 0 < 1024 || normalized.count != 64)
                }.textFieldStyle(.roundedBorder).padding(.vertical, 8)
            }.frame(maxWidth: 410)
        } else {
            Button("Forget Viewer", role: .destructive) { confirmForget = true }
                .confirmationDialog(
                    "Remove the saved viewer?", isPresented: $confirmForget, titleVisibility: .visible
                ) {
                    Button("Forget Viewer", role: .destructive) {
                        do {
                            guard let saved else { return }
                            try PairSecret.remove(host: true, peer: saved.0)
                            TrustedDevice.clear(TrustedDevice.tag(saved.0, host: true))
                            dismiss()
                        } catch { issue = String(describing: error) }
                    }
                }
        }
    }

    @ViewBuilder private func viewerView(_ local: DeviceIdentity) -> some View {
        if let pending {
            if let end = pending.searchDeadline {
                SearchCountdown(end: end)
            } else {
                ProgressView()
            }
            Text(pending.secret.isStored ? "Waiting for the network" : "Code scanned").font(.title2.bold())
            Text(
                "Keep the app open while Wi-Fi connects. Check that both devices are on the same network and allow Local Network access."
            ).foregroundStyle(.secondary)
        } else if manual || role == .manual {
            Text("Enter details from your Mac").font(.headline)
            Text("On your Mac, choose Show Code, then Advanced.").foregroundStyle(.secondary)
            TextField("Mac fingerprint", text: $pin, axis: .vertical)
            SecureField("Mac pairing phrase", text: $phrase)
            Button("Connect") {
                do {
                    start(
                        local, peer: normalized, secret: try PairSecret(phrase: phrase),
                        endpoint: Nearby.pairingAddresses.first ?? "")
                } catch { issue = "Check the 48-character phrase, including case." }
            }.horizonProminent().controlSize(.large)
        } else {
            ScanSheet(receive: scanned).id(scannerID).frame(maxWidth: 410)
            Menu("Advanced") { Button("Pair Manually") { manual = true } }
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    if let issue {
                        Label(issue, systemImage: "exclamationmark.circle")
                        Button("Try Again") {
                            self.issue = nil
                            generated = PairSecret()
                            optical = OpticalCode()
                            pending = nil
                            scannerID = UUID()
                            attempt = UUID()
                        }
                        .horizonProminent()
                    } else if role == .viewer, saved != nil {
                        ProgressView()
                    } else if let device {
                        if host { hostView(device) } else { viewerView(device) }
                    } else {
                        ProgressView("Getting ready…")
                        Text("Check for a Keychain prompt if this takes a moment.").font(.caption).foregroundStyle(
                            .secondary)
                    }
                }.frame(maxWidth: .infinity).padding(20).multilineTextAlignment(.center)
            }
            .defaultScrollAnchor(.center, for: .alignment).scrollBounceBehavior(.basedOnSize)
            .background(HorizonBackdrop().ignoresSafeArea())
            .navigationTitle(
                host
                    ? (saved == nil ? "Pair a Device" : "Share This Mac")
                    : role == .manual ? "Pair manually" : "Scan Mac Code"
            )
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .textFieldStyle(.roundedBorder).autocorrectionDisabled()
            #if os(iOS)
                .navigationBarTitleDisplayMode(.inline).textInputAutocapitalization(.never)
            #endif
        }
        #if os(macOS)
            .frame(width: 500, height: 640)
        #endif
        .task(id: pending?.id) { if let pending { await waitForAddress(pending) } }
        .onChange(of: manual) { _, _ in
            if host && !finished && saved == nil {
                device = nil
                generated = PairSecret()
                optical = OpticalCode()
                attempt = UUID()
            }
        }
        #if os(macOS)
            .onReceive(
                DistributedNotificationCenter.default().publisher(
                    for: Notification.Name("com.apple.screenIsLocked"))
            ) { _ in
                finished = true
                dismiss()
            }
            .onReceive(
                NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.screensDidSleepNotification)
            ) { _ in
                finished = true
                dismiss()
            }
            .onReceive(
                NSWorkspace.shared.notificationCenter.publisher(
                    for: NSWorkspace.sessionDidResignActiveNotification)
            ) { _ in
                finished = true
                dismiss()
            }
        #endif
        .task(id: attempt) {
            do {
                let sharing = host
                let target = role == .host ? selectedPeer : nil
                let (local, known) = try await Task.detached(priority: .userInitiated) {
                    (
                        try DeviceIdentity.local(),
                        try target.flatMap { try PairSecret.restore(host: sharing, peer: $0) }
                    )
                }.value
                try Task.checkCancellation()
                guard role != .host || known != nil else {
                    issue = "This pairing was removed. Pair again on the same network."
                    return
                }
                saved = known
                device = local
                guard sharing else { return }
                networkIssue = nil
                seconds = 0
                let timed = known == nil && !manual
                let deadline = ContinuousClock.now.advanced(by: .seconds(120))
                var previous: (ViewerBrowser, PairSecret, ContinuousClock.Instant)?
                #if os(macOS)
                    let signal = WaitingSignal()
                    defer { signal.stop() }
                #endif
                var current = ViewerBrowser(secret: credential, mac: local.fingerprint)
                defer {
                    current.stop()
                    previous?.0.stop()
                }
                var refresh = ContinuousClock.now.advanced(by: .seconds(30))
                while !finished && !Task.isCancelled && ContinuousClock.now < deadline {
                    let now = ContinuousClock.now
                    #if os(macOS)
                        if let known {
                            signal.refresh(known.1, nearby: known.1.settings(for: local.fingerprint).remote)
                        }
                    #endif
                    if let old = previous, old.2 <= now {
                        old.0.stop()
                        previous = nil
                    }
                    if timed && now >= refresh {
                        previous = (current, optical.secret, now.advanced(by: .seconds(8)))
                        optical = OpticalCode()
                        current = ViewerBrowser(secret: credential, mac: local.fingerprint)
                        refresh = now.advanced(by: .seconds(30))
                    }
                    let candidates = [(current, credential)] + (previous.map { [($0.0, $0.1)] } ?? [])
                    for (browser, key) in candidates {
                        guard let result = browser.match, !confirmForget else { continue }
                        #if os(macOS)
                            // Environment values captured at the start of a long task can
                            // reflect sheet presentation instead of current app focus.
                            // A fresh scan still has to pass the local comparison screen.
                            let foreground = NSApp.isActive && !NSApp.isHidden
                            let trusted = known?.1.settings(for: local.fingerprint)
                            let ready =
                                foreground || (!manual && known == nil && !NSApp.isHidden)
                                || (!manual && known?.0 == result.pin && trusted?.fastConnect == true
                                    && trusted?.display != nil && StandbyAccess.ready)
                        #else
                            let ready = phase == .active
                        #endif
                        if ready {
                            start(
                                local, peer: result.pin, secret: key, endpoint: result.address, port: result.port,
                                nearby: result.nearby)
                            return
                        }
                    }
                    networkIssue = current.error
                    if current.match != nil {
                        networkIssue = "Device found. Bring this app to the front to continue."
                    } else if seconds >= 12, known == nil, !manual, networkIssue == nil {
                        networkIssue = "If the phone is waiting for your Mac, tap Scan Mac Code on the phone."
                    }
                    let elapsed = 120 - Int(now.duration(to: deadline).components.seconds)
                    if seconds != elapsed { seconds = elapsed }
                    if timed { remaining = min(30, Int(now.duration(to: refresh).components.seconds) + 1) }
                    try await Task.sleep(for: .milliseconds(220))
                }
                if !finished && !Task.isCancelled {
                    issue =
                        known == nil
                        ? "The invitation expired. Try again for a new code."
                        : "No response from this device. Tap Connect on your viewer, then try again."
                }
            } catch is CancellationError {} catch { issue = String(describing: error) }
        }
    }
}

private struct MovingCode: View {
    let code: OpticalCode
    let pin: String
    @State private var second = false
    var body: some View {
        DeviceCode(payload: code.frame(pin: pin, second: second)).equatable()
            .task {
                while !Task.isCancelled {
                    try? await Task.sleep(for: .milliseconds(850))
                    if !Task.isCancelled { second.toggle() }
                }
            }
    }
}

/// A retry always builds a new authenticated connection. Never reuse inputs,
/// audio grants or open capture objects from a lost session.
struct RecoverConnection: View {
    @State private var discoveryStatus: String?
    let previous: Request
    var manage: (() -> Void)? = nil
    let complete: (Request?, String?) -> Void
    var body: some View {
        RecoveryStatus(
            request: previous, verifying: false, discoveryStatus: discoveryStatus, manage: manage,
            cancel: { complete(nil, nil) }
        )
        .task { await search.retry() }
        #if os(macOS)
            .task { await search.internetStandby() }
        #endif
        .onReceive(NotificationCenter.default.publisher(for: PairSecret.revocationNotice(host: previous.host))) {
            notice in
            if let peer = notice.object as? String, peer != previous.pin { return }
            complete(nil, nil)
        }
        #if os(macOS)
            .onReceive(
                NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.screensDidSleepNotification)
            ) { _ in
                // Home owns suspension for open-ended grants, including wake and re-authentication.
                if previous.standby?.whileOpen != true { complete(nil, nil) }
            }
            .onReceive(
                NSWorkspace.shared.notificationCenter.publisher(
                    for: NSWorkspace.sessionDidResignActiveNotification)
            ) { _ in
                // Home owns suspension for open-ended grants, including wake and re-authentication.
                if previous.standby?.whileOpen != true { complete(nil, nil) }
            }
        #endif
    }
    private var search: ConnectionSearch {
        ConnectionSearch(previous: previous, update: { discoveryStatus = $0 }, complete: complete)
    }
}

/// Discovery is shared by the application host and the interactive recovery UI.
/// No window, scene or view task is required to wait for a saved viewer.
@MainActor struct ConnectionSearch {
    let previous: Request
    var listening = false
    var update: (String?) -> Void = { _ in }
    var discoveryIssue: (String?) -> Void = { _ in }
    var heartbeat: (Duration) -> Void = { _ in }
    let complete: (Request?, String?) -> Void

    #if os(macOS)
        func internetStandby() async {
            guard InternetDiscovery.configured, previous.host, previous.remoteEnabled, let gate = previous.standby
            else { return }
            // Keep the waiting loop responsive in an inactive window. This activity
            // explicitly allows normal idle system sleep and ends with the grant.
            let activity = ProcessInfo.processInfo.beginActivity(
                options: [.userInitiatedAllowingIdleSystemSleep],
                reason: "Answer trusted devices")
            defer { ProcessInfo.processInfo.endActivity(activity) }
            var parking = InternetDiscovery.WaitingRoutes()
            var retry = InternetDiscovery.StandbyRetry()
            var checkOffer = false
            while !Task.isCancelled, gate.available {
                heartbeat(.zero)
                guard previous.canAnswer else {
                    update(nil)
                    try? await Task.sleep(for: .seconds(1))
                    continue
                }
                do {
                    // The waiting room signals both existing and new offers.
                    // Opening a listener no longer needs a separate empty poll.
                    let route = parking.next()
                    let lookup = checkOffer || route == .poll || !InternetDiscovery.canWaitForRequest
                    checkOffer = true
                    let path = lookup
                        ? try await InternetDiscovery.checkHost(
                            pair: previous.secret, identity: previous.device, peer: previous.pin, gate: gate,
                            checking: { update("Request received. Checking the direct connection…") })
                        : nil
                    guard let path else {
                        discoveryIssue(nil)
                        update(nil)
                        guard gate.available, previous.canAnswer else { continue }
                        if route != .poll {
                            let began = ContinuousClock.now
                            do {
                                try await InternetDiscovery.waitForRequest(pair: previous.secret, route: route) {
                                    heartbeat(.zero)
                                    return gate.available && previous.canAnswer && FallbackOffer.enabled
                                }
                                parking = InternetDiscovery.WaitingRoutes()
                                retry.answered()
                                // Bound retries for a stale or repeatedly signalled offer.
                                try await Task.sleep(for: .milliseconds(250))
                            } catch {
                                try Task.checkCancellation()
                                if InternetDiscovery.isOverloaded(error) { throw error }
                                parking.failed(route, listening: began.duration(to: .now))
                                retry.answered()
                                heartbeat(.zero)
                                try await Task.sleep(for: .seconds(1))
                            }
                        } else {
                            retry.answered()
                            try await Task.sleep(for: .seconds(6))
                        }
                        continue
                    }
                    discoveryIssue(nil)
                    update("Connecting…")
                    let direct: DirectPath?
                    let fallback: FallbackOffer?
                    switch path {
                    case .direct(let link):
                        direct = link
                        fallback = nil
                        // The viewer releases its probe socket and binds the QUIC listener.
                        try? await Task.sleep(for: .milliseconds(450))
                    case .fallback(let offer):
                        direct = nil
                        fallback = offer
                    }
                    guard !Task.isCancelled, gate.available else { return }
                    guard previous.canAnswer else { continue }
                    let deadline = gate.connectionDeadline(until: RecoveryPlan.deadline(remote: true))
                    complete(
                        Request(
                            device: previous.device, pin: previous.pin,
                            address: previous.secret.privateAddress ?? "", host: true, secret: previous.secret,
                            macInitiates: true, recoveryDeadline: deadline, standby: gate, directPath: direct,
                            fallback: fallback), nil)
                    return
                } catch {
                    guard !Task.isCancelled else { return }
                    let delay = retry.wait(after: error)
                    heartbeat(delay)
                    discoveryIssue(InternetDiscovery.hostExplanation(error))
                    update(InternetDiscovery.hostExplanation(error))
                    try? await Task.sleep(for: delay)
                }
            }
        }
    #endif
    func retry() async {
        let deadline =
            previous.searchDeadline ?? previous.recoveryDeadline
            ?? RecoveryPlan.deadline(remote: previous.remoteEnabled)
        do {
            if !previous.host, let scan = previous.scanDeadline, !previous.secret.isStored {
                while !Task.isCancelled && ContinuousClock.now < scan {
                    try await Task.sleep(for: .milliseconds(500))
                    if let ip = Nearby.pairingAddresses.first {
                        complete(
                            Request(
                                device: previous.device, pin: previous.pin, address: ip, host: false,
                                secret: previous.secret, macInitiates: true, scanDeadline: scan,
                                replacingMac: previous.replacingMac), nil)
                        return
                    }
                }
                if !Task.isCancelled { complete(nil, "The code expired. Scan the new code on the same Wi-Fi.") }
                return
            }
            func canSearch() -> Bool {
                (listening && previous.firstBinding)
                    || (previous.standby?.canDiscover(until: deadline) ?? (ContinuousClock.now < deadline))
            }
            guard canSearch() else {
                complete(nil, "The reconnect window ended. Choose Connect to start again.")
                return
            }
            guard let saved = try PairSecret.restore(host: previous.host, peer: previous.pin),
                saved.0 == previous.pin,
                saved.1.matches(previous.secret),
                !previous.host || saved.1.settings(for: previous.device.fingerprint).fastConnect
            else {
                complete(nil, "Start a new connection to verify this device.")
                return
            }
            if let guardrail = previous.standby {
                guard
                    guardrail.allows(
                        saved.1, peer: saved.0,
                        settings: saved.1.settings(for: previous.device.fingerprint))
                else {
                    complete(nil, "Check this device’s approval on your Mac.")
                    return
                }
            }
            func startBrowser() -> ViewerBrowser? {
                previous.host
                    ? ViewerBrowser(
                        secret: saved.1, mac: previous.device.fingerprint,
                        preferNearby: !previous.firstBinding && previous.nearby == nil
                            && previous.address != saved.1.privateAddress) : nil
            }
            #if os(macOS)
                let signal = WaitingSignal()
                defer { signal.stop() }
            #endif
            var browser = startBrowser()
            var refresh = ContinuousClock.now.advanced(by: .seconds(50))
            defer { browser?.stop() }
            try await Task.sleep(for: .milliseconds(previous.host ? 900 : 400))
            while !Task.isCancelled && canSearch() {
                let now = ContinuousClock.now
                #if os(macOS)
                    if previous.host && (previous.standby == nil || previous.canAnswer) {
                        signal.refresh(saved.1, nearby: previous.remoteEnabled)
                    } else {
                        signal.stop()
                    }
                #endif
                if previous.host && now >= refresh {
                    browser?.stop()
                    browser = startBrowser()
                    refresh = now.advanced(by: .seconds(50))
                }
                let remaining = Int(now.duration(to: deadline).components.seconds) + 1
                if let standby = previous.standby, !standby.available {
                    complete(nil, "This device’s approval ended.")
                    return
                }
                var address: String?
                var port: UInt16 = 49183
                var routed = false
                var nearby: NearbyService?
                let allowsRoute =
                    previous.host
                    ? saved.1.settings(for: previous.device.fingerprint).remote : saved.1.acceptsRemote
                if let reply = browser?.match, reply.pin == previous.pin,
                    !previous.firstBinding || reply.nearby == nil
                {
                    address = reply.address
                    port = reply.port
                    nearby = reply.nearby
                } else if previous.firstBinding {
                    try await Task.sleep(for: .milliseconds(400))
                    continue
                } else if !previous.host && allowsRoute {
                    address = Nearby.pairingAddresses.first ?? saved.1.privateAddress
                } else if let standby = previous.standby {
                    if standby.useSavedRoute, now >= (previous.nextRouteCheck ?? now), let last = saved.1.lastRoute
                    {
                        address = last
                        routed = true
                    }
                } else if let last = RecoveryPlan.route(
                    host: previous.host, allowed: allowsRoute, saved: saved.1.lastRoute,
                    available: Nearby.tunnelAddresses + Nearby.addresses, secondsLeft: remaining,
                    wasRouted: previous.routed, window: allowsRoute ? 120 : 45)
                {
                    address = last
                    routed = true
                } else if !previous.host {
                    address = Nearby.pairingAddresses.first
                }
                if let address {
                    complete(
                        Request(
                            device: previous.device, pin: saved.0, address: address, host: previous.host,
                            secret: saved.1, macInitiates: true, port: port, routed: routed,
                            recoveryDeadline: previous.searchDeadline == nil
                                ? previous.standby?.connectionDeadline(until: deadline, now: now)
                                    ?? (previous.firstBinding
                                        ? RecoveryPlan.deadline(remote: false, now: now) : deadline)
                                : nil,
                            searchDeadline: previous.searchDeadline, nearby: nearby, standby: previous.standby,
                            nextRouteCheck: routed ? now.advanced(by: .seconds(20)) : previous.nextRouteCheck,
                            firstBinding: previous.firstBinding, statusOnly: previous.statusOnly,
                            lastMonitorRetry: previous.lastMonitorRetry, monitorPosition: previous.monitorPosition,
                            monitorOpening: previous.monitorOpening),
                        nil
                    )
                    return
                }
                try await Task.sleep(for: .milliseconds(400))
            }
            if !Task.isCancelled {
                complete(
                    nil,
                    previous.standby != nil
                        ? "This device’s approval ended."
                        : "Couldn’t reconnect. Keep the Mac awake and signed in, then try Monitor."
                )
            }
        } catch is CancellationError {} catch { complete(nil, "Unlock your device and reconnect.") }
    }
}
