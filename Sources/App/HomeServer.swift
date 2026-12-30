#if os(macOS)
    import AppKit
    import Combine
    import Network
    import HorizonKit
    import Observation
    import os

    /// The signed-in user's application is the host. The dashboard only presents
    /// desktop sessions. No extra launch daemon or access before macOS login.
    @MainActor final class HostApplication: NSObject, NSApplicationDelegate {
        func applicationDidFinishLaunching(_ notification: Notification) {
            #if HORIZON_APP_STORE && DEBUG
                if CommandLine.arguments.contains("--store-test") {
                    // An XCTest runner must never become another visible Mac host.
                    NSApp.setActivationPolicy(.accessory)
                    return
                }
            #endif
            ServerWatch.shared.start()
            #if HORIZON_APP_STORE
                StoreHosting.install(nil)
                MacSubscription.shared.start { enabled in
                    if enabled { HomeServer.shared.start() } else { HomeServer.shared.stop() }
                }
            #else
                HomeServer.shared.start()
            #endif
            #if HORIZON_LOCK_CHECK && !HORIZON_APP_STORE
                // Explicit local test on launch only. No remote trigger or persisted result.
                if CommandLine.arguments.dropFirst().contains("--check-current-lock") {
                    Task { @MainActor in
                        let result = await LockScreenCheck.checkCurrentLock()
                        FileHandle.standardOutput.write(Data("Lock screen check: \(result.rawValue)\n".utf8))
                    }
                }
            #endif
            #if HORIZON_UPDATES
                MacUpdates.shared.start()
            #endif
        }

        func applicationWillTerminate(_ notification: Notification) {
            #if HORIZON_APP_STORE
                StoreRegistration.shared.update(nil)
                MacSubscription.shared.stop()
            #endif
            HomeServer.shared.stop()
            TaskWatch.shared.clear()
        }

        func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
    }

    /// The host lives as long as the signed-in app, including while the
    /// dashboard is hidden. Do not coalesce a lock and the following unlock.
    private final class ConsoleNotifications: NSObject {
        let deliver: @MainActor @Sendable (Bool) -> Void

        init(deliver: @escaping @MainActor @Sendable (Bool) -> Void) {
            self.deliver = deliver
            super.init()
            for name in ["com.apple.screenIsLocked", "com.apple.screenIsUnlocked"] {
                DistributedNotificationCenter.default().addObserver(
                    self, selector: #selector(changed(_:)), name: .init(name), object: nil,
                    suspensionBehavior: .deliverImmediately)
            }
        }

        @objc private func changed(_ notification: Notification) {
            let locked = notification.name.rawValue == "com.apple.screenIsLocked"
            DispatchQueue.main.async { [deliver] in deliver(locked) }
        }

        deinit { DistributedNotificationCenter.default().removeObserver(self) }
    }

    @MainActor @Observable final class HomeServer {
        static let shared = HomeServer()
        private init() {}
        private static let log = Logger(
            subsystem: Bundle.main.bundleIdentifier ?? "org.example.Horizon", category: "Discovery")
        private static let keychainIssue = "Couldn’t open trusted devices. Unlock Keychain and try again."
        private(set) var running = false
        private(set) var devices: [TrustedDevice] = []
        private(set) var identity: DeviceIdentity?
        private(set) var loaded = false
        private(set) var desktops = Set<String>()
        private(set) var monitors = Set<String>()
        private(set) var discoveryIssues: [String: String] = [:]
        var discoveryWarning: String? {
            devices.lazy.filter(\.isViewer).compactMap { self.discoveryIssues[$0.peer] }.first
        }
        private(set) var monitoringPeers: [String: String] = [:]
        var monitoringLabel: String? {
            guard let name = monitoringPeers.values.first else { return nil }
            return monitoringPeers.count == 1 ? name : "\(monitoringPeers.count) devices"
        }
        var issue: String?
        var editing = false {
            didSet {
                guard editing != oldValue else { return }
                if editing {
                    stopSearches()
                    if connection?.checkingStatus != true { cancelConnection() }
                    if HostConsole.access == .locked && pending == nil { reload() }
                } else if pending == nil {
                    reload()
                }
            }
        }
        var armedInSession: Request?
        var flow = ConnectionFlow<Request>.idle {
            didSet {
                guard oldValue.current?.id != flow.current?.id || oldValue.recovery?.id != flow.recovery?.id else {
                    return
                }
                if idle {
                    discardHandoff()
                } else {
                    stopSearches()
                    if connection?.checkingStatus != true { cancelConnection() }
                }
                if pending == nil { reload() }
            }
        }
        var idle: Bool { flow.current == nil && flow.recovery == nil }
        private var accepting: Bool {
            #if HORIZON_APP_STORE
                running && MacSubscription.shared.available
            #else
                running
            #endif
        }
        private var canListen: Bool {
            return accepting && (idle || flow.current?.host == true) && pending == nil
                && (!editing || HostConsole.access == .locked)
                && suspension.canCheckHealth
        }
        @ObservationIgnored private var events = Set<AnyCancellable>()
        @ObservationIgnored private var consoleEvents: ConsoleNotifications?
        @ObservationIgnored private var network: NWPathMonitor?
        @ObservationIgnored private var route = DiscoveryNetwork.Watch()
        @ObservationIgnored private var directory: Task<Void, Never>?
        @ObservationIgnored private var generation = UUID()
        @ObservationIgnored private var restoreFailures = 0
        @ObservationIgnored private var routes = RouteSchedule()
        @ObservationIgnored private var listeners: [Request] = []
        @ObservationIgnored private var searches = [UUID: Search]()
        @ObservationIgnored private var pending: Request?
        @ObservationIgnored private var connection: PrivateSession?
        @ObservationIgnored private var supervisor: Task<Void, Never>?
        // A verified Monitor is independent of the next handshake and of
        // the one desktop. Keep its supervisor alive until that exact link ends.
        private struct Monitor {
            let request: Request
            let link: PrivateSession
            let task: Task<Void, Never>
        }
        @ObservationIgnored private var live: [String: Monitor] = [:]
        @ObservationIgnored private var handoff: (id: UUID, link: PrivateSession)?
        @ObservationIgnored private var watchdog: Task<Void, Never>?

        private struct Search {
            let token: UUID
            let local: Task<Void, Never>
            var remote: Task<Void, Never>?
            var lease: DiscoveryLease?
            func cancel() {
                local.cancel()
                remote?.cancel()
            }
        }

        func start() {
            #if HORIZON_APP_STORE
                guard MacSubscription.shared.available else { return }
            #endif
            guard !running else { return }
            running = true
            TaskWatch.shared.refreshPhoneAlerts()
            if events.isEmpty { observeSession() }
            // A launch while locked predates our notification subscription.
            // Seed the lock lifetime from the active console, so a subsequent
            // unlock retires any old prompt even if no lock event was received.
            if HostConsole.isCurrentSessionLocked {
                suspension.pause(.locked)
                HostConsole.update(suspension)
                HostStatus.shared.accessPaused = true
            }
            watchRoute()
            editing = false
            PluggedInAwake.shared.setHosting(true)
            reload()
        }

        func stop() {
            running = false
            LocalViewers.shared.stop()
            TaskWatch.shared.cancelPhoneAlerts()
            network?.cancel()
            network = nil
            generation = UUID()
            directory?.cancel()
            directory = nil
            stopSearches()
            cancelConnection()
            endMonitoring()
            discoveryIssues.removeAll()
            discardHandoff()
            HostStatus.shared.session?.stop()
            standbyRequest?.standby?.cancel()
            armedInSession = nil
            flow = .idle
            listeners = []
            PluggedInAwake.shared.setHosting(false)
        }

        /// Rebind pending discovery after the default route returns or changes.
        /// An accepted handshake or live connection owns its own path handling.
        private func watchRoute() {
            let monitor = NWPathMonitor()
            network = monitor
            route = DiscoveryNetwork.Watch()
            monitor.pathUpdateHandler = { [weak self, weak monitor] path in
                let next = DiscoveryNetwork.active(path)
                Task { @MainActor in
                    guard let self, let monitor, self.network === monitor,
                        self.route.changed(to: next)
                    else { return }
                    LocalViewers.shared.stop()
                    #if HORIZON_APP_STORE
                        StoreRegistration.shared.routeRestored()
                    #endif
                    guard self.canListen, !self.searches.isEmpty else { return }
                    self.stopSearches()
                    self.reconcile()
                }
            }
            monitor.start(queue: .main)
        }

        private func observeSession() {
            func listen(
                _ publisher: NotificationCenter.Publisher, _ action: @escaping @MainActor (HomeServer) -> Void
            ) {
                publisher.receive(on: DispatchQueue.main).sink { [weak self] _ in
                    MainActor.assumeIsolated { if let self { action(self) } }
                }.store(in: &events)
            }
            let workspace = NSWorkspace.shared.notificationCenter
            consoleEvents = ConsoleNotifications { [weak self] locked in
                // Notifications update the suspension state only. HostConsole
                // still checks the actual user and desktop on every admission.
                if locked { self?.pauseStandby(.locked) } else { self?.resumeStandby(.locked) }
            }
            listen(workspace.publisher(for: NSWorkspace.screensDidSleepNotification)) { _ in
                DisplayPicker.screenPowerChanged(sleeping: true)
            }
            listen(workspace.publisher(for: NSWorkspace.screensDidWakeNotification)) { _ in
                DisplayPicker.screenPowerChanged(sleeping: false)
            }
            listen(workspace.publisher(for: NSWorkspace.willSleepNotification)) {
                HealthSharing.publish(nil)
                $0.pauseStandby(.sleeping)
            }
            listen(workspace.publisher(for: NSWorkspace.didWakeNotification)) {
                PluggedInAwake.shared.refresh()
                #if HORIZON_APP_STORE
                    StoreRegistration.shared.routeRestored()
                #endif
                $0.resumeStandby(.sleeping)
            }
            listen(workspace.publisher(for: NSWorkspace.sessionDidResignActiveNotification)) {
                $0.pauseStandby(.inactiveUser)
            }
            listen(workspace.publisher(for: NSWorkspace.sessionDidBecomeActiveNotification)) {
                $0.resumeStandby(.inactiveUser)
            }
            NotificationCenter.default.publisher(for: PairSecret.revocationNotice(host: true))
                .map { $0.object as? String }
                .receive(on: DispatchQueue.main)
                .sink { [weak self] peer in
                    MainActor.assumeIsolated { self?.revoked(peer) }
                }.store(in: &events)
        }

        private func revoked(_ peer: String?) {
            if peer == nil || pending?.pin == peer { cancelConnection() }
            endMonitoring(peer)
            if peer == nil || standbyRequest?.pin == peer {
                releaseSession(message: "Viewer removed.", offerHealth: false)
            }
            if pending == nil { reload() }
        }

        func reload(after delay: Duration = .zero) {
            stopSearches()
            directory?.cancel()
            listeners = []
            guard running, idle || flow.current?.host == true, pending == nil else { return }
            let token = UUID()
            generation = token
            directory = Task {
                do {
                    if delay > .zero { try await Task.sleep(for: delay) }
                    let (list, identity) = try await Task.detached(priority: .userInitiated) {
                        let computers = try PairSecret.devices(host: false)
                        var result = computers.map { TrustedDevice(peer: $0.0, key: $0.1, settings: nil) }
                        let viewers = try PairSecret.devices(host: true)
                        let identity = computers.isEmpty && viewers.isEmpty ? nil : try DeviceIdentity.local()
                        if let identity {
                            result += viewers.map {
                                TrustedDevice(
                                    peer: $0.0, key: $0.1, settings: $0.1.settings(for: identity.fingerprint))
                            }
                        }
                        return (
                            result.sorted { a, b in
                                if a.favorite != b.favorite { return a.favorite }
                                return a.title.localizedStandardCompare(b.title) == .orderedAscending
                            }, identity
                        )

                    }.value
                    try Task.checkCancellation()
                    guard generation == token else { return }
                    if issue == Self.keychainIssue {
                        issue = nil
                        restoreFailures = 0
                    }
                    self.identity = identity
                    devices = list
                    loaded = true
                    for (peer, monitor) in live {
                        let request = monitor.request
                        guard let saved = list.first(where: { $0.isViewer && $0.peer == peer }),
                            identity?.fingerprint == request.device.fingerprint,
                            saved.key.matches(request.secret), saved.key.remoteAccessOn,
                            saved.key.statusApproval == request.secret.statusApproval,
                            saved.key.backupDisplay == request.secret.backupDisplay,
                            request.monitorReady, saved.key.statusApproval.map(HealthSharing.monitoring) == true
                        else {
                            endMonitoring(peer)
                            continue
                        }
                        if monitoringPeers[peer] != saved.title { monitoringPeers[peer] = saved.title }
                    }
                    guard let identity else { return }
                    listeners = list.compactMap { device -> Request? in
                        guard device.isViewer else { return nil }
                        let gate = RemoteStandby.restore(device.key, owner: identity.fingerprint)
                        let local = device.key.canEnrollLocally(owner: identity.fingerprint)
                        guard gate != nil || local else { return nil }
                        return Request(
                            device: identity, pin: device.peer, address: device.key.privateAddress ?? "",
                            host: true, secret: device.key, macInitiates: true,
                            recoveryDeadline: RecoveryPlan.deadline(remote: true), standby: gate,
                            nextRouteCheck: routes.nextAttempt(for: device.peer), firstBinding: local)
                    }

                    while !Task.isCancelled && generation == token {
                        reconcile()
                        try await Task.sleep(for: .seconds(1))
                    }
                } catch is CancellationError { return } catch {
                    guard !Task.isCancelled, generation == token else { return }
                    if issue != Self.keychainIssue {
                        Self.log.error("Saved access is unavailable. Waiting to reopen Keychain.")
                    }
                    issue = Self.keychainIssue
                    devices = []
                    self.identity = nil
                    loaded = true
                    retry()
                }
            }
        }

        private func retry() {
            restoreFailures = min(restoreFailures + 1, 5)
            reload(after: .seconds(1 << restoreFailures))
        }

        #if HORIZON_APP_STORE
            // Only defer a connections-only renewal when *every* eligible
            // viewer is accounted for locally. Pending sessions and an
            // unavailable directory keep the normal verification schedule.
            var localViewersOnly: Bool {
                guard loaded, running, pending == nil, flow.recovery == nil,
                      issue != Self.keychainIssue else { return false }
                return devices.allSatisfy { device in
                    guard device.isViewer, device.settings?.remote == true else { return true }
                    if let monitor = live[device.peer] {
                        return monitor.request.directPath == nil && monitor.request.fallback == nil
                            && !monitor.request.routed && !monitor.link.internetConnected && !monitor.link.usingFallback
                    }
                    if let request = flow.current, request.host, request.pin == device.peer {
                        return request.directPath == nil && request.fallback == nil && !request.routed
                    }
                    return LocalViewers.shared.nearby(device.key)
                }
            }

            // Refresh only pending searches, leaving active sessions intact.
            func hostedAccessChanged() {
                guard running else { return }
                stopSearches()
                reconcile()
            }
        #endif

        private func stopSearches() {
            for search in searches.values { search.cancel() }
            searches.removeAll()
            if !discoveryIssues.isEmpty { discoveryIssues.removeAll() }
            update(desktop: [], monitor: [])
        }

        private func update(desktop: Set<String>, monitor: Set<String>) {
            if desktops != desktop { desktops = desktop }
            if monitors != monitor {
                monitors = monitor
                if !monitor.isEmpty, HostConsole.access == .locked {
                    Self.log.notice("Monitor listener available on the locked console.")
                }
            }
            let status = HostStatus.shared
            let count = desktop.union(monitor).count
            if status.readyCount != count { status.readyCount = count }
            let readiness = ServerReadiness.summary(
                devices.filter(\.isViewer).map { $0.readiness(desktop: desktop, monitor: monitor) })
            if status.readiness != readiness { status.readiness = readiness }
        }

        private func reconcile() {
            for monitor in live.values { monitor.link.checkMonitorDisplay(busy: !idle || editing) }
            let candidates =
                canListen && HostConsole.access != .blocked
                ? listeners.filter {
                    live[$0.pin] == nil && $0.pin != flow.current?.pin
                        && ($0.firstBinding || $0.standby?.available == true)
                } : []
            let desktop: Set<String> = idle && !editing ? Set(candidates.filter(\.desktopReady).map(\.pin)) : []
            let monitor = Set(candidates.filter(\.monitorReady).map(\.pin))
            let eligible = candidates.filter { desktop.contains($0.pin) || monitor.contains($0.pin) }
            LocalViewers.shared.observe(needed: eligible.contains { $0.remoteEnabled && !$0.firstBinding })
            for id in Array(searches.keys)
            where searches[id]?.lease?.stalled() == true || !eligible.contains(where: { $0.id == id }) {
                searches.removeValue(forKey: id)?.cancel()
                if let peer = listeners.first(where: { $0.id == id })?.pin {
                    discoveryIssues.removeValue(forKey: peer)
                }
            }
            for request in eligible {
                // Leave the LAN search intact. A local reply only affects the
                // Internet task for this one device, never its saved grant.
                let check = InternetDiscovery.configured && request.remoteEnabled && request.standby != nil
                    && !LocalViewers.shared.nearby(request.secret)
                if var existing = searches[request.id] {
                    if (existing.remote != nil) == check { continue }
                    if !check {
                        existing.remote?.cancel()
                        existing.remote = nil
                        existing.lease = nil
                        searches[request.id] = existing
                        discoveryIssues.removeValue(forKey: request.pin)
                        continue
                    }
                }
                let token = searches[request.id]?.token ?? UUID()
                let report: (String?) -> Void = { [weak self] message in
                    guard let self, self.searches[request.id]?.token == token,
                        self.discoveryIssues[request.pin] != message
                    else { return }
                    self.discoveryIssues[request.pin] = message
                }
                let pulse: (Duration) -> Void = { [weak self] delay in
                    guard let self, self.searches[request.id]?.token == token else { return }
                    self.searches[request.id]?.lease?.progress(wait: delay)
                }
                let search = ConnectionSearch(
                    previous: request, listening: true, discoveryIssue: report, heartbeat: pulse
                ) { [weak self] next, error in
                    self?.accept(request, token: token, next: next, error: error)
                }
                searches[request.id] = Search(
                    token: token,
                    local: searches[request.id]?.local ?? Task { await search.retry() },
                    remote: check ? Task { await search.internetStandby() } : nil,
                    lease: check ? DiscoveryLease() : nil)
            }
            update(desktop: desktop, monitor: monitor)
        }

        private func accept(_ source: Request, token: UUID, next: Request?, error: String?) {
            guard canListen, !Task.isCancelled, searches[source.id]?.token == token,
                listeners.contains(where: { $0.id == source.id })
            else { return }
            guard var next, next.standby === source.standby, next.pin == source.pin, next.host,
                next.firstBinding == source.firstBinding,
                source.canAnswer, let (_, current) = try? PairSecret.restore(host: true, peer: source.pin),
                current.matches(source.secret),
                current.settings(for: source.device.fingerprint)
                    == source.secret.settings(for: source.device.fingerprint),
                (idle && !editing && source.desktopReady)
                    || (current.statusApproval == source.secret.statusApproval && source.monitorReady),
                source.firstBinding
                    ? current.canEnrollLocally(owner: source.device.fingerprint) && !next.routed
                        && next.nearby == nil
                    : source.standby?.allows(
                        current, peer: source.pin, settings: current.settings(for: source.device.fingerprint))
                        == true
            else {
                source.standby?.cancel()
                stopSearches()
                issue = error
                // A lock, a changing display or a transient Keychain failure can
                // race a match. Rebuild from the stored grant, never the stale gate.
                retry()
                return
            }
            next.restrictToMonitor = !idle || editing || !source.canAttemptDesktop
            if next.routed { routes.attempted(next.pin) }

            stopSearches()
            directory?.cancel()
            issue = nil
            // Initial enrollment is always interactive and local.
            if next.firstBinding {
                guard idle, !editing, next.desktopReady else {
                    retry()
                    return
                }
                flow = .session(next)
                return
            }
            beginConnection(next)
        }
        private func beginConnection(_ request: Request) {
            guard request.standby?.saved == true, request.canAnswer else {
                retry()
                return
            }
            do {
                let profile =
                    StreamProfile(rawValue: UserDefaults.standard.string(forKey: "streamQuality") ?? "")
                    ?? .automatic
                let link = try PrivateSession(
                    identity: request.device, peer: request.pin, address: request.address,
                    host: true, secret: request.secret, port: request.port, macInitiates: true,
                    deviceType: "Mac", deviceName: LocalDevice.name, quality: profile.initial,
                    routed: request.routed, nearby: request.nearby, recovering: true, standby: request.standby,
                    directPath: request.directPath, fallback: request.fallback,
                    monitorOnlyHost: request.restrictToMonitor)
                link.checkMonitorDisplay(busy: !idle || editing)
                pending = request
                connection = link
                supervisor = Task { await supervise(request, link: link) }
            } catch {
                issue = "Couldn’t open a saved connection. Trying again…"
                retry()
            }
        }

        // Only the authenticated desktop crosses this boundary. The monitoring
        // transport owns its own freshness, biometric and permission checks.
        private func supervise(_ request: Request, link: PrivateSession) async {
            let activity = ProcessInfo.processInfo.beginActivity(
                options: [.userInitiatedAllowingIdleSystemSleep], reason: "Answer a paired device")
            defer { ProcessInfo.processInfo.endActivity(activity) }
            guard let gate = request.standby else { return }
            let outcome = await HostChannel.follow(link, approval: gate) {
                guard running, suspension.canCheckHealth else { return (false, false) }
                if live[request.pin]?.request.id == request.id {
                    return (
                        request.monitorReady
                            && request.secret.statusApproval.map(HealthSharing.monitoring) == true, false
                    )
                }
                guard accepting, pending?.id == request.id else { return (false, false) }
                // A live health check does not need to query screen permissions or displays.
                if link.checkingStatus, link.reading?.live == true { return (request.monitorReady, false) }
                return (request.monitorReady, idle && !editing && request.canAttemptDesktop)
            } monitoring: {
                guard pending?.id == request.id, let supervisor, live[request.pin] == nil else { return }
                live[request.pin] = Monitor(request: request, link: link, task: supervisor)
                monitoringPeers[request.pin] = TrustedDevice.name(peer: request.pin, settings: link.returning)
                pending = nil
                connection = nil
                self.supervisor = nil
                restoreFailures = 0
                reload()
            }
            if live[request.pin]?.request.id == request.id {
                endMonitoring(request.pin)
                return
            }
            guard !Task.isCancelled, pending?.id == request.id else { return }
            if outcome == .desktop, !editing, request.canAttemptDesktop, accepting, idle,
                let (_, saved) = try? PairSecret.restore(host: true, peer: request.pin),
                saved.matches(request.secret),
                saved.settings(for: request.device.fingerprint) == link.returning,
                gate.allows(saved, peer: request.pin, settings: link.returning)
            {
                restoreFailures = 0
                pending = nil
                connection = nil
                supervisor = nil
                var desktop = request
                desktop.requiresHandoff = true
                handoff = (desktop.id, link)
                flow = .session(desktop)
                watchdog = Task {
                    do { try await Task.sleep(for: .seconds(8)) } catch { return }
                    guard handoff?.id == request.id else { return }
                    discardHandoff()
                    flow.finish(from: request)
                }
                return
            }
            cancelConnection()
            reload(after: .milliseconds(200))
        }

        func takeDesktop(for request: Request) throws -> PrivateSession {
            guard request.host, request.requiresHandoff, handoff?.id == request.id, flow.current?.id == request.id,
                request.canAttemptDesktop, request.standby?.available == true,
                let link = handoff?.link, !link.checkingStatus, link.phase == .active
            else {
                throw CocoaError(.userCancelled)
            }
            handoff = nil
            watchdog?.cancel()
            watchdog = nil
            return link
        }

        private func discardHandoff() {
            watchdog?.cancel()
            watchdog = nil
            handoff?.link.stop()
            handoff = nil
        }

        func endMonitoring(_ peer: String? = nil) {
            for (pin, monitor) in live where peer == nil || pin == peer {
                live.removeValue(forKey: pin)
                monitoringPeers.removeValue(forKey: pin)
                monitor.task.cancel()
                monitor.request.standby?.cancel()
                monitor.link.stop()
            }
        }

        private func cancelConnection() {
            supervisor?.cancel()
            supervisor = nil
            pending?.standby?.cancel()
            pending = nil
            guard let link = connection else { return }
            connection = nil
            link.stop()
        }

        func disable(_ gate: RemoteStandby, message: String?) {
            do {
                try gate.turnOff()
                issue = message
            } catch {
                issue = "Access stopped for now. Unlock Keychain and turn it off again before reopening the app."
            }
        }
        private(set) var suspension = StandbySuspension()
        var standbyRequest: Request? {
            if let waiting = flow.recovery, waiting.standby != nil { return waiting }
            guard let current = flow.current, current.host else { return nil }
            return current.standby != nil ? current : armedInSession
        }

        func endStandby(
            message: String? = "Check this device’s approval and Screen Recording permission."
        ) {
            guard let gate = standbyRequest?.standby else { return }
            disable(gate, message: message)
            HostStatus.shared.session?.stop()
            armedInSession = nil
            flow = .idle
        }

        /// A temporary loss of a display or system permission ends this
        /// session, never the saved approval for a different device or Monitor.
        private func releaseSession(message: String? = nil, offerHealth: Bool = true) {
            guard let source = standbyRequest else { return }
            if let message { issue = message }
            let offerMonitor =
                offerHealth && source.monitorReady && HostStatus.shared.session?.checkingStatus == false
            source.standby?.cancel()
            if offerMonitor {
                HostStatus.shared.session?.pauseDesktopForMonitor()
            } else {
                HostStatus.shared.session?.stop()
            }
            armedInSession = nil
            flow = .idle
        }

        // Only a separately authorized health channel can survive screen lock.
        // A desktop cannot be upgraded or converted into that channel in place.
        private func pauseStandby(_ reason: StandbySuspension.Reason) {
            suspension.pause(reason)
            HostConsole.update(suspension)
            HostStatus.shared.accessPaused = suspension.paused
            for (pin, monitor) in live where !suspension.canCheckHealth || !monitor.request.monitorReady {
                endMonitoring(pin)
            }
            if let pending {
                if reason != .locked || !pending.monitorReady || connection?.checkingStatus != true {
                    cancelConnection()
                    reload()
                }
            }
            stopSearches()
            let allowMonitor = reason == .locked && standbyRequest?.monitorReady == true
            if allowMonitor && HostStatus.shared.session?.checkingStatus == true { return }
            guard standbyRequest != nil else {
                HostStatus.shared.session?.stop()
                if reason == .locked && idle && pending == nil { reload() }
                return
            }
            releaseSession()
        }

        private func resumeStandby(_ reason: StandbySuspension.Reason) {
            suspension.resume(reason)
            HostConsole.update(suspension)
            HostStatus.shared.accessPaused = suspension.paused
            // Keychain may have been unavailable while the screen was locked.
            if suspension.canCheckHealth && idle && pending == nil { reload() }
        }

        func monitorStandby(_ gate: RemoteStandby) async {
            let handoffGrace = ContinuousClock.now.advanced(by: .seconds(2))
            while !Task.isCancelled && standbyRequest?.standby === gate {
                guard gate.available else {
                    releaseSession()
                    return
                }
                let display = standbyRequest?.preferredDisplay
                let checking = HostStatus.shared.session?.checkingStatus == true
                let canMonitor =
                    standbyRequest?.monitorReady == true
                    && (checking || HostStatus.shared.session?.phase != .active)
                let waking = HostStatus.shared.session?.waitingForDisplay(display) == true
                let opening =
                    ContinuousClock.now < handoffGrace && HostStatus.shared.session?.showingDisplay != true
                    && standbyRequest?.canAttemptDesktop == true
                if !canMonitor
                    && (!StandbyAccess.unlocked || checking
                        || (!waking && !opening && displayName(display) == nil))
                {
                    releaseSession()
                    return
                } else if !canMonitor && !CGPreflightScreenCaptureAccess() {
                    releaseSession(
                        message: "Screen Recording permission changed. Check System Settings.")
                    return
                }
                try? await Task.sleep(for: .seconds(1))
            }
        }

    }
#endif
