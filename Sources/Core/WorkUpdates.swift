import Foundation

/// Live presentation only. A missing item is no longer shared, never a
/// recovery. A new connection starts with no assumptions about earlier work.
public struct WorkUpdates: Sendable {
    public struct Event: Equatable, Sendable {
        public let date: Date
        public let kind: SharedCheck.Kind
        public let label: String
        public let recovered: Bool
    }

    private struct Incident: Sendable {
        let kind: SharedCheck.Kind
        let since: Date
        var previousPass: Date?
    }
    private var open: [String: Incident] = [:]
    private var recoveries: [String: Event] = [:]
    private var last: Date?
    public private(set) var task: WatchedState?
    public private(set) var taskObserved: Date?
    public init() {}

    public func firstMiss(_ item: SharedCheck) -> Date? {
        guard item.state == .missing, let incident = open[item.id], incident.kind == item.kind else { return nil }
        return incident.since
    }

    /// Show one compact update. The full list remains in Activity.
    public var latestRecovery: Event? {
        recoveries.values.max { ($0.date, $0.label) < ($1.date, $1.label) }
    }

    public func recovery(for item: SharedCheck) -> Event? {
        guard item.state == .available, let update = recoveries[item.id], update.kind == item.kind else { return nil }
        return update
    }

    @discardableResult
    public mutating func observe(_ sample: ServerVitals, at date: Date) -> [Event] {
        guard sample.valid, last.map({ date > $0 }) ?? true else { return [] }
        if let last, date.timeIntervalSince(last) > 15 { self = Self() }
        last = date
        if task != sample.task {
            task = sample.task
            taskObserved = task == nil ? nil : date
        }
        let items = sample.details ?? []
        open = open.filter { key, issue in
            items.contains { $0.id == key && $0.kind == issue.kind }
        }
        recoveries = recoveries.filter { key, event in
            date.timeIntervalSince(event.date) < 60
                && items.contains { $0.id == key && $0.kind == event.kind && $0.state == .available }
        }
        var events = [Event]()
        for item in items {
            switch item.state {
            case .checking: continue
            case .missing:
                if var issue = open[item.id] {
                    // The host can see a pass between two phone readings. A
                    // subsequent replay of that pass cannot close this miss.
                    if let pass = item.lastGood, issue.previousPass.map({ pass > $0 }) ?? true {
                        issue.previousPass = pass
                        open[item.id] = issue
                    }
                    continue
                }
                open[item.id] = Incident(kind: item.kind, since: date, previousPass: item.lastGood)
                events.append(Event(date: date, kind: item.kind, label: item.label, recovered: false))
            case .available:
                guard let issue = open[item.id], let pass = item.lastGood,
                    issue.previousPass.map({ pass > $0 }) ?? true
                else { continue }
                open[item.id] = nil
                let event = Event(date: date, kind: item.kind, label: item.label, recovered: true)
                events.append(event)
                recoveries[item.id] = event
            }
        }
        return events
    }
}

extension WatchedState {
    public var canRemind: Bool {
        self == .running || self == .waiting || self == .appOpen
    }
}
