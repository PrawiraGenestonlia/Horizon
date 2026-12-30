#if os(iOS)
    import SwiftUI
    import UserNotifications
    import WidgetKit
    #if SWIFT_PACKAGE
        import HorizonKit
    #endif

    @MainActor enum PhoneHealth {
        static let enabled = "savePhoneHealth"
        static let reminder = "checkInReminder"
        static let notice = MonitorReminder.checkIn.identifier
        static func receive(_ v: ServerVitals, at date: Date, id: String, name: String, first: Bool) {
            guard UserDefaults.standard.bool(forKey: enabled), v.valid,
                (0..<10).contains(Date.now.timeIntervalSince(date))
            else { return }
            let old = PhoneSummary.read(id)
            let warning = !v.attention.isEmpty
            let task = v.task?.label
            guard MonitorEvidence.shouldWrite(
                measured: date, previous: old?.measured, first: first,
                detailsChanged: warning != old?.warning || task != old?.task || name != old?.name,
                scoped: old?.readingID, latest: PhoneSummary.read()?.readingID)
            else { return }
            let snapshot = PhoneSummary(
                name: name, measured: date, cpu: v.cpu, memory: v.memory, degrees: v.cpuC, warning: warning,
                task: task)
            guard snapshot.save(id) else { return }
            if !snapshot.save("latest") {
                // Don't leave a widget copy which no longer matches its source.
                PhoneSummary.remove("latest")
            }
            WidgetCenter.shared.reloadTimelines(ofKind: PhoneSummary.kind)
        }
        static func schedule(after hours: Int) async -> Bool {
            let center = UNUserNotificationCenter.current()
            center.removePendingNotificationRequests(withIdentifiers: [notice])
            center.removeDeliveredNotifications(withIdentifiers: [notice])
            guard hours > 0 else { return true }
            do {
                guard try await center.requestAuthorization(options: [.alert, .sound]) else { return false }
                let content = UNMutableNotificationContent()
                content.title = "Time to check your Mac"
                content.body = "Open Monitor for a fresh reading. This is your scheduled reminder."
                content.sound = .default
                try await center.add(
                    UNNotificationRequest(
                        identifier: notice, content: content,
                        trigger: UNTimeIntervalNotificationTrigger(
                            timeInterval: Double(hours) * 3600, repeats: true)))
                return true
            } catch { return false }
        }
    }

    @MainActor @Observable final class CellularHistory {
        struct Outcome: Codable {
            let date: Date
            let success: Bool
        }
        private(set) var checks = [String: AwayCheck]()
        func beginTest(_ kind: AwayCheck.Kind, id: String) {
            checks[id]?.beginTest(kind)
        }
        func openedMonitor(
            id: String, afterDay: Bool, at date: Date, route: AwayCheck.Route?, elapsed: Duration, locked: Bool?
        ) {
            checks[id, default: AwayCheck()].openedMonitor(
                afterDay: afterDay, route: route, at: date, elapsed: elapsed, locked: locked)
        }
        func observed(_ kind: AwayCheck.Kind, id: String, date: Date, route: AwayCheck.Route?) {
            guard let route else { return }
            checks[id, default: AwayCheck()].record(kind, route: route, at: date)
        }
        func remove(_ id: String) {
            checks[id] = nil
            results[id] = nil
            if UserDefaults.standard.bool(forKey: "autoCellularTest") {
                UserDefaults.standard.set(try? JSONEncoder().encode(results), forKey: key)
            }
        }
        static let shared = CellularHistory()
        private let key = "mobileRouteResults"
        private(set) var busy: String?
        private(set) var results =
            (try? JSONDecoder().decode(
                [String: Outcome].self, from: UserDefaults.standard.data(forKey: "mobileRouteResults") ?? Data()))
            ?? [:]
        func clear() {
            checks.removeAll()
            results.removeAll()
            UserDefaults.standard.removeObject(forKey: key)
        }
        func record(_ success: Bool, for id: String) {
            results[id] = Outcome(date: .now, success: success)
            if UserDefaults.standard.bool(forKey: "autoCellularTest") {
                UserDefaults.standard.set(try? JSONEncoder().encode(results), forKey: key)
            }
        }
        func begin(_ id: String) -> Bool {
            guard busy == nil else { return false }
            busy = id
            return true
        }
        func finish() { busy = nil }
        static func automatic(_ device: TrustedDevice) async {
            guard shared.busy == nil, UserDefaults.standard.bool(forKey: "autoCellularTest") else { return }
            if let result = shared.results[device.id], (0..<86400).contains(Date().timeIntervalSince(result.date))
            {
                return
            }
            shared.busy = device.id
            defer { shared.busy = nil }
            do {
                try await InternetDiscovery.checkCellular(pair: device.key) { _ in }
                guard !Task.isCancelled else { return }
                shared.record(true, for: device.id)
            } catch {
                guard !Task.isCancelled else { return }
                shared.record(false, for: device.id)
            }
        }
    }

    struct CellularTestPreference: View {
        @AppStorage("autoCellularTest") private var auto = false
        var body: some View {
            VStack(alignment: .leading, spacing: 8) {
                Toggle("Daily direct route check", isOn: $auto).onChange(of: auto) {
                    if !auto { CellularHistory.shared.clear() }
                }
                Text(
                    "While Home is open, check each paired Mac once a day using a little mobile data. Checks the direct route only."
                ).font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    struct CheckInHistoryPreference: View {
        @AppStorage(MonitorHistory.keep) private var timeline = false
        var body: some View {
            Section {
                Toggle("Keep check-in history", isOn: $timeline).onChange(of: timeline) {
                    if !timeline { MonitorHistory.clear() }
                }
            } header: {
                Text("Recent check-ins")
            } footer: {
                Text(
                    "See up to seven days of check-ins and changes in Monitor. Keeps task states, warning counts and times on this phone. Turning it off clears them."
                )
            }
        }
    }

    struct PhoneHealthSettings: View {
        @AppStorage(PhoneHealth.enabled) var enabled = false
        @AppStorage(PhoneHealth.reminder) var hours = 0
        @AppStorage(MonitorHistory.remind) private var stale = false
        @State private var denied = false
        @State private var saving = false
        var body: some View {
            Section {
                Toggle("Show last reading and widget", isOn: $enabled).onChange(of: enabled) {
                    if !enabled { PhoneSummary.clear() }
                }
                Picker(
                    "Check-in reminder",
                    selection: Binding(
                        get: { hours },
                        set: { next in
                            saving = true
                            Task {
                                let ok = await PhoneHealth.schedule(after: next)
                                hours = ok ? next : 0
                                denied = !ok
                                saving = false
                            }
                        })
                ) {
                    Text("Off").tag(0)
                    ForEach([1, 4, 12, 24], id: \.self) { Text("Every \($0) hours").tag($0) }
                }.disabled(saving)
                Toggle(
                    "Remind me after an hour without updates",
                    isOn: Binding(
                        get: { stale },
                        set: { on in
                            if !on {
                                stale = false
                                MonitorHistory.cancel(nil)
                                return
                            }
                            saving = true
                            Task {
                                let ok =
                                    (try? await UNUserNotificationCenter.current().requestAuthorization(options: [
                                        .alert, .sound,
                                    ])) == true
                                stale = ok
                                denied = !ok
                                saving = false
                            }
                        })
                ).disabled(saving)
                Text(
                    "One local reminder per Mac after your next live check. This can’t detect an outage while Monitor is closed."
                ).font(.footnote).foregroundStyle(.secondary)
                if denied {
                    Text("Allow notifications in iPhone Settings and try again.").foregroundStyle(
                        HorizonStyle.warning)
                }
            } header: {
                Text("Mac health")
            } footer: {
                Text(
                    "Show the last Monitor reading for up to 24 hours on each Mac card and the latest Mac in the widget. Includes the Mac name and task status. Turning this off clears saved readings. Reminders follow a schedule. Live alerts require an open Monitor."
                )
            }

        }
    }

    struct LastHealth: View {
        let id: String
        @AppStorage(PhoneHealth.enabled) private var enabled = false
        @State private var reading: PhoneSummary?
        @Environment(\.scenePhase) private var phase
        var body: some View {
            Group {
                if enabled, phase == .active, let v = reading {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Label(
                                "Previous reading",
                                systemImage: v.warning ? "exclamationmark.triangle.fill" : "clock"
                            )
                            .foregroundStyle(v.warning ? HorizonStyle.warning : .secondary)
                            Spacer()
                            Text(v.measured, format: .dateTime.month(.abbreviated).day().hour().minute())
                        }.font(.caption)
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 20) { metrics(v) }
                            VStack(alignment: .leading) { metrics(v) }
                        }
                        if let task = v.task { Text(task).font(.caption.weight(.medium)) }
                    }.padding(12).frame(maxWidth: .infinity, alignment: .leading)
                        .background(.quaternary.opacity(0.42), in: .rect(cornerRadius: 15)).privacySensitive()
                }
            }.task(id: "\(id)-\(enabled)-\(phase == .active)") {
                reading = nil
                guard enabled, phase == .active else { return }
                while !Task.isCancelled {
                    reading = PhoneSummary.read(id)
                    try? await Task.sleep(for: .seconds(30))
                }
            }
        }
        @ViewBuilder func metrics(_ v: PhoneSummary) -> some View {
            if let cpu = v.cpu { metric("CPU", "\(cpu)%") }
            if let ram = v.memory { metric("Memory", "\(ram)%") }
            if let temp = v.degrees { metric("CPU temp", "\(temp)°C") }
        }
        func metric(_ name: String, _ text: String) -> some View {
            VStack(alignment: .leading, spacing: 3) {
                Text(name).font(.caption).foregroundStyle(.secondary)
                Text(text).font(.headline).monospacedDigit()
            }.accessibilityElement(children: .combine)
        }
    }
#endif
