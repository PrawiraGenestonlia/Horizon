import Foundation
import Testing

@testable import HorizonKit

@Test func onlyMobilePathsContributeEvidence() {
    for fallback in [false, true] {
        for mobile in [false, true] {
            for cellularDefault in [false, true] {
                let route = AwayCheck.Route.observed(
                    fallback: fallback, cellularPath: mobile, mobileDefault: cellularDefault)
                #expect((route == .cellular) == (!fallback && mobile))
                #expect((route == .fallbackOnMobile) == (fallback && cellularDefault))
            }
        }
    }
}

@Test func monitorAndDesktopHaveSeparateFreshnessAndEvidence() {
    let now = Date()
    var evidence = AwayCheck()
    evidence.record(.monitor, route: nil, at: now, now: now)
    evidence.record(.desktop, route: .cellular, at: now - 10, now: now)
    evidence.record(.monitor, route: .cellular, at: now + 1, now: now)
    #expect(evidence == AwayCheck())
    evidence.record(.monitor, route: .fallbackOnMobile, at: now, now: now)
    #expect(evidence.recent(.desktop, at: now) == nil)
    evidence.record(.monitor, route: .cellular, at: now - 1, now: now)
    #expect(evidence.recent(.monitor, at: now)?.route == .fallbackOnMobile)
    evidence.record(.desktop, route: .cellular, at: now + 45, now: now + 45)
    #expect(evidence.recent(.desktop, at: now) == nil)
    #expect(evidence.recent(.monitor, at: now + 86400) == nil)
    #expect(evidence.recent(.desktop, at: now + 86400)?.route == .cellular)
    #expect(evidence.recent(.desktop, at: now + 86445) == nil)
}

@MainActor @Test func aMonitorJourneyOnlyTimesItsFirstResultAcrossRetries() {
    let start = ContinuousClock.now
    let request = MonitorOpening(at: start)
    let retry = request
    #expect(request.finish(at: start - .seconds(1)) == nil)
    #expect(retry.finish(at: start + .milliseconds(8200)) == .milliseconds(8200))
    #expect(request.finish(at: start + .seconds(10)) == nil)
}

@Test func firstMobileReadingUsesRealEvidenceAndDoesNotFollowLaterUpdates() throws {
    var evidence = AwayCheck()
    let now = Date()
    evidence.openedMonitor(afterDay: true, route: nil, at: now, now: now, elapsed: .seconds(1))
    evidence.openedMonitor(afterDay: true, route: .cellular, at: now - 30, now: now, elapsed: .seconds(1))
    #expect(evidence.recentOpening(at: now) == nil)
    #expect(evidence.recentOvernight(at: now) == nil)
    evidence.openedMonitor(
        afterDay: true, route: .fallbackOnMobile, at: now, now: now, elapsed: .seconds(32), locked: true)
    evidence.openedMonitor(afterDay: false, route: .cellular, at: now - 2, now: now, elapsed: .seconds(3))
    evidence.record(.monitor, route: .cellular, at: now + 3, now: now + 3)
    let first = try #require(evidence.recentOpening(at: now + 3))
    #expect(first.reading.route == .fallbackOnMobile && first.elapsed == .seconds(32))
    #expect(first.locked == true)
    #expect(evidence.recent(.monitor, at: now + 3)?.route == .cellular)
    #expect(evidence.recentOpening(at: now + 86400) == nil)
    evidence.openedMonitor(afterDay: false, route: .cellular, at: now + 5, now: now + 6, elapsed: .seconds(4))
    #expect(evidence.recentOpening(at: now + 6)?.locked == nil)
    #expect(evidence.recentOvernight(at: now + 6)?.at == now)
}
