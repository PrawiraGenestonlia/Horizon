import Foundation
import Testing

@testable import HorizonKit

private func observedCheck(_ state: SharedCheck.State, pass: Date? = nil, kind: SharedCheck.Kind = .app)
    -> ServerVitals
{
    var v = ServerVitals()
    v.details = [.init(label: "Build", kind: kind, state: state, lastGood: pass)]
    return v
}

@Test func activityRequiresFreshSuccessAndHonorsLossOfSharing() {
    let start = Date()
    var timeline = MonitorTimeline()
    func read(_ state: SharedCheck.State, _ seconds: Double, _ pass: Double?, fresh: Bool = false) {
        timeline.observe(
            observedCheck(state, pass: pass.map { start + $0 }), at: start + seconds,
            newSession: fresh, liveDetails: true)
    }
    read(.missing, 0, -10, fresh: true)
    read(.missing, 3, 1)
    read(.checking, 4, 1)
    read(.available, 5, 1)
    read(.available, 6, nil)
    #expect(!timeline.events.contains { $0.recoveredCheck == true })
    read(.available, 8, 7)
    read(.available, 9, 8)
    #expect(timeline.events.filter { $0.recoveredCheck == true }.count == 1)
    read(.missing, 10, 8)
    timeline.observe(ServerVitals(), at: start + 11, newSession: false, liveDetails: true)
    #expect(timeline.events.allSatisfy { $0.liveChecks.isEmpty })
    read(.available, 12, 11)
    read(.missing, 13, 11)
    read(.available, 14, 13, fresh: true)
    #expect(timeline.events.filter { $0.recoveredCheck == true }.count == 1)
    #expect(timeline.events.allSatisfy { $0.liveChecks.isEmpty })
}

@Test func widgetCopiesAreScopedEvenWithMatchingMacNames() {
    let a = UUID(), b = UUID(), now = Date()
    #expect(!MonitorEvidence.clearWidget(scoped: a, latest: b))
    #expect(MonitorEvidence.clearWidget(scoped: b, latest: b))
    #expect(MonitorEvidence.clearWidget(scoped: nil, latest: b))
    #expect(MonitorEvidence.clearWidget(scoped: a, latest: nil))
    func write(_ elapsed: Double, latest: UUID?, changed: Bool = false) -> Bool {
        MonitorEvidence.shouldWrite(measured: now + elapsed, previous: now, first: false,
            detailsChanged: changed, scoped: a, latest: latest)
    }
    #expect(write(3, latest: b))
    #expect(write(3, latest: nil))
    #expect(write(3, latest: a, changed: true))
    #expect(!write(-1, latest: b, changed: true))
    #expect(!write(59, latest: a))
    #expect(write(60, latest: a))
    #expect(write(86400, latest: a))
}

@Test func cellularRetestsNeverBorrowEarlierResults() {
    let now = Date()
    var checks = AwayCheck()
    checks.record(.desktop, route: .cellular, at: now, now: now)
    checks.record(.monitor, route: .cellular, at: now, now: now)
    checks.openedMonitor(afterDay: true, route: .cellular, at: now, now: now, elapsed: .seconds(2))
    checks.beginTest(.monitor)
    #expect(checks.recentOpening(at: now) == nil)
    #expect(checks.recentOvernight(at: now) == nil)
    #expect(checks.recent(.monitor, at: now) == nil)
    #expect(checks.recent(.desktop, at: now) != nil)
    checks.beginTest(.desktop)
    checks.record(.desktop, route: nil, at: now, now: now)
    #expect(checks.recent(.desktop, at: now) == nil)
}

@Test func liveMonitorGoesStaleBeforeTheTransportTimeout() {
    #expect(MonitorEvidence.isLive(age: .seconds(9)))
    #expect(!MonitorEvidence.isLive(age: .seconds(10)))
    #expect(!MonitorEvidence.isLive(age: .seconds(86_400)))
    #expect(!MonitorEvidence.isLive(age: .seconds(-1)))
}

@Test func workChangesRequireFreshPassAndRetainedAccess() {
    let start = Date()
    var items = WorkUpdates()
    let missing = observedCheck(.missing, pass: start - 10)
    #expect(items.observe(missing, at: start).count == 1)
    #expect(items.observe(missing, at: start + 3).isEmpty)
    #expect(items.observe(observedCheck(.checking), at: start + 6).isEmpty)
    #expect(items.observe(observedCheck(.available, pass: start - 10), at: start + 7).isEmpty)
    #expect(items.latestRecovery == nil)
    #expect(items.observe(observedCheck(.available, pass: start + 3), at: start + 2).isEmpty)
    let passing = observedCheck(.available, pass: start + 7)
    #expect(items.observe(passing, at: start + 8).first?.recovered == true)
    #expect(items.observe(passing, at: start + 11).isEmpty)
    #expect(items.latestRecovery?.label == "Build")
    items.observe(ServerVitals(), at: start + 14)
    #expect(items.latestRecovery == nil)
    #expect(items.observe(passing, at: start + 17).isEmpty)
}

@Test func disconnectRevocationAndReplacedChecksCannotProduceARecovery() {
    let start = Date()
    for removed in [false, true] {
        var items = WorkUpdates()
        items.observe(observedCheck(.missing), at: start)
        if removed { items.observe(ServerVitals(), at: start + 1) }
        items.observe(observedCheck(.available, pass: start + 2), at: start + (removed ? 4 : 16))
        #expect(items.latestRecovery == nil)
    }
    var items = WorkUpdates()
    items.observe(observedCheck(.missing), at: start)
    items.observe(observedCheck(.available, pass: start + 1, kind: .file), at: start + 3)
    #expect(items.latestRecovery == nil)
}

@Test func appCheckReconnectShowsOneVerifiedRecoveryThenRevocationClearsBothViews() throws {
    let time = Date(timeIntervalSince1970: 1_800_000_000)
    var activity = MonitorTimeline()
    var live = WorkUpdates()
    let down = observedCheck(.missing, pass: time - 30)
    let restored = observedCheck(.available, pass: time + 7)
    let item = try #require(restored.details?.first)
    func sample(_ reading: ServerVitals, _ seconds: Double, newSession: Bool = false) -> [WorkUpdates.Event] {
        if newSession { live = WorkUpdates() }
        activity.observe(reading, at: time + seconds, newSession: newSession, liveDetails: true)
        return live.observe(reading, at: time + seconds)
    }
    #expect(sample(down, 0, newSession: true).count == 1)
    #expect(sample(down, 4, newSession: true).first?.recovered == false)
    #expect(sample(observedCheck(.available, pass: time - 30), 6).isEmpty)
    #expect(live.recovery(for: item) == nil)
    #expect(sample(restored, 8).first?.recovered == true)
    #expect(sample(restored, 10).isEmpty)
    #expect(live.recovery(for: item)?.date == time + 8)
    #expect(activity.events.filter { $0.recoveredCheck == true }.count == 1)
    let replacement = try #require(observedCheck(.available, pass: time + 7, kind: .drive).details?.first)
    #expect(live.recovery(for: replacement) == nil)
    #expect(sample(ServerVitals(), 12).isEmpty)
    #expect(live.recovery(for: item) == nil)
    #expect(activity.events.allSatisfy { $0.liveChecks.isEmpty })
    #expect(sample(restored, 13).isEmpty)
}

@Test func taskObservationKeepsFirstSightTimeAndResetsWhenUnshared() {
    var updates = WorkUpdates()
    let now = Date()
    var v = ServerVitals()
    v.task = .running
    updates.observe(v, at: now)
    updates.observe(v, at: now + 3)
    #expect(updates.taskObserved == now)
    #expect(updates.task?.canRemind == true)
    v.task = .finished
    updates.observe(v, at: now + 5)
    #expect(updates.task?.canRemind == false)
    #expect(updates.taskObserved == now + 5)
    updates.observe(ServerVitals(), at: now + 7)
    #expect(updates.task == nil && updates.taskObserved == nil)
}
