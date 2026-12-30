#if os(iOS)
    import SwiftUI
    import Security
    import UserNotifications

    @MainActor enum MonitorHistory {
        static let keep = "monitor.keepTimeline"
        static let remind = "monitor.remindWhenStale"
        private static let service = "Horizon.MonitorHistory.1"
        private static let lastNotice = MonitorReminder.stalePrefix
        private static var scheduled = [String: Date]()
        private static var current = [String: MonitorTimeline]()
        private static func query(_ id: String?) -> [String: Any] {
            var q: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: service, kSecAttrSynchronizable as String: false,
            ]
            if let id { q[kSecAttrAccount as String] = id }
            return q
        }
        static func read(_ id: String) -> MonitorTimeline {
            guard UserDefaults.standard.bool(forKey: keep) else { return .init() }
            if var cached = current[id] {
                cached.prune(at: .now)
                return cached
            }
            var q = query(id)
            q[kSecReturnData as String] = true
            var output: CFTypeRef?
            guard SecItemCopyMatching(q as CFDictionary, &output) == errSecSuccess,
                let data = output as? Data, data.count < 64000,
                var value = try? JSONDecoder().decode(MonitorTimeline.self, from: data)
            else { return .init() }
            value.prune(at: .now)
            return value
        }
        static func record(_ sample: ServerVitals, id: String, at date: Date, first: Bool) {
            if first {
                UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: [lastNotice + id])
            }
            if UserDefaults.standard.bool(forKey: remind),
                scheduled[id].map({ date.timeIntervalSince($0) > 45 }) ?? true
            {
                scheduled[id] = date
                let content = UNMutableNotificationContent()
                content.title = "Time for a fresh reading"
                content.body = "No Monitor update for about an hour. Open Horizon to check your Mac."
                content.sound = .default
                let request = UNNotificationRequest(
                    identifier: lastNotice + id, content: content,
                    trigger: UNTimeIntervalNotificationTrigger(timeInterval: 3600, repeats: false))
                UNUserNotificationCenter.current().add(request) { error in
                    Task { @MainActor in
                        if scheduled[id] == nil || !UserDefaults.standard.bool(forKey: remind) {
                            let center = UNUserNotificationCenter.current()
                            center.removePendingNotificationRequests(withIdentifiers: [lastNotice + id])
                            center.removeDeliveredNotifications(withIdentifiers: [lastNotice + id])
                        } else if error != nil, scheduled[id] == date {
                            scheduled[id] = nil
                        }
                    }
                }
            }
            guard UserDefaults.standard.bool(forKey: keep) else { return }
            var journal = read(id)
            guard journal.observe(sample, at: date, newSession: first) else {
                current[id] = journal
                return
            }
            guard let bytes = try? JSONEncoder().encode(journal) else { return }
            var q = query(id)
            let attrs: [String: Any] = [
                kSecValueData as String: bytes,
                kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
            ]
            var result = SecItemUpdate(q as CFDictionary, attrs as CFDictionary)
            if result == errSecItemNotFound {
                q.merge(attrs) { _, new in new }
                result = SecItemAdd(q as CFDictionary, nil)
            }
            if result == errSecSuccess { current[id] = journal }
        }
        static func clear(_ id: String? = nil) {
            if let id { current[id] = nil } else { current.removeAll() }
            SecItemDelete(query(id) as CFDictionary)
        }
        nonisolated static func cancel(_ id: String?) {
            Task { @MainActor in
                let center = UNUserNotificationCenter.current()
                if let id {
                    scheduled[id] = nil
                    WorkReminder.shared.clear(id)
                    WorkReminder.overnight.clear(id)
                    center.removePendingNotificationRequests(withIdentifiers: [lastNotice + id])
                    center.removeDeliveredNotifications(withIdentifiers: [lastNotice + id])
                } else {
                    scheduled.removeAll()
                    let ids = await center.pendingNotificationRequests().map(\.identifier).filter {
                        $0.hasPrefix(lastNotice)
                    }
                    let delivered = await center.deliveredNotifications().map(\.request.identifier).filter {
                        $0.hasPrefix(lastNotice)
                    }
                    guard !UserDefaults.standard.bool(forKey: remind) else { return }
                    center.removePendingNotificationRequests(withIdentifiers: ids)
                    center.removeDeliveredNotifications(withIdentifiers: delivered)
                }
            }
        }
    }

    struct CheckInComparison: View {
        let reading: MonitorTimeline.Comparison

        var body: some View {
            VStack(alignment: .leading, spacing: 12) {
                Text("Since your last check-in").font(.headline).accessibilityAddTraits(.isHeader)
                observation("Now", at: reading.now, task: reading.taskNow, warnings: reading.warningsNow)
                observation(
                    "Previous reading", at: reading.earlier, task: reading.taskThen, warnings: reading.warningsThen
                )
                Text("Only these two readings are compared. Changes in between are unknown.")
                    .font(.footnote).foregroundStyle(HorizonStyle.secondaryText)
            }.frame(maxWidth: .infinity, alignment: .leading)
        }

        private func observation(_ title: String, at date: Date, task: WatchedState?, warnings: Int) -> some View {
            VStack(alignment: .leading, spacing: 4) {
                let time = Text(date, format: .dateTime.month().day().hour().minute())
                    .monospacedDigit().foregroundStyle(HorizonStyle.secondaryText)
                ViewThatFits(in: .horizontal) {
                    HStack {
                        Text(title).fixedSize()
                        Spacer()
                        time.fixedSize()
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title)
                        time
                    }
                }.font(.subheadline)
                if let task { Text(task.label).font(.body.weight(.semibold)) }
                if reading.warningsThen != reading.warningsNow {
                    Text("Health warnings · \(warnings)").font(.body.monospacedDigit())
                }
            }.accessibilityElement(children: .combine)
        }
    }

    struct TimelineDisclosure: View {
        let id: String
        let received: Date
        @AppStorage(MonitorHistory.keep) private var keep = false
        @State private var show = false
        var body: some View {
            if keep {
                DisclosureGroup("Recent check-ins", isExpanded: $show) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Only readings observed while Monitor was open. Gaps mean the status was unknown.")
                            .font(.footnote).foregroundStyle(.secondary)
                        ForEach(MonitorHistory.read(id).changes) { change in
                            HStack {
                                Text(change.title)
                                    .foregroundStyle(change.needsReview ? HorizonStyle.warning : Color.primary)
                                Spacer()
                                Text(change.at, format: .dateTime.month().day().hour().minute()).foregroundStyle(
                                    .secondary)
                            }.font(.subheadline).accessibilityElement(children: .combine)
                        }
                    }.padding(.top, 10)
                }.padding(.horizontal, 5)
            }
        }
    }
#endif
