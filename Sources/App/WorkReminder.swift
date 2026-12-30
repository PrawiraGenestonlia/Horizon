#if os(iOS)
    import SwiftUI
    import UserNotifications

    /// A user-requested local reminder. The phone cannot observe a remote
    /// job after Monitor disconnects, so the notification makes no status claim.
    @MainActor @Observable
    final class WorkReminder {
        static let shared = WorkReminder(overnight: false)
        static let overnight = WorkReminder(overnight: true)
        private let dayCheck: Bool
        private init(overnight: Bool) { dayCheck = overnight }
        private let center = UNUserNotificationCenter.current()
        private var requests = [String: UUID]()
        private var enabled = Set<String>()
        private var pending = Set<String>()
        private var issues = Set<String>()
        private func key(_ id: String) -> String {
            (dayCheck ? MonitorReminder.overnight(id) : .work(id)).identifier
        }

        func refresh(_ id: String) async {
            let previous = requests[id]
            let list = await center.pendingNotificationRequests()
            guard previous == requests[id], !pending.contains(id) else { return }
            if list.contains(where: { $0.identifier == key(id) }) {
                enabled.insert(id)
            } else {
                enabled.remove(id)
            }
        }

        func clear(_ id: String) {
            requests[id] = nil
            enabled.remove(id)
            pending.remove(id)
            issues.remove(id)
            center.removePendingNotificationRequests(withIdentifiers: [key(id)])
            center.removeDeliveredNotifications(withIdentifiers: [key(id)])
        }

        func toggle(_ id: String) {
            guard !pending.contains(id) else { return }
            if enabled.contains(id) {
                clear(id)
                return
            }
            let ticket = UUID()
            requests[id] = ticket
            pending.insert(id)
            issues.remove(id)
            Task {
                defer {
                    if requests[id] == ticket { pending.remove(id) }
                }
                do {
                    let granted = try await center.requestAuthorization(options: [.alert, .sound])
                    guard requests[id] == ticket else { return }
                    guard granted else {
                        issues.insert(id)
                        return
                    }
                    let content = UNMutableNotificationContent()
                    content.title = "Time to check in"
                    content.body =
                        dayCheck
                        ? "Check your connection on cellular when you’re ready."
                        : "Open Monitor for a fresh update."
                    content.sound = .default
                    try await center.add(
                        UNNotificationRequest(
                            identifier: key(id), content: content,
                            trigger: UNTimeIntervalNotificationTrigger(
                                timeInterval: dayCheck ? 86400 : 900, repeats: false)))
                    guard requests[id] == ticket else {
                        if requests[id] == nil { clear(id) }
                        return
                    }
                    enabled.insert(id)
                } catch {
                    if requests[id] == ticket { issues.insert(id) }
                }
            }
        }

        func scheduled(_ id: String) -> Bool { enabled.contains(id) }
        func busy(_ id: String) -> Bool { pending.contains(id) }
        func failed(_ id: String) -> Bool { issues.contains(id) }
    }

    struct RemindAboutWork: View {
        let id: String
        var overnight = false
        private var reminder: WorkReminder { overnight ? .overnight : .shared }
        var body: some View {
            VStack(alignment: .leading, spacing: 4) {
                Button(
                    reminder.scheduled(id)
                        ? "Cancel reminder" : (overnight ? "Remind me in 24 hours" : "Remind me in 15 minutes"),
                    systemImage: reminder.scheduled(id) ? "bell.slash" : "bell"
                ) { reminder.toggle(id) }
                .disabled(reminder.busy(id)).frame(minHeight: 44)
                Text(
                    reminder.failed(id)
                        ? "Couldn’t set a reminder. Check Notifications in Settings."
                        : (overnight
                            ? "One reminder on this iPhone. You start the test yourself."
                            : "A one-time reminder on this phone. Live updates stop when you leave Monitor.")
                )
                .font(.footnote).foregroundStyle(HorizonStyle.secondaryText)
            }.task(id: id) {
                while !Task.isCancelled {
                    await reminder.refresh(id)
                    do { try await Task.sleep(for: .seconds(30)) } catch { return }
                }
            }
        }
    }
#endif
