import Foundation

#if SWIFT_PACKAGE
    import HorizonKit
#endif

/// Standalone presentation checks. The app never constructs these readings.
@main
enum CheckDashboard {
    static func main() {
        let now = Date(timeIntervalSince1970: 34_860)
        var hour = ReadingHistory()
        precondition(hour.completed(at: now).isEmpty)
        // Same 3-second cadence as ServerWatch. The current minute is live.
        for tick in 0..<1200 {
            let date = now - Double(1200 - tick) * 3
            hour.record(date, critical: false, warning: tick >= 1020 ? "Memory pressure" : nil)
        }
        hour.record(now, critical: true, warning: nil)
        let past = hour.completed(at: now)
        precondition(past.count == 60)
        precondition(past[0].date == now - 3600 && past[59].date == now - 60)
        precondition(past.prefix(51).allSatisfy { $0.mark == .pass })
        precondition(past.suffix(9).allSatisfy { $0.mark == .failed })
        let chosen = past[46]
        hour.record(now + 3, critical: false, warning: "Another warning")
        let next = hour.completed(at: now + 60)
        precondition(next[45] == chosen && next[59].mark == .critical)
        precondition(hour.completed(at: now + 3660).isEmpty)
        var sparse = ReadingHistory()
        sparse.record(now - 60, critical: false, warning: nil)
        sparse.record(now - 3, critical: false, warning: nil)
        let sparseHour = sparse.completed(at: now)
        precondition(sparseHour[58].mark == .missing && sparseHour[59].mark == .incomplete)
        for offset in stride(from: 9, through: 57, by: 6) {
            sparse.record(now - Double(offset), critical: false, warning: nil)
        }
        precondition(sparse.completed(at: now)[59].mark == .pass)
        sparse.record(now - 8, critical: false, warning: "Memory pressure")
        sparse.record(now - 12, critical: false, warning: "Older warning")
        precondition(sparse.completed(at: now)[59].name == "Memory pressure")
        sparse.record(now - 40, critical: true, warning: nil)
        sparse.record(now - 1, critical: false, warning: nil)
        precondition(sparse.completed(at: now)[59].mark == .critical)
        sparse.record(now - 7200, critical: true, warning: nil)
        precondition(sparse.completed(at: now - 7100).isEmpty)

        var sample = ServerVitals()
        func view(_ live: Bool = true, mayOpen: Bool = false, unlock: Bool = false) -> ServerPage {
            ServerPage.monitor(sample, at: now, live: live, canOpenDesktop: mayOpen, canRequestUnlock: unlock)
        }
        precondition(view().rows.map(\.id) == [.health])
        precondition(OptionalChecks.heading(hasChecks: false, tracking: false) == nil)
        precondition(OptionalChecks.heading(hasChecks: true, tracking: false) == "Checks")
        precondition(OptionalChecks.heading(hasChecks: false, tracking: true) == "Tracked task")
        precondition(ServerLine.traffic(sample) == nil)
        sample.download = 0
        precondition(view().rows.last?.supporting == "Down 0 B/s")
        sample.upload = 800
        precondition(view().rows.last?.supporting == "Up 800 B/s  ·  Down 0 B/s")
        sample.download = nil
        precondition(view().rows.last?.supporting == "Up 800 B/s")
        sample.upload = nil
        precondition(view().rows.map(\.id) == [.health])
        sample.cpu = 24
        precondition(view().rows.first?.supporting == "CPU 24%")
        sample.memory = 60
        sample.battery = 93
        sample.plugged = true
        sample.networkAvailable = true
        precondition(view().rows.map(\.id) == [.health, .power, .network])
        precondition(view().rows.first?.supporting == "CPU 24%  ·  Memory 60%")
        precondition(view().rows.last?.id == .network && view().rows.last?.supporting == nil)
        precondition(view().rows.first(where: { $0.id == .power })?.supporting == "Battery 93%")
        sample = ServerVitals()
        precondition(view().rows.first?.supporting == nil)
        sample.desktopLocked = true
        precondition(!view().guidance.contains("desktop") && view(mayOpen: true).guidance.contains("desktop"))
        precondition(view(mayOpen: true, unlock: true).guidance.contains("Verify your identity"))
        precondition(!view(unlock: true).guidance.contains("Verify your identity"))
        precondition(!view(false, mayOpen: true, unlock: true).guidance.contains("Verify your identity"))
        // Live Monitor with valid control permission, a missing saved screen,
        // two healthy app checks and a separate sign-in offer.
        sample.desktopHold = .display
        sample.checks = CheckCounts(apps: 2, running: 2, services: 0, responding: 0, pending: 0)
        let missingDisplay = view(unlock: true)
        precondition(missingDisplay.headline == "Your Mac is locked")
        precondition(missingDisplay.explainsDisplay && missingDisplay.guidance.contains("Unlock Mac"))
        precondition(!missingDisplay.guidance.contains("open its desktop"))
        precondition(!view().explainsDisplay && !view(false, unlock: true).explainsDisplay)
        sample.heat = 3
        precondition(view(unlock: true).focus == .health && !view(unlock: true).explainsDisplay)
        sample.heat = 0
        sample.desktopLocked = false
        precondition(!view(unlock: true).explainsDisplay && !view().guidance.contains("Unlock Mac"))
        sample.desktopHold = nil
        sample.checks = nil
        precondition(!view(mayOpen: true, unlock: true).guidance.contains("Verify your identity"))
        sample.checks = CheckCounts(apps: 1, running: 0, services: 1, responding: 1, pending: 1)
        precondition(view().rows.first(where: { $0.id == .work })?.tone == .waiting)
        sample.checks = CheckCounts(apps: 1, running: 0, services: 1, responding: 1, pending: 0)
        precondition(view().focus == .work && view().rows[1].tone == .caution)
        sample.checks = nil
        precondition(view().rows.map(\.id) == [.health] && view(false).snapshot)
        sample.details = [
            SharedCheck(label: "Editor", kind: .app, state: .available, lastGood: now),
            SharedCheck(label: "Player", kind: .app, state: .checking, lastGood: nil),
        ]
        precondition(view().rows.first { $0.id == .work }?.supporting == "2 app checks")
        precondition(view().rows.first { $0.id == .work }?.tone == .waiting)
        sample.details = [SharedCheck(label: "Player", kind: .app, state: .missing, lastGood: now)]
        precondition(view().rows.first { $0.id == .work }?.supporting == "1 app check")
        precondition(view().focus == .work)
        precondition(view().headline == "Player is closed")
        precondition(view(false).headline == "Player was closed")
        precondition(view(mayOpen: true).guidance.contains("Open Desktop"))
        precondition(!view().guidance.contains("Open Desktop"))
        sample.desktopLocked = true
        precondition(!view(mayOpen: true).guidance.contains("Open Desktop"))
        sample.desktopLocked = false
        sample.details = nil
        precondition(!view().rows.contains { $0.id == .work })
        precondition(view().inspectedTopic(.work) == .health)
        sample.heat = 3
        precondition(view().rows.first?.tone == .critical)
        sample.lowStorage = true
        sample.task = .waiting
        precondition(view().focus == .health && view().headline == "Your Mac is critically hot")
        precondition(view().inspectedTopic(nil) == .health)
        precondition(view().inspectedTopic(.work) == .work)
        sample.lowStorage = nil
        sample.heat = 0
        sample.battery = 99
        sample.plugged = false
        precondition(view().focus == .work && view().headline == "Your task needs input")
        precondition(view().inspectedTopic(nil) == .work)
        precondition(view().inspectedTopic(.health) == .health)
        precondition(view().guidance.contains("battery"))
        sample.battery = 10
        precondition(view().focus == .health && view().headline == "Your Mac’s battery is low")
        sample.plugged = true
        sample.desktopLocked = true
        precondition(view().guidance.contains("Unlock"))
        precondition(view(mayOpen: true, unlock: true).guidance.contains("Unlock Mac"))
        precondition(!view(unlock: true).guidance.contains("Unlock Mac"))
        precondition(!view(false, mayOpen: true, unlock: true).guidance.contains("Unlock Mac"))
        sample.checks = CheckCounts(apps: 1, running: 0, services: 1, responding: 1, pending: 0)
        precondition(view().rows.first(where: { $0.id == .work })?.supporting == "A check also failed")
        sample.checks = nil
        precondition(view().rows.first(where: { $0.id == .work })?.supporting == nil)
        sample.task = .running
        precondition(view().headline == "Your task is running")
        precondition(view().rows.first(where: { $0.id == .work })?.title == "Tracked task")
        sample.task = nil
        precondition(!view().rows.contains(where: { $0.id == .work }))
        sample.task = .finished
        precondition(view().headline == "Your task finished" && view(false).snapshot)
        sample.task = .appClosed
        precondition(!view().headline.contains("finished"))
        let summary = DeviceAvailability([
            .init(enrolled: true, enabled: true, healthOnly: false, desktop: true, monitor: true),
            .init(enrolled: true, enabled: false, healthOnly: false, desktop: true, monitor: true),
        ])
        precondition(summary.mixed && summary.ready == 1 && summary.paused == 1)
        precondition(summary.headline == "1 of 2 devices ready")
        print(
            "Dashboard checks passed for history, health readings, competing warnings, optional checks, device readiness and lock state."
        )
    }
}
