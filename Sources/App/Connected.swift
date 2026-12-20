import AVFoundation
import SwiftUI

#if SWIFT_PACKAGE
    import HorizonKit
#endif

struct Connected: View {
    let request: Request
    @Binding var armedInSession: Request?
    let scanAgain: () -> Void
    let recover: (Request) -> Void
    let close: (String?) -> Void
    @AppStorage("streamQuality") private var quality = StreamQuality.hd
    @State private var pairStatus: PairStatus = .idle
    @State private var allowRemote = false
    @State private var approveInput = false
    @State private var didOffer = false
    @State private var session: PrivateSession?
    @State private var passphraseAttempts = 0
    @State private var canLeaveInStandby = false
    #if os(iOS)
        @State private var picture = DesktopPicture()
    #else
        @State private var surface = Surface()
    #endif
    @State private var phase = PrivateSession.Phase.waiting
    @State private var count = 0
    @State private var comparison: String?
    @State private var port: UInt16?
    @State private var showDetails = false
    @State private var hint: String?
    @State private var desktop = false
    @State private var zoom = 1.0
    @State private var pan = CGSize.zero
    #if os(macOS)
        @State private var picker: DisplayPicker?
        @State private var setupControl = false
        @State private var preferences = ViewerSettings()
        @State private var metrics = LinkMetrics()
        @State private var editingViewer = false
        @State private var confirmVoice = false
        @State private var confirmSound = false
        @State private var consent: ControlConsent?
        @State private var appliedControl: Bool?
        @State private var inputReady = MacControlAccess.current == .ready
        @State private var soundPending = false
        @State private var restoreAttempted = false
        @State private var didShare = false
        private var autoStandby: RemoteStandby? { armedInSession?.standby }
        // Turning off a protection mid-session must not silently switch a
        // later transport interruption to passphrase-free quick connect.
        @State private var disarmed = false
        @State private var setupStandby = false
        @State private var standbyRoute: String?
        private var activeGate: RemoteStandby? { request.standby ?? autoStandby }
        private func configureStandby() {
            if let gate = autoStandby {
                gate.cancel()
                disarmed = true
                armedInSession = nil
                return
            }
            if preferences.display == nil {
                editViewer()
                return
            }
            guard let session, session.phase == .active, session.showingDisplay,
                preferences.display == picker?.selectedID,
                let (peer, key) = try? PairSecret.restore(host: true), peer == request.pin,
                session.pairedWith(key)
            else {
                saveError = "Use your saved display to enable auto standby."
                return
            }
            pauseForConsent()
            standbyRoute = key.lastRoute
            setupStandby = true
        }

        private func armStandby(_ value: Request) {
            guard let gate = value.standby, gate.automatic,
                let session, session.phase == .active, session.showingDisplay,
                !session.controlEnabled, consent != nil, consent?.display == picker?.selectedID,
                value.pin == request.pin, value.device.fingerprint == request.device.fingerprint,
                session.pairedWith(value.secret), preferences.display == picker?.selectedID,
                gate.allows(value.secret, peer: request.pin, settings: preferences), StandbyAccess.ready
            else {
                value.standby?.cancel()
                saveError = "Check your saved display and permissions before enabling auto standby."
                return
            }
            disarmed = false
            armedInSession = value
        }
    #endif
    @State private var level = 0.0
    @State private var remembered = false
    @State private var rememberOnApproval = false
    @State private var saveWholeScreen = false
    @State private var didConnect = false
    @State private var committedSecret: PairSecret?
    @State private var suspending = false
    @State private var saveError: String?

    @State private var audio = SessionAudio()
    @State private var control = false
    @State private var explore = false
    @State private var direct = false
    @State private var keyboard = false
    @State private var flags: UInt8 = 0
    @State private var confirmControl = false
    @State private var shareSound = false
    @Environment(\.scenePhase) private var scenePhase
    #if os(macOS)
        @ViewBuilder private func viewer(_ session: PrivateSession, _ surface: Surface) -> some View {
            RemoteCanvas(
                session: session, surface: surface, desktop: desktop, controlling: control && !explore,
                direct: direct, zoom: $zoom, pan: $pan, keyboard: $keyboard, modifiers: $flags
            )
            .background(.black)
            HStack(spacing: 10) {
                AudioControls(audio: audio)
                Button {
                    zoom = zoom == 1 ? 2 : 1
                    pan = .zero
                } label: {
                    Label(
                        zoom == 1 ? "Zoom" : "Fit",
                        systemImage: zoom == 1 ? "plus.magnifyingglass" : "arrow.down.right.and.arrow.up.left"
                    ).frame(minWidth: 44, minHeight: 44)
                }
                Spacer(minLength: 0)
                if !desktop && !audio.voiceAllowed {
                    ProgressView(value: min(1, level * 5)).frame(maxWidth: 100).accessibilityLabel(
                        "Synthetic tone")
                }
                Menu {
                    if control {
                        Button(explore ? "Resume Input" : "Pause Input to Pan") {
                            session.input(.release)
                            keyboard = false
                            explore.toggle()
                        }
                        Button("Send Escape") {
                            session.input(.key(53, true, 0))
                            session.input(.key(53, false, 0))
                        }
                    }
                    Text("\(session.frames) frames decoded")
                    Text("Direct · TLS 1.3 · X-Wing")
                } label: {
                    Label("Session", systemImage: "ellipsis.circle").frame(minWidth: 44, minHeight: 44)
                }
            }
            .padding(.horizontal, 14)
        }
        private func changeControl() {
            if control {
                revokeControl()
            } else if desktop {
                if MacControlAccess.current == .ready {
                    confirmControl = true
                } else {
                    setupControl = true
                }
            }
        }
        @discardableResult private func savePreferences(_ settings: ViewerSettings) -> Bool {
            guard let session, remembered else { return false }
            do {
                try session.saveViewer(settings, updating: remembered)
                preferences = settings.normalized()
                if let gate = autoStandby,
                    preferences.remote == gate.localOnly || !preferences.fastConnect
                        || preferences.display != picker?.selectedID
                {
                    gate.cancel()
                    disarmed = true
                    armedInSession = nil
                }
                saveRoute()
                remembered = true
                return true
            } catch {
                editingViewer = false
                saveError = String(describing: error)
                return false
            }
        }

        private func revokeControl() {
            session?.allowControl(false)
            consent = nil
            if desktop && preferences.control {
                var value = preferences
                value.control = false
                savePreferences(value)
            }
        }
        private func grantFuture() {
            guard remembered, desktop, let session, session.showingDisplay, MacControlAccess.current == .ready
            else { return }
            var value = preferences
            value.fastConnect = true
            value.control = true
            if rememberOnApproval && saveWholeScreen { value.display = picker?.selectedID }
            if savePreferences(value) { session.allowControl(true, forDisplay: true) }
        }
        private func pauseForConsent() {
            appliedControl = nil
            consent = ControlConsent(
                display: picker?.selectedID, active: desktop && session?.controlEnabled == true,
                saved: preferences.control)
            if desktop { session?.allowControl(false) }
        }
        private func finishConsent() {
            defer {
                consent = nil
                appliedControl = nil
            }
            guard let consent, desktop, let session, session.phase == .active, session.showingDisplay else {
                return
            }
            let restore = consent.shouldResume(
                display: picker?.selectedID,
                authorized: MacControlAccess.current == .ready, applied: appliedControl)
            session.allowControl(restore, forDisplay: true)
        }
        private var inputNote: String {
            if consent != nil { return "Paused while you review access." }
            if control {
                return preferences.control ? "On now and saved for this device." : "Allowed for this session only."
            }
            if !inputReady { return "Allow Accessibility on this Mac to enable control." }
            if let id = preferences.display, preferences.control, id != picker?.selectedID {
                return "Different display. Approve control here to use it."
            }
            return preferences.control
                ? "Saved, currently paused. Turn on to resume." : "The viewer can only watch."
        }
        private func editViewer() {
            pauseForConsent()
            editingViewer = true
        }
        private func setVoice(_ on: Bool) {
            audio.routeVoice(on)
            if preferences.fastConnect && !on {
                var value = preferences
                value.voice = false
                savePreferences(value)
            }
        }
        private func changeSound() {
            guard !soundPending, let picker else { return }
            let enabled = !audio.soundAvailable
            soundPending = true
            Task {
                defer { soundPending = false }
                do {
                    try await picker.updateSound(enabled)
                    if preferences.fastConnect {
                        var value = preferences
                        value.sound = enabled
                        savePreferences(value)
                    }
                } catch { audio.error = String(describing: error) }
            }
        }
        private var draft: ViewerSettings {
            var value = preferences
            if !preferences.fastConnect {
                value.fastConnect = true
                value.display = saveWholeScreen ? picker?.selectedID : nil
                value.sound = desktop ? audio.soundAvailable : shareSound
                value.voice = audio.voiceAllowed
            }
            return value
        }
        private func restoreAccess(_ link: PrivateSession) async {
            metrics = link.statistics
            guard phase == .active else { return }
            if !restoreAttempted {
                if let gate = request.standby, !gate.available || !StandbyAccess.ready {
                    link.stop()
                    close("Standby ended. Check screen access and the time limit.")
                    return
                }
                if rememberOnApproval && !link.returning.fastConnect {
                    var value = preferences
                    value.fastConnect = true
                    value.sound = shareSound
                    value.control = approveInput && MacControlAccess.current == .ready
                    value.remote = allowRemote
                    if request.secret.isStored {
                        savePreferences(value)
                    } else {
                        if !didOffer {
                            didOffer = true
                            link.offerPairing(value)
                            return
                        }
                        switch pairStatus {
                        case .saved: preferences = value
                        case .once, .failed:
                            rememberOnApproval = false
                            saveWholeScreen = false
                        default: return
                        }
                    }
                }
                restoreAttempted = true
                if let picker {
                    if let id = link.returning.display {
                        if !(await picker.resume(id, sound: shareSound)), !Task.isCancelled {
                            if request.standby != nil {
                                link.stop()
                                close("Remote access ended because the saved display is unavailable.")
                                return
                            }
                            picker.choose(sound: shareSound)
                        }
                    } else if !Task.isCancelled {
                        if request.standby != nil {
                            link.stop()
                            close("Remote standby stopped. Check Screen Recording and your saved display.")
                            return
                        }
                        picker.choose(sound: shareSound)
                    }
                }
            }
            guard desktop && !didShare else { return }
            didShare = true
            if preferences.fastConnect && rememberOnApproval && saveWholeScreen && preferences.display == nil,
                let selected = picker?.selectedID
            {
                var value = preferences
                value.display = selected
                savePreferences(value)
            }
            if preferences.fastConnect && preferences.name.isEmpty && metrics.device != "Viewer" {
                var named = preferences
                named.name = metrics.device
                savePreferences(named)
            }
            let settings = preferences
            if settings.fastConnect && settings.sound != audio.soundAvailable {
                var value = preferences
                value.sound = audio.soundAvailable
                savePreferences(value)
            }
            if approveInput && !link.returning.fastConnect && MacControlAccess.current == .ready {
                link.allowControl(true, forDisplay: true)
            }
            guard link.returning.fastConnect, settings.fastConnect,
                settings.display == nil || settings.display == picker?.selectedID
            else {
                return
            }
            if settings.control && link.returning.control && MacControlAccess.current == .ready {
                link.allowControl(true, forDisplay: true)
            }
            if settings.voice && link.returning.voice && request.standby == nil { audio.routeVoice(true) }
        }
        private var hostSession: some View {
            MacSession(
                desktop: desktop, control: control, sound: audio.soundAvailable,
                voice: audio.voiceAllowed, startingVoice: audio.startingVoice, preferences: preferences,
                metrics: metrics,
                fingerprint: request.pin, remembered: remembered, local: request.address == "127.0.0.1",
                frames: count,
                chooseDisplay: {
                    if desktop && (audio.voiceAllowed || audio.startingVoice) { audio.routeVoice(false) }
                    picker?.choose(sound: desktop ? audio.soundAvailable : shareSound)
                },
                changeControl: changeControl,
                changeVoice: {
                    if audio.voiceAllowed {
                        setVoice(false)
                    } else {
                        pauseForConsent()
                        confirmVoice = true
                    }
                },
                changeSound: {
                    if audio.soundAvailable {
                        changeSound()
                    } else {
                        pauseForConsent()
                        confirmSound = true
                    }
                }, remember: editViewer,
                stop: {
                    activeGate?.cancel()
                    session?.stop()
                    close(nil)
                }, quality: session?.quality ?? .hd, inputNote: inputNote, inputPaused: consent != nil,
                standby: request.standby != nil, automatic: activeGate?.automatic == true,
                expires: activeGate?.expires, configureStandby: configureStandby
            )
            .sheet(isPresented: $setupStandby, onDismiss: finishConsent) {
                StandbySetup(
                    name: preferences.name.isEmpty ? metrics.device : preferences.name,
                    settings: preferences, route: standbyRoute, whileSharing: true, start: armStandby)
            }
            .sheet(
                isPresented: $editingViewer,
                onDismiss: finishConsent
            ) {
                RememberViewer(
                    device: metrics.device, fingerprint: request.pin, saved: remembered,
                    display: picker?.selectedID, canControl: desktop && MacControlAccess.current == .ready,
                    consent: consent,
                    save: { value in
                        if value.control
                            && (!desktop || picker?.selectedID != consent?.display
                                || MacControlAccess.current != .ready)
                        {
                            saveError = "Check Accessibility and the selected display, then try again."
                            editingViewer = false
                            return false
                        }
                        let success = savePreferences(value)
                        if success && !desktop { shareSound = value.sound }
                        if success { appliedControl = value.control }
                        return success
                    },
                    remove: {
                        do {
                            consent = nil
                            try PairSecret.remove(host: true)
                            UserDefaults.standard.removeObject(forKey: "viewerAddress")
                            session?.stop()
                        } catch { saveError = String(describing: error) }
                    }, draft: draft)
            }
            .alert("Share Mac audio?", isPresented: $confirmSound) {
                Button("Cancel", role: .cancel) { finishConsent() }
                Button("Share Audio") {
                    changeSound()
                    finishConsent()
                }
            } message: {
                Text(
                    preferences.fastConnect
                        ? "This viewer will hear audio from other Mac apps now and on future connections."
                        : "This viewer will hear audio from other Mac apps.")
            }
            .alert("Enable Horizon Microphone?", isPresented: $confirmVoice) {
                Button("Cancel", role: .cancel) { finishConsent() }
                Button("Enable") {
                    setVoice(true)
                    finishConsent()
                }
            } message: {
                Text(
                    "Select Horizon Microphone in the receiving Mac app. Other local apps may also use this temporary input. The viewer must hold Talk to send audio."
                        + (preferences.fastConnect ? " This choice will be remembered." : "")
                )
            }
            .onChange(of: audio.voiceAllowed) { _, allowed in
                if allowed && desktop && preferences.fastConnect && !preferences.voice {
                    var value = preferences
                    value.voice = true
                    savePreferences(value)
                }
            }
            .alert(
                "Couldn’t save preferences",
                isPresented: Binding(get: { saveError != nil }, set: { if !$0 { saveError = nil } })
            ) {
                Button("OK") { saveError = nil }
            } message: {
                Text(saveError ?? "")
            }
        }
    #endif

    private func saveRoute() {
        guard request.routed else { return }
        do { try session?.saveVerifiedRoute() } catch {
            saveError = "Couldn’t save the address for automatic reconnection."
        }
    }

    private var negotiating: Bool {
        phase == .active && !request.secret.isStored
            && ((request.host && rememberOnApproval && !remembered && pairStatus != .failed && pairStatus != .once)
                || pairStatus == .waiting || isOffer)
    }
    private var isOffer: Bool {
        if case .offer = pairStatus { return true }
        return false
    }
    private var pairingDecision: some View {
        VStack(spacing: 18) {
            HorizonSymbol(symbol: "link", size: 62).horizonEntrance()
            if case .offer(let remote) = pairStatus {
                Text(request.replacingMac == nil ? "Pair with this Mac?" : "Update this Mac’s pairing?").font(
                    .title.bold())
                if request.replacingMac != nil {
                    Text(
                        "Confirm only if the digits matched. Updating replaces the previous pairing and clears the old private route."
                    )
                    .font(.callout).foregroundStyle(.secondary)
                }
                Text(
                    remote
                        ? "Both devices will remember each other. You can reconnect over Wi-Fi or another network with a private route."
                        : "Both devices will remember each other for future connections on the same local network."
                )
                .foregroundStyle(.secondary)
                Text("Only pair a Mac you trust. You can forget it at any time.").font(.callout)
                Button(request.replacingMac == nil ? "Pair Both Devices" : "Update Pairing") {
                    session?.respondToPairing(accept: true)
                }.buttonStyle(
                    HorizonAction())
                Button("Use Once") { session?.respondToPairing(accept: false) }.controlSize(.large)
            } else {
                Text(request.host ? "Confirm on the viewer" : "Saving this pairing…").font(.title2.bold())
                if request.host {
                    Text(
                        "Choose Pair Both Devices or Use Once on your other device. Your screen is still private."
                    ).foregroundStyle(.secondary)
                }
                ProgressView()
            }
        }.multilineTextAlignment(.center).frame(maxWidth: 390).padding()
    }

    private var standard: some View {
        VStack(spacing: 0) {
            HStack {
                Label(
                    phase != .active
                        ? "Connecting"
                        : desktop
                            ? (control
                                ? (explore ? "Input Paused" : "Control On")
                                : (request.host ? "Sharing Display" : "View Only"))
                            : "Connected",
                    systemImage: request.host
                        ? "rectangle.on.rectangle" : (audio.speaking ? "mic.fill" : "mic.slash.fill")
                )
                .font(.headline)
                if audio.speaking { Text("LIVE").bold().foregroundStyle(.red) }
                Spacer()
                Button(
                    phase != .active ? "Cancel" : (request.host ? "Stop Sharing" : "Disconnect"),
                    role: .destructive
                ) {
                    session?.stop()
                    close(nil)
                }.keyboardShortcut(.escape, modifiers: [])
            }.padding()
            if negotiating {
                ScrollView { pairingDecision.frame(maxWidth: .infinity) }
                    .defaultScrollAnchor(.center, for: .alignment).scrollBounceBehavior(.basedOnSize)
            } else if phase == .approval || (!request.host && phase == .requesting), let comparison {
                VerifyConnection(
                    host: request.host, saved: remembered, digits: comparison,
                    mac: request.host ? request.device.fingerprint : request.pin,
                    viewer: request.host ? request.pin : request.device.fingerprint,
                    remember: $rememberOnApproval, wholeScreen: $saveWholeScreen, sound: $shareSound,
                    input: $approveInput, remote: $allowRemote, approve: { session?.approve() })
            } else if !request.host, phase == .active, desktop, let session {
                #if os(macOS)
                    if let surface { viewer(session, surface) }
                #endif
            } else {
                ScrollView {
                    VStack(spacing: 0) {
                        PairedDisplays().frame(maxWidth: 228)
                        Group {
                            switch phase {
                            case .waiting:
                                Text(
                                    request.recoveryDeadline != nil
                                        ? "Reconnecting…"
                                        : request.host
                                            ? "Finding viewer…"
                                            : remembered ? "Looking for your Mac" : "Waiting for your Mac")
                            case .requesting where request.host && request.macInitiates && count == 0:
                                Text("Connecting to viewer…")
                            case .requesting: Text(request.host ? "Opening video…" : "Verifying your Mac…")
                            case .approval: Text("Do the numbers match?")
                            case .active: Text("Waiting for a display")
                            case .ended: Text("Disconnected")
                            }
                        }.font(.title2.bold()).padding()
                        if let hint {
                            Text(hint).multilineTextAlignment(.center).foregroundStyle(.orange).padding()
                        }
                        if !request.host,
                            phase == .waiting || (phase == .requesting && request.searchDeadline != nil)
                        {
                            Text(
                                !remembered
                                    ? "Mac code scanned. Keep Horizon open on both devices."
                                    : request.routed
                                        ? "Check that your Mac is using this private address for sharing or standby."
                                        : request.secret.acceptsRemote
                                            ? "Keep Wi-Fi on. If Horizon shows its home screen on the Mac, choose Start Sharing or Remote Standby there."
                                            : "Choose Start Sharing on your Mac and keep both devices on the same Wi-Fi."
                            )
                            .multilineTextAlignment(.center).padding(.horizontal)
                            if let end = request.searchDeadline {
                                SearchCountdown(end: end).padding()
                            } else {
                                ProgressView().padding()
                            }
                            if phase == .waiting && remembered && !request.routed {
                                VStack(spacing: 10) {
                                    Text("Does your Mac show a code?").font(.headline)
                                    Button {
                                        guard phase == .waiting, session?.phase == .waiting else { return }
                                        session?.stop()
                                        scanAgain()
                                    } label: {
                                        Label("Scan Mac Code", systemImage: "qrcode.viewfinder")
                                    }
                                    .buttonStyle(HorizonAction()).frame(maxWidth: 265)
                                }.padding(.bottom, 14)
                            }
                            if session?.nearbyDiscovery == true, let address = request.secret.privateAddress {
                                PrivateAddressRow(address: address).padding(.horizontal)
                                Text("Wi-Fi can connect nearby devices even when they join different networks.")
                                    .font(
                                        .callout
                                    ).foregroundStyle(.secondary).multilineTextAlignment(.center).padding()
                            }
                            if let port, !request.address.hasPrefix("hz-") {
                                DisclosureGroup("Connection Details", isExpanded: $showDetails) {
                                    VStack(spacing: 8) {
                                        Text("Viewer address  " + request.address)
                                        Text("Port  " + String(port))
                                        Text(request.device.fingerprint).font(.caption.monospaced())
                                    }.textSelection(.enabled)
                                }.frame(maxWidth: 370).padding()
                            }
                        }
                        if phase == .active {
                            Text("Choose a display on your Mac to start sharing.").multilineTextAlignment(.center)
                                .foregroundStyle(.secondary).padding(.horizontal)
                            if let saveError { Text(saveError).foregroundStyle(.orange) }
                            ProgressView().padding()
                        }
                    }.padding(.vertical, 20).frame(maxWidth: 440).frame(maxWidth: .infinity)
                }.defaultScrollAnchor(.center, for: .alignment).scrollBounceBehavior(.basedOnSize)
            }
        }.background { if !desktop { HorizonBackdrop().ignoresSafeArea() } }
    }
    private var deviceType: String {
        #if os(iOS)
            UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone"
        #else
            "Mac"
        #endif
    }
    #if os(iOS)
        private func pauseViewer() {
            guard !suspending else { return }
            picture.finish()
            suspending = true
            audio.stop()
            let key = committedSecret ?? request.secret
            guard let session, remembered, key.isStored, session.pairedWith(key),
                session.phase == .active || session.interrupted || request.recoveryDeadline != nil,
                didConnect || request.recoveryDeadline != nil
            else {
                session?.detach()
                close(nil)
                return
            }
            session.suspendViewer()
            let deadline =
                didConnect ? RecoveryPlan.deadline(remote: key.acceptsRemote) : request.recoveryDeadline
            recover(
                Request(
                    device: request.device, pin: request.pin, address: request.address, host: false,
                    secret: key, macInitiates: true, port: request.port, routed: request.routed,
                    recoveryDeadline: deadline))
        }
    #endif

    var body: some View {
        // Keep one session task as SwiftUI replaces the search, challenge,
        // approval and desktop views. A Group forwards lifecycle to its children.
        ZStack {
            if !request.host, let session, passphraseAttempts != 0, phase != .active {
                StandbyPassphrase(attempts: passphraseAttempts, submit: session.submitPassphrase) {
                    // Cancel only this challenge. The host still decides whether to wait.
                    session.suspendViewer()
                    close(nil)
                }
            } else if !request.host, request.secret.isStored, !desktop,
                request.searchDeadline != nil || phase == .active
            {
                SavedConnectionProgress(
                    deadline: request.searchDeadline,
                    code: phase == .requesting ? comparison : nil,
                    displayPending: phase == .active, hint: hint
                ) {
                    session?.stop()
                    close(nil)
                }
            } else if request.recoveryDeadline != nil, phase != .active, phase != .approval {
                RecoveryStatus(
                    request: request, verifying: phase == .requesting,
                    cancel: {
                        session?.stop()
                        close(nil)
                    })
            } else {
                #if os(iOS)
                    if phase == .active, desktop || request.address == "127.0.0.1", let session {
                        MobileDesktop(
                            session: session, picture: picture, audio: audio, desktop: desktop, control: control,
                            autoStandby: canLeaveInStandby,
                            leaveInStandby: {
                                guard session.phase == .active, session.autoStandbyReported else { return }
                                audio.stop()
                                session.suspendViewer()
                                close(nil)
                            },
                            disconnect: {
                                audio.stop()
                                session.stop()
                                close(nil)
                            }
                        )
                        .alert(
                            "Cannot Remember Mac",
                            isPresented: Binding(get: { saveError != nil }, set: { if !$0 { saveError = nil } })
                        ) {
                            Button("OK") { saveError = nil }
                        } message: {
                            Text(saveError ?? "")
                        }
                    } else {
                        standard
                    }
                #else
                    if request.host && phase == .active && !negotiating { hostSession } else { standard }
                #endif
            }
        }
        .task {
            do {
                #if os(iOS)
                    guard scenePhase != .background else {
                        close(nil)
                        return
                    }
                #endif
                remembered = request.secret.isStored
                showDetails = request.routed

                #if os(iOS)
                    let liveVideo = picture.frames
                    let sink: Pipeline.Sink? = nil
                #else
                    guard let surface else {
                        close("Metal unavailable")
                        return
                    }
                    let liveVideo: LiveVideo? = nil
                    let sink: Pipeline.Sink = { surface.show($0) }
                #endif
                if let expiry = request.recoveryDeadline, ContinuousClock.now >= expiry {
                    close("The reconnect window ended. Start a new connection.")
                    return
                }
                let link = try PrivateSession(
                    identity: request.device, peer: request.pin, address: request.address,
                    host: request.host, secret: request.secret, port: request.port,
                    macInitiates: request.macInitiates, deviceType: deviceType, quality: quality,
                    routed: request.routed, nearby: request.nearby, recovering: request.recoveryDeadline != nil,
                    standby: request.standby, replacingMac: request.replacingMac, liveVideo: liveVideo, sink: sink)
                session = link
                audio.attach(link)
                #if os(macOS)
                    if request.host {
                        preferences = link.returning
                        shareSound = link.returning.sound
                        picker = DisplayPicker(session: link)
                        HostStatus.shared.revoke = revokeControl
                        HostStatus.shared.session = link
                        HostStatus.shared.pin = request.pin
                    }
                #endif
                defer {
                    audio.stop()
                    link.detach()
                    #if os(iOS)
                        picture.finish()
                    #else
                        picker?.stop()
                        if HostStatus.shared.session === link {
                            HostStatus.shared.revoke = nil
                            HostStatus.shared.session = nil
                        }
                    #endif
                }
                #if targetEnvironment(simulator)
                    if request.address == "127.0.0.1", CommandLine.arguments.contains("--tls-probe") {
                        // Count starts across all SwiftUI copies of this simulator request.
                        let file = FileManager.default.temporaryDirectory.appending(path: "viewer-starts")
                        let starts = (try? Data(contentsOf: file).count) ?? 0
                        try Data(repeating: 1, count: min(2, starts + 1)).write(to: file, options: .atomic)
                    }
                    var probed = false
                #endif
                let started = ContinuousClock.now
                while !Task.isCancelled {
                    if suspending { return }
                    #if os(macOS)
                        if let gate = autoStandby, !gate.available || (!gate.whileOpen && !StandbyAccess.ready) {
                            gate.cancel()
                            link.stop()
                            close("Auto standby ended. Check the time limit and screen access.")
                            return
                        }
                    #endif
                    let next = link.pairing
                    if next != pairStatus {
                        pairStatus = next
                        if next == .saved {
                            remembered = true
                            if let saved = try? PairSecret.restore(host: request.host), link.pairedWith(saved.1) {
                                committedSecret = saved.1
                            }
                        }
                        if next == .failed {
                            saveError =
                                "The devices couldn’t save this pairing. This session will be used only once."
                        }
                    }
                    passphraseAttempts = link.passphraseAttempts
                    comparison = link.confirmationCode
                    port = link.waitingPort
                    hint = link.connectionHint
                    if let end = request.searchDeadline, !request.routed, !didConnect,
                        link.interrupted, comparison == nil, ContinuousClock.now < end
                    {
                        recover(request)
                        return
                    }
                    if phase == .waiting, link.interrupted, request.scanDeadline != nil,
                        !Nearby.addresses.contains(request.address)
                    {
                        recover(request)
                        return
                    }
                    phase = link.phase
                    if phase == .active && !didConnect {
                        didConnect = true
                        if remembered { saveRoute() }
                    }
                    if case .ended(let reason) = phase {
                        if link.interrupted && remembered
                            && (didConnect || request.recoveryDeadline != nil || link.returning.fastConnect),
                            let saved = try? PairSecret.restore(host: request.host), saved.0 == request.pin,
                            link.pairedWith(saved.1)
                        {
                            var value = Request(
                                device: request.device, pin: request.pin, address: request.address,
                                host: request.host, secret: saved.1, macInitiates: true, port: request.port,
                                routed: request.routed, nearby: request.nearby, standby: request.standby,
                                nextRouteCheck: request.nextRouteCheck)
                            value.recoveryDeadline =
                                didConnect || request.recoveryDeadline == nil
                                ? RecoveryPlan.deadline(remote: value.remoteEnabled) : request.recoveryDeadline
                            #if os(macOS)
                                guard !disarmed, !setupStandby else {
                                    close("Sharing ended. Start a new session on this Mac.")
                                    return
                                }
                                if let gate = activeGate, didConnect {
                                    guard request.host, StandbyAccess.ready,
                                        let deadline = gate.retryDeadline(
                                            afterInterruption: link.interrupted, secret: saved.1, peer: saved.0,
                                            settings: saved.1.settings(for: request.device.fingerprint),
                                            selectedDisplay: picker?.selectedID)
                                    else {
                                        close("Standby ended. Check the saved display, access and time limit.")
                                        return
                                    }
                                    value.standby = gate
                                    value.recoveryDeadline = deadline
                                }
                            #endif
                            recover(value)
                        } else {
                            #if os(macOS)
                                // Home checks the request ID before revoking. A late
                                // completion from before sleep must not disarm its replacement.
                                if activeGate != nil {
                                    close(reason + " Standby is off.")
                                    return
                                }
                            #endif
                            close(reason)
                        }
                        return
                    }
                    if phase == .waiting && link.nearbyDiscovery
                        && (request.recoveryDeadline != nil || request.searchDeadline != nil)
                    {
                        // Recreate an obsolete encrypted reply when a Wi-Fi
                        // address changes or the listener has waited too long.
                        if RecoveryPlan.refreshViewer(
                            advertised: request.address,
                            current: Nearby.addresses, age: ContinuousClock.now - started)
                        {
                            link.detach()
                            recover(request)
                            return
                        }
                        if request.recoveryDeadline != nil, let last = request.secret.lastRoute,
                            !link.hasPrivateListener,
                            (Nearby.tunnelAddresses + Nearby.addresses).contains(last),
                            ContinuousClock.now - started > .seconds(5)
                        {
                            link.detach()
                            recover(request)
                            return
                        }
                    }
                    if let end = request.searchDeadline, !didConnect, passphraseAttempts == 0,
                        phase == .waiting || (phase == .requesting && comparison == nil),
                        ContinuousClock.now >= end
                    {
                        close(
                            hint
                                ?? (request.routed
                                    ? "No reply at this address. Check the private route and the address selected on the Mac."
                                    : request.secret.acceptsRemote
                                        ? "No reply. Your Mac needs to be awake and unlocked. Choose Remote Standby on the Mac to allow later connections."
                                        : "No reply. Join the same Wi-Fi and check that your Mac is awake and sharing or in Remote Standby.")
                        )
                        return
                    }
                    if phase == .waiting, let expiry = request.scanDeadline, ContinuousClock.now >= expiry {
                        close(
                            "The Mac didn’t answer. Check Local Network access and scan the current code on the same Wi-Fi."
                        )
                        return
                    }
                    if phase == .waiting, request.scanDeadline != nil, ContinuousClock.now - started > .seconds(1),
                        !Nearby.addresses.contains(request.address)
                    {
                        link.detach()
                        recover(request)
                        return
                    }
                    if phase != .active, let deadline = request.recoveryDeadline {
                        if ContinuousClock.now >= deadline {
                            close(
                                "No direct route found. Keep Wi-Fi on nearby or use a private route both devices can reach."
                            )
                            return
                        }
                        if phase != .approval && passphraseAttempts == 0
                            && !(phase == .waiting && link.nearbyDiscovery)
                            && (ContinuousClock.now - started > .seconds(9))
                        {
                            link.detach()
                            recover(request)
                            return
                        }
                    }
                    #if targetEnvironment(simulator)
                        if !probed, request.address == "127.0.0.1", CommandLine.arguments.contains("--tls-probe"),
                            link.controlEnabled, link.voiceEnabled
                        {
                            probed = true
                            link.input(.pointer(.down, 480, 320))
                            link.input(.pointer(.up, 480, 320))
                            link.input(.key(0, true, 0))
                            link.input(.key(0, false, 0))
                            link.input(.scroll(0, 24))
                            link.input(.release)
                            link.sendVoice(Data(repeating: 0x02, count: 960))
                            link.sendVoice(nil)
                        }
                    #endif
                    desktop = link.showingDisplay
                    if !request.host {
                        canLeaveInStandby = link.autoStandbyReported
                    }
                    audio.refresh()
                    if control != link.controlEnabled {
                        keyboard = false
                        flags = 0
                        explore = false
                        control = link.controlEnabled
                    }
                    #if os(macOS)
                        if request.host {
                            let ready = MacControlAccess.current == .ready
                            if inputReady != ready { inputReady = ready }
                            await restoreAccess(link)
                            if Task.isCancelled { return }
                            let enabled =
                                desktop && activeGate?.automatic == true
                                && activeGate?.available == true && preferences.display != nil
                                && preferences.display == picker?.selectedID
                            if enabled != link.autoStandbyReported { link.reportAutoStandby(enabled) }
                            HostStatus.shared.desktop = desktop
                            HostStatus.shared.control = link.controlEnabled
                            HostStatus.shared.voice = link.voiceEnabled
                        }
                    #endif
                    count = link.frames
                    level = link.level
                    try await Task.sleep(for: .milliseconds(150))
                }
            } catch is CancellationError {} catch { close(String(describing: error)) }
        }
        .onDisappear {
            audio.stop()
            session?.detach()
        }
        .alert("Allow control of this Mac?", isPresented: $confirmControl) {
            Button("Cancel", role: .cancel) {}
            Button("Allow This Session Only") {
                #if os(macOS)
                    if preferences.control {
                        var value = preferences
                        value.control = false
                        guard savePreferences(value) else { return }
                    }
                #endif
                session?.allowControl(true, forDisplay: true)
            }
            #if os(macOS)
                if remembered { Button("Allow Now and on Future Connections") { grantFuture() } }
            #endif
        } message: {
            Text(
                remembered
                    ? "This device can type, use shortcuts and change files. You can revoke saved control in Viewer Settings."
                    : "This viewer can type, use shortcuts and change files for this session only."
            )
        }
        .alert("Horizon", isPresented: Binding(get: { audio.error != nil }, set: { if !$0 { audio.error = nil } }))
        {
            Button("OK") { audio.error = nil }
        } message: {
            Text(audio.error ?? "")
        }
        .onChange(of: scenePhase) {
            if scenePhase != .active {
                audio.mute()
                session?.input(.release)
            }
            #if os(iOS)
                if scenePhase == .inactive && picture.supported && picture.automatic {
                    try? audio.prepareVideo()
                }
                if scenePhase == .active { picture.restore() }
            #endif
        }
        #if os(macOS)
            .onReceive(
                NSWorkspace.shared.notificationCenter.publisher(
                    for: NSWorkspace.sessionDidResignActiveNotification)
            ) { _ in session?.stop() }
            .onReceive(
                NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.screensDidSleepNotification)
            ) { _ in session?.stop() }
            .sheet(
                isPresented: $setupControl,
                onDismiss: {
                    inputReady = MacControlAccess.current == .ready
                    if inputReady && desktop && preferences.control && preferences.fastConnect
                        && (preferences.display == nil || preferences.display == picker?.selectedID)
                    {
                        session?.allowControl(true, forDisplay: true)
                    }
                }
            ) { ControlSetup() }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in
                session?.input(.release)
                audio.mute()
            }
            .onReceive(NotificationCenter.default.publisher(for: .AVAudioEngineConfigurationChange)) { _ in
                if audio.speaking || audio.listening || (request.host && audio.voiceAllowed) { audio.stop() }
            }
        #else
            // Automatic PiP and scene transitions are delivered independently.
            // Allow AVKit to finish presenting or returning to the app.
            .task(id: scenePhase) {
                guard scenePhase == .background, !suspending else { return }
                let start = ContinuousClock.now
                var wasFloating = false
                while !Task.isCancelled && !suspending {
                    let state = ViewerContinuity.state(
                        background: true, live: session?.phase == .active && picture.supported,
                        canPresent: picture.automatic, presenting: picture.starting, active: picture.active,
                        elapsed: ContinuousClock.now - start,
                        protectedDataAvailable: UIApplication.shared.isProtectedDataAvailable)
                    switch state {
                    case .inline: return
                    case .transitioning: break
                    case .floating: wasFloating = true
                    case .suspend:
                        // A PiP restore can precede the scene's foreground notification.
                        if wasFloating { try? await Task.sleep(for: .milliseconds(650)) }
                        guard !Task.isCancelled else { return }
                        if picture.active && UIApplication.shared.isProtectedDataAvailable
                            && session?.phase == .active
                        {
                            continue
                        }
                        pauseViewer()
                        return
                    }
                    try? await Task.sleep(for: .milliseconds(state == .floating ? 400 : 120))
                }
            }
            .onReceive(
                NotificationCenter.default.publisher(
                    for: UIApplication.protectedDataWillBecomeUnavailableNotification)
            ) { _ in
                pauseViewer()
            }
            .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification)) {
                notification in
                guard let raw = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                    let event = AVAudioSession.InterruptionType(rawValue: raw)
                else { return }
                if event == .began {
                    audio.stopMedia()
                } else if picture.active || (picture.supported && picture.automatic && scenePhase == .active) {
                    try? audio.prepareVideo()
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification)) {
                change in
                if let reason = change.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
                    reason != AVAudioSession.RouteChangeReason.categoryChange.rawValue
                {
                    audio.stopMedia()
                }
            }
        #endif
    }
}

#if os(macOS)
    @MainActor @Observable final class HostStatus {
        static let shared = HostStatus()
        var session: PrivateSession?
        var standbyOn = false
        var revoke: (() -> Void)?
        var pin = ""
        var desktop = false
        var control = false
        var voice = false
    }
    struct HostPanel: View {
        private let status = HostStatus.shared
        @Environment(\.openWindow) private var openWindow
        var body: some View {
            VStack(alignment: .leading, spacing: 12) {
                Label("Horizon", systemImage: "sun.horizon").font(.headline)
                if let session = status.session {
                    Text(status.desktop ? "Sharing display" : "Display off")
                    Text("Viewer  " + status.pin.prefix(12) + "…").font(.caption.monospaced())
                    Text(
                        status.control
                            ? (status.desktop ? "Keyboard and mouse allowed" : "Waiting for display")
                            : "Remote control off")
                    if status.control { Button("Revoke Control") { status.revoke?() } }
                    Text(status.voice ? "Voice input allowed" : "Voice input off").foregroundStyle(
                        .secondary)
                    Button("Stop Sharing", role: .destructive) { session.stop() }.buttonStyle(.borderedProminent)
                        .tint(.red)
                } else {
                    if status.standbyOn {
                        Label("Remote standby on", systemImage: "lock.shield.fill")
                        Text("Your display is private.").foregroundStyle(.secondary)
                    } else {
                        Text("Sharing is off").foregroundStyle(.secondary)
                    }
                    Button("Show Horizon") { openWindow(id: "main") }
                }
            }.padding().frame(width: 260, alignment: .leading)
        }
    }
#endif
