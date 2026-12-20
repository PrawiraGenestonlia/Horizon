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
    var remoteEnabled: Bool {
        host ? secret.settings(for: device.fingerprint).remote : secret.acceptsRemote
    }
}

enum PairRole: String, Identifiable {
    case host, viewer, manual, remote, rescan
    var id: Self { self }
}

struct PairSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    let role: PairRole
    let connect: (Request) -> Void
    private var host: Bool { role == .host }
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
        guard peer != local.fingerprint, peer.count == 64, peer.allSatisfy(\.isHexDigit) else {
            issue = "Check the other device’s fingerprint."
            return
        }
        let routed =
            role == .remote
            || (host && nearby == nil && saved?.1.settings(for: local.fingerprint).remote == true && manual
                && port == 49183)
        guard endpoint != "127.0.0.1" else {
            issue = "Choose another device."
            return
        }
        var value = Request(
            device: local, pin: peer, address: endpoint, host: host, secret: secret, macInitiates: true,
            port: port, routed: routed, nearby: nearby)
        if !host && secret.isStored {
            value.searchDeadline = RecoveryPlan.searchDeadline(routed: routed)
        }
        if !host && !secret.isStored {
            if let previous = saved?.1 {
                guard previous.canRescan(peer: peer) else {
                    issue =
                        "This code belongs to a different Mac. To change Macs, cancel and choose Forget Mac in the menu first."
                    return
                }
                value.replacingMac = previous
            }
            value.scanDeadline = .now.advanced(by: .seconds(manual || role == .manual ? 90 : 38))
        }
        if !host && endpoint.isEmpty {
            pending = value
            return
        }
        guard !endpoint.isEmpty, !host || routed || nearby != nil || Nearby.local(endpoint) else {
            issue =
                "Pair on the same local network. Access from another network requires a saved device and a private route."
            return
        }
        finished = true
        connect(value)
        dismiss()
    }

    private func waitForAddress(_ value: Request) async {
        let deadline = value.searchDeadline ?? .now.advanced(by: .seconds(30))
        while !Task.isCancelled && !finished && ContinuousClock.now < deadline {
            if let ip = Nearby.addresses.first {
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
                "No local IPv4 address yet. Join the Mac’s Wi-Fi, check Local Network access for Horizon, then try again."
        }
    }

    private func scanned(_ value: String) {
        guard !host, let device else { return }
        do {
            let code = try Invitation(scanned: value, expectMac: true)
            guard code.macInitiates, let credential = code.phrase else {
                issue = "Choose Show Code in the latest Horizon and scan that code."
                return
            }
            start(
                device, peer: code.pin, secret: try PairSecret(phrase: credential),
                endpoint: Nearby.addresses.first ?? "")
        } catch { issue = "Choose Show Code on the Mac and hold steady for both parts." }
    }

    @ViewBuilder private func hostView(_ local: DeviceIdentity) -> some View {
        if saved == nil {
            Text(manual ? "Pair manually" : "Pair a device").font(.title.bold())
            if !manual {
                Text("On your other device, join the same Wi-Fi and tap Scan Mac Code, even if you paired before.")
                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                if phase == .active {
                    MovingCode(code: optical, pin: local.fingerprint)
                } else {
                    Label("Code hidden", systemImage: "eye.slash").frame(height: 282)
                }
                Label("New code in \(remaining)s", systemImage: "timer").monospacedDigit().foregroundStyle(
                    .secondary)
                Text("Hold steady until both parts scan. Keep this code private.").font(.callout)
                    .foregroundStyle(.secondary)
            }
        } else {
            PairedDisplays().frame(maxWidth: 206)
            let prefs = saved?.1.settings(for: local.fingerprint) ?? ViewerSettings()
            Text(prefs.name.isEmpty ? "Ready for your paired device" : "Ready for " + prefs.name).font(
                .title2.bold())
            if prefs.fastConnect {
                Label(
                    prefs.control ? "Quick connect · Control allowed" : "Quick connect · View only",
                    systemImage: "lock.fill")
                if prefs.display != nil {
                    Text("Your saved display will resume when the viewer connects.").foregroundStyle(.secondary)
                }
            }
            if prefs.remote, let address = saved?.1.privateAddress {
                PrivateAddressRow(address: address)
                Text(
                    "Choose Connect on the viewer. Keep Wi-Fi on for a nearby connection, even on different networks."
                ).foregroundStyle(.secondary)
            } else {
                Text("On the same network, open Horizon on the viewer and choose Connect.").foregroundStyle(
                    .secondary)
            }
        }
        HStack {
            ProgressView().controlSize(.small)
            Text("Looking for your device…").font(.callout)
        }
        if let networkIssue {
            Text(networkIssue).foregroundStyle(.orange)
        } else if seconds >= 15 {
            Text(
                saved?.1.settings(for: local.fingerprint).remote == true
                    ? "Keep Horizon open on both devices with Wi-Fi enabled. For a distant viewer, use a reachable private address."
                    : "Keep Horizon open on both devices. Check Wi-Fi and Local Network access."
            )
            .font(.callout).foregroundStyle(.secondary)
        }
        DisclosureGroup(saved == nil ? "Pair manually instead" : "Connect by address", isExpanded: $manual) {
            VStack(alignment: .leading, spacing: 10) {
                if saved == nil {
                    Text("Mac fingerprint").font(.caption)
                    Text(local.fingerprint).font(.caption.monospaced()).textSelection(.enabled)
                    Text("One-time pairing phrase · Keep private").font(.caption)
                    if phase == .active {
                        Text(generated.phrase).font(.caption.monospaced()).privacySensitive()
                    }
                    TextField("Viewer fingerprint", text: $pin)
                }
                if saved?.1.settings(for: local.fingerprint).remote == true {
                    Text(
                        "For a distant viewer, choose Connect by IP on the viewer. Enter its reachable private IP and port below."
                    ).font(.callout)
                } else {
                    Text("Use the local address and port shown under Connection Details on the viewer.").font(
                        .callout)
                }
                TextField("Viewer’s private IPv4 address", text: $address)
                TextField("Port", text: $port)
                Button("Use Address") {
                    if let selected = UInt16(port), selected >= 1024 {
                        start(
                            local, peer: saved?.0 ?? normalized, secret: credential, endpoint: address,
                            port: selected)
                    }
                }.disabled(address.isEmpty || UInt16(port) ?? 0 < 1024 || (saved == nil && normalized.count != 64))
            }.textFieldStyle(.roundedBorder).padding(.vertical, 8)
        }.frame(maxWidth: 410)
        if saved != nil {
            Button("Forget Viewer", role: .destructive) { confirmForget = true }
                .confirmationDialog(
                    "Remove the saved viewer?", isPresented: $confirmForget, titleVisibility: .visible
                ) {
                    Button("Forget Viewer", role: .destructive) {
                        do {
                            try PairSecret.remove(host: true)
                            UserDefaults.standard.removeObject(forKey: "viewerAddress")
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
                "Keep Horizon open while Wi-Fi connects. Check that both devices are on the same network and Horizon has Local Network access."
            ).foregroundStyle(.secondary)
        } else if role == .remote, let saved, saved.1.acceptsRemote {
            RemoteRoute { ip in start(local, peer: saved.0, secret: saved.1, endpoint: ip) }
        } else if manual || role == .manual {
            Text("Enter details from your Mac").font(.headline)
            Text("On your Mac, choose Show Code, then Pair manually instead.").foregroundStyle(.secondary)
            TextField("Mac fingerprint", text: $pin, axis: .vertical)
            SecureField("Mac pairing phrase", text: $phrase)
            Button("Connect") {
                do {
                    start(
                        local, peer: normalized, secret: try PairSecret(phrase: phrase),
                        endpoint: Nearby.addresses.first ?? "")
                } catch { issue = "Check the 48-character phrase, including case." }
            }.buttonStyle(.borderedProminent).controlSize(.large)
        } else {
            ScanSheet(receive: scanned).id(scannerID).frame(maxWidth: 410)
            Button("Enter Details Manually") { manual = true }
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
                        .buttonStyle(.borderedProminent)
                    } else if role == .viewer, saved != nil {
                        ProgressView()
                    } else if let device {
                        if host { hostView(device) } else { viewerView(device) }
                    } else {
                        ProgressView("Opening Horizon…")
                        Text("Check for a Keychain prompt if this takes a moment.").font(.caption).foregroundStyle(
                            .secondary)
                    }
                }.frame(maxWidth: .infinity).padding(20).multilineTextAlignment(.center)
            }
            .defaultScrollAnchor(.center, for: .alignment).scrollBounceBehavior(.basedOnSize)
            .background(HorizonBackdrop().ignoresSafeArea())
            .navigationTitle(
                host
                    ? "Share This Mac"
                    : role == .remote ? "Remote access" : role == .manual ? "Pair manually" : "Scan Mac Code"
            )
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .textFieldStyle(.roundedBorder).autocorrectionDisabled()
            #if os(iOS)
                .navigationBarTitleDisplayMode(.inline).textInputAutocapitalization(.never)
            #endif
        }
        #if os(macOS)
            .frame(width: 500, height: 595)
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
                let (local, known) = try await Task.detached(priority: .userInitiated) {
                    (try DeviceIdentity.local(), try PairSecret.restore(host: sharing))
                }.value
                try Task.checkCancellation()
                saved = known
                device = local
                if !sharing {
                    if role == .remote {
                        guard known?.1.acceptsRemote == true else {
                            issue = "Pair locally and allow remote access first."
                            return
                        }
                    } else if role == .viewer, known != nil {
                        // The record changed while this sheet was opening.
                        dismiss()
                    }
                    return
                }
                if known?.1.settings(for: local.fingerprint).remote == true {
                    port = "49183"
                    address = known?.1.lastRoute ?? ""
                }
                networkIssue = nil
                seconds = 0
                let timed = known == nil && !manual
                let deadline = ContinuousClock.now.advanced(by: .seconds(120))
                var previous: (ViewerBrowser, PairSecret, ContinuousClock.Instant)?
                var current = ViewerBrowser(secret: credential, mac: local.fingerprint)
                defer {
                    current.stop()
                    previous?.0.stop()
                }
                var refresh = ContinuousClock.now.advanced(by: .seconds(30))
                while !finished && !Task.isCancelled && ContinuousClock.now < deadline {
                    let now = ContinuousClock.now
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
                        networkIssue = "Device found. Bring Horizon to the front to continue."
                    } else if seconds >= 12, known == nil, !manual, networkIssue == nil {
                        networkIssue = "If the phone is waiting for your Mac, tap Scan Mac Code on the phone."
                    }
                    let elapsed = 120 - Int(now.duration(to: deadline).components.seconds)
                    if seconds != elapsed { seconds = elapsed }
                    if timed { remaining = min(30, Int(now.duration(to: refresh).components.seconds) + 1) }
                    try await Task.sleep(for: .milliseconds(220))
                }
                if !finished && !Task.isCancelled { issue = "The invitation expired. Try again for a new code." }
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

private struct RemoteRoute: View {
    let select: (String) -> Void
    @State private var routes = [String]()
    var body: some View {
        Label("Private connection", systemImage: "lock.shield").font(.title2.bold())
        Text(
            "Use a private IP the Mac can reach. On the Mac, choose Start Sharing, then Connect by address. For nearby devices, go back and choose Connect instead."
        ).foregroundStyle(.secondary)
        ForEach(routes, id: \.self) { ip in
            Button("Use \(ip)") { select(ip) }.buttonStyle(.borderedProminent).controlSize(.large)
        }
        if routes.isEmpty { ProgressView("Waiting for a private network…") }
        Text("Horizon provides no relay. Your VPN provider may route traffic through its own servers.").font(
            .footnote
        ).foregroundStyle(.secondary)
            .task {
                while !Task.isCancelled {
                    routes = Array(Set(Nearby.tunnelAddresses + Nearby.addresses)).sorted()
                    try? await Task.sleep(for: .seconds(1))
                }
            }
    }
}

/// A retry always builds a new authenticated connection. Never reuse inputs,
/// audio grants or open capture objects from a lost session.
struct RecoverConnection: View {
    let previous: Request
    let complete: (Request?, String?) -> Void
    var body: some View {
        RecoveryStatus(request: previous, verifying: false, cancel: { complete(nil, nil) })
            .task { await retry() }
            .onReceive(NotificationCenter.default.publisher(for: PairSecret.revocationNotice(host: previous.host)))
        { _ in complete(nil, nil) }
            #if os(macOS)
                .onReceive(
                    NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.screensDidSleepNotification)
                ) { _ in complete(nil, nil) }
                .onReceive(
                    NSWorkspace.shared.notificationCenter.publisher(
                        for: NSWorkspace.sessionDidResignActiveNotification)
                ) { _ in complete(nil, nil) }
            #endif
    }
    private func retry() async {
        let deadline =
            previous.searchDeadline ?? previous.recoveryDeadline
            ?? RecoveryPlan.deadline(remote: previous.remoteEnabled)
        do {
            if !previous.host, let scan = previous.scanDeadline, !previous.secret.isStored {
                while !Task.isCancelled && ContinuousClock.now < scan {
                    try await Task.sleep(for: .milliseconds(500))
                    if let ip = Nearby.addresses.first {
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
                previous.standby?.canDiscover(until: deadline) ?? (ContinuousClock.now < deadline)
            }
            guard canSearch() else {
                complete(nil, "The reconnect window ended. Choose Connect to start again.")
                return
            }
            guard let saved = try PairSecret.restore(host: previous.host), saved.0 == previous.pin,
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
                    complete(nil, "Remote standby ended. Set it up on the Mac again.")
                    return
                }
            }
            func startBrowser() -> ViewerBrowser? {
                previous.host
                    ? ViewerBrowser(
                        secret: saved.1, mac: previous.device.fingerprint,
                        preferNearby: previous.nearby == nil && previous.address != saved.1.privateAddress) : nil
            }
            var browser = startBrowser()
            var refresh = ContinuousClock.now.advanced(by: .seconds(50))
            defer { browser?.stop() }
            try await Task.sleep(for: .milliseconds(previous.host ? 900 : 400))
            while !Task.isCancelled && canSearch() {
                let now = ContinuousClock.now
                if previous.host && now >= refresh {
                    browser?.stop()
                    browser = startBrowser()
                    refresh = now.advanced(by: .seconds(50))
                }
                let remaining = Int(now.duration(to: deadline).components.seconds) + 1
                if let standby = previous.standby, !standby.available {
                    complete(nil, "Remote standby ended.")
                    return
                }
                var address: String?
                var port: UInt16 = 49183
                var routed = false
                var nearby: NearbyService?
                let allowsRoute =
                    previous.host
                    ? saved.1.settings(for: previous.device.fingerprint).remote : saved.1.acceptsRemote
                if let reply = browser?.match, reply.pin == previous.pin {
                    address = reply.address
                    port = reply.port
                    nearby = reply.nearby
                } else if !previous.host && allowsRoute {
                    address = Nearby.addresses.first ?? saved.1.privateAddress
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
                    address = Nearby.addresses.first
                }
                if let address {
                    complete(
                        Request(
                            device: previous.device, pin: saved.0, address: address, host: previous.host,
                            secret: saved.1, macInitiates: true, port: port, routed: routed,
                            recoveryDeadline: previous.searchDeadline == nil
                                ? previous.standby?.connectionDeadline(until: deadline, now: now) ?? deadline
                                : nil,
                            searchDeadline: previous.searchDeadline, nearby: nearby, standby: previous.standby,
                            nextRouteCheck: routed ? now.advanced(by: .seconds(20)) : previous.nextRouteCheck), nil
                    )
                    return
                }
                try await Task.sleep(for: .milliseconds(400))
            }
            if !Task.isCancelled {
                complete(
                    nil,
                    previous.standby != nil
                        ? "Remote standby ended."
                        : "No direct route found. Move closer with Wi-Fi on or restore the private network."
                )
            }
        } catch is CancellationError {} catch { complete(nil, "Unlock your device and reconnect.") }
    }
}
