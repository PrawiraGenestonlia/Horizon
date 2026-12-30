#if os(macOS)
    import Foundation
    import Security
    import Testing

    @testable import PowerSupport

    // No test in this suite registers a service, changes sleep settings or needs root.
    @Test func sharedPowerPreferencesKeepLidOptInExplicit() throws {
        let suite = "HorizonTest." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        #expect(WakePreference(defaults: defaults) == .off)
        defaults.set(true, forKey: "keepAwakeClosedLid")
        #expect(WakePreference(defaults: defaults) == .off)
        defaults.set(true, forKey: "keepAwakeOnPower")
        #expect(WakePreference(defaults: defaults) == .includingLid)
        WakePreference.off.save(to: defaults)
        #expect(!defaults.bool(forKey: "keepAwakeClosedLid"))
        #expect(!defaults.bool(forKey: "keepAwakeOnPower"))
        WakePreference.onPower.save(to: defaults)
        #expect(WakePreference(defaults: defaults) == .onPower)
        WakePreference.includingLid.save(to: defaults)
        #expect(WakePreference(defaults: defaults) == .includingLid)
        WakePreference.onPower.save(to: defaults)
        #expect(defaults.bool(forKey: "keepAwakeOnPower"))
        #expect(!defaults.bool(forKey: "keepAwakeClosedLid"))
    }

    @Test(arguments: [WakePreference.off, .onPower, .includingLid])
    func closingTheDashboardReleasesButDoesNotErasePreferences(_ preference: WakePreference) {
        #expect(preference.effective(dashboardOpen: false) == .off)
        #expect(preference.effective(dashboardOpen: true) == preference)
    }

    private final class SimulatedSleep: SleepSystem {
        var disabled: Bool? = false
        var journal = false
        var permitClaim = true
        var failRestore = false
        var failEnable = false
        var writes: [Bool] = []

        func claim() -> Bool {
            guard permitClaim, !journal else { return false }
            journal = true
            return true
        }
        func clear() -> Bool {
            journal = false
            return true
        }
        func setDisabled(_ value: Bool) -> Bool {
            writes.append(value)
            if !value && failRestore { return false }
            disabled = value
            return !value || !failEnable
        }
    }

    private struct Rig {
        let system: SimulatedSleep
        var lease: LidLease
        let start = ContinuousClock.now
        init(_ system: SimulatedSleep = SimulatedSleep()) {
            self.system = system
            lease = LidLease(system: system)
        }
        @discardableResult mutating func step(
            seconds: Int = 0, pulse: Bool = true, connected: Bool = true, console: Bool = true,
            ac: Bool = true, cool: Bool = true, lid: Bool = true
        ) -> LidStatus {
            lease.reconcile(
                system, now: start.advanced(by: .seconds(seconds)), renew: pulse, connected: connected,
                consoleUser: console, onAC: ac, cool: cool, hasLid: lid)
        }
    }

    @Test func closedLidOnlyForActiveLaptopOnMains() {
        var rig = Rig()
        #expect(rig.step(ac: false) == .battery)
        #expect(rig.step(console: false) == .inactiveUser)
        #expect(rig.step(cool: false) == .thermal)
        #expect(rig.step(lid: false) == .unavailable)
        #expect(rig.step(connected: false) == .waiting)
        #expect(rig.step(pulse: false) == .waiting)
        #expect(rig.system.writes.isEmpty)
    }

    @Test func unplugReleasesAndRequiresAnotherHeartbeat() {
        var rig = Rig()
        #expect(rig.step() == .active)
        #expect(rig.step(seconds: 1, pulse: false, ac: false) == .battery)
        #expect(rig.step(seconds: 2, pulse: false) == .waiting)
        #expect(!rig.system.journal)
        #expect(rig.step(seconds: 4) == .active)
        #expect(rig.step(seconds: 6, connected: false) == .waiting)
        #expect(rig.system.writes == [true, false, true, false])
    }

    @Test func heatAndUserSwitchBothEndLease() {
        var rig = Rig()
        rig.step()
        #expect(rig.step(cool: false) == .thermal)
        #expect(!rig.system.journal)
        rig.step()
        #expect(rig.step(console: false) == .inactiveUser)
        #expect(rig.system.writes == [true, false, true, false])
    }

    @Test func leaseSurvivesDaysOfRenewalsButNotStalledApp() {
        var rig = Rig()
        for t in stride(from: 0, through: 172_800, by: 4) { rig.step(seconds: t) }
        #expect(rig.step(seconds: 172_814, pulse: false) == .active)
        #expect(rig.system.writes == [true])
        #expect(rig.step(seconds: 172_815, pulse: false) == .waiting)
        #expect(rig.system.writes == [true, false])
        #expect(!rig.system.journal)
    }

    @Test func preexistingPolicyAndUnknownStateAreUntouched() {
        var rig = Rig()
        rig.system.disabled = true
        #expect(rig.step() == .otherOwner)
        #expect(rig.step(connected: false) == .waiting)
        rig.system.disabled = nil
        #expect(rig.step() == .unavailable)
        rig.system.disabled = false
        rig.system.permitClaim = false
        #expect(rig.step() == .unavailable)
        #expect(rig.system.writes.isEmpty)
    }

    @Test func failedEnableRollsBackEvenIfWritePartiallySucceeded() {
        var rig = Rig()
        rig.system.failEnable = true
        #expect(rig.step() == .unavailable)
        #expect(rig.system.writes == [true, false])
        #expect(!rig.system.journal)
    }

    @Test func crashRecoveryPrecedesNewRequestAndRetriesFailedReset() {
        var old = Rig()
        old.step()
        var next = Rig(old.system)
        next.system.failRestore = true
        #expect(next.step() == .restoring)
        #expect(next.system.journal)
        next.system.failRestore = false
        #expect(next.step() == .waiting)
        #expect(!next.system.journal)
        #expect(next.step() == .active)
        #expect(next.system.writes == [true, false, false, true])
    }

    @Test func powerServiceBindsBothSignatures() throws {
        let app = try #require(PowerIdentity(id: "org.example.Horizon", team: "TESTTEAM00", helper: false))
        let helper = try #require(PowerIdentity(id: app.label, team: "TESTTEAM00", helper: true))
        #expect(helper.app == app.app)
        #expect(app.requirement(forHelper: false) != helper.requirement(forHelper: true))
        for requirement in [helper.requirement(forHelper: false), app.requirement(forHelper: true)] {
            var result: SecRequirement?
            #expect(SecRequirementCreateWithString(requirement as CFString, [], &result) == errSecSuccess)
        }
        #expect(PowerIdentity(id: app.app, team: "TESTTEAM00", helper: true) == nil)
        #expect(PowerIdentity(id: app.label, team: "TESTTEAM00", helper: false) == nil)
        #expect(PowerIdentity(id: app.app, team: "", helper: false) == nil)
        #expect(PowerIdentity(id: "other.app\" or true", team: "TESTTEAM00", helper: false) == nil)
    }
#endif

#if os(macOS)
    import ServiceManagement

    @Test func firstInstallRegistersMissingLidHelper() throws {
        for initial in [SMAppService.Status.notFound, .notRegistered, .requiresApproval, .enabled] {
            var current = initial
            var calls = 0
            let status = try PowerRegistration.prepare(
                status: { current },
                register: {
                    calls += 1
                    current = .requiresApproval
                })
            #expect(calls == (initial == .enabled || initial == .requiresApproval ? 0 : 1))
            #expect(status == (initial == .enabled ? .enabled : .requiresApproval))
        }
    }
    @Test @MainActor func interruptedPowerProxyReportsBackWithoutAnActorTrap() async throws {
        // Simulate an unavailable service without addressing the installed helper.
        let listener = NSXPCListener.anonymous()
        let channel = NSXPCConnection(listenerEndpoint: listener.endpoint)
        listener.resume()
        listener.invalidate()
        channel.remoteObjectInterface = NSXPCInterface(with: PowerLease.self)
        channel.resume()
        defer { channel.invalidate() }
        let failure = AsyncStream<Void>.makeStream()
        let service = try #require(
            PowerChannel.proxy(channel) {
                failure.continuation.yield(())
                failure.continuation.finish()
            })
        let timeout = Task {
            try await Task.sleep(for: .seconds(4))
            failure.continuation.finish()
        }
        defer { timeout.cancel() }
        service.renew { _ in failure.continuation.finish() }
        var events = failure.stream.makeAsyncIterator()
        let reported = await events.next() != nil
        #expect(reported)
    }

    @Test func pendingApprovalIsDistinctFromRejectedRegistration() throws {
        var state = SMAppService.Status.notFound
        let value = try PowerRegistration.prepare(
            status: { state },
            register: {
                state = .requiresApproval
                throw CocoaError(.userCancelled)
            })
        #expect(value == .requiresApproval)
        #expect(throws: CocoaError.self) {
            try PowerRegistration.prepare(status: { .notFound }, register: { throw CocoaError(.fileNoSuchFile) })
        }
    }
#endif
