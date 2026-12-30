#if os(macOS)
    import SwiftUI
    import IOKit.ps
    import ServiceManagement
    import PowerSupport
    import HorizonKit

    /// The standard idle assertion never changes system settings. Closing the lid
    /// is a separate opt-in, limited to signed builds that bundle the power service.
    @MainActor @Observable final class PluggedInAwake {
        static let shared = PluggedInAwake()
        #if !HORIZON_APP_STORE
            private let identity = PowerIdentity.current(helper: false)
            private let daemon = SMAppService.daemon(plistName: "HorizonPower.plist")
        #endif
        let laptop = HostPower.hasLid
        var offersLidControl: Bool {
            #if HORIZON_APP_STORE
            false
            #else
            laptop && identity != nil
                && FileManager.default.fileExists(
                    atPath: Bundle.main.bundleURL.appendingPathComponent(
                        "Contents/Library/LaunchDaemons/HorizonPower.plist"
                    ).path)
            #endif
        }
        private(set) var hosting = false
        private var savedPreference = WakePreference(defaults: .standard)
        var preference: WakePreference {
            savedPreference.supported(helperAvailable: savedPreference == .includingLid && offersLidControl)
        }
        private(set) var away = UserDefaults.standard.bool(forKey: "awayProfile")
        private(set) var login = SMAppService.mainApp.status
        private(set) var registration: SMAppService.Status = .notRegistered
        private(set) var registering = false
        private(set) var active = false
        private(set) var reason = "Off"
        private(set) var lid = LidStatus.waiting
        private(set) var approvalNeeded = false
        private(set) var enabled = false
        private(set) var closed = false
        private(set) var temporaryUntil: Date?
        private(set) var untilTask = false
        private var taskStart: Date?
        var temporary: Bool { temporaryUntil != nil || untilTask }
        var canFollowTask: Bool {
            TaskWatch.shared.status == .running || TaskWatch.shared.status == .waiting
                || TaskWatch.shared.status == .appOpen
        }
        var durationLabel: String {
            if let end = temporaryUntil { return "Until " + end.formatted(.dateTime.weekday().hour().minute()) }
            if untilTask { return "Until the watched task ends" }
            if preference == .includingLid { return "Closed-lid hosting" }
            if away && preference == .onPower { return "Away" }
            return preference == .onPower ? "Home server" : "Normal sleep"
        }
        func stay(until end: Date? = nil) {
            guard hosting, preference == .off, end.map({ $0 > .now }) ?? canFollowTask else { return }
            temporaryUntil = end
            untilTask = end == nil
            taskStart = TaskWatch.shared.started
            configure()
        }
        func clearTimer() {
            temporaryUntil = nil
            untilTask = false
            taskStart = nil
            configure()
        }
        private var activity: NSObjectProtocol?
        private var source: CFRunLoopSource?
        private var timer: Timer?
        #if !HORIZON_APP_STORE
            private var connection: NSXPCConnection?
            private var generation = UUID()
            private var pending: ContinuousClock.Instant?
        #endif
        var summary: String {
            if !active { return reason }
            if !closed { return "Awake on power" }
            if approvalNeeded { return "Approve in System Settings" }
            switch lid {
            case .active: return "Awake with lid open or closed"
            case .otherOwner: return "Sleep managed elsewhere"
            case .thermal: return "Cooling down"
            case .inactiveUser: return "Waiting for your login"
            case .restoring: return "Restoring normal sleep"
            case .waiting: return "Checking lid protection…"
            case .battery: return "Waiting for power"
            case .unavailable: return "Keep the lid open"
            }
        }

        func updateServices() {
            login = SMAppService.mainApp.status
            #if !HORIZON_APP_STORE
                registration = daemon.status
            #endif
        }

        func setLogin(_ start: Bool) throws {
            defer { updateServices() }
            if start {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        }

        #if !HORIZON_APP_STORE
            func prepareLid() async throws {
                guard !registering else { return }
                registering = true
                defer {
                    registering = false
                    updateServices()
                }
                registration = try requestClosedLid()
                for _ in 0..<8 {
                    if registration == .enabled || registration == .requiresApproval { return }
                    try await Task.sleep(for: .milliseconds(250))
                    registration = daemon.status
                }
            }

            private func requestClosedLid() throws -> SMAppService.Status {
                guard offersLidControl else { throw CocoaError(.featureUnsupported) }
                return try PowerRegistration.prepare(status: { daemon.status }, register: { try daemon.register() })
            }

            var canRemoveService: Bool {
                offersLidControl && preference != .includingLid
                    && (daemon.status == .enabled || daemon.status == .requiresApproval)
            }

            func removeService() throws {
                // Unregistering can kill a running helper immediately. Never do that during a restore.
                guard canRemoveService && HostPower.sleepDisabled == false else {
                    throw CocoaError(.featureUnsupported)
                }
                defer { updateServices() }
                try daemon.unregister()
            }
        #endif
        func setHosting(_ open: Bool) {
            hosting = open
            if !open { clearTimer() } else { configure() }
        }

        func setPreference(_ choice: WakePreference, away: Bool = false) {
            // Verify approval again at the point of confirmation, even if the
            // other settings view or System Settings changed in the meantime.
            if choice == .includingLid {
                updateServices()
                guard enabled, offersLidControl, registration == .enabled else { return }
            }
            temporaryUntil = nil
            untilTask = false
            taskStart = nil
            savedPreference = choice
            self.away = away && choice == .onPower
            UserDefaults.standard.set(self.away, forKey: "awayProfile")
            choice.save(to: .standard)
            configure()
        }

        private func configure() {
            let current = (temporary ? WakePreference.onPower : preference).effective(dashboardOpen: hosting)
            enabled = current != .off
            closed = current == .includingLid
            if enabled && timer == nil {
                source = IOPSNotificationCreateRunLoopSource(
                    { _ in
                        MainActor.assumeIsolated { PluggedInAwake.shared.refresh() }
                    }, nil)?.takeRetainedValue()
                if let source { CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes) }
                let timer = Timer(timeInterval: 4, repeats: true) { _ in
                    MainActor.assumeIsolated { PluggedInAwake.shared.refresh() }
                }
                RunLoop.main.add(timer, forMode: .common)
                self.timer = timer
            } else if !enabled {
                if let source { CFRunLoopSourceInvalidate(source) }
                source = nil
                timer?.invalidate()
                timer = nil
            }
            refresh()
        }

        func refresh() {
            if temporaryUntil.map({ $0 <= Date() }) == true
                || (untilTask && (!canFollowTask || TaskWatch.shared.started != taskStart))
            {
                clearTimer()
                return
            }
            let power = HostPower.source
            let cool = HostPower.safeTemperature
            let canRun = enabled && power == .mains && cool
            if canRun && activity == nil {
                activity = ProcessInfo.processInfo.beginActivity(
                    options: [.idleSystemSleepDisabled],
                    reason: "Keep this Mac available to trusted devices on power")
            } else if !canRun, let activity {
                ProcessInfo.processInfo.endActivity(activity)
                self.activity = nil
            }
            active = activity != nil
            if !enabled {
                reason = "Off"
            } else if !cool {
                reason = "Paused to cool down"
            } else if power == .unknown {
                reason = "Checking power…"
            } else {
                reason = "Paused on battery"
            }

            #if !HORIZON_APP_STORE
                refreshLid()
            #endif
        }

        #if !HORIZON_APP_STORE
            private func refreshLid() {
                if closed { registration = offersLidControl ? daemon.status : .notRegistered }
                approvalNeeded = closed && registration == .requiresApproval
                guard active && closed && registration == .enabled, let identity else {
                    release()
                    lid = closed && active && !approvalNeeded ? .unavailable : .waiting
                    return
                }
                if let pending {
                    guard ContinuousClock.now - pending >= .seconds(8) else { return }
                    release()
                    lid = .unavailable
                }
                let token = generation
                let failed: @Sendable () -> Void = { [weak self] in
                    Task { @MainActor in
                        guard let self, self.generation == token else { return }
                        self.release()
                        self.lid = .unavailable
                    }
                }
                if connection == nil {
                    let channel = NSXPCConnection(machServiceName: identity.label, options: .privileged)
                    channel.setCodeSigningRequirement(identity.requirement(forHelper: true))
                    channel.remoteObjectInterface = NSXPCInterface(with: PowerLease.self)
                    channel.invalidationHandler = failed
                    channel.interruptionHandler = failed
                    connection = channel
                    channel.resume()
                }
                guard let connection, let service = PowerChannel.proxy(connection, failed: failed)
                else {
                    failed()
                    return
                }
                pending = .now
                service.renew { [weak self] raw in
                    Task { @MainActor in
                        guard let self, self.generation == token else { return }
                        self.pending = nil
                        let result = LidStatus(rawValue: raw) ?? .unavailable
                        self.lid = result == .active && HostPower.sleepDisabled != true ? .unavailable : result
                    }
                }
            }

            private func release() {
                guard let connection else { return }
                generation = UUID()
                pending = nil
                self.connection = nil
                connection.invalidate()
            }
        #endif
    }

    struct PowerControls: View {
        var compact = false
        @Environment(\.openWindow) private var openWindow
        private let power = PluggedInAwake.shared
        private var enabled: Bool { power.preference != .off || power.temporary }
        private var closed: Bool { power.preference == .includingLid }
        @State private var error: String?
        #if !HORIZON_APP_STORE
            @State private var prompt: LidPrompt?
            @State private var sleepDisabled: Bool?
            @State private var checkingRestore = false

            private enum LidPrompt {
                case setup, enable
                var title: String {
                    self == .enable ? "Keep awake with the lid closed?" : "Set up the built-in power helper?"
                }
                var action: String { self == .enable ? "Turn On" : "Set Up" }
                var message: String {
                    if self == .enable {
                        return
                            "This disables sleep for the entire Mac while plugged in, including Sleep in the Apple menu. Keep it ventilated and turn this off before packing it."
                    }
                    return
                        "macOS may ask an administrator to approve Horizon in Login Items & Extensions. Setup alone leaves sleep settings unchanged."
                }
            }
        #endif
        var body: some View {
            VStack(alignment: .leading, spacing: compact ? 10 : 16) {
                if compact {
                    Text("Power & Startup").font(.headline).accessibilityAddTraits(.isHeader)
                }
                if power.hosting {
                    if compact {
                        PowerChoices()
                    } else {
                        LabeledContent("Power profile") { PowerChoices() }
                    }
                }
                row("Keep awake on power", icon: "powerplug.fill", value: enabled) { on in
                    #if !HORIZON_APP_STORE
                        prompt = nil
                    #endif
                    error = nil
                    power.setPreference(on ? .onPower : .off)
                    if on && !power.hosting {
                        NSApp.unhide(nil)
                        NSApp.activate()
                        openWindow(id: "main")
                    }
                }
                #if HORIZON_APP_STORE
                    .disabled(!power.hosting && !enabled)
                #endif
                if !power.hosting && !compact {
                    detail("Keep awake applies while hosting. Your Mac can sleep while hosting is paused.")
                } else if !compact {
                    detail(
                        "The display can sleep. Unplug the Mac, stop hosting or quit Horizon to restore normal idle sleep."
                    )
                }
                if power.temporary {
                    Label("Expires automatically. Keep the lid open.", systemImage: "timer").foregroundStyle(
                        .secondary)
                } else if power.offersLidControl || closed {
                    #if !HORIZON_APP_STORE
                        lidControl
                    #endif
                } else if power.laptop && !compact {
                    DisclosureGroup("Using a closed MacBook") {
                        TimelineView(.periodic(from: .now, by: 4)) { _ in
                            let mains = HostPower.source == .mains
                            let screen = DisplayPicker.hasExternalDisplay()
                            VStack(alignment: .leading, spacing: 8) {
                                Label(mains ? "Connected to power" : "Connect power",
                                    systemImage: mains ? "checkmark.circle" : "powerplug")
                                Label(screen ? "External display detected" : "Connect an external display and extend the desktop",
                                    systemImage: screen ? "checkmark.circle" : "display")
                                detail("Connect an external keyboard and mouse. In Devices, choose the external display for your phone. Test a connection before leaving.")
                                detail("macOS controls sleep when the lid closes. Without this setup, keep the lid open. A locked Mac pauses the desktop.")
                                Link("Apple’s display setup", destination: URL(string: "https://support.apple.com/en-us/102501")!)
                            }.frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 8)
                        }
                    }
                }
                #if !HORIZON_APP_STORE
                    if let prompt, compact {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(prompt.title).fontWeight(.semibold)
                            Text(prompt.message).font(.callout).fixedSize(horizontal: false, vertical: true)
                            HStack {
                                Spacer()
                                Button("Cancel") { self.prompt = nil }.keyboardShortcut(.cancelAction)
                                Button(prompt.action) { confirm(prompt) }.horizonProminent()
                            }
                        }.padding(10).background(.quaternary, in: .rect(cornerRadius: 10))
                    }
                #endif
                #if HORIZON_APP_STORE
                    if compact {
                        Label(power.summary, systemImage: "info.circle")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                #else
                    if compact || sleepDisabled == true && power.lid != .active { sleepStatus }
                #endif
                row(
                    "Open at login", icon: "arrow.right.square",
                    value: power.login == .enabled || power.login == .requiresApproval
                ) { on in
                    do {
                        try power.setLogin(on)
                        error = nil
                    } catch { self.error = "Check Horizon in System Settings → Login Items & Extensions." }
                }
                if power.login == .requiresApproval {
                    Button("Review Login Items…") { SMAppService.openSystemSettingsLoginItems() }
                }
                if let error {
                    Label(error, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(HorizonStyle.warning).fixedSize(horizontal: false, vertical: true)
                }
            }
            .onAppear { power.updateServices() }
            #if !HORIZON_APP_STORE
                .onDisappear { prompt = nil }
                .onChange(of: power.preference) { prompt = nil }
            #endif
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                power.updateServices()
                if power.registration == .enabled || power.registration == .requiresApproval { error = nil }
            }
            #if !HORIZON_APP_STORE
                .task(id: power.closed) {
                    // Releasing a lease is asynchronous. Never claim normal sleep
                    // has returned while the system still reports it disabled.
                    sleepDisabled = HostPower.sleepDisabled
                    checkingRestore = false
                    guard !power.closed, sleepDisabled == true else { return }
                    checkingRestore = true
                    for _ in 0..<20 {
                        do { try await Task.sleep(for: .milliseconds(500)) } catch { return }
                        sleepDisabled = HostPower.sleepDisabled
                        if sleepDisabled != true { break }
                    }
                    checkingRestore = false
                }
                .alert(
                    prompt?.title ?? "",
                    isPresented: Binding(
                        get: { !compact && prompt != nil }, set: { if !$0 { prompt = nil } }
                    ), presenting: prompt
                ) { choice in
                    Button(choice.action) { confirm(choice) }
                    Button("Cancel", role: .cancel) {}
                } message: { choice in
                    Text(choice.message)
                }
            #endif
        }

        private func row(
            _ title: String, icon: String, value: Bool, change: @escaping @MainActor @Sendable (Bool) -> Void
        ) -> some View {
            HStack(spacing: 8) {
                Image(systemName: icon).foregroundStyle(HorizonStyle.secondaryText)
                    .frame(width: compact ? 18 : 22).accessibilityHidden(true)
                Text(title).fontWeight(.medium).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                Toggle(title, isOn: Binding(get: { value }, set: change))
                    .labelsHidden().toggleStyle(.switch).controlSize(compact ? .small : .regular)
            }
        }

        #if !HORIZON_APP_STORE
            @ViewBuilder private var lidControl: some View {
                if closed || power.registration == .enabled {
                    row("Keep awake with lid closed", icon: "macbook", value: closed) { on in
                        error = nil
                        if on {
                            prompt = .enable
                        } else {
                            prompt = nil
                            power.setPreference(.onPower)
                        }
                    }.disabled(!power.enabled && !closed)
                    if !compact { detail(lidExplanation) }
                } else {
                    HStack {
                        if !compact {
                            Image(systemName: "macbook").foregroundStyle(HorizonStyle.secondaryText)
                                .frame(width: 22).accessibilityHidden(true)
                        }
                        Text("Closed-lid hosting").fontWeight(.medium)
                        Spacer()
                        if power.registering {
                            ProgressView().controlSize(.small)
                        } else if power.registration == .requiresApproval {
                            Button("Open Login Items…") { SMAppService.openSystemSettingsLoginItems() }
                        } else {
                            Button(error == nil ? "Set Up…" : "Retry Setup…") { prompt = .setup }
                                .disabled(!power.enabled)
                        }
                    }
                    if !compact {
                        detail(
                            power.registration == .requiresApproval
                                ? "Allow Horizon under Login Items & Extensions. Then return here to turn on closed-lid hosting."
                                : "Set up the built-in power helper first. Keep the lid open until protection is active."
                        )
                    }
                }
                if closed && power.approvalNeeded {
                    Button("Approve in Login Items & Extensions…") {
                        SMAppService.openSystemSettingsLoginItems()
                    }
                }
                if !compact && power.canRemoveService {
                    Button("Remove Power Helper") {
                        do {
                            try power.removeService()
                            error = nil
                        } catch {
                            self.error =
                                "Keep the lid open. Wait for normal sleep to return before removing the helper."
                        }
                    }.controlSize(.small)
                }
            }

            private var sleepStatus: some View {
                let protected = power.active && power.closed && power.lid == .active
                let restoring = !power.closed && sleepDisabled == true
                let paused = enabled && !power.hosting
                let warning = protected || restoring || (power.closed && power.active && power.lid != .active)
                let summary: String =
                    if protected {
                        "System sleep is disabled. Turn off closed-lid mode before packing your Mac."
                    } else if restoring {
                        checkingRestore
                            ? "Checking whether system sleep has resumed…"
                            : "System sleep is still disabled. Keep your Mac ventilated and check Power & Startup."
                    } else if paused {
                        "Paused. Reopen the main window to resume."
                    } else if !power.hosting {
                        "Turning on Keep awake opens the main window."
                    } else if !enabled {
                        "Keep awake is off."
                    } else if power.approvalNeeded {
                        "Keep the lid open until approved."
                    } else if power.active && !closed {
                        power.laptop
                            ? "Idle sleep paused. Keep the lid open." : "Idle sleep paused. The display can sleep."
                    } else {
                        power.summary
                    }
                return Label(summary, systemImage: warning ? "exclamationmark.triangle.fill" : "info.circle")
                    .font(.callout).foregroundStyle(warning ? HorizonStyle.warning : .secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            private func confirm(_ choice: LidPrompt) {
                prompt = nil
                error = nil
                guard power.enabled, !closed else { return }
                switch choice {
                case .enable:
                    power.setPreference(.includingLid)
                    if !closed { error = "Keep the lid open. Review the power helper in Login Items & Extensions." }
                case .setup:
                    Task {
                        do {
                            try await power.prepareLid()
                            if power.registration != .enabled && power.registration != .requiresApproval {
                                error =
                                    "macOS couldn’t find the registered helper. Reopen Horizon from Applications and retry."
                            }
                        } catch {
                            if power.registration == .requiresApproval || power.registration == .enabled { return }
                            self.error =
                                "macOS declined the helper (\((error as NSError).code)). \(error.localizedDescription) Leave the lid open."
                        }
                    }
                }
            }

            private var lidExplanation: String {
                guard enabled && closed else {
                    return "Optional. Requires administrator approval. Leave the lid open until protection is active."
                }
                if power.approvalNeeded {
                    return "Allow the built-in power helper in System Settings before closing the lid."
                }
                switch power.lid {
                case .active:
                    return
                        "System sleep is disabled while active. Keep the Mac ventilated. Turn this off before putting it in a bag."
                case .otherOwner: return "Another setting already prevents sleep. Horizon will leave it alone."
                case .unavailable, .restoring:
                    return
                        "Keep the lid open. Check Login Items & Extensions. If sleep stays disabled after turning this off, see the recovery steps in the guide."
                default: return "Keep the lid open until the status above confirms it can stay closed."
                }
            }
        #endif
        private func detail(_ text: String) -> some View {
            Text(text).font(.callout).foregroundStyle(HorizonStyle.secondaryText)
                .fixedSize(horizontal: false, vertical: true).padding(.top, -10).padding(.leading, 30)
        }
    }

    struct PowerChoices: View {
        private let power = PluggedInAwake.shared
        var body: some View {
            Menu {
                Button("Normal sleep", systemImage: "moon") { power.setPreference(.off) }
                Button("Home server · While plugged in", systemImage: "powerplug") {
                    power.setPreference(.onPower)
                }
                Button("Away · Stay awake on power, limit remote video", systemImage: "leaf") {
                    power.setPreference(.onPower, away: true)
                }
                if power.preference == .off {
                    Section("Temporarily on power") {
                        ForEach([1, 4, 8], id: \.self) { hour in
                            Button("For \(hour) \(hour == 1 ? "hour" : "hours")") {
                                power.stay(until: Date().addingTimeInterval(Double(hour) * 3600))
                            }
                        }
                        Button("Until tomorrow at 8 AM") {
                            let tomorrow = Calendar.current.startOfDay(for: Date()).addingTimeInterval(
                                86400 + 12 * 3600)
                            if let end = Calendar.current.date(
                                bySettingHour: 8, minute: 0, second: 0, of: tomorrow)
                            {
                                power.stay(until: end)
                            }
                        }
                        Button("Until watched task ends") { power.stay() }.disabled(!power.canFollowTask)
                    }
                } else {
                    Text("Choose Normal sleep before starting a timer.")
                }
            } label: {
                Label(power.durationLabel, systemImage: power.temporary ? "timer" : "powerplug.fill")
            }
            .accessibilityLabel("Power profile · \(power.durationLabel)")
        }
    }

#endif
