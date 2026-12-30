#if os(macOS)
    import AppKit
    import HorizonKit
    import UserNotifications
    import Observation

    @MainActor @Observable final class ServerWatch {
        static let shared = ServerWatch()
        let started = Date()
        private(set) var lastGap: (start: Date, end: Date)?
        private(set) var latest: ServerReading?
        private(set) var charge = ChargeHistory()
        private(set) var history = [ServerVitals]()
        private(set) var issues = [HealthIssue]()
        private(set) var events = [Event]()
        private(set) var permissionIssue: String?
        private(set) var notifications = UserDefaults.standard.bool(forKey: "serverNotifications")
        var trafficLimit = UserDefaults.standard.integer(forKey: "serverTrafficLimit") {
            didSet { UserDefaults.standard.set(trafficLimit, forKey: "serverTrafficLimit") }
        }
        struct Event: Identifiable {
            let id = UUID()
            let time = Date()
            let issue: HealthIssue
            let resolved: Bool
        }
        @ObservationIgnored private var running = false
        @ObservationIgnored private var rules = HealthAlerts()
        @ObservationIgnored private var continuity = SamplingContinuity()
        @ObservationIgnored private var observedDay = false
        @ObservationIgnored private let banners = ForegroundBanners()

        var status: String {
            if let issue = issues.first { return issue.label }
            return latest == nil ? "Checking your Mac…" : "No health alerts"
        }

        func clearEvents() { events.removeAll() }

        func publishSnapshot() {
            let now = Date()
            guard let reading = latest, (0...12).contains(now.timeIntervalSince(reading.measured)) else {
                HealthSharing.publish(nil)
                return
            }
            var summary = reading.vitals
            summary.observedForDay = observedDay
            summary.keepAwake = PluggedInAwake.shared.active
            if TaskWatch.shared.sharing { summary.task = TaskWatch.shared.status }
            summary.checks = Watchlist.shared.approvedCounts
            // A permissions or watchlist edit must not make an old reading fresh.
            HealthSharing.publish(
                summary, entries: Watchlist.shared.items,
                now: ContinuousClock.now - .seconds(now.timeIntervalSince(reading.measured)))
        }

        func start() {
            guard !running else { return }
            running = true
            if Bundle.main.bundleIdentifier != nil {
                UNUserNotificationCenter.current().delegate = banners
            }
            Task {
                let probe = ServerProbe()
                while !Task.isCancelled {
                    let reading = await probe.read()
                    let gap = latest.map { reading.measured.timeIntervalSince($0.measured) } ?? 0
                    let continuous = (0...15).contains(gap)
                    if !continuous {
                        if let last = latest?.measured, last < reading.measured {
                            lastGap = (last, reading.measured)
                        }
                        history = []
                    }
                    HistoryLog.shared.record(reading, gap: gap)
                    charge.record(reading.vitals.battery, at: reading.measured)
                    if !continuous { continuity = SamplingContinuity() }
                    observedDay = continuity.sample()
                    latest = reading
                    history.append(reading.vitals)
                    if history.count > 120 { history.removeFirst(history.count - 120) }
                    TaskWatch.shared.poll()
                    Watchlist.shared.poll()
                    publishSnapshot()
                    let changed = rules.update(
                        reading.vitals, free: reading.freeDisk, trafficLimitMB: trafficLimit,
                        requiresPower: PluggedInAwake.shared.enabled, now: Date.timeIntervalSinceReferenceDate)
                    for event in AlertTransition.events(
                        before: issues, after: rules.active, continuous: continuous)
                    {
                        events.insert(Event(issue: event.issue, resolved: event.resolved), at: 0)
                    }
                    issues = rules.active
                    if events.count > 30 { events.removeLast(events.count - 30) }
                    for issue in changed where notifications { await send(issue) }
                    try? await Task.sleep(for: .seconds(3))
                }
            }
        }

        func enableNotifications(_ on: Bool) async {
            permissionIssue = nil
            guard Bundle.main.bundleIdentifier != nil else {
                permissionIssue = "Launch the installed app to enable notifications."
                return
            }
            if on {
                do {
                    notifications = try await UNUserNotificationCenter.current().requestAuthorization(options: [
                        .alert, .sound,
                    ])
                    if !notifications {
                        permissionIssue = "Allow notifications for Horizon in System Settings, then try again."
                    }
                } catch {
                    notifications = false
                    permissionIssue = "Couldn’t request notifications. Check System Settings."
                }
            } else {
                notifications = false
                let ids = HealthIssue.allCases.map(\.id) + ["server.task", "server.checks"]
                let center = UNUserNotificationCenter.current()
                center.removePendingNotificationRequests(withIdentifiers: ids)
                center.removeDeliveredNotifications(withIdentifiers: ids)
            }
            UserDefaults.standard.set(notifications, forKey: "serverNotifications")
            if notifications, let issue = issues.first { await send(issue) }
        }

        func refreshPermission() async {
            guard notifications, Bundle.main.bundleIdentifier != nil else { return }
            let status = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
            if status == .denied || status == .notDetermined {
                notifications = false
                UserDefaults.standard.set(false, forKey: "serverNotifications")
                permissionIssue = "Notifications are off in System Settings."
            }
        }

        func sendCheckUpdate(recovered: Bool) async {
            guard notifications, Bundle.main.bundleIdentifier != nil else { return }
            let content = UNMutableNotificationContent()
            content.title = recovered ? "A check has recovered" : "An item is unavailable"
            content.body = "Open Health and choose Checks to review changes."
            content.threadIdentifier = "server.checks"
            do {
                try await UNUserNotificationCenter.current().add(
                    UNNotificationRequest(identifier: "server.checks", content: content, trigger: nil))
            } catch { permissionIssue = "Couldn’t deliver a notification. Check System Settings." }
        }
        private func send(_ issue: HealthIssue) async {
            guard Bundle.main.bundleIdentifier != nil else { return }
            let content = UNMutableNotificationContent()
            content.title = issue.label
            content.body = issue.advice
            content.sound = .default
            content.threadIdentifier = "server.health"
            do {
                try await UNUserNotificationCenter.current().add(
                    UNNotificationRequest(identifier: issue.id, content: content, trigger: nil))
            } catch { permissionIssue = "Couldn’t deliver a notification. Check System Settings." }
        }
    }

    private final class ForegroundBanners: NSObject, UNUserNotificationCenterDelegate {
        func userNotificationCenter(
            _ center: UNUserNotificationCenter, willPresent notification: UNNotification,
            withCompletionHandler completionHandler:
                @escaping @Sendable (UNNotificationPresentationOptions) -> Void
        ) {
            completionHandler([.banner, .sound])
        }
    }
#endif
