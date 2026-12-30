import Foundation
import Testing

@testable import HorizonKit

@Test func remindersResolveOnlyThePairedMacOrShowThePicker() {
    let mac = "mac." + String(repeating: "ac", count: 16)
    let another = "mac." + String(repeating: "d", count: 32)
    for reminder in [MonitorReminder.work(mac), .overnight(mac), .stale(mac)] {
        let restored = MonitorReminder(identifier: reminder.identifier)
        #expect(restored == reminder)
        #expect(restored?.includes(mac) == true)
        #expect(restored?.includes(another) == false)
        #expect(restored?.includes("viewer." + mac.dropFirst(4)) == false)
    }
    let daily = MonitorReminder(identifier: "Horizon.LocalCheckIn")
    #expect(daily == .checkIn)
    #expect(daily?.includes(another) == true)
    #expect(daily?.includes("viewer." + mac.dropFirst(4)) == false)
    for invalid in [
        "", "Horizon.LocalCheckIn.extra", "Horizon.Overnight.", "Horizon.ReviewWork.mac.demo",
        "Horizon.StaleReading." + mac + ".", "Horizon.ReviewWork." + mac.uppercased(),
        "Horizon.Overnight.mac." + String(repeating: "g", count: 32), "horizon://check/" + mac,
    ] {
        #expect(MonitorReminder(identifier: invalid) == nil)
    }
}

@Test func monitoringGapsDoNotInferRecovery() {
    var journal = MonitorTimeline()
    var sample = ServerVitals()
    let start = Date()
    sample.task = .waiting
    sample.details = [.init(label: "Backup", kind: .drive, state: .missing, lastGood: nil)]
    journal.observe(sample, at: start, newSession: true, liveDetails: true)
    sample.task = .running
    sample.details = [.init(label: "Backup", kind: .drive, state: .available, lastGood: nil)]
    journal.observe(sample, at: start + 300, newSession: false, liveDetails: true)
    #expect(journal.changes.first?.resumedTask == nil)
    #expect(journal.changes.first?.recoveredCheck == nil)
    #expect(journal.changes.allSatisfy { $0.liveChecks.isEmpty })
    let late = journal.observe(sample, at: start + 1, newSession: false, liveDetails: true)
    #expect(!late)
    #expect(journal.changes.first?.at == start + 300)
    #expect(journal.compare(with: sample, at: start + 300)?.taskThen == .waiting)
}

@Test func quietIntervalsWithFreshSamplesStillHaveContinuity() {
    var journal = MonitorTimeline()
    var sample = ServerVitals()
    let start = Date()
    sample.task = .waiting
    for second in 0...20 {
        journal.observe(sample, at: start + Double(second) * 5, newSession: second == 0)
    }
    #expect(journal.changes.count == 1)
    sample.task = .running
    journal.observe(sample, at: start + 103, newSession: false)
    #expect(journal.changes.first?.resumedTask == true)
    #expect(journal.compare(with: sample, at: start + 103) == nil)
}

@Test func reusedLabelsAreNotRecoveries() {
    var journal = MonitorTimeline()
    var sample = ServerVitals()
    let start = Date()
    sample.details = [.init(label: "Studio", kind: .drive, state: .missing, lastGood: nil)]
    journal.observe(sample, at: start, newSession: true, liveDetails: true)
    sample.details = [.init(label: "Studio", kind: .app, state: .available, lastGood: nil)]
    journal.observe(sample, at: start + 3, newSession: false, liveDetails: true)
    #expect(journal.changes.first?.recoveredCheck == nil)
    #expect(journal.changes.allSatisfy { $0.liveChecks.isEmpty })
}

@Test func comparingVisitsRequiresCurrentConsentAndRespectsExpiry() throws {
    let date = Date()
    var sample = ServerVitals()
    var journal = MonitorTimeline()
    sample.task = .waiting
    sample.heat = 3
    sample.details = [.init(label: "Private label", kind: .drive, state: .missing, lastGood: nil)]
    journal.observe(sample, at: date, newSession: true, liveDetails: true)
    sample.details = nil
    sample.task = .running
    sample.heat = 0
    journal.observe(sample, at: date + 120, newSession: true)
    let delta = try #require(journal.compare(with: sample, at: date + 120))
    #expect(delta.taskThen == .waiting && delta.taskNow == .running)
    #expect(delta.warningsThen == 1 && delta.warningsNow == 0)
    #expect(journal.compare(with: sample, at: date + 119) == nil)
    sample.task = nil
    journal.observe(sample, at: date + 121, newSession: false)
    let limited = try #require(journal.compare(with: sample, at: date + 121))
    #expect(limited.taskThen == nil && limited.taskNow == nil)
    let data = try JSONEncoder().encode(journal)
    let saved = String(decoding: data, as: UTF8.self)
    #expect(!saved.contains("Private label") && !saved.contains("previousVisit"))
    let restored = try JSONDecoder().decode(MonitorTimeline.self, from: data)
    #expect(restored.compare(with: sample, at: date + 121) == nil)
    journal.prune(at: date + 604800)
    #expect(journal.compare(with: sample, at: date + 121) == nil)
}
