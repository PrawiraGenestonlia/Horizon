import AVFoundation
import Combine
import SwiftUI

#if SWIFT_PACKAGE
    import HorizonKit
#endif

#if os(iOS)
    /// Keep the process runnable just long enough to hand the pause packet
    /// to Network.framework. The Mac holds the five-minute window.
    @MainActor private final class ViewerDeparture {
        private var background = UIBackgroundTaskIdentifier.invalid
        private var attempt: UUID?
        private var work: Task<Void, Never>?

        func finish(_ id: UUID? = nil) {
            guard id == nil || id == attempt else { return }
            attempt = nil
            work?.cancel()
            work = nil
            if background != .invalid {
                UIApplication.shared.endBackgroundTask(background)
                background = .invalid
            }
        }

        func pause(_ session: PrivateSession?, allowing picture: DesktopPicture? = nil, locking: Bool = false) {
            finish()
            guard let session, picture?.active != true else { return }
            let id = UUID()
            attempt = id
            background = UIApplication.shared.beginBackgroundTask(withName: "Pause Horizon viewer") {
                [weak self] in self?.finish(id)
            }
            work = Task { [weak self] in
                if let picture, picture.starting || (picture.supported && picture.automatic) {
                    do { try await Task.sleep(for: .milliseconds(850)) } catch { return }
                    if picture.starting {
                        do { try await Task.sleep(for: .milliseconds(650)) } catch { return }
                    }
                }
                guard !Task.isCancelled, self?.attempt == id, picture?.active != true else {
                    self?.finish(id)
                    return
                }
                session.parkViewer(locking: locking) { [weak self] in
                    Task { @MainActor in self?.finish(id) }
                }
                // Bound even a wedged send. Never hold a task for the whole absence.
                try? await Task.sleep(for: .seconds(1))
                self?.finish(id)
            }
        }
    }
#endif

struct Connected: View {
    let request: Request
    @Binding var armedInSession: Request?
    let scanAgain: () -> Void
    let resumeFromStatus: (Bool, Bool, DesktopApproval?) -> Void
    let recover: (Request) -> Void
    let close: (String?) -> Void
    @AppStorage("streamQuality") private var profile = StreamProfile.automatic
    @AppStorage("streamCap") private var cap = 0
    @AppStorage("streamFps") private var fps = 60
    @State private var policy = StreamPolicy(.automatic)
    @State private var lastSample: UInt64 = 0
    @State private var activeQuality: StreamQuality = .hd
    @State private var qualityBlocked = false
    @State private var pairStatus: PairStatus = .idle
    @State private var approveInput = false
    @State private var didOffer = false
    @State private var selectedShare: PairSource?
    @State private var choosingFirstShare = false
    @State private var selectionError: String?
    @State private var decisionSent = false
    @State private var monitorPairDeadline: ContinuousClock.Instant?
    private var pairingMonitor: Bool {
        selectedShare == .monitor || session?.proposedAccess?.source == .monitor
    }
    @Environment(\.accessibilityReduceMotion) private var reducePairMotion
    @State private var peerName: String?
    @State private var session: PrivateSession?
    @State private var unlockAttempts = 0
    @State private var statusResult: StatusResult?
    @State private var hostMonitoring = false
    @State private var monitoredBy = "Your device"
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
    @State private var discovery: DiscoveryStep?
    @State private var videoSize: StreamQuality = .hd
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
        @State private var privateWindow = false
        @State private var workspace = false
        @State private var choosingSource = false
        @State private var buildingWorkspace = false
        @State private var workspaceDeadline: ContinuousClock.Instant?
        private var workspaceWaitExpired: Bool { workspaceDeadline.map { ContinuousClock.now >= $0 } ?? false }
        @State private var portraitSupport = false
        @State private var sendText = false
        @State private var outgoingText = ""
        @State private var viewerAway = false
        private var autoStandby: RemoteStandby? { armedInSession?.standby }
        // Turning off a protection mid-session must not silently switch a
        // later transport interruption to unattended quick connect.
        @State private var disarmed = false
        @State private var enrollmentAttempted = false
        private var activeGate: RemoteStandby? { request.standby ?? autoStandby }
        // The saved primary stays unchanged during a backup session.
        private var approvedDisplay: UUID? {
            guard let primary = preferences.display else { return nil }
            return activeGate?.pinnedDisplay ?? primary
        }
        private var approvedWorkspace: Bool { approvedDisplay == ViewerSettings.phoneWorkspace }
        private var usingBackup: Bool {
            guard let pinned = activeGate?.pinnedDisplay else { return false }
            return pinned == activeGate?.backupDisplay
        }

        private func enrollIfNeeded(_ link: PrivateSession) async {
            // Only an owner-initiated local share can bind a new key. Never
            // learn one from recovery, remote paths or a paused approval.
            guard !enrollmentAttempted, !disarmed, !privateWindow, desktop, didShare, remembered,
                consent == nil, !editingViewer, !request.chooseSource, activeGate == nil,
                preferences.canRememberConnection(
                    selected: picker?.selectedID,
                    localApproval: request.host && request.recoveryDeadline == nil && !request.routed
                        && (request.secret.isStored || rememberOnApproval && saveWholeScreen),
                    alreadyBound: request.secret.hasBiometricGrant),
                let selected = picker?.selectedID, link.enrollmentKey != nil, StandbyAccess.ready
            else { return }
            enrollmentAttempted = true
            do {
                let gate = try await link.rememberConnection(settings: preferences, selected: selected)
                guard !Task.isCancelled, link.phase == .active, link.showingDisplay,
                    picker?.selectedID == selected, StandbyAccess.ready,
                    let (_, key) = try PairSecret.restore(host: true, peer: request.pin),
                    gate.allows(key, peer: request.pin, settings: preferences)
                else {
                    try gate.turnOff()
                    return
                }
                armedInSession = Request(
                    device: request.device, pin: request.pin, address: key.privateAddress ?? "",
                    host: true, secret: key, macInitiates: true,
                    recoveryDeadline: RecoveryPlan.deadline(remote: true), standby: gate)
            } catch {
                if !Task.isCancelled {
                    saveError =
                        "Couldn’t save automatic connections. Check Screen Recording and reconnect on the same Wi-Fi."
                }
            }
        }
    #endif
    @State private var level = 0.0
    @State private var remembered = false
    @State private var offeredKey = false
    @State private var rememberOnApproval = false
    @State private var saveWholeScreen = true
    @State private var didConnect = false
    @State private var committedSecret: PairSecret?
    @State private var suspending = false
    #if os(iOS)
        @State private var returnWindow: ViewerReturnWindow?
        @State private var needsRejoin = false
        @State private var awaitingReturn = false
        @State private var departure = ViewerDeparture()
        @State private var phoneLocked = false
    #endif
    @State private var desktopPaused = false
    @State private var fallbackEnded = false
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
                session: session, surface: surface, videoSize: videoSize, desktop: desktop,
                controlling: control && !explore,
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
                    Text(session.usingFallback ? "Fallback · TLS 1.3 · X-Wing" : "Direct · TLS 1.3 · X-Wing")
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
                let previous = preferences
                try session.saveViewer(settings, updating: remembered)
                preferences = settings.normalized()
                if let gate = activeGate,
                    preferences.remote == gate.localOnly || !preferences.fastConnect
                        || approvedDisplay != picker?.selectedID
                        || (gate.backupDisplay != nil && (!preferences.control || previous.display != preferences.display))
                {
                    let endBackup = usingBackup
                    gate.cancel()
                    disarmed = true
                    armedInSession = nil
                    if endBackup {
                        consent = nil
                        session.allowControl(false)
                        session.stop()
                        return true
                    }
                }
                saveRoute()
                remembered = true
                return true
            } catch {
                if !editingViewer { saveError = String(describing: error) }
                return false
            }
        }

        private func revokeControl() {
            session?.allowControl(false)
            consent = nil
            if desktop && (!workspace || approvedWorkspace) && !privateWindow && preferences.control {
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
            if rememberOnApproval && saveWholeScreen && !usingBackup { value.display = picker?.selectedID }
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
            if workspace && !approvedWorkspace {
                return control ? "Allowed for this session only." : "Starts off for this workspace."
            }
            if control {
                return preferences.control ? "On now and saved for this device." : "Allowed for this session only."
            }
            if !inputReady {
                return preferences.control
                    ? "Saved · Check keyboard and mouse permission to resume control."
                    : "Review keyboard and mouse permission on this Mac."
            }
            if let id = approvedDisplay, preferences.control, id != picker?.selectedID {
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
            if preferences.fastConnect && !on && !workspace {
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
                    if preferences.fastConnect && !workspace {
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
        private func approveSource(_ source: PairSource) {
            guard !choosingFirstShare, selectedShare == nil, let session, session.phase == .approval,
                let picker
            else { return }
            guard !request.secret.isStored && request.macInitiates && request.address != "127.0.0.1" else {
                session.approve()
                return
            }
            selectionError = nil
            let summary = source.preview(
                rememberDisplay: saveWholeScreen, control: approveInput,
                audio: shareSound, remote: true)
            let selected: (Bool) -> Void = { [weak session] ready in
                choosingFirstShare = false
                guard ready, let session, session.phase == .approval else { return }
                selectedShare = source
                approveInput = summary.control && MacControlAccess.current == .ready
                shareSound = summary.audio
                saveWholeScreen = summary.display && rememberOnApproval
                session.approve()
            }
            if source == .monitor {
                rememberOnApproval = true
                selected(true)
            } else if source == .workspace {
                guard DisplayPicker.supportsWorkspace, CGPreflightScreenCaptureAccess() else {
                    selectionError = "Allow Screen Recording to use a phone workspace, or choose a screen."
                    _ = CGRequestScreenCaptureAccess()
                    return
                }
                selected(true)
            } else {
                choosingFirstShare = true
                picker.prepare(window: source == .window, sound: summary.audio, completion: selected)
            }
        }

        private func restoreAccess(_ link: PrivateSession) async {
            metrics = link.statistics
            portraitSupport = link.supportsPortrait
            guard phase == .active else { return }
            if selectedShare == .monitor {
                // This branch has no display picker, media start or control restoration.
                if !didOffer {
                    didOffer = true
                    link.offerPairing(ViewerSettings().remembering(isNewPair: true), source: .monitor)
                } else if pairStatus == .saved && !enrollmentAttempted && link.enrollmentKey != nil {
                    enrollmentAttempted = true
                    do {
                        guard StandbyAccess.unlocked else { throw CancellationError() }
                        try await link.finishMonitorPairing()
                    } catch {
                        link.stop()
                        close("Couldn’t finish Monitor setup. Pair again on the same Wi-Fi.")
                    }
                }
                return
            }
            if policy.profile != profile {
                policy = StreamPolicy(profile)
                qualityBlocked = false
            }
            if desktop, metrics.sample != lastSample {
                lastSample = metrics.sample
                policy.observe(
                    delay: metrics.frameDelay, framesPerSecond: metrics.fps, cap: cap, traffic: metrics.megabits,
                    local: metrics.localVideo)
            }
            let conserve =
                PluggedInAwake.shared.away && PluggedInAwake.shared.preference == .onPower && !metrics.localVideo
            let target = policy.target(cap: cap, local: metrics.localVideo)
            link.tuneVideo(
                cap: conserve ? min(6, target) : target, fps: conserve ? min(30, fps) : fps,
                maximum: !conserve && profile == .maximum,
                smoothLocal: !conserve && profile != .responsive)
            if let picker {
                let desired = policy.captureQuality(
                    local: metrics.localVideo, supported: metrics.nativeAllowed && !picker.isWorkspace,
                    native: picker.nativeQuality)
                if desktop && !picker.isWorkspace && !picker.privateWindow && !qualityBlocked && picker.quality != desired && !soundPending
                    && consent == nil
                {
                    do { try await picker.setQuality(desired) } catch {
                        qualityBlocked = true
                        saveError = "Couldn’t change resolution. Choose another video preset to retry."
                    }
                }
                activeQuality = picker.quality
            }
            if !restoreAttempted {
                if request.firstBinding {
                    // The active control channel carries no display. Validate both
                    // connections on the LAN and pin the key before starting capture.
                    do {
                        guard !enrollmentAttempted, StandbyAccess.ready, let selected = preferences.display,
                            displayName(selected) != nil
                        else { throw CancellationError() }
                        enrollmentAttempted = true
                        let gate = try await link.rememberConnection(settings: preferences, selected: selected)
                        guard !Task.isCancelled, link.phase == .active, StandbyAccess.ready,
                            let (_, key) = try PairSecret.restore(host: true, peer: request.pin),
                            gate.allows(key, peer: request.pin, settings: preferences)
                        else {
                            try gate.turnOff()
                            throw CancellationError()
                        }
                        armedInSession = Request(
                            device: request.device, pin: request.pin, address: key.privateAddress ?? "",
                            host: true, secret: key, macInitiates: true,
                            recoveryDeadline: RecoveryPlan.deadline(remote: true), standby: gate)
                    } catch {
                        link.stop()
                        close(
                            "Couldn’t approve this device. Check Screen Recording and connect on the same Wi-Fi.")
                        return
                    }
                }
                if let gate = request.standby, !gate.available || !StandbyAccess.ready {
                    link.stop()
                    close("Check Screen Recording permission and reconnect.")
                    return
                }
                let askedToSave = rememberOnApproval
                if selectedShare == .workspace && !link.supportsPortrait {
                    // The first encrypted status announces workspace support.
                    if !workspaceWaitExpired {
                        if workspaceDeadline == nil { workspaceDeadline = .now.advanced(by: .seconds(5)) }
                        return
                    }
                    link.stop()
                    close("This device couldn’t open a phone workspace. Pair again and choose Screen.")
                    return
                }
                if rememberOnApproval && !link.returning.fastConnect {
                    var value = preferences
                    value = value.remembering(isNewPair: !request.secret.isStored, reuseDisplay: saveWholeScreen)
                    value.sound = shareSound
                    value.control = approveInput && MacControlAccess.current == .ready
                    if request.secret.isStored {
                        savePreferences(value)
                    } else {
                        if !didOffer {
                            didOffer = true
                            link.offerPairing(value, rememberDisplay: saveWholeScreen, source: selectedShare)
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
                    if let selectedShare {
                        guard PairSource.mayStart(askedToSave: askedToSave, response: link.pairing) else {
                            link.stop()
                            close("Couldn’t confirm pairing. Your screen stayed private.")
                            return
                        }
                        let started: Bool
                        if selectedShare == .workspace {
                            started = await picker.startWorkspace()
                        } else {
                            started = picker.startPrepared(askedToSave: askedToSave)
                        }
                        if !started && !Task.isCancelled {
                            link.stop()
                            close("Couldn’t open the selection. Your screen stayed private.")
                        }
                        return
                    }
                    if !request.chooseSource, let id = link.approvedDesktop() {
                        let started: Bool
                        if id == ViewerSettings.phoneWorkspace {
                            // Recreate the selected workspace only. Never fall back to
                            // a physical display when its virtual replacement fails.
                            started = await picker.startWorkspace()
                        } else {
                            started = await picker.resume(id, sound: shareSound)
                        }
                        if !started, !Task.isCancelled {
                            if request.standby != nil || request.firstBinding {
                                if request.monitorReady {
                                    link.pauseDesktopForMonitor()
                                } else {
                                    link.stop()
                                }
                                close("The saved display is unavailable. Your screen stayed private.")
                                return
                            }
                            choosingSource = true
                        }
                    } else if !Task.isCancelled {
                        if request.standby != nil || request.firstBinding {
                            if request.monitorReady { link.pauseDesktopForMonitor() } else { link.stop() }
                            close("Check Screen Recording and your saved display.")
                            return
                        }
                        choosingSource = true
                    }
                }
            }
            guard desktop && !didShare else { return }
            didShare = true
            privateWindow = picker?.privateWindow == true
            workspace = picker?.isWorkspace == true
            if privateWindow { return }
            if workspace {
                if rememberOnApproval && saveWholeScreen && preferences.fastConnect && preferences.display == nil {
                    var value = preferences
                    value.display = ViewerSettings.phoneWorkspace
                    value.sound = false
                    value.voice = false
                    savePreferences(value)
                }
                let approvedNow = selectedShare == .workspace && approveInput && !request.secret.isStored
                if (approvedNow
                    || (approvedWorkspace && preferences.control
                        && (approveInput || link.returning.control)))
                    && MacControlAccess.current == .ready
                {
                    link.allowControl(true, forDisplay: true)
                }
                return
            }
            if preferences.fastConnect && rememberOnApproval && saveWholeScreen && preferences.display == nil,
                let selected = picker?.selectedID
            {
                var value = preferences
                value.display = selected
                savePreferences(value)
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
                settings.display == nil || approvedDisplay == picker?.selectedID
            else {
                return
            }
            if settings.control && link.returning.control && MacControlAccess.current == .ready {
                link.allowControl(true, forDisplay: true)
            }
            if settings.voice && link.returning.voice && request.standby == nil && !request.firstBinding {
                audio.routeVoice(true)
            }
        }
        private var sourceChooser: some View {
            HorizonScroll {
                VStack(alignment: .leading, spacing: 18) {
                    Text("What do you want to share?").font(.largeTitle.bold())
                    Label("Nothing is visible to the viewer yet.", systemImage: "eye.slash")
                        .foregroundStyle(.secondary)
                    VStack(spacing: 10) {
                        sourceOption(
                            "Entire display", "display",
                            "Choose a screen. Your approved audio and control settings apply."
                        ) {
                            picker?.choose(sound: shareSound)
                        }
                        sourceOption(
                            "Private window", "macwindow",
                            "Share one window, sized for your phone. View only, with no audio or microphone."
                        ) {
                            picker?.chooseWindow()
                        }
                        if DisplayPicker.supportsWorkspace && portraitSupport {
                            sourceOption(
                                "Phone workspace", "iphone",
                                saveWholeScreen && rememberOnApproval
                                    ? "Size a virtual display for your device at each connection. Control applies across this Mac."
                                    : "Size a virtual display for this session. Drag a window onto it or use Move a Window."
                            ) {
                                guard CGPreflightScreenCaptureAccess() else {
                                    saveError = "Allow Screen Recording for the phone workspace."
                                    _ = CGRequestScreenCaptureAccess()
                                    return
                                }
                                buildingWorkspace = true
                                Task {
                                    defer { buildingWorkspace = false }
                                    guard await picker?.startWorkspace() == true else {
                                        saveError = "Couldn’t create a phone display. Your screen stays private."
                                        return
                                    }
                                }
                            }
                        }
                    }.disabled(buildingWorkspace)
                    HStack {
                        Button("Disconnect", role: .cancel) {
                            session?.stop()
                            close(nil)
                        }
                        Spacer()
                        if buildingWorkspace { ProgressView("Preparing display…").controlSize(.small) }
                    }
                }.frame(maxWidth: 505).padding(26).frame(maxWidth: .infinity)
            }.defaultScrollAnchor(.center, for: .alignment).background(HorizonBackdrop().ignoresSafeArea())
                .alert(
                    "Couldn’t start sharing",
                    isPresented: Binding(get: { saveError != nil }, set: { if !$0 { saveError = nil } })
                ) {
                    Button("OK") { saveError = nil }
                } message: {
                    Text(saveError ?? "")
                }
        }

        private func sourceOption(
            _ title: String, _ symbol: String, _ detail: String,
            action: @escaping () -> Void
        ) -> some View {
            Button(action: action) {
                HStack(spacing: 16) {
                    Image(systemName: symbol).font(.title2).foregroundStyle(.tint).frame(width: 32)
                    VStack(alignment: .leading, spacing: 5) {
                        Text(title).font(.headline)
                        Text(detail).font(.callout).foregroundStyle(.secondary).fixedSize(
                            horizontal: false, vertical: true)
                    }
                    Spacer()
                    Image(systemName: "chevron.right").foregroundStyle(.secondary)
                }.padding(14).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }.buttonStyle(.plain).horizonGlass(interactive: true)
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
                    session?.stop()
                    close(nil)
                }, quality: activeQuality, screenTitle: HostStatus.shared.screenName, inputNote: inputNote,
                inputPaused: consent != nil, viewerAway: viewerAway,
                standby: request.standby != nil, automatic: activeGate?.available == true,
                privateWindow: privateWindow, workspace: workspace, workspaceID: picker?.workspaceID,
                workspaceSession: session,
                shareText: session?.canShareText == true ? { sendText = true } : nil
            )
            .sheet(isPresented: $sendText, onDismiss: { outgoingText = "" }) {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Send text to viewer").font(.title2.bold())
                    Text("Type or paste up to 256 characters. The viewer chooses whether to copy it.")
                    TextEditor(text: $outgoingText).font(.body).frame(height: 96).privacySensitive()
                    HStack {
                        Button("Cancel", role: .cancel) { sendText = false }
                        Spacer()
                        Text("\(outgoingText.utf16.count) / 256").monospacedDigit()
                        Button("Send Text") {
                            session?.shareText(outgoingText)
                            sendText = false
                        }.horizonProminent().disabled(
                            !control || !(1...256).contains(outgoingText.utf16.count))
                    }
                }.padding(22).frame(width: 405)
            }
            .onChange(of: control) {
                if !control {
                    sendText = false
                    outgoingText = ""
                }
            }
            .sheet(
                isPresented: $editingViewer,
                onDismiss: finishConsent
            ) {
                RememberViewer(
                    device: peerName ?? metrics.device, fingerprint: request.pin, saved: remembered,
                    display: usingBackup ? preferences.display : picker?.selectedID,
                    desktop: desktop,
                    consent: consent,
                    hasBiometricGrant: activeGate?.saved == true || request.secret.hasBiometricGrant,
                    hasBackup: !disarmed && request.secret.backupDisplay != nil,
                    save: { value in
                        if value.control
                            && (!desktop || picker?.selectedID != consent?.display
                                || MacControlAccess.current != .ready)
                        {
                            return false
                        }
                        let success = savePreferences(value)
                        if success && !desktop { shareSound = value.sound }
                        if success { appliedControl = value.control }
                        return success
                    },
                    remove: {
                        do {
                            try PairSecret.remove(host: true, peer: request.pin)
                            consent = nil
                            TrustedDevice.clear(TrustedDevice.tag(request.pin, host: true))
                            UserDefaults.standard.removeObject(forKey: "viewerAddress")
                            session?.stop()
                            return true
                        } catch { return false }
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
                if !workspace && allowed && desktop && preferences.fastConnect && !preferences.voice {
                    var value = preferences
                    value.voice = true
                    savePreferences(value)
                }
            }
            .alert(
                "Couldn’t complete this action",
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
            PairingSignal(stage: isOffer && !decisionSent || request.host ? .confirming : .saving)
            if case .offer(let remote) = pairStatus, !decisionSent {
                Text(
                    request.replacingMac == nil
                        ? "Pair with \(peerName ?? "this Mac")?" : "Update pairing with \(peerName ?? "this Mac")?"
                )
                .font(.title.bold()).privacySensitive().fixedSize(horizontal: false, vertical: true)
                if request.replacingMac != nil {
                    Text("This replaces your previous pairing.").font(.callout).foregroundStyle(.secondary)
                }
                Text(
                    remote
                        ? (session?.proposedAccess?.display == true || pairingMonitor
                            ? "Reconnect with Face ID or Touch ID while the Mac is awake and unlocked."
                            : "Next time, choose what to share on the Mac.")
                        : "Reconnect on the same Wi-Fi."
                )
                .foregroundStyle(.secondary)
                if let access = session?.proposedAccess {
                    AccessSummary(access: access)
                } else {
                    Text("Review the permissions on your Mac before pairing.").font(.callout)
                }
                Text("Pair only if the codes matched. Both devices will save each other’s names.").font(.callout)
                Button(request.replacingMac == nil ? "Pair Both Devices" : "Update Pairing") {
                    decisionSent = true
                    session?.respondToPairing(accept: true)
                }.buttonStyle(
                    HorizonAction())
                Button(pairingMonitor ? "Cancel" : "Use Once") {
                    decisionSent = true
                    session?.respondToPairing(accept: false)
                }.controlSize(.large).frame(minHeight: 44)
            } else {
                Text(request.host ? "Finish on your other device" : "Finishing setup…")
                    .font(.title2.bold()).accessibilityAddTraits(.isHeader)
                if request.host {
                    Text(
                        pairingMonitor
                            ? "Tap Pair Both Devices to finish setting up Monitor."
                            : "Choose Pair Both Devices to save this Mac, or Use Once for this session."
                    )
                    .foregroundStyle(.secondary)
                    Label("Your screen is still private", systemImage: "lock.fill").font(.callout)
                }
            }
        }.multilineTextAlignment(.center).frame(maxWidth: 390).padding()
            .animation(reducePairMotion ? nil : .smooth(duration: 0.2), value: decisionSent)
    }

    private var progressStage: PairingStage {
        switch phase {
        case .waiting, .ended: .finding
        case .requesting, .approval: .verifying
        case .active: .opening
        }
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
                HorizonScroll { pairingDecision.frame(maxWidth: .infinity) }
                    .defaultScrollAnchor(.center, for: .alignment).scrollBounceBehavior(.basedOnSize)
            } else if phase == .approval || (!request.host && phase == .requesting), let comparison {
                VerifyConnection(
                    host: request.host, saved: remembered, digits: comparison,
                    mac: request.host ? request.device.fingerprint : request.pin,
                    viewer: request.host ? request.pin : request.device.fingerprint,
                    remember: $rememberOnApproval, wholeScreen: $saveWholeScreen, sound: $shareSound,
                    input: $approveInput, selecting: choosingFirstShare || selectedShare != nil,
                    selectionError: selectionError,
                    reject: {
                        session?.stop()
                        close("Connection cancelled. Compare a fresh code before sharing.")
                    },
                    approve: { source in
                        #if os(macOS)
                            approveSource(source)
                        #endif
                    })
            } else if !request.host, phase == .active, desktop, let session {
                #if os(macOS)
                    if let surface { viewer(session, surface) }
                #endif
            } else {
                HorizonScroll {
                    VStack(spacing: 0) {
                        PairingSignal(stage: progressStage, active: hint == nil)

                        Group {
                            switch phase {
                            case .waiting:
                                Text(
                                    request.recoveryDeadline != nil
                                        ? "Reconnecting…"
                                        : request.host
                                            ? "Finding your device…"
                                            : remembered ? "Looking for your Mac" : "Waiting for your Mac")
                            case .requesting where request.host && request.macInitiates && count == 0:
                                Text("Connecting your devices…")
                            case .requesting: Text(request.host ? "Opening video…" : "Verifying your Mac…")
                            case .approval: Text("Do the numbers match?")
                            case .active:
                                Text(
                                    pairingMonitor
                                        ? "Setting up Monitor…"
                                        : request.secret.isStored
                                            ? "Waiting for a display" : "Connecting your display…")
                            case .ended: Text("Disconnected")
                            }
                        }.font(.title2.bold()).padding()
                            .contentTransition(.opacity)
                            .animation(reducePairMotion ? nil : .smooth(duration: 0.2), value: progressStage)
                        if let hint {
                            Text(hint).multilineTextAlignment(.center).foregroundStyle(HorizonStyle.warning)
                                .padding()
                        }
                        if !request.host,
                            phase == .waiting || (phase == .requesting && request.searchDeadline != nil)
                        {
                            Text(
                                !remembered
                                    ? "Code scanned. Keep the app open on both devices."
                                    : request.secret.acceptsRemote
                                        ? "Keep your Mac awake and signed in. You can check a locked Mac in Monitor."
                                        : "Join your Mac’s Wi-Fi and check the device on your Mac."
                            )
                            .multilineTextAlignment(.center).padding(.horizontal)
                            if let end = request.searchDeadline ?? request.scanDeadline {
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
                            if !remembered, let port, !request.address.hasPrefix("hz-") {
                                DisclosureGroup("Advanced", isExpanded: $showDetails) {
                                    VStack(spacing: 8) {
                                        Text("Viewer address  " + request.address)
                                        Text("Port  " + String(port))
                                        Text(request.device.fingerprint).font(.caption.monospaced())
                                    }.textSelection(.enabled)
                                }.frame(maxWidth: 370).padding()
                            }
                        }
                        if phase == .active {
                            if request.secret.isStored
                                || (session?.proposedAccess?.source == nil && pairStatus == .saved)
                            {
                                Text("Choose what to share on your Mac.").multilineTextAlignment(.center)
                                    .foregroundStyle(.secondary).padding(.horizontal)
                            }
                            if let saveError { Text(saveError).foregroundStyle(HorizonStyle.warning) }
                        }
                    }.padding(.vertical, 20).frame(maxWidth: 440).frame(maxWidth: .infinity)
                }.defaultScrollAnchor(.center, for: .alignment).scrollBounceBehavior(.basedOnSize)
            }
        }.background { if !desktop { HorizonBackdrop().ignoresSafeArea() } }
    }
    private var viewerPreset: Int? {
        #if os(iOS)
            guard
                let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
                    .first(where: { $0.activationState == .foregroundActive }), let window = scene.keyWindow
            else { return nil }
            let size = window.bounds.size
            return StreamQuality.workspaceIndex(
                for: CGSize(
                    width: size.width * scene.screen.scale,
                    height: size.height * scene.screen.scale))
        #else
            return nil
        #endif
    }
    private var deviceType: String {
        #if os(iOS)
            UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone"
        #else
            "Mac"
        #endif
    }
    #if os(iOS)
        private func endBackgroundSession() {
            departure.finish()
            returnWindow = nil
            suspending = true
            picture.finish()
            audio.stop()
            session?.stop()
            close(nil)
        }

        private func pauseForPhoneLock() {
            request.approval?.cancel()
            guard !request.host, !desktopPaused, !fallbackEnded, !phoneLocked else { return }
            guard (committedSecret ?? request.secret).isStored,
                request.statusOnly ? statusResult?.live == true : didConnect
            else {
                endBackgroundSession()
                return
            }
            phoneLocked = true
            if returnWindow == nil { returnWindow = ViewerReturnWindow() }
            if !request.statusOnly {
                picture.protectDisplay(true)
                session?.input(.release)
            } else {
                session?.cancelMacUnlock()
            }
            audio.stopMedia()
            // Do not wait for Picture in Picture while the phone is locked.
            departure.pause(session, locking: true)
        }

        private func returnToForeground() {
            guard scenePhase == .active else { return }
            // The process may have been suspended before the lock notification.
            guard UIApplication.shared.isProtectedDataAvailable else {
                if returnWindow != nil { pauseForPhoneLock() }
                return
            }
            departure.finish()
            phoneLocked = false
            checkReturnWindow()
        }

        private func checkReturnWindow() {
            guard let window = returnWindow else { return }
            let key = committedSecret ?? request.secret
            switch window.action(
                foreground: scenePhase == .active,
                protected: !phoneLocked && UIApplication.shared.isProtectedDataAvailable,
                interrupted: needsRejoin, saved: key.isStored)
            {
            case .wait: break
            case .end: endBackgroundSession()
            case .resume:
                returnWindow = nil
                if !request.statusOnly { picture.protectDisplay(false) }
                if let session {
                    awaitingReturn = session.viewerPaused
                    session.returnViewer()
                }
                if !request.statusOnly { picture.restore() }
            case .rejoin:
                returnWindow = nil
                // Never turn a Monitor return into control or reuse a proof.
                guard let current = try? PairSecret.restore(host: false, peer: request.pin),
                    current.0 == request.pin, current.1.matches(key)
                else {
                    endBackgroundSession()
                    return
                }
                var retry = request
                retry.approval = nil
                retry.searchDeadline = RecoveryPlan.viewerDeadline(
                    internet: InternetDiscovery.canFindHost(current.1),
                    fallback: FallbackOffer.enabled, routed: current.1.acceptsRemote && current.1.lastRoute != nil)
                retry.recoveryDeadline = nil
                if request.statusOnly { retry.lastMonitorRetry = .now }
                recover(retry)
            }
        }
    #endif

    private var selectedMacName: String {
        TrustedDevice(peer: request.pin, key: request.secret, settings: nil).title
    }

    var body: some View {
        // Keep one session task as SwiftUI replaces the search, challenge,
        // approval and desktop views. A Group forwards lifecycle to its children.
        ZStack {
            if hostMonitoring {
                VStack(spacing: 16) {
                    HorizonScroll {
                        VStack(spacing: 16) {
                            HorizonSymbol(symbol: "waveform.path.ecg", color: HorizonStyle.action, size: 54)
                            Text("Read-only monitoring").font(.title.bold())
                            if session?.usingFallback == true {
                                Label("Encrypted fallback", systemImage: "lock.shield")
                            }
                            Text("\(monitoredBy) can see Mac health.").font(.headline).privacySensitive()
                            Label("Screen, audio and controls are private", systemImage: "lock.shield.fill")
                                .foregroundStyle(.secondary)
                            #if os(macOS)
                                SessionMacStatus().frame(maxWidth: 370)
                            #endif
                        }.frame(maxWidth: .infinity).padding(.horizontal, 24).padding(.vertical, 4)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .defaultScrollAnchor(.center, for: .alignment)
                    Button("End Monitoring", role: .destructive) { session?.stop() }
                        .controlSize(.large)
                }.frame(maxHeight: 590).padding(.vertical, 20).multilineTextAlignment(.center)
            } else if fallbackEnded {
                ContentUnavailableView {
                    Label("Fallback session ended", systemImage: "hourglass")
                } description: {
                    Text(
                        "This session was near a time or usage limit. Reconnect to try a direct connection first.")
                } actions: {
                    Button("Reconnect", systemImage: "arrow.clockwise") {
                        guard scenePhase == .active else { return }
                        resumeFromStatus(request.statusOnly, false, nil)
                    }.horizonProminent().controlSize(.large)
                    Button("Done") { close(nil) }
                }
            } else if desktopPaused {
                ContentUnavailableView {
                    Label("Desktop paused", systemImage: "lock.display")
                } description: {
                    Text(
                        "Open Monitor to check your Mac and see whether you can unlock it from here."
                    )
                } actions: {
                    Button("Open Monitor", systemImage: "waveform.path.ecg") {
                        resumeFromStatus(true, session?.usingFallback == true, nil)
                    }
                    .horizonProminent().controlSize(.large)
                    Button("Done") { close(nil) }
                }
            } else if let statusResult {
                MonitorView(
                    result: statusResult, mac: selectedMacName, position: request.monitorPosition,
                    fallback: session?.usingFallback == true,
                    route: session?.readingRoute ?? "", historyID: TrustedDevice.tag(request.pin, host: false),
                    unlockSession: session, unlockPair: request.secret,
                    openAfterUnlock: { approval in
                        session?.stop()
                        resumeFromStatus(false, statusResult.live && session?.usingFallback == true, approval)
                    },
                    canOpenDesktop: !UserDefaults.standard.bool(
                        forKey: "healthOnly." + TrustedDevice.tag(request.pin, host: false)),
                    connect: {
                        session?.stop()
                        resumeFromStatus(false, statusResult.live && session?.usingFallback == true, nil)
                    },
                    refresh: { resumeFromStatus(true, false, nil) }
                ) {
                    session?.stop()
                    close(nil)
                }
            } else if !request.host, let session, unlockAttempts != 0, phase != .active {
                BiometricUnlock(
                    attempts: unlockAttempts, macName: selectedMacName, session: session,
                    tag: request.secret.isStored ? TrustedDevice.tag(request.pin, host: false) : nil,
                    approval: request.approval, pair: request.secret
                ) {
                    // Cancel only this challenge. The host still decides whether to wait.
                    session.suspendViewer()
                    close(nil)
                }
            } else if request.statusOnly {
                SavedConnectionProgress(
                    macName: selectedMacName, deadline: request.searchDeadline, code: nil,
                    verifying: phase == .requesting, displayPending: false, hint: hint,
                    discovery: discovery, monitor: true
                ) {
                    session?.stop()
                    close(nil)
                }
            } else if !request.host, request.secret.isStored, !desktop,
                request.recoveryDeadline == nil || comparison != nil && phase == .requesting,
                request.searchDeadline != nil || phase == .active
            {
                SavedConnectionProgress(
                    macName: selectedMacName, deadline: request.searchDeadline,
                    code: phase == .requesting ? comparison : nil,
                    verifying: phase == .requesting, displayPending: phase == .active, hint: hint,
                    discovery: discovery
                ) {
                    session?.stop()
                    close(nil)
                }
            } else if request.recoveryDeadline != nil, phase != .active || (!request.host && !desktop),
                phase != .approval
            {
                RecoveryStatus(
                    request: request, verifying: phase == .requesting || phase == .active,
                    discoveryStatus: discovery?.failure == nil ? discovery?.message : nil,
                    cancel: {
                        if let gate = request.standby {
                            do { try gate.turnOff() } catch {
                                session?.stop()
                                close("Couldn’t pause connections. Unlock Keychain and try again.")
                                return
                            }
                        }
                        session?.stop()
                        close(nil)
                    })
            } else {
                #if os(iOS)
                    if phase == .active, desktop || request.address == "127.0.0.1", let session {
                        MobileDesktop(
                            deviceTag: remembered ? TrustedDevice.tag(request.pin, host: false) : nil,
                            session: session, picture: picture, videoSize: videoSize, audio: audio,
                            desktop: desktop, control: control,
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
                    if request.host && selectedShare != nil && phase == .requesting {
                        PairingProgress(
                            stage: .verifying, title: "Verifying your device",
                            detail: "Your screen is still private."
                        ) {
                            session?.stop()
                            close(nil)
                        }
                    } else if request.host && phase == .active && !negotiating {
                        if !desktop && selectedShare != nil {
                            PairingProgress(
                                stage: .opening,
                                title: pairingMonitor ? "Setting up Monitor" : "Starting your share",
                                detail: pairingMonitor
                                    ? "Your screen stays private." : "Opening the selected content."
                            ) {
                                session?.stop()
                                close(nil)
                            }
                        } else if !desktop && choosingSource {
                            sourceChooser
                        } else {
                            hostSession
                        }
                    } else {
                        standard
                    }
                #endif
            }
        }
        .overlay(alignment: .top) {
            if let session, session.usingFallback, phase == .active || hostMonitoring || statusResult?.live == true
            {
                BudgetBadge(session: session)
            }
        }
        #if os(iOS)
            .accessibilityHidden(phoneLocked || awaitingReturn)
            .allowsHitTesting(!phoneLocked && !awaitingReturn)
            .overlay {
                // Keep the actual verification view under Face ID. Private content
                // is still hidden when switching apps or opening Control Center.
                if phoneLocked {
                    SessionPrivacyCover()
                } else if awaitingReturn && scenePhase == .active {
                    ZStack {
                        HorizonStyle.canvas.ignoresSafeArea()
                        VStack(spacing: 16) {
                            BrandMark(size: 58)
                            Text(request.statusOnly ? "Updating Monitor…" : "Resuming desktop…")
                            .font(.headline)
                            ConnectionSweep()
                        }
                    }
                } else if scenePhase == .inactive
                    && (didConnect || statusResult != nil || !request.secret.isStored
                        || unlockAttempts == 0)
                {
                    SessionPrivacyCover()
                }
            }
        #endif
        .task {
            do {
                #if os(iOS)
                    guard scenePhase != .background else {
                        close(nil)
                        return
                    }
                #endif
                remembered = request.secret.isStored
                // “Show Code” starts a pairing offer. Neither device saves anything
                // until both people accept. Old grants and demos keep their own flow.
                if request.host && request.macInitiates && !remembered && request.address != "127.0.0.1" {
                    rememberOnApproval = true
                }

                #if os(iOS)
                    let liveVideo = request.statusOnly ? nil : picture.frames
                    let sink: Pipeline.Sink? = nil
                #else
                    let liveVideo: LiveVideo? = nil
                    let sink: Pipeline.Sink?
                    if request.host {
                        sink = nil
                    } else if let surface {
                        sink = { surface.show($0) }
                    } else {
                        close("Metal unavailable")
                        return
                    }
                #endif
                if let expiry = request.recoveryDeadline, ContinuousClock.now >= expiry {
                    close("The reconnect window ended. Start a new connection.")
                    return
                }
                #if os(macOS)
                    let monitorOnly = request.host && request.standby != nil && !request.canAttemptDesktop
                    if monitorOnly && !request.monitorReady {
                        close("This device isn’t ready. Check Devices on the Mac.")
                        return
                    }
                #else
                    let monitorOnly = false
                #endif
                @MainActor func createSession() throws -> PrivateSession {
                    try PrivateSession(
                        identity: request.device, peer: request.pin, address: request.address,
                        host: request.host, secret: request.secret, port: request.port,
                        macInitiates: request.macInitiates, deviceType: deviceType,
                        deviceName: request.address == "127.0.0.1" ? nil : LocalDevice.name,
                        quality: profile.initial,
                        routed: request.routed, nearby: request.nearby,
                        recovering: request.recoveryDeadline != nil,
                        searching: request.searchDeadline != nil, standby: request.standby,
                        replacingMac: request.replacingMac, directPath: request.directPath,
                        fallback: request.fallback,
                        firstBinding: request.firstBinding, liveVideo: liveVideo,
                        viewerPreset: viewerPreset, statusOnly: request.statusOnly, monitorOnlyHost: monitorOnly,
                        afterFallback: request.afterFallback, sink: sink)
                }
                #if os(macOS)
                    let link =
                        try request.requiresHandoff
                        ? HomeServer.shared.takeDesktop(for: request) : createSession()
                #else
                    let link = try createSession()
                #endif
                session = link
                if !request.statusOnly && !monitorOnly { audio.attach(link) }
                #if os(macOS)
                    if request.host {
                        preferences = link.returning
                        shareSound = link.returning.sound
                        if !monitorOnly {
                            picker = DisplayPicker(session: link)
                            HostStatus.shared.revoke = revokeControl
                        }
                        HostStatus.shared.session = link
                        HostStatus.shared.name = TrustedDevice.name(peer: request.pin, settings: link.returning)
                        HostStatus.shared.started = .now
                    }
                #endif
                #if os(macOS)
                    var monitorActivity: NSObjectProtocol?
                #endif
                #if os(iOS)
                    var reportedVideo: Date?
                #endif
                var didSaveName = false
                var firstDisplay: Date?
                var hadControl = false
                var hadSound = false
                var hadVoice = false
                defer {
                    if let start = firstDisplay, remembered, request.address != "127.0.0.1",
                        let saved = try? PairSecret.restore(host: request.host, peer: request.pin),
                        link.pairedWith(saved.1)
                    {
                        ActivityLog(
                            tag: TrustedDevice.tag(request.pin, host: request.host), date: start,
                            seconds: max(0, Int(Date().timeIntervalSince(start))), controlled: hadControl,
                            sound: hadSound, voice: hadVoice,
                            route: link.statistics.sample == 0 ? nil : link.statistics.interface
                        ).record()
                    }
                    audio.stop()
                    link.detach()
                    #if os(iOS)
                        picture.finish()
                    #else
                        if let monitorActivity { ProcessInfo.processInfo.endActivity(monitorActivity) }
                        picker?.stop()
                        if HostStatus.shared.session === link {
                            HostStatus.shared.monitoring = false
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
                    var signalledReady = false
                #endif
                let started = ContinuousClock.now
                var progress = ConnectionProgress(now: started)
                while !Task.isCancelled {
                    if suspending { return }
                    #if os(iOS)
                        if awaitingReturn && !link.viewerPaused { awaitingReturn = false }
                    #endif
                    // A verified monitor stays entirely outside the desktop setup, recovery,
                    // capture and input paths. The channel has its own liveness deadline.
                    if link.checkingStatus, let reading = link.reading, reading.live {
                        if request.host {
                            #if os(macOS)
                                if !hostMonitoring {
                                    // Keep the three-second refresh responsive in a hidden window.
                                    // This activity cannot prevent idle system sleep.
                                    monitorActivity = ProcessInfo.processInfo.beginActivity(
                                        options: [.userInitiatedAllowingIdleSystemSleep],
                                        reason: "Answer an authenticated health check")
                                    monitoredBy = HostStatus.shared.name
                                    HostStatus.shared.monitoring = true
                                    hostMonitoring = true
                                }
                            #endif
                        } else if reading.observedAt != statusResult?.observedAt,
                            MonitorEvidence.isLive(age: .now - reading.observedAt) {
                            #if os(iOS)
                                if request.statusOnly && request.secret.isStored {
                                    let id = TrustedDevice.tag(request.pin, host: false)
                                    if reading.sample.task?.canRemind != true,
                                        statusResult == nil || statusResult?.sample?.task?.canRemind == true
                                    {
                                        WorkReminder.shared.clear(id)
                                    }
                                    MonitorHistory.record(
                                        reading.sample, id: id, at: reading.received, first: statusResult == nil)
                                    if statusResult == nil, let elapsed = request.monitorOpening?.finish() {
                                        CellularHistory.shared.openedMonitor(
                                            id: id,
                                            afterDay: reading.sample.observedForDay == true, at: reading.received,
                                            route: reading.awayRoute, elapsed: elapsed,
                                            locked: reading.sample.desktopLocked)
                                    }
                                    CellularHistory.shared.observed(
                                        .monitor, id: id, date: reading.received, route: reading.awayRoute)
                                    PhoneHealth.receive(
                                        reading.sample, at: reading.received,
                                        id: id, name: selectedMacName, first: statusResult == nil)
                                }
                            #endif
                            statusResult = StatusResult(
                                sample: reading.sample, permissionNeeded: false, live: true,
                                received: reading.received, observedAt: reading.observedAt)
                        }
                        try await Task.sleep(for: .milliseconds(250))
                        continue
                    }
                    #if os(macOS)
                        if let gate = autoStandby, !gate.available || (!gate.whileOpen && !StandbyAccess.ready) {
                            gate.cancel()
                            link.stop()
                            close("Check this device’s approval and Screen Recording permission.")
                            return
                        }
                    #endif
                    let next = link.pairing
                    if peerName == nil, let received = link.statistics.deviceName {
                        peerName = received
                    }
                    if next != pairStatus {
                        pairStatus = next
                        if next == .saved {
                            if !request.host {
                                #if os(iOS)
                                    let previous = TrustedDevice.tag(request.pin, host: false)
                                    MonitorHistory.clear(previous)
                                    MonitorHistory.cancel(previous)
                                    PhoneSummary.clear(previous)
                                    CellularHistory.shared.remove(previous)
                                #endif
                                UserDefaults.standard.set(
                                    pairingMonitor,
                                    forKey: "healthOnly." + TrustedDevice.tag(request.pin, host: false))
                                _ = BiometricAccess.remove(TrustedDevice.tag(request.pin, host: false))
                                offeredKey = false
                            }
                            remembered = true
                            if let saved = try? PairSecret.restore(host: request.host, peer: request.pin),
                                link.pairedWith(saved.1)
                            {
                                committedSecret = saved.1
                            }
                        }
                        if next == .failed {
                            saveError =
                                "The devices couldn’t save this pairing. This session will be used only once."
                        }
                    }
                    // A one-time connection or a replaced pairing must not rename a saved peer.
                    if !didSaveName, remembered, link.phase == .active, let peerName,
                        request.address != "127.0.0.1"
                    {
                        didSaveName = true
                        if let saved = try? PairSecret.restore(host: request.host, peer: request.pin),
                            link.pairedWith(saved.1)
                        {
                            let key = "peerName." + TrustedDevice.tag(request.pin, host: request.host)
                            if UserDefaults.standard.string(forKey: key) != peerName {
                                UserDefaults.standard.set(peerName, forKey: key)
                            }
                        }
                    }
                    unlockAttempts = link.unlockAttempts
                    comparison = link.confirmationCode
                    port = link.waitingPort
                    #if targetEnvironment(simulator)
                        if !signalledReady, request.address == "127.0.0.1", request.macInitiates, port != nil,
                            CommandLine.arguments.contains("--tls-probe")
                        {
                            let marker = FileManager.default.temporaryDirectory.appending(path: "listener-ready")
                            try Data(request.device.fingerprint.utf8).write(to: marker, options: .atomic)
                            signalledReady = true
                        }
                    #endif
                    discovery = link.discoveryStep
                    // A failed lookup can still be followed by a nearby connection.
                    // Show errors only when the search actually ends.
                    hint = discovery?.failure == nil ? link.connectionHint : nil
                    // Only restart an interrupted Monitor lookup before a challenge
                    // or reading. A denied or closed monitor must stay closed.
                    if request.statusOnly, !request.host, !link.checkingStatus,
                        unlockAttempts == 0, statusResult == nil,
                        let deadline = request.searchDeadline, ContinuousClock.now < deadline,
                        link.interrupted, comparison == nil
                    {
                        recover(request)
                        return
                    }
                    if !request.statusOnly, !link.checkingStatus, let end = request.searchDeadline,
                        !request.routed, !didConnect,
                        link.interrupted, comparison == nil, ContinuousClock.now < end
                    {
                        recover(request)
                        return
                    }
                    if phase == .waiting, link.interrupted, request.scanDeadline != nil,
                        !Nearby.pairingAddresses.contains(request.address)
                    {
                        recover(request)
                        return
                    }
                    phase = link.phase
                    if phase == .active && !request.host && remembered && !offeredKey && !request.routed {
                        offeredKey = true
                        if let key = try? BiometricAccess.prepare(TrustedDevice.tag(request.pin, host: false)) {
                            link.offerBiometricKey(key)
                        }
                    }
                    if pairingMonitor {
                        if pairStatus == .once || pairStatus == .failed {
                            link.stop()
                            close(
                                pairStatus == .once
                                    ? nil : "Couldn’t save Monitor. Try pairing again on the same Wi-Fi.")
                            return
                        }
                        if !request.host, link.monitorPairComplete, pairStatus == .saved,
                            let saved = committedSecret, link.pairedWith(saved)
                        {
                            link.stop()
                            resumeFromStatus(true, false, nil)
                            return
                        }
                        if pairStatus == .saved {
                            if monitorPairDeadline == nil { monitorPairDeadline = .now.advanced(by: .seconds(16)) }
                            if let end = monitorPairDeadline, ContinuousClock.now >= end {
                                link.stop()
                                close(
                                    link.monitorPairComplete
                                        ? nil : "Couldn’t verify biometrics. Pair again on the same Wi-Fi.")
                                return
                            }
                        }
                        if case .ended = phase {
                            close(link.monitorPairComplete ? nil : "Monitor setup ended. Pair again to finish.")
                            return
                        }
                    }
                    if phase == .active && !didConnect {
                        didConnect = true
                        if remembered { saveRoute() }
                    }
                    if case .ended(let reason) = phase {
                        if !request.host, link.fallbackEndedAtLimit, request.secret.isStored,
                            didConnect || statusResult?.live == true
                        {
                            statusResult = nil
                            fallbackEnded = true
                            return
                        }
                        if !request.host, link.canSwitchToMonitor, request.secret.isStored {
                            // An authenticated host offered a *new*, read-only connection.
                            // Never reuse the desktop ticket, reopen a closed Monitor,
                            // or prompt for biometrics while the viewer is in the background.
                            if !request.statusOnly && !didConnect && scenePhase == .active && !Task.isCancelled {
                                resumeFromStatus(true, link.usingFallback, nil)
                            } else {
                                desktopPaused = true
                            }
                            return
                        }
                        #if os(iOS)
                            // Explicit stops, grant changes and fallback limits stay terminal.
                            if returnWindow != nil, link.interrupted, !request.host,
                                link.fallbackUsage?.likelyExhausted != true,
                                request.statusOnly ? statusResult?.live == true : didConnect
                            {
                                needsRejoin = true
                                suspending = true
                                checkReturnWindow()
                                return
                            }
                        #endif
                        if link.checkingStatus || request.statusOnly {
                            #if os(iOS)
                                if request.statusOnly, !request.host,
                                    ViewerContinuity.retryMonitor(
                                        live: statusResult?.live == true, foreground: scenePhase == .active,
                                        interrupted: link.interrupted, changedNetwork: link.changedNetwork,
                                        fallback: link.usingFallback,
                                        exhausted: link.fallbackUsage?.likelyExhausted == true,
                                        lastAttempt: request.lastMonitorRetry),
                                    let pair = try? PairSecret.restore(host: false, peer: request.pin),
                                    pair.0 == request.pin, link.pairedWith(pair.1)
                                {
                                    var retry = request
                                    retry.lastMonitorRetry = .now
                                    retry.searchDeadline = RecoveryPlan.viewerDeadline(
                                        internet: InternetDiscovery.canFindHost(pair.1),
                                        fallback: FallbackOffer.enabled,
                                        routed: pair.1.acceptsRemote && pair.1.lastRoute != nil)
                                    retry.recoveryDeadline = nil
                                    recover(retry)
                                    return
                                }
                            #endif
                            if request.host {
                                close(nil)
                            } else {
                                #if os(iOS)
                                    if reason == "Status unavailable" {
                                        let id = TrustedDevice.tag(request.pin, host: false)
                                        MonitorHistory.clear(id)
                                        MonitorHistory.cancel(id)
                                        PhoneSummary.clear(id)
                                        CellularHistory.shared.remove(id)
                                    }
                                #endif
                                statusResult = StatusResult(
                                    sample: link.snapshot, permissionNeeded: reason == "Status unavailable",
                                    interrupted: statusResult?.live == true,
                                    discovery: statusResult == nil && unlockAttempts == 0 ? discovery : nil)
                            }
                            return
                        }
                        #if os(macOS)
                            if request.firstBinding {
                                close(nil)
                                return
                            }
                            if request.host
                                && (request.chooseSource || choosingSource && !desktop || privateWindow
                                    || workspace || picker?.privateWindow == true || picker?.isWorkspace == true)
                            {
                                close(nil)
                                return
                            }
                        #endif
                        if link.interrupted && remembered
                            && (didConnect || request.recoveryDeadline != nil || link.returning.fastConnect),
                            let saved = try? PairSecret.restore(host: request.host, peer: request.pin),
                            saved.0 == request.pin,
                            link.pairedWith(saved.1)
                        {
                            var value = Request(
                                device: request.device, pin: request.pin, address: request.address,
                                host: request.host, secret: saved.1, macInitiates: true, port: request.port,
                                routed: request.routed, nearby: request.nearby, standby: request.standby,
                                nextRouteCheck: request.nextRouteCheck)
                            value.recoveryDeadline =
                                didConnect && scenePhase == .background && !request.host
                                ? nil
                                : (didConnect || request.recoveryDeadline == nil
                                    ? RecoveryPlan.deadline(remote: value.remoteEnabled)
                                    : request.recoveryDeadline)
                            #if os(macOS)
                                guard !disarmed else {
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
                                        close(
                                            "Check the saved display and device permissions.")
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
                                    close(activeGate?.saved == true ? reason : reason + " Connections are paused.")
                                    return
                                }
                            #endif
                            close(reason)
                        }
                        return
                    }
                    if phase == .waiting && !request.host && !request.routed
                        && (request.recoveryDeadline != nil || request.searchDeadline != nil)
                    {
                        // For an explicit search without a usable private route,
                        // give the user the actual discovery failure immediately.
                        if let reason = discovery?.failure, request.searchDeadline != nil,
                            !link.hasPrivateListener, Nearby.pairingAddresses.isEmpty,
                            ContinuousClock.now - started > .seconds(6)
                        {
                            link.detach()
                            if request.statusOnly {
                                statusResult = StatusResult(
                                    sample: nil, permissionNeeded: false, discovery: discovery)
                            } else {
                                close(reason)
                            }
                            return
                        }
                        // Recreate an obsolete encrypted reply when a Wi-Fi
                        // address changes or the listener has waited too long.
                        if !link.usingFallback,
                            RecoveryPlan.refreshViewer(
                                advertised: request.address,
                                current: Nearby.pairingAddresses, age: ContinuousClock.now - started,
                                openingRoute: discovery == .opening)
                        {
                            link.detach()
                            recover(request)
                            return
                        }
                        if !link.usingFallback, discovery != .opening, link.nearbyDiscovery,
                            let last = request.secret.lastRoute,
                            ContinuousClock.now - started > .seconds(2),
                            link.viewerRoute
                                != RecoveryPlan.viewerRoute(
                                    saved: last,
                                    available: Nearby.tunnelAddresses + Nearby.addresses,
                                    permitted: request.secret.acceptsRemote,
                                    searching: request.searchDeadline != nil,
                                    recovering: request.recoveryDeadline != nil)
                        {
                            link.detach()
                            recover(request)
                            return
                        }
                    }
                    if let end = request.searchDeadline, !didConnect, unlockAttempts == 0,
                        phase == .waiting || (phase == .requesting && comparison == nil),
                        ContinuousClock.now >= end
                    {
                        if request.statusOnly {
                            link.detach()
                            statusResult = StatusResult(sample: nil, permissionNeeded: false, discovery: discovery)
                            return
                        }
                        close(
                            discovery?.timeoutMessage ?? hint
                                ?? (request.secret.acceptsRemote
                                    ? "No reply. Keep your Mac awake with Horizon open. Check this device’s monitoring access on the Mac."
                                    : "No reply. Join the same Wi-Fi and check the device on your Mac.")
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
                        !Nearby.pairingAddresses.contains(request.address)
                    {
                        link.detach()
                        recover(request)
                        return
                    }
                    if phase != .active, let deadline = request.recoveryDeadline {
                        if ContinuousClock.now >= deadline {
                            close(
                                discovery?.timeoutMessage
                                    ?? "Couldn’t reconnect. Check Monitor while the Mac is awake and signed in."
                            )
                            return
                        }
                        let fallback = link.usingFallback
                        if RecoveryPlan.retryStalledSetup(
                            age: progress.age(in: phase, fallback: fallback),
                            waitingForNearby: !fallback && phase == .waiting
                                && (link.nearbyDiscovery || discovery == .opening),
                            reviewing: phase == .approval || unlockAttempts != 0,
                            fallback: fallback)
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
                            if let grant = link.voiceGrant {
                                // Exercise the same off-main callback as push-to-talk
                                // without starting an audio session or using a real mic.
                                let tap = MicrophoneTap { link.sendVoice($0, grant: grant) }
                                let callback = tap.callback
                                DispatchQueue(label: "Horizon.simulator.audio").async {
                                    guard
                                        let format = AVAudioFormat(
                                            commonFormat: .pcmFormatInt16, sampleRate: 48000,
                                            channels: 1, interleaved: false),
                                        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 480)
                                    else { return }
                                    buffer.frameLength = 480
                                    buffer.int16ChannelData?[0].update(repeating: 0x0202, count: 480)
                                    let time = AVAudioTime(sampleTime: 0, atRate: 48000)
                                    callback(buffer, time)
                                    tap.close()
                                    link.sendVoice(nil, grant: grant)
                                    callback(buffer, time)
                                }
                            }
                        }
                    #endif
                    desktop = link.showingDisplay
                    #if os(iOS)
                        if desktop, !request.host, request.secret.isStored, link.phase == .active,
                            let video = link.lastMobileVideo, video.at != reportedVideo,
                            picture.frames.layer.isReadyForDisplay, !picture.frames.paused
                        {
                            reportedVideo = video.at
                            CellularHistory.shared.observed(
                                .desktop, id: TrustedDevice.tag(request.pin, host: false),
                                date: video.at, route: video.route)
                        }
                    #endif
                    if !request.host, let received = link.statistics.videoSize, received != videoSize {
                        videoSize = received
                    }
                    if !request.host {
                        canLeaveInStandby = link.autoStandbyReported
                    }
                    audio.refresh()
                    if desktop && remembered && UserDefaults.standard.bool(forKey: ActivityLog.setting) {
                        if firstDisplay == nil { firstDisplay = Date() }
                        hadControl = hadControl || link.controlEnabled
                        hadSound = hadSound || audio.soundAvailable
                        hadVoice = hadVoice || link.voiceEnabled
                    }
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
                            await enrollIfNeeded(link)
                            if Task.isCancelled { return }
                            let enabled =
                                desktop && activeGate?.automatic == true
                                && activeGate?.available == true && preferences.display != nil
                                && approvedDisplay == picker?.selectedID
                            if enabled != link.autoStandbyReported { link.reportAutoStandby(enabled) }
                            HostStatus.shared.name = TrustedDevice.name(
                                peer: request.pin, settings: preferences, current: peerName,
                                fallback: metrics.device)
                            HostStatus.shared.sound = audio.soundAvailable
                            HostStatus.shared.desktop = desktop
                            if HostStatus.shared.displayID != picker?.selectedID {
                                HostStatus.shared.displayID = picker?.selectedID
                                HostStatus.shared.screenName =
                                    privateWindow
                                    ? "Private window"
                                    : workspace ? "Phone workspace" : displayName(picker?.selectedID)
                            }
                            HostStatus.shared.control = link.controlEnabled
                            HostStatus.shared.voice = link.voiceEnabled
                        }
                    #endif
                    #if os(macOS)
                        if request.host && viewerAway != link.viewerPaused { viewerAway = link.viewerPaused }
                    #endif
                    count = link.frames
                    level = link.level
                    try await Task.sleep(for: .milliseconds(150))
                }
            } catch is CancellationError {} catch { close(String(describing: error)) }
        }
        .onDisappear {
            #if os(iOS)
                departure.finish()
            #endif
            audio.stop()
            session?.detach()
        }
        .alert("Allow control of this Mac?", isPresented: $confirmControl) {
            Button("Cancel", role: .cancel) {}
            Button("Allow This Session Only") {
                #if os(macOS)
                    if (!workspace || approvedWorkspace) && preferences.control {
                        var value = preferences
                        value.control = false
                        guard savePreferences(value) else { return }
                    }
                #endif
                session?.allowControl(true, forDisplay: true)
            }
            #if os(macOS)
                if remembered && (!workspace || approvedWorkspace) && !privateWindow {
                    Button("Allow Now and on Future Connections") { grantFuture() }
                }
            #endif
        } message: {
            Text(
                remembered
                    ? "This device can type, run app actions and change files. Transfers need acceptance. Revoke saved control in Device Settings."
                    : "This viewer can type, run app actions and change files this session. Transfers need acceptance."
            )
        }
        .alert(
            "Audio unavailable",
            isPresented: Binding(get: { audio.error != nil }, set: { if !$0 { audio.error = nil } })
        ) {
            Button("OK") { audio.error = nil }
        } message: {
            Text(audio.error ?? "")
        }
        .onChange(of: scenePhase) {
            if scenePhase != .active && !request.statusOnly {
                audio.mute()
                session?.input(.release)
            }
            #if os(iOS)
                if scenePhase == .background {
                    request.approval?.cancel()
                    guard !desktopPaused, !fallbackEnded, !request.host,
                        request.statusOnly ? statusResult?.live == true : didConnect
                    else {
                        if !desktopPaused && !fallbackEnded { endBackgroundSession() }
                        return
                    }
                    if returnWindow == nil { returnWindow = ViewerReturnWindow() }
                    if !phoneLocked {
                        departure.pause(session, allowing: request.statusOnly ? nil : picture)
                    }
                } else if scenePhase == .active {
                    returnToForeground()
                } else if !phoneLocked && didConnect && !request.statusOnly && picture.supported
                    && picture.automatic
                {
                    try? audio.prepareVideo()
                }
            #endif
        }
        #if os(macOS)
            .onReceive(
                NSWorkspace.shared.notificationCenter.publisher(
                    for: NSWorkspace.sessionDidResignActiveNotification)
            ) { _ in session?.stop() }
            .sheet(
                isPresented: $setupControl,
                onDismiss: {
                    inputReady = MacControlAccess.current == .ready
                    if !workspace && !privateWindow && inputReady && desktop && preferences.control
                        && preferences.fastConnect
                        && (preferences.display == nil || approvedDisplay == picker?.selectedID)
                    {
                        session?.allowControl(true, forDisplay: true)
                    }
                }
            ) { ControlSetup(context: .session) }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in
                session?.input(.release)
                audio.mute()
            }
            .onReceive(
                NotificationCenter.default.publisher(for: .AVAudioEngineConfigurationChange).receive(
                    on: DispatchQueue.main)
            ) { _ in
                if audio.speaking || audio.listening || (request.host && audio.voiceAllowed) { audio.stop() }
            }
        #else
            .sensoryFeedback(.success, trigger: remembered) { old, new in !old && new && pairStatus == .saved }
            // A pending PiP request can fail. Only the visible floating
            // window needs media, and closing it starts the pause immediately.
            .onChange(of: picture.floating) { _, floating in
                guard !phoneLocked, !request.statusOnly, scenePhase == .background, returnWindow != nil else {
                    return
                }
                if floating {
                    departure.finish()
                    session?.returnViewer()
                } else {
                    departure.pause(session)
                }
            }
            // PiP may stay visible. Otherwise let iOS suspend normally. No
            // silent playback, forced keepalive or background Face ID prompt.
            .task(id: returnWindow) {
                guard let window = returnWindow else { return }
                do { try await Task.sleep(until: window.deadline, clock: .continuous) } catch { return }
                guard !Task.isCancelled, returnWindow == window else { return }
                checkReturnWindow()
            }
            .onReceive(
                NotificationCenter.default.publisher(
                    for: UIApplication.protectedDataWillBecomeUnavailableNotification)
            ) { _ in pauseForPhoneLock() }
            .onReceive(
                NotificationCenter.default.publisher(
                    for: UIApplication.protectedDataDidBecomeAvailableNotification)
            ) { _ in
                if phoneLocked { returnToForeground() }
            }
            .onReceive(
                NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification).receive(
                    on: DispatchQueue.main)
            ) {
                notification in
                guard !request.statusOnly,
                    let raw = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                    let event = AVAudioSession.InterruptionType(rawValue: raw)
                else { return }
                if event == .began {
                    audio.stopMedia()
                } else if picture.active || (picture.supported && picture.automatic && scenePhase == .active) {
                    try? audio.prepareVideo()
                }
            }
            .onReceive(
                NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification).receive(
                    on: DispatchQueue.main)
            ) {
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
        var readyCount = 0
        var readiness = ServerReadiness.unpaired
        var screenName: String?
        var displayID: UUID?
        var waitingFor: String?
        var accessPaused = false
        var revoke: (() -> Void)?
        var name = ""
        var started = Date()
        var monitoring = false
        var sound = false
        var stopAccess: (() -> Void)?
        var desktop = false
        var control = false
        var voice = false
    }

#endif

private struct BudgetBadge: View {
    let session: PrivateSession
    @State private var expanded = false
    @State private var acknowledged = false
    var body: some View {
        TimelineView(.periodic(from: .now, by: 2)) { _ in
            if let value = session.fallbackUsage {
                let warning = value.nearLimit()
                let show = expanded || (warning && !acknowledged)
                Button {
                    if show { acknowledged = true }
                    expanded = !show
                } label: {
                    VStack(spacing: 4) {
                        Label(
                            warning ? "Fallback ending soon" : "Fallback · \(value.remainingMiB) MiB left",
                            systemImage: warning ? "exclamationmark.triangle.fill" : "lock.shield"
                        )
                        .font(.caption.bold())
                        if show {
                            Text(
                                "\(value.remainingMiB) MiB · \(value.messagePercent)% of messages left"
                            )
                            let minutes = (value.estimatedSeconds() + 59) / 60
                            Text(
                                minutes <= 1
                                    ? "About a minute or less left" : "About \(minutes) min left at this rate")
                            Text("Save your work before the session ends.")
                        }
                    }.font(.caption).monospacedDigit().multilineTextAlignment(.center).padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .foregroundStyle(warning ? HorizonStyle.warning : .primary)
                        .background(.regularMaterial, in: .rect(cornerRadius: 16))
                }.buttonStyle(.plain).padding(.top, 4).accessibilityHint("Toggle connection limits")
            }
        }
    }
}
