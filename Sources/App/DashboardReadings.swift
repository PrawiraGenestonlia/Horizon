import Foundation

#if SWIFT_PACKAGE
    import HorizonKit
#endif

enum VitalText {
    static func percent(_ value: Int?) -> String { value.map { "\($0)%" } ?? "—" }
    static func speed(_ value: Int?) -> String {
        guard let value else { return "—" }
        if value < 1000 { return "\(value) B/s" }
        let scale = value >= 1_000_000_000 ? 1e9 : value >= 1_000_000 ? 1e6 : 1e3
        let suffix = scale == 1e9 ? "GB/s" : scale == 1e6 ? "MB/s" : "KB/s"
        return (Double(value) / scale).formatted(.number.precision(.fractionLength(0...1))) + " " + suffix
    }
    static func measurement(_ value: Double, _ unit: String) -> String {
        value.formatted(.number.precision(.fractionLength(1))) + " " + unit
    }
}

/// Presentation for the dashboard and authenticated Monitor. Its rows are built
/// exclusively from the readings already available to the current screen.
enum ServerTopic: String, Identifiable, Hashable {
    case desktop, power, health, network, work
    var id: Self { self }
}

enum ReadingTone {
    case normal, good, caution, critical, waiting, paused, unknown
}

struct ServerLine: Identifiable {
    let id: ServerTopic
    let title: String
    let value: String
    let tone: ReadingTone
    let note: String
    var time: Date? = nil
    var supporting: String? = nil

    static func utilization(_ sample: ServerVitals) -> String? {
        summary([sample.cpu.map { "CPU \($0)%" }, sample.memory.map { "Memory \($0)%" }])
    }

    static func traffic(_ sample: ServerVitals) -> String? {
        summary([
            sample.upload.map { "Up " + VitalText.speed($0) },
            sample.download.map { "Down " + VitalText.speed($0) },
        ])
    }

    private static func summary(_ values: [String?]) -> String? {
        let readings = values.compactMap { $0 }
        return readings.isEmpty ? nil : readings.joined(separator: "  ·  ")
    }
}

/// Without an approved reading or local configuration there is no row to show.
enum OptionalChecks {
    static func heading(hasChecks: Bool, tracking: Bool) -> String? {
        if hasChecks { return "Checks" }
        return tracking ? "Tracked task" : nil
    }
}

struct ServerPage {
    let title: String
    let headline: String
    let guidance: String
    let state: String
    let tone: ReadingTone
    let date: Date?
    let rows: [ServerLine]
    let focus: ServerTopic
    var snapshot = false
    var explainsDisplay = false

    /// Preserve explicit selection through refresh. Never retain a removed row.
    func inspectedTopic(_ selected: ServerTopic?) -> ServerTopic? {
        if let selected, rows.contains(where: { $0.id == selected }) { return selected }
        if (tone == .critical || tone == .caution), rows.contains(where: { $0.id == focus }) { return focus }
        return rows.first(where: { $0.id == .work })?.id
            ?? rows.first(where: { $0.id == .health })?.id ?? rows.first?.id
    }
}

/// Both screens order the evidence they have, without inferring desktop access
/// or a successful job from a healthy Mac. The host uses its debounced alerts.
enum OverviewPriority: Equatable {
    case health, task, check, access

    static func first(urgent: Bool, hasHealthWarning: Bool, task: WatchedState?, failedCheck: Bool) -> Self {
        if urgent { return .health }
        if task == .waiting || task == .failed { return .task }
        if failedCheck { return .check }
        if task == .unknown { return .task }
        if hasHealthWarning { return .health }
        return task == nil ? .access : .task
    }
}

extension WatchedState {
    var impact: String {
        switch self {
        case .waiting: "Your task needs input"
        case .failed: "Your task failed"
        case .running: "Your task is running"
        case .finished: "Your task finished"
        case .unknown: "No recent task update"
        case .appOpen: "The watched app is open"
        case .appClosed: "The watched app closed"
        }
    }

    func nextStep(locked: Bool) -> String {
        switch self {
        case .waiting: locked ? "Unlock the Mac to answer the prompt." : "Return to the task window to continue."
        case .failed: "Review the command’s output on the Mac."
        case .running: "Horizon will show the result when the command ends."
        case .finished: "The command reported success."
        case .unknown: "Check the original app for the result."
        case .appOpen: "Horizon can see that the app is open. Check the app for progress."
        case .appClosed: "Check the result on your Mac."
        }
    }
}

struct DeviceAvailability {
    let ready: Int
    let total: Int
    let paused: Int
    let monitorOnly: Int

    init(_ viewers: [ServerReadiness.Viewer]) {
        total = viewers.count
        ready = viewers.filter { $0.state == .desktop || $0.state == .monitor }.count
        paused = viewers.filter { $0.state == .paused }.count
        monitorOnly = viewers.filter { $0.state == .monitor }.count
    }
    var mixed: Bool { total > 1 && ready > 0 && (ready < total || (monitorOnly > 0 && monitorOnly < ready)) }
    var count: String { "\(ready) of \(total) ready" }
    var headline: String { "\(ready) of \(total) devices ready" }
    var detail: String {
        var lines: [String] = []
        if ready > monitorOnly { lines.append("Desktop · \(ready - monitorOnly)") }
        if monitorOnly > 0 { lines.append("Monitor only · \(monitorOnly)") }
        if paused > 0 { lines.append("Paused · \(paused)") }
        if total > ready + paused { lines.append("Needs setup · \(total - ready - paused)") }
        return lines.joined(separator: "   ")
    }
}

extension ServerPage {
    static let missingUnlockDisplay =
        "Your saved display may be asleep. Tap Unlock Mac to check again before signing in."

    /// Only use the values supplied by the existing monitor approval. In
    /// particular, desktop readiness cannot be inferred from a health reading.
    static func monitor(
        _ sample: ServerVitals, at time: Date, live: Bool, canOpenDesktop: Bool, canRequestUnlock: Bool = false
    ) -> Self {
        let locked = sample.desktopLocked == true
        let items = sample.details ?? []
        let checksTitle = OptionalChecks.heading(
            hasChecks: !items.isEmpty || sample.checks?.valid == true, tracking: sample.task != nil)
        let missing = items.first { $0.state == .missing }
        let failed = (sample.checks?.failed ?? 0) > 0 || missing != nil
        let pending = (sample.checks?.pending ?? 0) > 0 || items.contains { $0.state == .checking }
        let taskIssue = sample.task?.needsReview == true
        let workTone: ReadingTone = failed || taskIssue ? .caution : pending ? .waiting : .good
        let workValue =
            taskIssue
            ? sample.task?.label ?? "Needs attention"
            : failed ? "Check failed" : pending ? "Checking…" : sample.task?.label ?? "Checks passed"
        var rows = [ServerLine]()
        let health = sample.warningKinds.first
        let healthTone: ReadingTone = health == .criticalHeat ? .critical : health == nil ? .good : .caution
        let priority = OverviewPriority.first(
            urgent: health?.urgent == true, hasHealthWarning: health != nil,
            task: sample.task, failedCheck: failed)
        let focus: ServerTopic
        let headline: String
        let advice: String
        var explainsDisplay = false
        if priority == .health, let health {
            focus = .health
            headline = health.title
            advice = health.guidance
        } else if priority == .task, let task = sample.task {
            focus = .work
            headline = task.impact
            if let health {
                advice = health == .onBattery ? "On battery. Your Mac may sleep." : health.message
            } else if task == .running {
                advice = live ? "Keep Monitor open to see when it finishes." : "Refresh to check for a result."
            } else if task == .waiting && !locked && canOpenDesktop {
                advice = "Open Desktop to answer the prompt."
            } else {
                advice =
                    task == .waiting && locked && canRequestUnlock && canOpenDesktop && live
                    ? "Choose Unlock Mac, then open the desktop to answer the prompt."
                    : task.nextStep(locked: locked)
            }
        } else if let missing {
            focus = .work
            if missing.kind == .app {
                headline = live ? "\(missing.label) is closed" : "\(missing.label) was closed"
                advice = !live ? "Refresh to see if the app has reopened."
                    : locked ? "The Mac is locked. Sign in there to reopen the app."
                    : canOpenDesktop && sample.desktopHold == nil && sample.desktopLocked == false
                        ? "Open Desktop to check the app on your Mac."
                        : "Reopen the app on your Mac. Monitor will show when it’s running."
            } else {
                headline = "\(missing.label) needs attention"
                advice = live ? missing.condition : "Refresh to check its current status."
            }
        } else if failed {
            focus = .work
            headline = "A check failed"
            advice = "Open Checks for the latest result."
        } else if live && sample.desktopLocked == nil && canOpenDesktop {
            focus = .health
            headline = "Monitoring is live"
            advice = "Waiting for macOS to confirm desktop access."
        } else if live && locked && sample.desktopHold == .display && canRequestUnlock {
            focus = .health
            headline = "Your Mac is locked"
            advice = missingUnlockDisplay
            explainsDisplay = true
        } else if live && sample.desktopHold != nil {
            focus = .health
            headline = locked ? "Your Mac is locked" : "Monitoring is live"
            advice = "You can keep checking your Mac while desktop access is paused."
        } else if locked {
            focus = .health
            headline = "Your Mac is locked"
            if live && canOpenDesktop && canRequestUnlock {
                advice = "Verify your identity to unlock this Mac and open its desktop."
            } else {
                advice =
                    canOpenDesktop
                    ? "Unlock your Mac in person to open the desktop."
                    : "You can still check its status."
            }
        } else if !live {
            focus = .health
            headline = "A snapshot of your Mac"
            advice = "Refresh to request a new reading."
        } else {
            focus = .health
            headline = "Your Mac is awake"
            advice =
                pending
                ? "Some checks are still in progress."
                : canOpenDesktop
                    ? "Your screen stays private until you open the desktop."
                    : "You can check Mac health without sharing the screen."
        }
        rows.append(
            .init(
                id: .health, title: "Mac health",
                value: health?.shortLabel ?? "No alerts",
                tone: healthTone, note: health?.message ?? "", time: time,
                supporting: ServerLine.utilization(sample)))
        if let checksTitle {
            let apps = items.filter { $0.kind == .app }.count
            let appCount: String? = apps == 0 ? nil : apps == 1 ? "1 app check" : "\(apps) app checks"
            let secondIssue: String? =
                taskIssue && failed
                ? missing.map { "\($0.label) also needs attention" } ?? "A check also failed" : nil
            rows.append(
                .init(
                    id: .work, title: checksTitle, value: workValue, tone: workTone,
                    note: sample.task == nil
                        ? "These checks are shared by your Mac."
                        : "Task output stays on the Mac.", time: time,
                    supporting: secondIssue ?? appCount))
        }
        if sample.plugged != nil || sample.battery != nil || sample.keepAwake != nil || sample.watts != nil {
            let power =
                sample.plugged.map { $0 ? "Plugged in" : "On battery" } ?? sample.watts.map {
                    $0.formatted(.number.precision(.fractionLength(1))) + " W"
                } ?? "Power"
            rows.append(
                .init(
                    id: .power, title: "Power", value: power, tone: sample.plugged == false ? .caution : .normal,
                    note: sample.keepAwake.map { $0 ? "Idle sleep is paused." : "Keep awake is off." }
                        ?? "Last power reading from this Mac.", time: time,
                    supporting: sample.battery.map { "Battery \($0)%" }
                        ?? sample.keepAwake.map { $0 ? "Idle sleep paused" : "Normal sleep" }))
        }
        if sample.upload != nil || sample.download != nil || sample.networkAvailable != nil {
            rows.append(
                .init(
                    id: .network, title: "Network",
                    value: sample.networkAvailable.map { $0 ? "Connected" : "Offline" } ?? "Traffic",
                    tone: sample.networkAvailable.map { $0 ? .good : .caution } ?? .normal,
                    note: "Upload and download rates measured on your Mac.", time: time,
                    supporting: ServerLine.traffic(sample)))
        }
        return Self(
            title: "Home", headline: headline, guidance: advice, state: live ? "Live monitoring" : "Snapshot",
            tone: focus == .work ? workTone : healthTone, date: time, rows: rows, focus: focus, snapshot: !live,
            explainsDisplay: explainsDisplay)
    }
}

/// A view-only aggregation of readings that were actually displayed.
/// Nothing is persisted, requested from a peer, or carried to another session.
enum HealthMinute: Equatable {
    case pass, failed, critical, missing, incomplete
    var explanation: String {
        switch self {
        case .pass: "No health warnings"
        case .failed: "Health warning"
        case .critical: "Critical thermal pressure"
        case .missing: "No readings"
        case .incomplete: "Partial readings"
        }
    }
}
struct MinuteReading: Identifiable, Equatable {
    let date: Date
    let mark: HealthMinute
    let name: String
    var id: Date { date }
}

struct ReadingHistory {
    private struct Minute {
        // At most 60 observations per bucket. A delayed reading can repair
        // an earlier gap, but a later passing check cannot erase a warning.
        var observations: [Int: Date] = [:]
        var mark: HealthMinute = .pass
        var warningAt: Date?
        var warning: String?

        func complete(start: Date) -> Bool {
            let times = observations.values.sorted()
            guard let first = times.first, let last = times.last,
                first <= start + 7, last >= start + 53 else { return false }
            return zip(times, times.dropFirst()).allSatisfy { $1.timeIntervalSince($0) <= 8 }
        }
    }
    private var minutes: [Date: Minute] = [:]
    private var last: Date?
    private func start(_ date: Date) -> Date {
        Date(timeIntervalSince1970: floor(date.timeIntervalSince1970 / 60) * 60)
    }
    mutating func record(_ date: Date, critical: Bool, warning: String?) {
        let bucket = start(date)
        if let last, bucket < start(last) - 3600 { return }
        var minute = minutes[bucket] ?? Minute()
        let second = Int(date.timeIntervalSince(bucket))
        minute.observations[second] = max(date, minute.observations[second] ?? date)
        if critical {
            minute.mark = .critical
            minute.warning = nil
        } else if let warning, minute.mark != .critical, minute.warningAt.map({ $0 < date }) ?? true {
            minute.mark = .failed
            minute.warning = warning
            minute.warningAt = date
        }
        minutes[bucket] = minute
        guard last.map({ $0 < date }) ?? true else { return }
        if last.map(start) != bucket { minutes = minutes.filter { $0.key >= bucket - 3600 } }
        last = date
    }
    func completed(at now: Date) -> [MinuteReading] {
        let end = start(now)
        guard minutes.keys.contains(where: { $0 < end && $0 >= end - 3600 }) else { return [] }
        return (1...60).reversed().map { count in
            let date = end - Double(count * 60)
            guard let bucket = minutes[date] else {
                return MinuteReading(date: date, mark: .missing, name: "Mac health")
            }
            let mark: HealthMinute = bucket.mark == .pass && !bucket.complete(start: date) ? .incomplete : bucket.mark
            return MinuteReading(date: date, mark: mark, name: bucket.warning ?? "Mac health")
        }
    }
}
