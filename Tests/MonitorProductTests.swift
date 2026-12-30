import Foundation
import Testing

@testable import HorizonKit

@Test func taskWarningsLeadEvenWhenEveryCheckPasses() {
    for state in [WatchedState.waiting, .unknown, .failed] {
        #expect(state.needsReview)
    }
    for state in [WatchedState.appClosed, .appOpen, .running, .finished] {
        #expect(!state.needsReview)
    }
}

@Test func alertCanReturnAfterRecovery() {
    var sample = ServerVitals()
    var alerts = MonitorAlerts()
    sample.task = .waiting
    #expect(alerts.update(sample).count == 1)
    #expect(alerts.update(sample).isEmpty)
    sample.lowStorage = true
    #expect(alerts.update(sample).count == 1)
    sample.task = .running
    #expect(alerts.update(sample).isEmpty)
    sample.task = .waiting
    #expect(alerts.update(sample).count == 1)
}

@Test func journalPreservesObservationWithoutGuessingExitStatus() throws {
    var journal = TaskJournal()
    journal.record(.waiting)
    let pending = TaskJournal.restore(try JSONEncoder().encode(journal))
    #expect(pending.entries.count == 2)
    #expect(pending.entries.first?.state == nil)
    #expect(pending.entries.last?.state == .waiting)
    for _ in 0..<51 { journal.record(.running) }
    journal.record(.failed)
    let failed = TaskJournal.restore(try JSONEncoder().encode(journal))
    #expect(failed.entries.count == 30)
    #expect(failed.entries.first?.state == .failed)
    journal.record(.finished)
    journal.record(nil)
    #expect(journal.entries.first?.state == .finished)
    #expect(TaskJournal.restore(Data(repeating: 0, count: 16385)).entries.isEmpty)
}

@Test func healthPairHasNoMediaAndCannotAcquireADisplayFromDefaults() throws {
    let offer = PairSource.monitor.preview(rememberDisplay: true, control: true, audio: true, remote: true)
    #expect(!offer.display && !offer.audio && !offer.control && offer.source == .monitor)
    var settings = ViewerSettings.monitorSettings
    settings.display = UUID()
    settings.control = true
    settings.voice = true
    settings.sound = true
    settings = try JSONDecoder().decode(ViewerSettings.self, from: JSONEncoder().encode(settings)).normalized()
    #expect(settings.monitorOnly && settings.remote && settings.fastConnect)
    #expect(settings.display == nil && !settings.control && !settings.voice && !settings.sound)
    #expect(!settings.canRememberConnection(selected: nil, localApproval: true, alreadyBound: false))
    #expect(!ViewerSettings().remembering(isNewPair: true).monitorOnly)
}

#if os(macOS)
    @Test func sharedCheckDoesNotExposeTheUnderlyingTarget() throws {
        let date = Date()
        var entry = try #require(HomeCheck(name: "Private job", target: .completionFile("/tmp/private-job", 24)))
        entry.record(available: true, at: date)
        entry.record(available: false, at: date.addingTimeInterval(14))
        entry.record(available: false, at: date.addingTimeInterval(28))
        let report = try #require(entry.summary(label: "Nightly backup", at: date.addingTimeInterval(29)))
        #expect(report.kind == .file && report.state == .missing && report.lastGood == date)
        #expect(entry.summary(label: "Backup", at: date.addingTimeInterval(78))?.state == .checking)
        let bytes = try JSONEncoder().encode(report)
        let text = String(decoding: bytes, as: UTF8.self)
        #expect(!text.contains("Private") && !text.contains("tmp") && !text.contains(entry.id.uuidString))
        var summary = ServerVitals()
        summary.details = [report]
        #expect(summary.valid && summary.attention.first?.contains("Nightly backup") == true)
        summary.details = [report, report]
        #expect(!summary.valid)
        for invalid in [
            "", "/private/account", "10.1.2.3", "A\nB", "Backend:445", String(repeating: "X", count: 33),
        ] {
            #expect(!SharedCheck.accepts(invalid))
        }
    }

    @Test func automaticAppLabelsRespectAliasesAndStopSharing() throws {
        let grant = UUID()
        defer { HealthSharing.revoke(grant) }
        let first = try #require(HomeCheck(name: "Music.app", target: .app("example.music")))
        let second = try #require(HomeCheck(name: "Music app", target: .app("example.player")))
        let third = try #require(HomeCheck(name: "Jobs", target: .app("example.secret")))
        let other = try #require(HomeCheck(name: "Archive", target: .completionFile("/tmp/private", 24)))
        let items = [first, second, third, other]
        func labels() -> [String: String] { HealthSharing.sharedLabels(for: grant, entries: items) }
        HealthSharing.allow(grant, enabled: true)
        HealthSharing.setAppSync(true, grant: grant)
        #expect(labels().isEmpty)
        HealthSharing.allowMonitoring(grant, enabled: true)
        #expect(labels().isEmpty)
        HealthSharing.setAppSync(true, grant: grant)
        #expect(HealthSharing.setLabel("Music app", check: third.id, grant: grant))
        let saved = labels()
        #expect(saved[third.id.uuidString] == "Music app")
        #expect(saved[first.id.uuidString] == "Music app 2")
        #expect(saved[second.id.uuidString] == "Music app 3")
        #expect(saved[other.id.uuidString] == nil)
        HealthSharing.allowMonitoring(grant, enabled: true)
        #expect(labels() == saved)
        #expect(HealthSharing.setLabel(nil, check: third.id, grant: grant, excludeFromSync: true))
        #expect(HealthSharing.setLabel(nil, check: first.id, grant: grant, excludeFromSync: true))
        HealthSharing.setAppSync(false, grant: grant)
        #expect(labels().isEmpty)
        HealthSharing.setAppSync(true, grant: grant)
        #expect(labels() == [second.id.uuidString: "Music app"])
        #expect(HealthSharing.setLabel(nil, check: first.id, grant: grant))
        #expect(labels()[first.id.uuidString] == "Music app")
        #expect(HealthSharing.setLabel("Player", check: first.id, grant: grant))
        #expect(labels()[first.id.uuidString] == "Player")
        HealthSharing.forgetCheck(first.id, grant: grant)
        #expect(HealthSharing.labels(for: grant).isEmpty)
    }

    @Test func appCheckLabelsFitTheExistingMonitorProtocol() throws {
        let grant = UUID()
        defer { HealthSharing.revoke(grant) }
        HealthSharing.allowMonitoring(grant, enabled: true)
        HealthSharing.setAppSync(true, grant: grant)
        for name in ["📁", "1234", "C++", String(repeating: "開", count: 80), String(repeating: "𐐀", count: 70)] {
            let items = try (0..<HomeCheck.limit).map { index in
                try #require(HomeCheck(name: name, target: .app("example.private.\(index)")))
            }
            let restored = HomeCheck.restore(try HomeCheck.archive(items))
            let labels = HealthSharing.sharedLabels(for: grant, entries: restored)
            #expect(labels.count == HomeCheck.limit && Set(labels.values).count == HomeCheck.limit)
            #expect(labels.values.allSatisfy { SharedCheck.accepts($0) && !$0.contains("private") })
            #expect(labels == HealthSharing.sharedLabels(for: grant, entries: items))
        }
    }

    @Test func labelsRequireLiveConsentAndFollowOneGrant() throws {
        let first = UUID()
        let second = UUID()
        let check = UUID()
        defer {
            HealthSharing.allow(first, enabled: false)
            HealthSharing.allow(second, enabled: false)
        }
        HealthSharing.allow(first, enabled: true)
        #expect(!HealthSharing.setLabel("Renderer", check: check, grant: first))
        HealthSharing.allowMonitoring(first, enabled: true)
        HealthSharing.allowMonitoring(second, enabled: true)
        #expect(HealthSharing.setLabel("Renderer", check: check, grant: first))
        #expect(!HealthSharing.setLabel("renderer", check: UUID(), grant: first))
        #expect(HealthSharing.labels(for: first)[check.uuidString] == "Renderer")
        #expect(HealthSharing.labels(for: second).isEmpty)
        HealthSharing.allow(first, enabled: false)
        HealthSharing.allowMonitoring(first, enabled: true)
        #expect(HealthSharing.labels(for: first).isEmpty)
    }
#endif

@Test func timelineCapturesTransitionsAndDoesNotRecordLabels() throws {
    var journal = MonitorTimeline()
    var sample = ServerVitals()
    let now = Date()
    @discardableResult func observe(_ fresh: Bool) -> Bool { journal.observe(sample, at: now, newSession: fresh) }
    sample.task = .running
    #expect(observe(true))
    #expect(!observe(false))
    sample.task = .waiting
    #expect(observe(false))
    #expect(journal.changes.first?.needsReview == true)
    #expect(observe(true))
    sample.details = [SharedCheck(label: "Render job", kind: .app, state: .missing, lastGood: nil)]
    #expect(observe(false))
    let encoded = String(decoding: try JSONEncoder().encode(journal), as: UTF8.self)
    #expect(!encoded.contains("Render job"))
    for _ in 0..<105 { observe(true) }
    #expect(journal.changes.count == 96)
    journal.prune(at: now.addingTimeInterval(604800))
    #expect(journal.changes.isEmpty)
}

@Test func monitorTracksExchangedFailuresWithoutSavingNames() throws {
    var timeline = MonitorTimeline()
    var vitals = ServerVitals()
    let start = Date(timeIntervalSince1970: 100_000)
    func pair(_ first: SharedCheck.State, _ second: SharedCheck.State) -> [SharedCheck] {
        [
            SharedCheck(label: "Archive", kind: .drive, state: first, lastGood: first == .available ? start + 3 : nil),
            SharedCheck(label: "Build", kind: .drive, state: second, lastGood: second == .available ? start : nil),
        ]
    }
    vitals.details = pair(.missing, .available)
    let initialFailure = timeline.observe(vitals, at: start, newSession: true, liveDetails: true)
    #expect(initialFailure)
    vitals.details = pair(.available, .missing)
    let swapped = timeline.observe(vitals, at: start + 3, newSession: false, liveDetails: true)
    #expect(swapped)
    let repeatReading = timeline.observe(vitals, at: start + 6, newSession: false, liveDetails: true)
    #expect(!repeatReading)
    #expect(timeline.changes.count == 2)
    #expect(timeline.changes.first?.liveChecks == ["Archive · Available again", "Build · Check failed"])
    #expect(timeline.changes.first?.showsWork == true)
    let encoded = try JSONEncoder().encode(timeline)
    let text = String(decoding: encoded, as: UTF8.self)
    #expect(!text.contains("Archive") && !text.contains("Build"))
    let restored = try JSONDecoder().decode(MonitorTimeline.self, from: encoded)
    #expect(restored.changes.count == 2)
    #expect(restored.changes.allSatisfy { $0.liveChecks.isEmpty })
    vitals.details = [pair(.available, .missing)[1]]
    timeline.observe(vitals, at: start + 9, newSession: false, liveDetails: true)
    #expect(timeline.changes.allSatisfy { $0.liveChecks.isEmpty })
}

@Test func urgentHealthAndTaskEvidenceSetActivityPriority() throws {
    var timeline = MonitorTimeline()
    var sample = ServerVitals()
    let now = Date()
    sample.plugged = false
    sample.battery = 99
    sample.task = .waiting
    #expect(sample.attention.first?.contains("input") == true)
    let waiting = timeline.observe(sample, at: now, newSession: true, liveDetails: true)
    #expect(waiting)
    #expect(timeline.changes.first?.showsWork == true)
    sample.plugged = true
    sample.heat = 3
    let hot = timeline.observe(sample, at: now + 3, newSession: false, liveDetails: true)
    #expect(hot)
    #expect(timeline.changes.first?.showsWork == false)
    #expect(timeline.changes.first?.title == ServerVitals.Warning.criticalHeat.title)
    sample.lowStorage = true
    #expect(sample.warningKinds == [.criticalHeat, .storage])
    #expect(sample.attention.first == ServerVitals.Warning.criticalHeat.message)
    let data = try JSONEncoder().encode(timeline)
    let saved = try JSONDecoder().decode(MonitorTimeline.self, from: data)
    #expect(saved.changes.allSatisfy { $0.liveWarning == nil && $0.liveChecks.isEmpty })
    let nextSession = timeline.observe(sample, at: now + 6, newSession: true)
    #expect(nextSession)
    #expect(timeline.changes.allSatisfy { $0.liveWarning == nil })
}

@Test func anonymousHistoryDoesNotDuplicateUnchangedWarningsAfterReload() throws {
    var timeline = MonitorTimeline()
    var sample = ServerVitals()
    sample.lowStorage = true
    sample.details = [.init(label: "Backup", kind: .drive, state: .missing, lastGood: nil)]
    let now = Date()
    let newEntry = timeline.observe(sample, at: now, newSession: true)
    #expect(newEntry)
    let encoded = try JSONEncoder().encode(timeline)
    var loaded = try JSONDecoder().decode(MonitorTimeline.self, from: encoded)
    let repeatedWarning = loaded.observe(sample, at: now + 3, newSession: false)
    #expect(!repeatedWarning)
    #expect(loaded.changes.count == 1)
}

@Test func quietReadingIsNotAnIncidentAndPromptResumeNeedsContinuity() {
    var timeline = MonitorTimeline()
    var sample = ServerVitals()
    let start = Date()
    timeline.observe(sample, at: start, newSession: true)
    #expect(timeline.events.isEmpty && timeline.changes.count == 1)
    sample.task = .waiting
    timeline.observe(sample, at: start + 1, newSession: false)
    timeline.observe(sample, at: start + 2, newSession: false)
    #expect(timeline.events.count == 1)
    sample.task = .running
    timeline.observe(sample, at: start + 3, newSession: false)
    #expect(timeline.events.first?.title == "Task resumed")
    sample.task = .waiting
    timeline.observe(sample, at: start + 4, newSession: false)
    sample.task = .running
    timeline.observe(sample, at: start + 5, newSession: true)
    #expect(timeline.events.first?.resumedTask == nil)
}
