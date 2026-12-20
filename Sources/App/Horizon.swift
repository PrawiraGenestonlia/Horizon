import SwiftUI
import os

#if SWIFT_PACKAGE
    import HorizonKit
#endif

@main
struct HorizonApp: App {
    var body: some SwiftUI.Scene {
        #if os(macOS)
            Window("Horizon", id: "main") { Home() }
                .defaultSize(width: 800, height: 570)
        #else
            WindowGroup("Horizon") { Home() }
        #endif
        #if os(macOS)
            MenuBarExtra(
                "Horizon",
                systemImage: HostStatus.shared.session == nil
                    ? "sun.horizon" : "rectangle.inset.filled.and.person.filled"
            ) {
                HostPanel()
            }.menuBarExtraStyle(.window)
        #endif
    }
}

struct Home: View {
    @Environment(\.scenePhase) private var phase
    @State private var live = CommandLine.arguments.contains("--demo")
    @State private var issue: String?
    @State private var flow = ConnectionFlow<Request>.idle
    @State private var armedInSession: Request?
    private static let recoveryLog = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "org.example.Horizon", category: "Recovery")
    private var mayRecover: Bool {
        #if os(iOS)
            phase == .active
        #else
            standbyRequest == nil || !suspension.paused
        #endif
    }
    @State private var loaded = false
    @State private var hostName: String?
    @State private var editSaved = false
    @State private var hostPrefs: ViewerSettings?
    @State private var viewerID = ""
    @State private var hostAddress: String?
    @State private var savedRoute: String?
    @State private var showStandby = false
    @State private var setupControl = false
    @State private var pairing: PairRole?
    @State private var tested = false
    @State private var savedPin = ""
    @State private var confirmForget = false
    @State private var paired: (String, PairSecret)?
    @State private var viewerIdentity: DeviceIdentity?

    private func connectViewer() {
        guard let (pin, key) = paired else {
            pairing = .viewer
            return
        }
        // The scanner belongs only to an explicit scan. Saved Connect goes
        // straight to the listener and revalidates both identities there.
        guard let viewerIdentity, viewerIdentity.fingerprint != pin else {
            issue = "Unable to open the saved identity. Unlock your device and try again."
            return
        }
        guard let address = Nearby.addresses.first ?? (key.acceptsRemote ? key.privateAddress : nil) else {
            issue = "Join your Mac’s Wi-Fi, then choose Connect."
            return
        }
        issue = nil
        flow = .session(
            Request(
                device: viewerIdentity, pin: pin, address: address, host: false,
                secret: key, macInitiates: true, searchDeadline: RecoveryPlan.searchDeadline(routed: false)))
    }
    #if os(macOS)
        @State private var suspension = StandbySuspension()
        private var standbyRequest: Request? {
            if let waiting = flow.recovery, waiting.standby != nil { return waiting }
            guard let current = flow.current, current.host else { return nil }
            return current.standby != nil ? current : armedInSession
        }

        private func endStandby(
            message: String? = "Standby ended. Check the time limit, attempts and screen access."
        ) {
            guard let gate = standbyRequest?.standby else { return }
            gate.cancel()
            HostStatus.shared.session?.stop()
            armedInSession = nil
            flow = .idle
            issue = message
        }

        // Pause discovery as well as capture. On return, the only path back
        // is a fresh request, a Keychain check and a new passphrase challenge.
        private func pauseStandby(_ reason: StandbySuspension.Reason) {
            suspension.pause(reason)
            guard let source = standbyRequest, let gate = source.standby else {
                HostStatus.shared.session?.stop()
                return
            }
            guard gate.whileOpen, gate.available else {
                endStandby(message: "Timed standby ended when the Mac became unavailable.")
                return
            }
            HostStatus.shared.session?.stop()
            armedInSession = nil
            flow = .recovering(
                Request(
                    device: source.device, pin: source.pin, address: source.secret.privateAddress ?? "",
                    host: true, secret: source.secret, macInitiates: true,
                    recoveryDeadline: RecoveryPlan.deadline(remote: true), standby: gate))
        }

        private func resumeStandby(_ reason: StandbySuspension.Reason) {
            if standbyRequest != nil && !StandbyAccess.ready { suspension.pause(.unavailable) }
            suspension.resume(reason)
        }

        private func monitorStandby(_ gate: RemoteStandby) async {
            while !Task.isCancelled && standbyRequest?.standby === gate {
                guard gate.available else {
                    endStandby()
                    return
                }
                if !StandbyAccess.unlocked {
                    if !suspension.paused { pauseStandby(.unavailable) }
                } else if !CGPreflightScreenCaptureAccess() {
                    endStandby(message: "Standby ended because Horizon no longer has Screen Recording access.")
                    return
                } else {
                    suspension.resume(.unavailable)
                }
                try? await Task.sleep(for: .seconds(1))
            }
        }
    #endif
    var body: some View {
        Group {
            if let request = flow.current {
                Connected(
                    request: request, armedInSession: $armedInSession,
                    scanAgain: {
                        guard !request.host, flow.finish(from: request) else { return }
                        issue = nil
                        pairing = .rescan
                    },
                    recover: { value in
                        if flow.interrupt(from: request, retry: value) {
                            armedInSession = nil
                            Self.recoveryLog.notice("Transport interrupted. Scheduling rediscovery.")
                        }
                    }
                ) { error in
                    guard flow.finish(from: request) else { return }
                    armedInSession?.standby?.cancel()
                    armedInSession = nil
                    request.standby?.cancel()
                    issue = error
                }
                #if os(iOS)
                    .modifier(ViewerMount(presentation: request.presentation))
                #endif
                .id(request.id)
            } else if let recovering = flow.recovery {
                if mayRecover {
                    RecoverConnection(previous: recovering) { result, error in
                        guard flow.resume(from: recovering, next: result) else { return }
                        if result != nil {
                            Self.recoveryLog.notice("Retrying connection. Peer verification required.")
                        } else {
                            recovering.standby?.cancel()
                            Self.recoveryLog.notice("Recovery ended without a new connection.")
                        }
                        issue = error
                    }.id(recovering.id)
                } else {
                    #if os(macOS)
                        RecoveryStatus(request: recovering, verifying: false, paused: true) {
                            endStandby(message: nil)
                        }
                    #else
                        Color.black.ignoresSafeArea()
                    #endif
                }
            } else if live {
                Session { error in
                    issue = error
                    live = false
                }
            } else {
                StartScreen(
                    paired: !savedPin.isEmpty, issue: issue,
                    share: { pairing = .host }, connect: connectViewer, manual: { pairing = .manual },
                    setup: { setupControl = true }, forget: { confirmForget = true },
                    demo: {
                        issue = nil
                        live = true
                    }, canRoute: paired?.1.acceptsRemote == true, remote: { pairing = .remote },
                    hostName: hostName, manage: { editSaved = true }, savedSettings: hostPrefs,
                    viewerAddress: paired?.1.privateAddress, hostAddress: hostAddress,
                    standby: { showStandby = true }, scanAgain: { pairing = .rescan }
                ).opacity(loaded ? 1 : 0).disabled(!loaded)
                    .overlay {
                        if !loaded { ProgressView("Opening Horizon…").controlSize(.small) }
                    }
                    #if os(macOS)
                        .sheet(isPresented: $setupControl) { ControlSetup() }
                        .sheet(isPresented: $showStandby) {
                            if let hostPrefs {
                                StandbySetup(
                                    name: hostName ?? "your viewer", settings: hostPrefs, route: savedRoute
                                ) {
                                    value in
                                    issue = nil
                                    showStandby = false
                                    flow = .recovering(value)
                                }
                            }
                        }
                        .sheet(isPresented: $editSaved) {
                            if let saved = hostPrefs {
                                RememberViewer(
                                    device: hostName ?? "Viewer", fingerprint: viewerID, saved: true,
                                    display: saved.display, canControl: MacControlAccess.current == .ready,
                                    save: { value in
                                        do {
                                            try PairSecret.editSavedViewer(peer: viewerID, preferences: value)
                                            hostPrefs = value
                                            hostName = value.name.isEmpty ? "your viewer" : value.name
                                        } catch { issue = String(describing: error) }
                                        return true
                                    },
                                    remove: {
                                        do {
                                            try PairSecret.remove(host: true)
                                            hostPrefs = nil
                                            hostName = nil
                                            viewerID = ""
                                        } catch { issue = String(describing: error) }
                                    }, draft: saved)
                            }
                        }
                    #endif
                    .confirmationDialog(
                        "Remove this Mac and its saved pairing?", isPresented: $confirmForget,
                        titleVisibility: .visible
                    ) {
                        Button("Forget Mac", role: .destructive) {
                            do {
                                try PairSecret.remove(host: false)
                                paired = nil
                                viewerIdentity = nil
                                savedPin = ""
                                issue = nil
                            } catch { issue = String(describing: error) }
                        }
                    }
                    .task(id: pairing) {
                        guard pairing == nil else { return }
                        defer { if !Task.isCancelled { loaded = true } }
                        do {
                            let (saved, identity) = try await Task.detached {
                                let saved = try PairSecret.restore(host: false)
                                return (saved, try saved.map { _ in try DeviceIdentity.local() })
                            }.value
                            try Task.checkCancellation()
                            viewerIdentity = identity
                            paired = saved
                            savedPin = saved?.0 ?? ""
                            #if os(macOS)
                                let record = try await Task.detached {
                                    () -> (String, ViewerSettings, String?, String?)? in
                                    guard let stored = try PairSecret.restore(host: true) else { return nil }
                                    return (
                                        stored.0, stored.1.settings(for: try DeviceIdentity.local().fingerprint),
                                        stored.1.privateAddress, stored.1.lastRoute
                                    )
                                }.value
                                try Task.checkCancellation()
                                viewerID = record?.0 ?? ""
                                hostPrefs = record?.1
                                hostAddress = record?.2
                                savedRoute = record?.3
                                hostName = hostPrefs.map { $0.name.isEmpty ? "your viewer" : $0.name }
                            #endif
                        } catch is CancellationError {} catch { issue = String(describing: error) }
                    }
                    .sheet(item: $pairing) { role in
                        PairSheet(role: role) { value in
                            guard role == pairing else { return }
                            pairing = nil
                            issue = nil
                            flow = .session(value)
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
            .frame(minWidth: 560, minHeight: 400)
            .task(id: standbyRequest?.standby?.id) {
                if let gate = standbyRequest?.standby { await monitorStandby(gate) }
            }
            .onChange(of: standbyRequest?.standby?.id, initial: true) {
                HostStatus.shared.standbyOn = standbyRequest?.standby != nil
            }
            .onDisappear {
                HostStatus.shared.standbyOn = false
            }
            .onReceive(NotificationCenter.default.publisher(for: PairSecret.revocationNotice(host: true))) { _ in
                endStandby(message: "Standby ended because the viewer was removed.")
            }
            .onReceive(
                DistributedNotificationCenter.default().publisher(
                    for: Notification.Name("com.apple.screenIsLocked"))
            ) { _ in
                pauseStandby(.locked)
            }
            .onReceive(
                DistributedNotificationCenter.default().publisher(
                    for: Notification.Name("com.apple.screenIsUnlocked"))
            ) { _ in
                resumeStandby(.locked)
            }
            .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.willSleepNotification)) {
                _ in
                pauseStandby(.sleeping)
            }
            .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification)) {
                _ in
                resumeStandby(.sleeping)
            }
            .onReceive(
                NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.screensDidSleepNotification)
            ) { _ in
                pauseStandby(.displayAsleep)
            }
            .onReceive(
                NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.screensDidWakeNotification)
            ) { _ in
                resumeStandby(.displayAsleep)
            }
            .onReceive(
                NSWorkspace.shared.notificationCenter.publisher(
                    for: NSWorkspace.sessionDidResignActiveNotification)
            ) { _ in
                pauseStandby(.inactiveUser)
            }
            .onReceive(
                NSWorkspace.shared.notificationCenter.publisher(
                    for: NSWorkspace.sessionDidBecomeActiveNotification)
            ) { _ in
                resumeStandby(.inactiveUser)
            }
        #else
            .privacySensitive()
            .overlay { if phase != .active && flow.current != nil { Color.black.ignoresSafeArea() } }
            .onChange(of: phase) { _, new in
                if new == .background {
                    live = false
                    pairing = nil
                    // The viewer owns PiP and suspension. Only discard an
                    // unsaved retry here, never a running session.
                    if flow.recovery?.secret.isStored == false { flow = .idle }
                }
            }
        #endif
    }
}

#if os(iOS)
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
                    Color.black.ignoresSafeArea()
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
    @Binding var zoom: Double
    @Binding var pan: CGSize
    @GestureState private var scale = 1.0
    @GestureState private var offset = CGSize.zero
    @State private var touch: CGPoint?

    var body: some View {
        GeometryReader { geo in
            let viewport = Viewport(
                size: geo.size, zoom: zoom * scale,
                pan: CGSize(width: pan.width + offset.width, height: pan.height + offset.height))
            let rect = viewport.frame
            ZStack(alignment: .topLeading) {
                CanvasView(surface: surface).frame(width: rect.width, height: rect.height)
                    .position(x: rect.midX, y: rect.midY).accessibilityLabel(label + " desktop")
                if compare {
                    Text(label).font(.caption).padding(6).background(.black.opacity(0.75)).foregroundStyle(.white)
                }
                if let touch {
                    Circle().stroke(.orange, lineWidth: 3).frame(width: 24, height: 24).position(touch)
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
