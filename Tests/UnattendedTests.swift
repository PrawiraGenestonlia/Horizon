import Foundation
import Testing

@testable import HorizonKit

@Test func continuousSavedAccessAcrossThreeIdleDays() throws {
    let owner = String(repeating: "A", count: 64)
    let peer = String(repeating: "B", count: 64)
    let secret = PairSecret()
    let display = UUID()
    var settings = ViewerSettings()
    settings.fastConnect = true
    settings.remote = true
    settings.display = display
    var record = HostRecord(owner: owner, settings: settings)
    let pair = try PairSecret.decode(secret.data(peer: peer, record: record), host: true).1
    let original = try RemoteStandby(
        publicKey: TestSigner.publicKey(UUID().uuidString), peer: peer, pairing: pair,
        display: display, hours: nil, automatic: true)
    record.access = try original.record(owner: owner)
    let restored = try PairSecret.decode(secret.data(peer: peer, record: record), host: true).1
    let gate = try #require(RemoteStandby.restore(restored, owner: owner))
    let start = ContinuousClock.now
    let initial = RecoveryPlan.deadline(remote: true, now: start)
    let grant = try #require(restored.statusApproval)
    HealthSharing.approveMonitor(grant)
    defer { HealthSharing.allow(grant, enabled: false) }
    var session = StandbySuspension()
    session.pause(.displayAsleep)
    for hours in [24, 48, 72] {
        let later = start.advanced(by: .seconds(hours * 3600 + 1))
        #expect(gate.canDiscover(until: initial, now: later))
        #expect(gate.connectionDeadline(until: initial, now: later) == later.advanced(by: .seconds(120)))
        #expect(gate.allows(restored, peer: peer, settings: settings))
        #expect(session.admission(onConsole: true, unlocked: true) == .desktop)
        session.pause(.locked)
        let access = session.admission(onConsole: true, unlocked: false)
        #expect(access == .locked)
        #expect(HealthSharing.permitted(grant, access: access))
        #expect(session.admission(onConsole: false, unlocked: true) == .blocked)
        session.pause(.sleeping)
        #expect(!HealthSharing.permitted(grant, access: session.admission(onConsole: true, unlocked: false)))
        session.resume(.sleeping)
        #expect(session.admission(onConsole: true, unlocked: true) == .locked)
        session.resume(.locked)
    }
    HealthSharing.allowWhileLocked(grant, enabled: false)
    #expect(!HealthSharing.permitted(grant, access: .locked))
    gate.cancel()
    #expect(!gate.canDiscover(until: initial, now: start + .seconds(72 * 3600)))
}

@Test func discoverySurvivesIdleAndRestartsAStalledPollWithoutDefeatingBackoff() {
    let start = ContinuousClock.now
    var first = DiscoveryLease(now: start)
    var other = first
    var clock = start
    // Simulated monotonic time, without sending network traffic.
    for _ in 0..<(3 * 24 * 600) {
        clock += .seconds(6)
        first.progress(now: clock)
        other.progress(now: clock)
    }
    #expect(!first.stalled(at: clock))
    first.progress(wait: .seconds(60), now: clock)
    #expect(!first.stalled(at: clock + .seconds(60)))
    #expect(other.stalled(at: clock + .seconds(45)))
    #expect(first.stalled(at: clock + .seconds(105)))
    other.progress(now: clock + .seconds(105))
    #expect(!other.stalled(at: clock + .seconds(110)))
}

@Test func desktopWaitsForAStableApprovedDisplayAfterReconfiguration() {
    let start = ContinuousClock.now
    let id = UUID()
    let target = SavedScreen(id: 9, identity: id, asleep: false, active: true, mirrored: false)
    let changed = SavedScreen(id: 12, identity: id, asleep: false, active: true, mirrored: false)
    let other = SavedScreen(id: 9, identity: UUID(), asleep: false, active: true, mirrored: false)
    let mirror = SavedScreen(id: 9, identity: id, asleep: false, active: true, mirrored: true)
    var restore = SavedScreen.Restore(id, now: start)
    func next(_ screens: [SavedScreen]?, allowed: Bool = true, elapsed: Duration = .zero) -> SavedScreen.Step {
        restore.next(screens, authorized: allowed, requested: false, displaySleep: false, now: start + elapsed)
    }
    #expect(next([target]) == .capture(9))
    #expect(next(nil) == .wait)
    #expect(next([]) == .wait)
    #expect(next([other]) == .wait)
    #expect(next([target]) == .wait)
    #expect(next([changed]) == .wait)
    #expect(next([changed]) == .capture(12))
    #expect(next([changed], allowed: false) == .unavailable)
    #expect(next([mirror]) == .unavailable)
    #expect(next([target, changed]) == .unavailable)
    #expect(next([other], elapsed: .seconds(2)) == .unavailable)
    #expect(next([], elapsed: .seconds(2)) == .unavailable)
}

@Test func coldStartCanProbeOnlyAfterDesktopAuthenticationAndWaitsForAStableMatch() {
    let start = ContinuousClock.now
    let saved = UUID()
    let target = SavedScreen(id: 9, identity: saved, asleep: false, active: true, mirrored: false)
    let other = SavedScreen(id: 9, identity: UUID(), asleep: false, active: true, mirrored: false)
    var restore = SavedScreen.Restore(saved, now: start)
    func tryRestore(_ screens: [SavedScreen]?, grant: Bool = true, requested: Bool = false) -> SavedScreen.Step {
        restore.next(screens, authorized: grant, requested: requested, displaySleep: false,
                     allowWakeProbe: true, now: start + .seconds(3))
    }
    #expect(tryRestore(nil) == .wait)
    #expect(tryRestore([], grant: false) == .unavailable)
    #expect(tryRestore([other]) == .unavailable)
    #expect(tryRestore([]) == .wake)
    #expect(tryRestore([], requested: true) == .wait)
    #expect(tryRestore([other], requested: true) == .wait)
    #expect(tryRestore([target], requested: true) == .wait)
    #expect(tryRestore([target], requested: true) == .capture(9))
    #expect(tryRestore([target], grant: false, requested: true) == .unavailable)
    var virtual = SavedScreen.Restore(ViewerSettings.phoneWorkspace)
    #expect(virtual.next([], authorized: true, requested: false, displaySleep: false,
                         allowWakeProbe: true) == .unavailable)
}

@Test func coldDisplayRetryIsOnlyALiveHintForAnUnlockedDesktop() throws {
    let saved = UUID()
    func resolve(_ inventory: [SavedScreen]?, locked: Bool = false, busy: Bool = false,
                 permission: Bool = true, backup: UUID? = nil) -> MonitorDisplayCheck {
        .resolve(saved: saved, screens: inventory, busy: busy, workspaceSupported: true,
                 displaySleep: false, locked: locked, recording: permission, backup: backup)
    }
    let retry = resolve([])
    #expect(retry.mayTryWake && retry.hold == .display && !retry.allowsUnlock)
    let other = SavedScreen(id: 7, identity: UUID(), asleep: false, active: true, mirrored: false)
    let back = SavedScreen(id: 8, identity: saved, asleep: false, active: true, mirrored: false)
    for denied in [resolve(nil), resolve([other]), resolve([], locked: true), resolve([], busy: true),
                   resolve([], permission: false), resolve([], backup: ViewerSettings.phoneWorkspace)] {
        #expect(!denied.mayTryWake)
    }
    #expect(!resolve([back]).mayTryWake && resolve([back]).hold == nil)
    var sample = ServerVitals()
    sample.desktopLocked = false
    sample.desktopHold = retry.hold
    sample.mayTryDisplayWake = true
    #expect(sample.valid)
    let data = try JSONEncoder().encode(sample)
    #expect(try JSONDecoder().decode(ServerVitals.self, from: data).offersDisplayRetry)
    #expect(HealthSharing.filtered(sample).mayTryDisplayWake == nil)
    sample.desktopLocked = true
    #expect(!sample.valid && !sample.offersDisplayRetry)
    sample.desktopLocked = false
    sample.desktopHold = .mirror
    #expect(!sample.valid && !sample.offersDisplayRetry)
}

@Test func missingSleepingDisplayCanOnlyRestoreExactSavedIdentity() {
    let saved = UUID()
    let target = SavedScreen(id: 8, identity: saved, asleep: false, active: true, mirrored: false)
    let second = SavedScreen(id: 9, identity: UUID(), asleep: false, active: true, mirrored: false)
    let mirror = SavedScreen(id: 8, identity: saved, asleep: true, active: false, mirrored: true)
    let inactive = SavedScreen(id: 8, identity: saved, asleep: false, active: false, mirrored: false)
    func step(_ screens: [SavedScreen], sent: Bool = false, allowed: Bool = true) -> SavedScreen.Step {
        SavedScreen.restoreStep(
            for: saved, among: screens, desktopAllowed: allowed, wakeRequested: sent, displaySleep: true)
    }
    #expect(step([]) == .wake)
    #expect(step([], sent: true) == .wait)
    #expect(step([inactive]) == .wake)
    #expect(step([inactive], sent: true) == .wait)
    #expect(step([second]) == .unavailable)
    #expect(step([second], sent: true) == .wait)
    #expect(step([mirror], sent: true) == .unavailable)
    #expect(step([target, target], sent: true) == .unavailable)
    #expect(step([], allowed: false) == .unavailable)
    #expect(step([target], sent: true, allowed: false) == .unavailable)
    #expect(step([second, target], sent: true) == .capture(8))
    #expect(
        SavedScreen.restoreStep(
            for: ViewerSettings.phoneWorkspace, among: [], desktopAllowed: true, wakeRequested: false,
            displaySleep: true) == .unavailable)
}

@Test func cellularStartsDirectAndOnlyASameSessionModeSwitchCanSkipProbing() {
    typealias Plan = InternetDiscovery.ViewerRoutePlan
    for cellular in [false, true] {
        for switching in [false, true] {
            #expect(Plan(cellular: cellular, switchingFromFallback: switching, fallbackAllowed: false)
                == .directWithRetry)
        }
        #expect(Plan(cellular: cellular, switchingFromFallback: true, fallbackAllowed: true)
            == .fallbackHandoff)
    }
    #expect(Plan(cellular: true, switchingFromFallback: false, fallbackAllowed: true) == .directOnce)
    #expect(Plan(cellular: false, switchingFromFallback: false, fallbackAllowed: true) == .directWithRetry)
    #expect(InternetDiscovery.freshFallback(PairSecret()) == nil)
}

@Test func cellularCanUseFallbackOnFirstBlockedRoute() async throws {
    let result = try await InternetDiscovery.tryRoutes(
        singleProbe: true, progress: { _ in }, pause: { _ in Issue.record("No retry on success") },
        resolve: { attempt, _ in
            #expect(attempt == .initial)
            return true
        })
    #expect(result)
    do {
        let _: Int = try await InternetDiscovery.tryRoutes(
            singleProbe: true, progress: { _ in }, pause: { _ in Issue.record("Unexpected second probe") },
            resolve: { attempt, _ in
                #expect(attempt == .initial)
                throw DirectError.blocked
            })
        Issue.record("The path should fail")
    } catch let issue as DirectError {
        #expect(issue == .blocked && issue.permitsFallback)
    }
    for blocked in [DirectError.blocked, .oneWay] {
        #expect(InternetDiscovery.retryInterval(for: blocked) < .seconds(1))
    }
    #expect(InternetDiscovery.retryInterval(for: DirectError.capacity) == .seconds(60))
    for issue in [DirectError.unverified, .invalid, .busy, .capacity] {
        #expect(!issue.permitsFallback)
    }
}

@Test func onlyAnUnansweredFallbackMaySendOneFreshInvitation() {
    typealias End = FallbackBridge.End
    let conflict = End(joined: false, normalClose: false, age: .seconds(1), httpStatus: 409)
    #expect(conflict == .occupied)
    #expect(conflict.canReinvite(host: false, alreadyRetried: false, hasPeer: false))
    #expect(!conflict.canReinvite(host: true, alreadyRetried: false, hasPeer: false))
    #expect(!conflict.canReinvite(host: false, alreadyRetried: true, hasPeer: false))
    #expect(!conflict.canReinvite(host: false, alreadyRetried: false, hasPeer: true))
    for code in [400, 401, 403, 429, 500, 503] {
        let refused = End(joined: false, normalClose: true, age: .seconds(22), httpStatus: code)
        #expect(!refused.canReinvite(host: false, alreadyRetried: false, hasPeer: false))
    }
    let missed = End(joined: false, normalClose: true, age: .seconds(22))
    #expect(missed.canReinvite(host: false, alreadyRetried: false, hasPeer: false))
    #expect(!missed.canReinvite(host: true, alreadyRetried: false, hasPeer: false))
    #expect(!missed.canReinvite(host: false, alreadyRetried: true, hasPeer: false))
    #expect(!missed.canReinvite(host: false, alreadyRetried: false, hasPeer: true))
    for terminal in [
        End(joined: false, normalClose: true, age: .seconds(4)),
        End(joined: false, normalClose: false, age: .seconds(22)),
        End(joined: true, normalClose: true, age: .seconds(22)),
        End(joined: true, normalClose: false, age: .seconds(22))
    ] {
        #expect(!terminal.canReinvite(host: false, alreadyRetried: false, hasPeer: false))
    }
}

@Test func overnightEvidenceRequiresANewMobileReadingAfterUninterruptedSampling() {
    var continuity = SamplingContinuity()
    let start = ContinuousClock.now
    var early = false
    for s in stride(from: 0, to: 86400, by: 15) {
        if continuity.sample(at: start.advanced(by: .seconds(s))) { early = true }
    }
    #expect(!early)
    let complete = continuity.sample(at: start.advanced(by: .seconds(86400)))
    #expect(complete)
    let slept = continuity.sample(at: start.advanced(by: .seconds(86416)))
    #expect(!slept)
    var result = AwayCheck()
    let now = Date()
    result.record(.monitor, route: .cellular, at: now, now: now)
    result.openedMonitor(afterDay: false, route: .cellular, at: now, now: now)
    result.openedMonitor(afterDay: true, route: nil, at: now, now: now)
    result.openedMonitor(afterDay: true, route: .cellular, at: now - 12, now: now)
    #expect(result.recentOvernight(at: now) == nil)
    result.openedMonitor(afterDay: true, route: .fallbackOnMobile, at: now, now: now)
    #expect(result.recentOvernight(at: now)?.route == .fallbackOnMobile)
    #expect(result.recentOvernight(at: now + 86400) == nil)
    #expect(result.recent(.desktop, at: now) == nil)
}

#if os(macOS)
    @Test func backupDisplayIsLocalToOneSavedDesktopAndOneConnection() throws {
        let owner = String(repeating: "C", count: 64)
        let peer = String(repeating: "D", count: 64)
        let secret = PairSecret()
        let primary = UUID()
        var settings = ViewerSettings().remembering(isNewPair: true)
        settings.display = primary
        settings.control = true
        var record = HostRecord(owner: owner, settings: settings)
        func load() throws -> PairSecret {
            try PairSecret.decode(secret.data(peer: peer, record: record), host: true).1
        }
        let original = try RemoteStandby(
            publicKey: TestSigner.publicKey(UUID().uuidString), peer: peer, pairing: load(),
            display: primary, hours: nil, automatic: true)
        let initial = try original.record(owner: owner)
        record.access = initial
        let first = try load()
        let old = try #require(RemoteStandby.restore(first, owner: owner))
        #expect(first.backupDisplay == nil)
        for backup in [UUID(), ViewerSettings.phoneWorkspace] {
            record.access?.backupDisplay = backup
            let saved = try load()
            #expect(saved.statusApproval == first.statusApproval)
            #expect(saved.settings(for: owner) == settings)
            #expect(saved.backupDisplay == backup)
            #expect(!old.allows(saved, peer: peer, settings: settings))
            #expect(!old.pinDisplay(backup))
            let desktop = try #require(RemoteStandby.restore(saved, owner: owner))
            #expect(!desktop.pinDisplay(UUID()))
            #expect(desktop.pinDisplay(backup))
            #expect(desktop.pinDisplay(backup))
            #expect(!desktop.pinDisplay(primary))
            #expect(desktop.retryDeadline(afterInterruption: true, secret: saved, peer: peer,
                settings: settings, selectedDisplay: backup) != nil)
            #expect(desktop.retryDeadline(afterInterruption: true, secret: saved, peer: peer,
                settings: settings, selectedDisplay: primary) == nil)
            #expect(!desktop.allows(first, peer: peer, settings: settings))
            let next = try #require(RemoteStandby.restore(saved, owner: owner))
            #expect(next.pinDisplay(primary))
            #expect(!next.pinDisplay(backup))
            var changed = settings
            changed.name = "Family phone"
            let grant = try #require(saved.savedAccess)
            #expect(grant.retained(for: changed, owner: owner, route: nil)?.backupDisplay == backup)
            changed.control = false
            let stripped = try #require(grant.retained(for: changed, owner: owner, route: nil))
            #expect(stripped.retained(for: settings, owner: owner, route: nil)?.backupDisplay == nil)
            changed.display = UUID()
            #expect(grant.retained(for: changed, owner: owner, route: nil) == nil)
            #expect(grant.retained(for: settings, owner: peer, route: nil) == nil)
        }
        settings.control = false
        record = HostRecord(owner: owner, settings: settings, access: record.access)
        #expect(try RemoteStandby.restore(load(), owner: owner) == nil)
    }

    @Test func backupDisplayRequiresMissingPrimaryAndExactApprovedPanel() throws {
        let primary = UUID(), panel = UUID()
        let builtIn = SavedScreen(
            id: 1, identity: panel, asleep: true, active: false, mirrored: false, builtIn: true)
        let awake = SavedScreen(
            id: 1, identity: panel, asleep: false, active: true, mirrored: false, builtIn: true)
        let other = SavedScreen(id: 2, identity: UUID(), asleep: false, active: true, mirrored: false)
        let external = SavedScreen(id: 3, identity: primary, asleep: true, active: false, mirrored: false)
        let mirror = SavedScreen(id: 3, identity: primary, asleep: false, active: true, mirrored: true)
        let spoof = SavedScreen(id: 4, identity: panel, asleep: false, active: true, mirrored: false)
        #expect(SavedScreen.isSinglePanel(panel, screens: [external, builtIn]))
        #expect(!SavedScreen.isSinglePanel(panel, screens: [spoof, builtIn]))
        #expect(!SavedScreen.isSinglePanel(panel, screens: [spoof]))
        #expect(!SavedScreen.isSinglePanel(primary, screens: [external, builtIn]))
        #expect(!SavedScreen.isSinglePanel(panel, screens: nil))
        func check(_ screens: [SavedScreen]?, backup: UUID?, locked: Bool = true, busy: Bool = false,
                   supported: Bool = true, recording: Bool = true) -> MonitorDisplayCheck {
            .resolve(saved: primary, screens: screens, busy: busy, workspaceSupported: supported,
                     displaySleep: false, locked: locked, recording: recording, backup: backup)
        }
        #expect(SavedScreen.validatesBackup(panel, primary: primary, screens: [external, awake],
                                           workspaceSupported: true))
        #expect(!SavedScreen.validatesBackup(panel, primary: primary, screens: [spoof],
                                            workspaceSupported: true))
        #expect(!SavedScreen.validatesBackup(panel, primary: primary, screens: [mirror, awake],
                                            workspaceSupported: true))
        let sleeping = check([builtIn], backup: panel)
        #expect(sleeping.backup == .builtIn && sleeping.hold == nil && sleeping.allowsUnlock)
        #expect(check([builtIn], backup: nil).hold == .display)
        #expect(check([builtIn], backup: UUID()).hold == .display)
        #expect(check([awake], backup: panel, locked: false).backup == .builtIn)
        #expect(SavedScreen.step(for: panel, among: [builtIn], desktopAllowed: false,
                                wakeRequested: false) == .unavailable)
        #expect(SavedScreen.step(for: panel, among: [builtIn], desktopAllowed: true,
                                wakeRequested: false) == .wake)
        #expect(SavedScreen.step(for: panel, among: [awake], desktopAllowed: true,
                                wakeRequested: true) == .capture(1))
        for screens in [[other], [spoof], [builtIn, spoof], [builtIn, awake], []] {
            #expect(check(screens, backup: panel).hold == .display)
        }
        for backup in [panel, ViewerSettings.phoneWorkspace] {
            #expect(check(nil, backup: backup).hold == .display)
            #expect(check([builtIn], backup: backup, busy: true) == .busy)
            #expect(check([builtIn], backup: backup, recording: false).hold == .recording)
            #expect(check([builtIn, mirror], backup: backup).hold == .mirror)
            #expect(check([builtIn, external, external], backup: backup).hold == .display)
            let normal = check([builtIn, external], backup: backup)
            #expect(normal.hold == nil && normal.backup == nil && normal.allowsUnlock)
        }
        #expect(check([], backup: ViewerSettings.phoneWorkspace).backup == .workspace)
        #expect(check([], backup: ViewerSettings.phoneWorkspace, supported: false).hold == .display)
        #expect(SavedScreen.preferred(primary: ViewerSettings.phoneWorkspace, backup: panel,
                    screens: [awake], workspaceSupported: false) == ViewerSettings.phoneWorkspace)
    }

    @Test func backupDisplayInformationStaysInsideLiveMonitor() throws {
        var sample = ServerVitals()
        sample.desktopBackup = .builtIn
        let data = try JSONEncoder().encode(sample)
        #expect(try JSONDecoder().decode(ServerVitals.self, from: data).desktopBackup == .builtIn)
        #expect(HealthSharing.filtered(sample).desktopBackup == nil)
        #expect(try JSONDecoder().decode(ServerVitals.self, from: Data(#"{"heat":0}"#.utf8)).desktopBackup == nil)
    }

    @Test func lockedMonitorCanRecoverAMissingSavedDisplayWithoutChangingTheGrant() throws {
        let saved = UUID()
        let builtIn = SavedScreen(id: 1, identity: UUID(), asleep: false, active: true, mirrored: false)
        let external = SavedScreen(id: 2, identity: saved, asleep: false, active: true, mirrored: false)
        let asleep = SavedScreen(id: 2, identity: saved, asleep: true, active: false, mirrored: false)
        func check(_ screens: [SavedScreen], locked: Bool) -> MonitorDisplayCheck {
            .resolve(
                saved: saved, screens: screens, busy: false, workspaceSupported: true,
                displaySleep: false, locked: locked, recording: true)
        }
        let missing = check([builtIn], locked: true)
        #expect(missing.hold == .display)
        #expect(missing.allowsUnlock)
        var sample = ServerVitals()
        sample.desktopLocked = true
        sample.desktopHold = missing.hold
        let message = Command.statusSnapshot(sample, live: true, macUnlock: missing.allowsUnlock)
        let roundTrip = try JSONDecoder().decode(Command.self, from: JSONEncoder().encode(message))
        guard case .statusSnapshot(let reading?, let live, let unlock, _, _) = roundTrip else {
            Issue.record("Missing live Monitor snapshot")
            return
        }
        let mode = try #require(MacUnlockMode(
            live: live == true, locked: reading.desktopLocked, hold: reading.desktopHold, offered: unlock == true))
        #expect(mode == .unlockOnly && mode.allows(openDesktop: false))
        #expect(!mode.allows(openDesktop: true))
        #expect(check([builtIn], locked: false).hold == .display)
        #expect(SavedScreen.step(
            for: saved, among: [builtIn], desktopAllowed: true, wakeRequested: true) == .unavailable)

        for screens in [[asleep, builtIn], [builtIn, external]] {
            let found = check(screens, locked: true)
            #expect(MacUnlockMode(
                live: true, locked: true, hold: found.hold, offered: found.allowsUnlock) == .unlockAndOpen)
            #expect(SavedScreen.step(
                for: saved, among: screens, desktopAllowed: false, wakeRequested: true) == .unavailable)
        }
        #expect(SavedScreen.step(
            for: saved, among: [builtIn, external], desktopAllowed: true, wakeRequested: true) == .capture(2))
    }

    @Test func displayRetryRejectsAmbiguousIncompleteAndUnapprovedSources() {
        let saved = UUID()
        let target = SavedScreen(id: 1, identity: saved, asleep: false, active: true, mirrored: false)
        let mirror = SavedScreen(id: 2, identity: saved, asleep: false, active: true, mirrored: true)
        let other = SavedScreen(id: 3, identity: UUID(), asleep: true, active: false, mirrored: false)
        func check(_ screens: [SavedScreen]?, display: UUID? = nil, busy: Bool = false,
                   supported: Bool = true, recording: Bool = true) -> MonitorDisplayCheck {
            .resolve(
                saved: display ?? saved, screens: screens, busy: busy, workspaceSupported: supported,
                displaySleep: true, locked: true, recording: recording)
        }
        #expect(check([other]).hold == .display && check([other]).allowsUnlock)
        #expect(check([]).hold == .display && check([]).allowsUnlock)
        #expect(check([], display: ViewerSettings.phoneWorkspace).hold == nil)
        #expect(!MonitorDisplayCheck.resolve(
            saved: nil, screens: [], busy: false, workspaceSupported: true,
            displaySleep: false, locked: true, recording: true).allowsUnlock)
        for refused in [
            check(nil), check([target, target]), check([mirror]), check([target], busy: true),
            check([other], busy: true), check([target], recording: false),
            check([], display: ViewerSettings.phoneWorkspace, supported: false)
        ] {
            #expect(refused.hold != nil)
            #expect(!refused.allowsUnlock)
            #expect(MacUnlockMode(
                live: true, locked: true, hold: refused.hold, offered: refused.allowsUnlock) == nil)
        }
    }

    @Test func coldLaunchCanNoticeSleepWithoutAMainDisplayButNeverCaptureAnotherScreen() {
        let saved = UUID()
        let other = SavedScreen(id: 1, identity: UUID(), asleep: true, active: false, mirrored: false)
        let awake = SavedScreen(id: 2, identity: UUID(), asleep: false, active: true, mirrored: false)
        func next(_ screens: [SavedScreen], requested: Bool = false) -> SavedScreen.Step {
            SavedScreen.restoreStep(
                for: saved, among: screens, desktopAllowed: true, wakeRequested: requested, displaySleep: false)
        }
        #expect(next([other]) == .wake)
        #expect(next([other], requested: true) == .wait)
        #expect(next([other, awake]) == .unavailable)
        #expect(next([]) == .unavailable)
        #expect(next([awake]) == .unavailable)
        #expect(SavedScreen.step(
            for: saved, among: [other, awake], desktopAllowed: true, wakeRequested: true) == .unavailable)
    }

    @Test func monitorReportsOnlyTheApprovedDisplayProblem() {
        let id = UUID()
        let active = SavedScreen(id: 1, identity: id, asleep: false, active: true, mirrored: false)
        let mirror = SavedScreen(id: 1, identity: id, asleep: false, active: true, mirrored: true)
        let asleep = SavedScreen(id: 1, identity: id, asleep: true, active: false, mirrored: false)
        func issue(_ screens: [SavedScreen], _ sleep: Bool = false) -> ServerVitals.DesktopHold? {
            SavedScreen.hold(for: id, screens: screens, displaySleep: sleep, workspaceSupported: true)
        }
        #expect(issue([]) == .display)
        #expect(issue([], true) == nil)
        #expect(issue([active, active]) == .display)
        #expect(issue([mirror]) == .mirror)
        #expect(issue([asleep]) == nil)
        #expect(issue([active]) == nil)
        for supported in [true, false] {
            #expect(SavedScreen.hold(for: ViewerSettings.phoneWorkspace, screens: [], displaySleep: false,
                                     workspaceSupported: supported) == (supported ? nil : .workspace))
        }
    }

    @Test func displayIssueNeverBecomesASharedHealthPermission() throws {
        var v = ServerVitals()
        v.desktopHold = .mirror
        let data = try JSONEncoder().encode(v)
        #expect(try JSONDecoder().decode(ServerVitals.self, from: data).desktopHold == .mirror)
        #expect(HealthSharing.filtered(v).desktopHold == nil)
        #expect(try JSONDecoder().decode(ServerVitals.self, from: Data(#"{"heat":0}"#.utf8)).desktopHold == nil)
    }
#endif
