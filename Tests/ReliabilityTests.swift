import Foundation
import Testing

@testable import HorizonKit

@Test func hostPollHonorsOnlyTheCurrentPhysicalDisplayWake() {
    let id = UUID()
    let deadline = ContinuousClock.now + .seconds(9)
    let wake = SavedScreen.Wake(identity: id, deadline: deadline)
    #expect(wake.pending(for: id, now: deadline - .milliseconds(1)))
    #expect(!wake.pending(for: UUID()))
    #expect(!wake.pending(for: nil))
    #expect(!wake.pending(for: id, now: deadline))
    #expect(!wake.pending(for: id, now: deadline + .seconds(1)))
    let workspace = SavedScreen.Wake(identity: ViewerSettings.phoneWorkspace, deadline: deadline)
    #expect(!workspace.pending(for: ViewerSettings.phoneWorkspace))
}

@Test func retryLiveMonitorOnceWithoutReopeningAStoppedOrExhaustedSession() {
    let now = ContinuousClock.now
    func retry(
        _ age: Int?, live: Bool = true, active: Bool = true, interrupted: Bool = true,
        changed: Bool = true, fallback: Bool = false, exhausted: Bool = false
    ) -> Bool {
        ViewerContinuity.retryMonitor(
            live: live, foreground: active, interrupted: interrupted, changedNetwork: changed,
            fallback: fallback, exhausted: exhausted, lastAttempt: age.map { now - .seconds($0) }, now: now)
    }
    #expect(retry(nil))
    #expect(!retry(12))
    #expect(retry(30))
    #expect(!retry(nil, live: false))
    #expect(!retry(nil, active: false))
    #expect(!retry(nil, interrupted: false))
    #expect(retry(nil, changed: false))
    #expect(!retry(59, changed: false))
    #expect(retry(60, changed: false))
    #expect(!retry(nil, interrupted: false, changed: false))
    #expect(!retry(nil, live: false, changed: false))
    #expect(retry(nil, changed: false, fallback: true))
    #expect(!retry(nil, fallback: true, exhausted: true))
}

@Test func displayGapRequiresAValidFrameFromTheApprovedSurface() {
    let target = WorkspaceSurface(id: 43, identity: UUID(), width: 3840, height: 2160)
    #expect(target.acceptsFrame(width: 1920, height: 1080, virtual: false))
    #expect(!target.acceptsFrame(width: 0, height: 0, virtual: false))
    #expect(!target.acceptsFrame(width: 1920, height: 1080, virtual: true))
    #expect(target.acceptsFrame(width: 3840, height: 2160, virtual: true))
}

@Test func noPathDuringHandoffCountsOnceForLiveMonitor() {
    let wifi = DiscoveryNetwork(interfaces: [1], ipv4: true, ipv6: true)
    let cell = DiscoveryNetwork(interfaces: [2], ipv4: false, ipv6: true)
    var live = DiscoveryNetwork.Watch()
    let transitions = [wifi, nil, nil, cell, cell].map { live.changed(to: $0, includeLoss: true) }
    #expect(transitions == [false, true, false, true, false])
    var lookup = DiscoveryNetwork.Watch()
    let refreshes = [wifi, nil, wifi].map { lookup.changed(to: $0) }
    #expect(refreshes == [false, false, true])
}

@Test func lengthyDiscoveryDoesNotCancelTheFirstHandshake() {
    let now = ContinuousClock.now
    var progress = ConnectionProgress(now: now)
    #expect(progress.age(in: .waiting, fallback: false, now: now + .seconds(21)) == .seconds(21))
    #expect(progress.age(in: .requesting, fallback: false, now: now + .seconds(22)) == .zero)
    #expect(progress.age(in: .requesting, fallback: false, now: now + .seconds(34)) == .seconds(12))
    #expect(progress.age(in: .requesting, fallback: true, now: now + .seconds(35)) == .zero)
    #expect(progress.age(in: .requesting, fallback: true, now: now + .seconds(60)) == .seconds(25))
}

@Test func savedSearchKeepsItsRouteUntilHandoff() {
    let now = ContinuousClock.now
    func budget(_ internet: Bool, _ fallback: Bool, _ routed: Bool) -> Duration {
        RecoveryPlan.viewerDeadline(
            internet: internet, fallback: fallback, routed: routed, now: now) - now
    }
    #expect(budget(false, true, false) == .seconds(20))
    #expect(budget(false, true, true) == .seconds(35))
    #expect(budget(true, false, false) == .seconds(48))
    #expect(budget(true, true, false) == .seconds(76))
    for time in [2, 55, 74] {
        #expect(
            !RecoveryPlan.refreshViewer(
                advertised: "hz-saved", current: ["10.0.0.8"], age: .seconds(time), openingRoute: true))
    }
    #expect(RecoveryPlan.refreshViewer(advertised: "hz-saved", current: ["10.0.0.8"], age: .seconds(2)))
}

@Test func boundedHandshakePreservesUserApproval() {
    func retry(_ age: Int, fallback: Bool = false, nearby: Bool = false, prompt: Bool = false) -> Bool {
        RecoveryPlan.retryStalledSetup(
            age: .seconds(age), waitingForNearby: nearby, reviewing: prompt, fallback: fallback)
    }
    #expect(!retry(11))
    #expect(retry(12))
    #expect(!retry(12, fallback: true))
    #expect(!retry(25, fallback: true))
    #expect(retry(32, fallback: true))
    #expect(!retry(40, nearby: true))
    #expect(!retry(40, prompt: true))
    #expect(!HostChannel.setupExpired(age: .seconds(11), verified: false, fallback: false))
    #expect(HostChannel.setupExpired(age: .seconds(12), verified: false, fallback: false))
    #expect(!HostChannel.setupExpired(age: .seconds(23), verified: false, fallback: true))
    #expect(HostChannel.setupExpired(age: .seconds(32), verified: false, fallback: true))
    #expect(!HostChannel.setupExpired(age: .seconds(80), verified: true, fallback: false))
    #expect(HostChannel.setupExpired(age: .seconds(85), verified: true, fallback: true))
}

@Test func aStaleAddressDoesNotMonopolizeListening() {
    let now = ContinuousClock.now
    var routes = RouteSchedule()
    routes.attempted("a", now: now)
    #expect(routes.nextAttempt(for: "a") == now.advanced(by: .seconds(20)))
    #expect(routes.nextAttempt(for: "b") == nil)
    routes.attempted("b", now: now.advanced(by: .seconds(12)))
    #expect(routes.nextAttempt(for: "a") == now.advanced(by: .seconds(20)))
    routes.attempted("c", now: now.advanced(by: .seconds(21)))
    #expect(routes.nextAttempt(for: "a") == nil)
    #expect(routes.nextAttempt(for: "b") == now.advanced(by: .seconds(32)))
}

@Test func onlyEstablishedViewerDefersRecoveryUntilForeground() {
    let expired = ContinuousClock.now - .seconds(24 * 60 * 60)
    #expect(ViewerContinuity.suspendedDeadline(wasConnected: true, prior: expired) == nil)
    #expect(ViewerContinuity.suspendedDeadline(wasConnected: false, prior: expired) == expired)
}

@Test func wakeRechecksTheOriginalDisplay() {
    let saved = UUID()
    func resolve(_ screens: [SavedScreen], granted: Bool = true, waking: Bool = true) -> SavedScreen.Step {
        SavedScreen.restoreStep(for: saved, among: screens, desktopAllowed: granted, wakeRequested: waking)
    }
    let awake = SavedScreen(id: 46, identity: saved, asleep: false, active: true, mirrored: false)
    #expect(resolve([]) == .wait)
    #expect(resolve([], waking: false) == .unavailable)
    #expect(resolve([], granted: false) == .unavailable)
    #expect(resolve([awake]) == .capture(46))
    #expect(resolve([awake], granted: false) == .unavailable)
    #expect(resolve([awake, awake]) == .unavailable)
    #expect(
        resolve([.init(id: 46, identity: UUID(), asleep: false, active: true, mirrored: false)]) == .unavailable)
    #expect(resolve([.init(id: 46, identity: saved, asleep: false, active: true, mirrored: true)]) == .unavailable)
}

@Test func automaticOnlyRaisesResolutionOnSustainedLocalThroughput() {
    #expect(StreamPolicy.frameWindow(localMax: false, smoothLocal: true, oldestAge: 30) == 2)
    #expect(StreamPolicy.frameWindow(localMax: false, smoothLocal: true, oldestAge: 42) == 1)
    #expect(StreamPolicy.frameWindow(localMax: false, oldestAge: 30) == 1)
    for local in [false, true] {
        var policy = StreamPolicy(.automatic)
        for _ in 0..<7 { policy.observe(delay: 24, framesPerSecond: 52, local: local) }
        #expect(policy.resolution == .hd)
        policy.observe(delay: 24, framesPerSecond: 52, local: local)
        #expect(policy.resolution == (local ? .uhd : .hd))
        for _ in 0..<2 { policy.observe(delay: 58, framesPerSecond: 14, local: local) }
        #expect(policy.resolution == .hd)
    }
}

@Test func appSwitchWindowPreservesScopeAndExpiresEvenAcrossSuspension() {
    let now = ContinuousClock.now
    let window = ViewerReturnWindow(now: now)
    func action(
        _ elapsed: Duration, active: Bool = true, unlocked: Bool = true,
        interrupted: Bool = false, saved: Bool = true
    ) -> ViewerReturnWindow.Action {
        window.action(
            foreground: active, protected: unlocked, interrupted: interrupted,
            saved: saved, now: now + elapsed)
    }
    #expect(action(.seconds(299), active: false) == .wait)
    #expect(action(.seconds(1), active: false, interrupted: true) == .wait)
    #expect(action(.seconds(270)) == .resume)
    #expect(action(.seconds(290), interrupted: true) == .rejoin)
    #expect(action(.seconds(300)) == .end)
    #expect(action(.seconds(500), interrupted: true) == .end)
    #expect(action(.seconds(2), unlocked: false) == .wait)
    #expect(action(.seconds(4), active: false, unlocked: false) == .wait)
    #expect(action(.seconds(5), active: false, unlocked: true) == .wait)
    #expect(action(.seconds(6), unlocked: true) == .resume)
    #expect(action(.seconds(7), unlocked: false, interrupted: true) == .wait)
    #expect(action(.seconds(8), unlocked: true, interrupted: true) == .rejoin)
    #expect(action(.seconds(10), unlocked: false, saved: false) == .end)
    #expect(action(.seconds(299), unlocked: false) == .wait)
    #expect(action(.seconds(300), unlocked: false) == .end)
    #expect(action(.seconds(301), unlocked: true) == .end)
    #expect(action(.seconds(3), interrupted: true, saved: false) == .end)
}

@Test func fallbackDefaultDoesNotOverrideExplicitChoices() throws {
    let name = "test." + UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: name))
    defer { defaults.removePersistentDomain(forName: name) }
    #expect(FallbackOffer.isEnabled(in: defaults))
    defaults.set(false, forKey: "allowEncryptedFallback")
    #expect(!FallbackOffer.isEnabled(in: defaults))
    defaults.set(true, forKey: "allowEncryptedFallback")
    #expect(FallbackOffer.isEnabled(in: defaults))
}
