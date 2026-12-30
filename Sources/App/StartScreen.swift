import SwiftUI

#if SWIFT_PACKAGE
    import HorizonKit
#endif

struct StartScreen: View {
    enum Action {
        case checkStatus, chooseSource, workspace, backup, start, availability, manage, forget, refresh
    }
    let devices: [TrustedDevice]
    var availablePeers: Set<String> = []
    var monitoring: Set<String> = []
    let issue: String?
    var retryID: String? = nil
    let share, connect, manual, setup, demo: () -> Void
    let action: (TrustedDevice, Action) -> Void
    @State private var panel: HomePanel?
    @State private var showDiagnostics = false
    @State private var requestedTest: (TrustedDevice, Bool)?
    #if os(iOS)
        @AppStorage("autoCellularTest") private var runTest = false
    #endif
    @State private var query = ""
    private var filteredDevices: [TrustedDevice] {
        let name = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard devices.count >= 4, !name.isEmpty else { return devices }
        return devices.filter { $0.title.localizedStandardContains(name) }
    }
    @State private var presence = PresenceObserver()
    private var visiblePeers: [String] {
        guard scene == .active, panel == nil else { return [] }
        return devices.filter { !$0.isViewer }.map(\.id)
    }
    @State private var local = !Nearby.pairingAddresses.isEmpty

    #if os(macOS)
        @AppStorage("presenceDisabled") private var previouslyHidden = false
        @SceneStorage("serverSection") private var macSection = ServerSection.overview.rawValue
        @State private var ready = MacControlAccess.current == .ready
        @State private var captureReady = CGPreflightScreenCaptureAccess()
    #endif
    @Environment(\.scenePhase) private var scene
    private var accent: Color { HorizonStyle.action }
    var body: some View {
        Group {
            #if os(macOS)
                mac
            #else
                mobile
            #endif
        }
        .task(id: visiblePeers) {
            if !visiblePeers.isEmpty { await presence.run(devices) }
        }
        .task {
            while !Task.isCancelled {
                let online = !Nearby.pairingAddresses.isEmpty
                if local != online { local = online }
                #if os(macOS)
                    let access = MacControlAccess.current == .ready
                    if ready != access { ready = access }
                    let capture = CGPreflightScreenCaptureAccess()
                    if captureReady != capture { captureReady = capture }
                #endif
                try? await Task.sleep(for: .seconds(2))
            }
        }
        #if os(iOS)
            .task(id: "\(visiblePeers)-\(runTest && panel == nil && scene == .active)") {
                guard runTest, panel == nil, scene == .active else { return }
                do { try await Task.sleep(for: .seconds(5)) } catch { return }
                for device in devices where !device.isViewer && InternetDiscovery.canFindHost(device.key) {
                    guard !Task.isCancelled else { return }
                    guard !presence.seen.contains(device.id) else { continue }
                    await CellularHistory.automatic(device)
                }
            }
        #endif
        .sheet(
            item: $panel,
            onDismiss: {
                if let (selected, desktop) = requestedTest {
                    requestedTest = nil
                    guard
                        let device = devices.first(where: { $0.id == selected.id && $0.key.matches(selected.key) }
                        ),
                        !desktop || !device.healthOnly
                    else { return }
                    action(device, desktop ? .start : .checkStatus)
                }
            },
            content: { page in
                HomePanelSheet(
                    devices: devices, local: local, topic: page, demo: demo,
                    diagnose: {
                        #if os(macOS)
                            showDiagnostics = true
                        #endif
                        panel = nil
                    },
                    test: { device, desktop in
                        requestedTest = (device, desktop)
                        panel = nil
                    })
            })
    }
    private var tools: some View {
        HomeMenu(open: { panel = $0 }).foregroundStyle(accent)
    }
    private var inputReady: Bool {
        #if os(macOS)
            ready
        #else
            true
        #endif
    }
    @ViewBuilder private var cards: some View {
        if devices.count >= 4 {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(HorizonStyle.secondaryText)
                    .accessibilityHidden(true)
                TextField("Find a device", text: $query).textFieldStyle(.plain)
                    .autocorrectionDisabled()
                if !query.isEmpty {
                    Button("Clear search", systemImage: "xmark.circle.fill") { query = "" }
                        .labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(HorizonStyle.secondaryText)
                        .frame(minWidth: 32, minHeight: 32)
                }
            }
            .frame(minHeight: 44).padding(.horizontal, 12).background(.quaternary.opacity(0.5), in: Capsule())
        }
        if filteredDevices.isEmpty {
            ContentUnavailableView(
                "No matching devices", systemImage: "magnifyingglass",
                description: Text("Try another name or clear the search."))
        }
        let visible = filteredDevices
        ForEach(visible) { device in
            if device.id != visible.first?.id { Divider() }
            TrustedCard(
                device: device, featured: devices.count == 1,
                duplicateName: devices.contains {
                    $0.id != device.id && $0.title.localizedCaseInsensitiveCompare(device.title) == .orderedSame
                }, detected: presence.seen.contains(device.id),
                searching: !device.isViewer && presence.searching && !presence.blocked,
                inputReady: inputReady, monitoring: monitoring.contains(device.peer),
                ready: availablePeers.contains(device.peer),
                primary: { action(device, .start) }, checkStatus: { action(device, .checkStatus) },
                manage: { action(device, .manage) },
                forget: { action(device, .forget) },
                refresh: { action(device, .refresh) }, retry: retryID == device.id)
        }
    }

    @ViewBuilder private var notice: some View {
        if let issue, !issue.isEmpty {
            let stopped = ["Sharing stopped.", "The other device ended the session."].contains(issue)
            Label(issue, systemImage: stopped ? "info.circle" : "exclamationmark.triangle.fill")
                .foregroundStyle(stopped ? Color.secondary : HorizonStyle.warning)
                .font(.callout).fixedSize(horizontal: false, vertical: true)
                .accessibilityElement(children: .combine)
        }
    }

    #if os(macOS)
        @ViewBuilder private var mac: some View {
            ServerDashboard(
                devices: devices, available: availablePeers, monitoring: monitoring, local: local,
                issue: issue,
                hosting: DashboardHosting(
                    pair: share, scan: connect, connectHost: { action($0, .start) },
                    configureDisplay: { action($0, $0.canManageBackup ? .backup : .workspace) }),
                present: { panel = $0 },
                showDiagnostics: $showDiagnostics, selection: $macSection, remote: { remoteAccess }
            )
        }

        @ViewBuilder private var macPermissions: some View {
            let needsScreen = !captureReady && devices.contains { $0.isViewer && !$0.healthOnly }
            let needsInput = !ready && devices.contains { $0.settings?.control == true }
            if needsScreen || needsInput {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Mac permissions").font(DashboardText.section).accessibilityAddTraits(.isHeader)
                    if needsScreen {
                        permissionRow("Screen Recording", icon: "display",
                            detail: "Allow Horizon to share the saved display.") {
                            captureReady = CGRequestScreenCaptureAccess()
                            if !captureReady, let url = URL(string:
                                "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
                                NSWorkspace.shared.open(url)
                            }
                        }
                    }
                    if needsScreen && needsInput { Divider().padding(.leading, 32) }
                    if needsInput {
                        permissionRow("Keyboard & mouse", icon: "keyboard",
                            detail: "Allow approved devices to click and type.", action: setup)
                    }
                }
            }
        }

        private func permissionRow(_ title: String, icon: String, detail: String,
                                   action: @escaping () -> Void) -> some View {
            HStack(spacing: 12) {
                Image(systemName: icon).foregroundStyle(HorizonStyle.secondaryText)
                    .frame(width: 20).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).fontWeight(.medium)
                    Text(detail).font(.callout).foregroundStyle(HorizonStyle.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                Button("Review…", action: action).accessibilityLabel("Review " + title + " access")
            }.frame(minHeight: 44)
        }

        private var remoteAccess: some View {
            VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("Devices")
                            .font(.title.bold()).accessibilityAddTraits(.isHeader)
                        if !devices.isEmpty {
                            Text("Choose what each device can do on this Mac.").foregroundStyle(
                                HorizonStyle.secondaryText)
                        }
                    }
                    Spacer(minLength: 10)
                    if !devices.isEmpty {
                        Button("Add Device", systemImage: "plus", action: share)
                            .horizonProminent().controlSize(.large)
                    }
                }
                notice
                if issue != nil { ConnectionHelp(paired: !devices.isEmpty, state: .idle) }
                if devices.isEmpty {
                    HorizonPanel {
                        VStack(spacing: 10) {
                            ServerIllustration().frame(maxWidth: 240)
                            Text("Pair a device").font(.title3.bold())
                            Text(
                                "On the same Wi-Fi, tap Scan Mac Code on your phone or choose Connect to another Mac on a second Mac."
                            )
                            .foregroundStyle(HorizonStyle.secondaryText).multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true).frame(maxWidth: 320)
                            Button(action: share) { Label("Show Code", systemImage: "qrcode") }
                                .buttonStyle(HorizonAction()).frame(maxWidth: 252)
                        }.padding(.vertical, 16).frame(maxWidth: .infinity)
                    }
                } else {
                    cards
                }
                macPermissions
                if previouslyHidden && devices.contains(where: { $0.isViewer }) {
                    Button("Resume Nearby Discovery", systemImage: "antenna.radiowaves.left.and.right") {
                        previouslyHidden = false
                    }
                }
                if devices.isEmpty && !local {
                    Label("Join the same Wi-Fi as your phone to pair.", systemImage: "wifi.slash").foregroundStyle(
                        HorizonStyle.warning)
                }
                Button(action: connect) {
                    Label("Connect to another Mac", systemImage: "qrcode.viewfinder")
                        .fontWeight(.medium).frame(minHeight: 32)
                }.buttonStyle(.plain).foregroundStyle(accent)
            }
        }
    #else
        private var mobile: some View {
            NavigationStack {
                GeometryReader { proxy in
                    let solo = devices.count <= 1
                    let margin: CGFloat = proxy.size.width < 375 ? 16 : 20
                    ScrollView {
                        VStack(alignment: .leading, spacing: 20) {
                            notice
                            if devices.isEmpty {
                                firstPair
                            } else {
                                if devices.count > 1 {
                                    let count = devices.filter { presence.seen.contains($0.id) }.count
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(
                                            count > 0 && !presence.blocked
                                                ? "\(devices.count) paired · \(count) seen nearby"
                                                : "\(devices.count) paired Macs"
                                        )
                                        .font(.headline).monospacedDigit()
                                        Text(
                                            "Choose Monitor for a live reading. A Mac can still be reachable away from home."
                                        )
                                        .font(.subheadline).foregroundStyle(HorizonStyle.secondaryText)
                                    }
                                }
                                cards
                                if issue != nil || presence.blocked {
                                    ConnectionHelp(paired: true, state: .idle)
                                }
                            }
                        }
                        .frame(maxWidth: solo ? 450 : 580, alignment: .leading)
                        .padding(.horizontal, margin)
                        .padding(.vertical, solo ? 32 : 16)
                        .frame(maxWidth: .infinity)
                    }
                    .scrollDismissesKeyboard(.interactively)
                    .scrollBounceBehavior(.basedOnSize)
                    .defaultScrollAnchor(solo ? .center : .top, for: .alignment)
                }.background(HorizonStyle.canvas.ignoresSafeArea())
                    .navigationTitle(
                        devices.isEmpty ? "" : devices.count == 1 ? "Home" : "My Macs"
                    )
                    .navigationBarTitleDisplayMode(devices.count <= 1 ? .inline : .large)
                    .toolbar {
                        if !devices.isEmpty {
                            ToolbarItem(placement: .topBarTrailing) {
                                Button("Add Mac", systemImage: "plus", action: connect)
                            }
                        }
                        ToolbarItem(placement: .topBarTrailing) { tools }
                    }
            }
        }

        private var firstPair: some View {
            VStack(spacing: 0) {
                DevicePortrait(.pair, reveal: true).frame(maxWidth: 272)
                Text("Pair your Mac").font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
                    .foregroundStyle(HorizonStyle.text).padding(.top, 28)
                Text("Open Horizon on your Mac and finish setup. On the same Wi‑Fi, choose Show Code on the Mac, then scan it here.")
                    .foregroundStyle(HorizonStyle.secondaryText).lineSpacing(2)
                    .frame(maxWidth: 330).padding(.top, 12)
                if !local {
                    Label("Waiting for a local network", systemImage: "wifi.exclamationmark")
                        .foregroundStyle(HorizonStyle.warning).padding(.top, 12)
                }
                Button(action: connect) {
                    Label("Scan Mac Code", systemImage: "qrcode.viewfinder")
                }.buttonStyle(HorizonAction()).padding(.top, 32)
                Button("Pair manually", action: manual).tint(HorizonStyle.action).frame(minHeight: 44)
                    .padding(.top, 8)
                DisclosureGroup("Can’t find Show Code?") {
                    Text("In Horizon on your Mac, open Home. If Devices is locked, finish setup or restore your subscription on the Mac first.")
                        .font(.subheadline).foregroundStyle(HorizonStyle.secondaryText)
                        .fixedSize(horizontal: false, vertical: true).padding(.top, 6)
                }
                .font(.subheadline).tint(HorizonStyle.action)
                .frame(maxWidth: 272, minHeight: 44)
            }.multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity)
        }
    #endif
}

struct PrivateAddressRow: View {
    let address: String
    @State private var explain = false
    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: "point.3.connected.trianglepath.dotted").font(.title3).foregroundStyle(.tint)
                .frame(width: 24).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text("Pairing ID").font(.headline)
                Text(address).font(.callout.monospaced()).foregroundStyle(HorizonStyle.secondaryText)
                    .textSelection(.enabled).privacySensitive()
            }
            Spacer(minLength: 4)
            Button("About this ID", systemImage: "info.circle") { explain = true }
                .labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(.tint)
                .frame(minWidth: 32, minHeight: 32)
                .popover(isPresented: $explain) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Private to this pair").font(.headline)
                        Text("Your devices use this ID to recognize each other. You never need to enter it.")
                    }.frame(idealWidth: 288, maxWidth: 320).fixedSize(horizontal: false, vertical: true).padding()
                        .presentationCompactAdaptation(.popover)
                }
        }
    }
}
