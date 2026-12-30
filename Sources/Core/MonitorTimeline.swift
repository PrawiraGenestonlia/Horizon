import Foundation

/// Changes observed in the foreground. Saved summaries contain counts and task
/// state only. Optional names and the comparison state never enter the archive.
public struct MonitorTimeline: Codable, Sendable {
    public struct Change: Codable, Identifiable, Sendable {
        public let id: UUID
        public let at: Date
        public let task: WatchedState?
        public let warnings: Int
        public let failed: Int
        public let namedIssues: Int
        public fileprivate(set) var resumedTask: Bool?
        public fileprivate(set) var recoveredCheck: Bool?
        private enum CodingKeys: CodingKey {
            case id, at, task, warnings, failed, namedIssues, resumedTask, recoveredCheck
        }
        public fileprivate(set) var liveChecks: [String] = []
        public fileprivate(set) var liveWarning: ServerVitals.Warning?
        public var showsWork: Bool {
            if liveWarning?.urgent == true { return false }
            return task?.needsReview == true || failed > 0 || namedIssues > 0 || !liveChecks.isEmpty
                || (task != nil && warnings == 0)
        }
        public var needsReview: Bool {
            warnings > 0 || failed > 0 || namedIssues > 0 || task?.needsReview == true
        }
        public var title: String {
            if let liveWarning, liveWarning.urgent { return liveWarning.title }
            if let task, task == .waiting || task == .failed { return task.label }
            if namedIssues > 0 || failed > 0 { return "Check needs attention" }
            if task == .unknown { return WatchedState.unknown.label }
            if let liveWarning { return liveWarning.title }
            if warnings > 0 { return "Mac health warning" }
            if recoveredCheck == true { return "Check passed again" }
            if resumedTask == true { return "Task resumed" }
            return task?.label ?? "No warnings reported"
        }
    }
    private enum CodingKeys: CodingKey { case changes }
    private struct CheckIdentity: Hashable, Sendable {
        let label: String
        let kind: SharedCheck.Kind
        init(_ check: SharedCheck) {
            label = check.label
            kind = check.kind
        }
    }
    private var previousChecks = Set<CheckIdentity>()
    private var work = WorkUpdates()
    private var lastObserved: Date?
    private var previousVisit: Change?

    public struct Comparison: Sendable {
        public let earlier: Date
        public let now: Date
        public let taskThen: WatchedState?
        public let taskNow: WatchedState?
        public let warningsThen: Int
        public let warningsNow: Int
    }

    /// Two observed readings only. No attribution to a specific job or a
    /// recovery during the interval when the phone was away.
    public func compare(with sample: ServerVitals, at now: Date) -> Comparison? {
        guard let old = previousVisit, old.at < now, now.timeIntervalSince(old.at) < 604800,
            sample.valid, now == lastObserved
        else { return nil }
        let compareTask = old.task != nil && sample.task != nil && old.task != sample.task
        guard compareTask || old.warnings != sample.warnings.count else { return nil }
        return Comparison(
            earlier: old.at, now: now,
            taskThen: compareTask ? old.task : nil, taskNow: compareTask ? sample.task : nil,
            warningsThen: old.warnings, warningsNow: sample.warnings.count)
    }
    private var previousWarnings = Set<ServerVitals.Warning>()
    public private(set) var changes: [Change] = []
    public init() {}

    /// Keep a quiet first reading for check-in history, not as an incident.
    public var events: [Change] {
        guard let initial = changes.last, !initial.needsReview, initial.task == nil,
            initial.liveChecks.isEmpty
        else { return changes }
        return Array(changes.dropLast())
    }

    public mutating func prune(at now: Date) {
        changes = Array(changes.filter { (0..<604800).contains(now.timeIntervalSince($0.at)) }.prefix(96))
        if let earlier = previousVisit, !changes.contains(where: { $0.id == earlier.id }) {
            previousVisit = nil
        }
        if changes.isEmpty {
            lastObserved = nil
            previousChecks = []
            work = WorkUpdates()
            previousWarnings = []
        }
    }
    @discardableResult public mutating func observe(
        _ sample: ServerVitals, at now: Date, newSession: Bool, liveDetails: Bool = false
    ) -> Bool {
        guard sample.valid else { return false }
        let previous = lastObserved ?? changes.first?.at
        if !newSession, let previous, now < previous { return false }
        prune(at: now)
        // A quiet period with duplicate readings is continuous. A long
        // interval without *any* reading is a break in our evidence.
        let boundary = newSession || (previous.map { now.timeIntervalSince($0) > 15 } ?? true)
        lastObserved = now
        let items = liveDetails ? sample.details ?? [] : []
        let checks = Set(items.map(CheckIdentity.init))
        let warnings = liveDetails ? Set(sample.warningKinds) : []
        let changedWarning = liveDetails && warnings != previousWarnings
        let labelsRemoved = !previousChecks.isSubset(of: checks)
        if boundary || labelsRemoved || (!liveDetails && (!previousChecks.isEmpty || !previousWarnings.isEmpty)) {
            // Never retain a label after the viewer loses that approval.
            for index in changes.indices {
                changes[index].liveChecks = []
                if boundary || !liveDetails { changes[index].liveWarning = nil }
            }
        }
        if boundary { previousVisit = changes.first }
        // Use the same pass evidence as the live check list. A cached success
        // or a gap in sharing must never become an observed recovery.
        if boundary || !liveDetails { work = WorkUpdates() }
        let events = liveDetails ? work.observe(sample, at: now) : []
        let updates = events.map { $0.label + ($0.recovered ? " · Available again" : " · Check failed") }
        let recovered = events.contains(where: \.recovered)
        previousChecks = checks
        previousWarnings = warnings
        var next = Change(
            id: UUID(), at: now, task: sample.task, warnings: sample.warnings.count,
            failed: sample.checks?.failed ?? 0,
            namedIssues: sample.details?.filter { $0.state == .missing }.count ?? 0)
        if !boundary && changes.first?.task == .waiting && sample.task == .running {
            next.resumedTask = true
        }
        if recovered && !boundary { next.recoveredCheck = true }
        if liveDetails {
            next.liveChecks = updates
            next.liveWarning = sample.warningKinds.first
        }
        if let old = changes.first, updates.isEmpty && !changedWarning,
            !boundary && next.task == old.task && next.warnings == old.warnings
                && next.failed == old.failed && next.namedIssues == old.namedIssues
        {
            return false
        }
        changes = [next] + changes.prefix(95)
        return true
    }
}
