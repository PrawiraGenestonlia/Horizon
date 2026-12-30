import CryptoKit
import Foundation
import Testing

@testable import HorizonKit

@Test func eligibleDesktopIncludesUnlockRequestsWithoutAnotherSetting() {
    let id = UUID()
    defer { HealthSharing.allow(id, enabled: false) }
    HealthSharing.approveMonitor(id)
    var settings = ViewerSettings().remembering(isNewPair: true, reuseDisplay: true)
    settings.control = true
    settings.display = ViewerSettings.phoneWorkspace
    func allowed(_ settings: ViewerSettings, _ state: StandbySuspension.Admission = .locked) -> Bool {
        MacUnlockPermission.permitted(grant: id, settings: settings, access: state)
    }
    #expect(allowed(settings))
    #expect(!DevicePermissions(id).power)
    #expect(!allowed(settings, .desktop) && !allowed(settings, .blocked))
    #expect(!allowed(.monitorSettings))
    #expect(!MacUnlockPermission.permitted(grant: UUID(), settings: settings, access: .locked))
    settings.display = UUID()
    #expect(allowed(settings))
    var changed = settings
    changed.control = false
    #expect(!allowed(changed))
    changed = settings
    changed.display = nil
    #expect(!allowed(changed))
    changed = settings
    changed.fastConnect = false
    #expect(!allowed(changed))
    changed = .monitorSettings
    changed.control = true
    changed.display = UUID()
    #expect(!allowed(changed))
}

@Test func unlockFollowsCurrentLockedMonitoringGrant() {
    let id = UUID()
    defer {
        HealthSharing.allow(id, enabled: false)
        UserDefaults.standard.removeObject(forKey: PowerAction.preference(id))
    }
    var settings = ViewerSettings()
    settings.fastConnect = true
    settings.control = true
    settings.display = UUID()
    func allowed() -> Bool {
        MacUnlockPermission.permitted(grant: id, settings: settings, access: .locked)
    }
    #expect(!allowed())
    HealthSharing.allow(id, enabled: true)
    #expect(!allowed())
    HealthSharing.allowMonitoring(id, enabled: true)
    #expect(!allowed())
    var draft = DevicePermissions(id)
    draft.setMonitoring(true)
    draft.apply(to: UUID(), enabled: true, control: true, access: .desktop)
    draft.apply(to: id, enabled: true, control: true, access: .locked)
    #expect(!allowed())
    draft.apply(to: id, enabled: true, control: true, access: .desktop)
    #expect(allowed())
    HealthSharing.allowWhileLocked(id, enabled: false)
    #expect(!allowed())
    HealthSharing.allowWhileLocked(id, enabled: true)
    #expect(allowed())
    HealthSharing.allow(id, enabled: false)
    #expect(!allowed())
}

@Test func macUnlockTicketRequiresFreshConsentForThisGrantAndLock() throws {
    let now = ContinuousClock.now
    let testKey = P256.Signing.PrivateKey()
    let key = testKey.publicKey.x963Representation
    let id = UUID()
    let lifetime = UUID()
    let ticket = MacUnlockTicket(grant: id, lifetime: lifetime, now: now)
    let envelope = try #require(MacUnlock.envelope(UUID().uuidString))
    let request = MacUnlock.challenge(nonce: ticket.nonce, envelope: envelope)
    let proof = try testKey.signature(for: request).rawRepresentation
    var pending: MacUnlockTicket? = ticket
    #expect(
        MacUnlockTicket.consume(
            &pending, grant: id, lifetime: lifetime, publicKey: key, proof: proof, envelope: envelope))
    #expect(
        !MacUnlockTicket.consume(
            &pending, grant: id, lifetime: lifetime, publicKey: key, proof: proof, envelope: envelope))
    let power = try testKey.signature(for: PowerAction.lock.challenge(ticket.nonce)).rawRepresentation
    let other = try #require(MacUnlock.envelope(UUID().uuidString))
    for (approval, lock, signer, data, signature, at) in [
        (id, lifetime, key, envelope, proof, now.advanced(by: .seconds(60))),
        (UUID(), lifetime, key, envelope, proof, now),
        (id, UUID(), key, envelope, proof, now),
        (id, lifetime, key, envelope, power, now),
        (id, lifetime, key, other, proof, now),
        (id, lifetime, P256.Signing.PrivateKey().publicKey.x963Representation, envelope, proof, now),
        (id, lifetime, key, envelope, Data(), now),
    ] {
        pending = ticket
        let ok = MacUnlockTicket.consume(
            &pending, grant: approval, lifetime: lock, publicKey: signer,
            proof: signature, envelope: data, now: at)
        #expect(!ok && pending == nil)
    }
}

@Test func unlockRequestIsBoundedAndUsesThePrivateChannel() throws {
    let key = SymmetricKey(size: .bits256)
    var sender = try ControlChannel(host: false) { _, _ in key }
    var receiver = try ControlChannel(host: true) { _, _ in key }
    let text = UUID().uuidString + " \u{00E9} \u{03A9} "
    let envelope = try #require(MacUnlock.envelope(text))
    #expect(MacUnlock.password(envelope) == text)
    #expect(MacUnlock.envelope("") == nil)
    #expect(MacUnlock.envelope("a\u{0}b") == nil)
    #expect(MacUnlock.envelope(String(repeating: "x", count: MacUnlock.length)) == nil)
    #expect(MacUnlock.password(Data([65])) == nil)
    let id = UUID()
    let signature = Data(repeating: 1, count: 64)
    let request = Command.confirmMacUnlock(id, envelope, signature)
    let wire = try sender.seal(request)
    #expect(wire.range(of: Data(text.utf8)) == nil)
    #expect(try receiver.open(wire.dropFirst(2)) == request)
    let short = try #require(MacUnlock.envelope("x"))
    let other = try sender.seal(.confirmMacUnlock(id, short, signature))
    #expect(other.count == wire.count)
}

@Test @MainActor func preflightCannotStartWithoutApproval() async {
    let (prompt, result) = await MacLockPrompt.prepare(grant: UUID()) { false }
    #expect(prompt == nil && result == .unavailable)
}

@Test func unlockRequiresANewExplicitLiveReading() {
    let start = ContinuousClock.now
    func result(_ offset: Int?, locked: Bool? = false, live: Bool = true, at elapsed: Int = 4)
        -> MacUnlockObservation
    {
        .resolve(
            since: start, received: offset.map { start + .seconds($0) },
            locked: locked, live: live, now: start + .seconds(elapsed))
    }
    #expect(result(nil) == .waiting)
    #expect(result(-1) == .waiting)
    #expect(result(0) == .waiting)
    #expect(result(5) == .waiting)
    #expect(result(2, locked: nil) == .waiting)
    #expect(result(2, live: false) == .noUpdate)
    #expect(result(2, locked: true) == .waiting)
    #expect(result(3) == .unlocked)
    #expect(result(1, at: 12) == .noUpdate)
    #expect(result(10, locked: true, at: 12) == .waiting)
    #expect(result(12, locked: true, at: 12) == .stillLocked)
    #expect(result(11, locked: true, at: 16) == .noUpdate)
    #expect(result(13, locked: nil, at: 13) == .noUpdate)
    #expect(result(13, locked: false, at: 13) == .unlocked)
    #expect(result(14, at: 15) == .unlocked)
    #expect(result(16, locked: true, at: 17) == .stillLocked)
    #expect(result(16, locked: nil, at: 17) == .noUpdate)
}

@Test func unlockCancellationRequiresHostSupportAndKeepsPreviousRepliesReadable() throws {
    enum Prior: Codable, Equatable { case macUnlockResponse(UUID, MacUnlockReply) }
    let id = UUID()
    let prompt = MacUnlockReply.prompt(Data(repeating: 31, count: 32))
    let earlier = Prior.macUnlockResponse(id, prompt)
    let current = Command.macUnlockResponse(id, prompt, canCancel: true)
    let encode = JSONEncoder()
    let decode = JSONDecoder()
    #expect(try decode.decode(Prior.self, from: encode.encode(current)) == earlier)
    #expect(try decode.decode(Command.self, from: encode.encode(earlier)) == .macUnlockResponse(id, prompt))
    for action in [MacSignInAction.field, .defaultButton] {
        let sent = Command.macUnlockResponse(id, .submitted, action: action)
        let encoded = try encode.encode(sent)
        #expect(try decode.decode(Prior.self, from: encoded) == .macUnlockResponse(id, .submitted))
        #expect(try decode.decode(Command.self, from: encoded) == sent)
        #expect(MacUnlockDelivery.response(.submitted, action: action) == .submittedVia(action))
        #expect(MacUnlockDelivery.response(.submitted, action: action).outcome == .submitted)
        #expect(MacUnlockDelivery.response(.unavailable, action: action).outcome == .unavailable)
        #expect(MacUnlockDelivery.response(.expired, action: action).outcome == .expired)
        #expect(MacUnlockDelivery.response(.limited, action: action).outcome == .limited)
    }
    #expect(MacUnlockDelivery.response(.submitted, action: nil) == .received(.submitted))
    let cancel = Command.cancelMacUnlock(id)
    #expect(try decode.decode(Command.self, from: encode.encode(cancel)) == cancel)
}

@Test func unlockReceiptMustBeFreshAndExplicitToSaveOrContinue() {
    let time = ContinuousClock.now
    func allows(
        _ state: MacUnlockObservation, received: Bool = true, active: Bool = true, captured: Bool = false,
        age: Int = 2
    ) -> Bool {
        state.permitsContinuation(
            acknowledged: received, foreground: active, captured: captured, since: time, now: time + .seconds(age))
    }
    #expect(allows(.unlocked))
    #expect(!allows(.unlocked, age: 12))
    #expect(!allows(.unlocked, received: false))
    #expect(!allows(.unlocked, active: false))
    #expect(!allows(.unlocked, captured: true))
    for state in [MacUnlockObservation.stillLocked, .noUpdate, .waiting] {
        #expect(!allows(state))
    }
}

@Test func unlockNoticesRemainAdvisoryAcrossVersions() throws {
    enum Prior: Codable, Equatable {
        case macUnlockResponse(UUID, MacUnlockReply, canCancel: Bool?, action: MacSignInAction?)
    }
    let nonce = Data(repeating: 3, count: 32)
    let id = UUID()
    let old = Prior.macUnlockResponse(id, .prompt(nonce), canCancel: true, action: nil)
    let new = Command.macUnlockResponse(id, .prompt(nonce), canCancel: true, notice: .fieldOnly)
    let encode = JSONEncoder()
    let decode = JSONDecoder()
    #expect(try decode.decode(Prior.self, from: encode.encode(new)) == old)
    #expect(try decode.decode(Command.self, from: encode.encode(old))
        == .macUnlockResponse(id, .prompt(nonce), canCancel: true))
    let prompt = MacUnlockDelivery.response(.prompt(nonce), action: nil, notice: .fieldOnly)
    #expect(prompt.challenge?.nonce == nonce)
    #expect(prompt.challenge?.fieldOnly == true)
    #expect(MacUnlockDelivery.received(.prompt(nonce)).challenge?.fieldOnly == false)
    #expect(MacUnlockDelivery.fieldPrompt(Data()).challenge == nil)
    let uncertain = MacUnlockDelivery.response(.unavailable, action: nil, notice: .confirmationUnknown)
    #expect(uncertain.outcome == .unknown && uncertain.challenge == nil)
    let failed = Command.macUnlockResponse(id, .unavailable, notice: .confirmationUnknown)
    #expect(try decode.decode(Prior.self, from: encode.encode(failed))
        == .macUnlockResponse(id, .unavailable, canCancel: nil, action: nil))
    for reason in [MacUnlockReply.unavailable, .limited, .expired, .submitted] {
        for notice in [MacSignInNotice.fieldOnly, .confirmationUnknown] {
            let result = MacUnlockDelivery.response(reason, action: .defaultButton, notice: notice)
            #expect(result.outcome != .submitted && result.challenge == nil)
        }
    }
}

@Test func unlockOnlyNeverImpliesDesktopConsentOrBypassesTheLiveOffer() {
    for hold in [ServerVitals.DesktopHold.busy, .mirror, .recording, .workspace] {
        #expect(MacUnlockMode(live: true, locked: true, hold: hold, offered: true) == nil)
        #expect(!MacUnlockHandoff.canObserve(live: true, permitted: true, hasSample: true, hold: hold))
    }
    for hold: ServerVitals.DesktopHold? in [nil, .display] {
        #expect(MacUnlockMode(live: false, locked: true, hold: hold, offered: true) == nil)
        #expect(MacUnlockMode(live: true, locked: false, hold: hold, offered: true) == nil)
        #expect(MacUnlockMode(live: true, locked: nil, hold: hold, offered: true) == nil)
        #expect(MacUnlockMode(live: true, locked: true, hold: hold, offered: false) == nil)
    }
    let observing = MacUnlockHandoff.canObserve(live: true, permitted: true, hasSample: true, hold: .display)
    #expect(observing)
    #expect(!MacUnlockHandoff.canObserve(live: true, permitted: false, hasSample: true, hold: .display))
    #expect(!MacUnlockHandoff.canOpen(
        observing: observing, active: true, samePair: true, live: true, locked: false, held: true, received: .now))
    var consent = DesktopConsent(openDesktop: false)
    let authorized = consent.consume(verified: true, sameDevice: true)
    #expect(!authorized)
}

@Test func unlockTransitionKeepsObservingButRequiresFreshApprovalToOpen() {
    let now = ContinuousClock.now
    let observing = MacUnlockHandoff.canObserve(live: true, permitted: true, hasSample: true, hold: nil)
    #expect(observing)
    for (live, permit, sample, held) in [
        (false, true, true, false), (true, false, true, false), (true, true, false, false), (true, true, true, true)
    ] {
        #expect(!MacUnlockHandoff.canObserve(
            live: live, permitted: permit, hasSample: sample, hold: held ? .busy : nil))
    }
    func opens(
        _ locked: Bool?, active: Bool = true, same: Bool = true, live: Bool = true,
        held: Bool = false, age: Int = 0
    ) -> Bool {
        MacUnlockHandoff.canOpen(
            observing: observing, active: active, samePair: same, live: live,
            locked: locked, held: held, received: now - .seconds(age), now: now)
    }
    #expect([true, nil, false].map { opens($0) } == [false, false, true])
    #expect(!opens(false, active: false))
    #expect(!opens(false, same: false))
    #expect(!opens(false, live: false))
    #expect(!opens(false, held: true))
    #expect(!opens(false, age: 7))
    #expect(!opens(false, age: -1))
    let state = MacUnlockObservation.resolve(
        since: now - .seconds(2), received: now, locked: false, live: true, now: now)
    #expect(!state.permitsContinuation(
        acknowledged: false, foreground: true, captured: false, since: now - .seconds(2), now: now))
}

@Test func combinedUnlockConsentCanOnlyBeUsedOnceForThatPair() {
    let now = ContinuousClock.now
    var grant = DesktopConsent(openDesktop: true, now: now)
    let firstUse = grant.consume(verified: true, sameDevice: true, now: now + .seconds(10))
    #expect(firstUse)
    let secondUse = grant.consume(verified: true, sameDevice: true, now: now + .seconds(11))
    #expect(!secondUse)
    for (open, verified, same, seconds) in [
        (false, true, true, 5), (true, false, true, 3), (true, true, false, 2), (true, true, true, 25),
    ] {
        var refused = DesktopConsent(openDesktop: open, now: now)
        let wrongScope = refused.consume(verified: verified, sameDevice: same, now: now + .seconds(seconds))
        #expect(!wrongScope)
        let replay = refused.consume(verified: true, sameDevice: true, now: now + .seconds(seconds + 1))
        #expect(!replay)
    }
    #expect(PairSecret().unlockBinding(for: Data([42])) == nil)
}

@Test func unlockDeliveryPreservesUncertainty() {
    #expect(MacUnlockDelivery.notSent.outcome == .notSent)
    #expect(MacUnlockDelivery.noReply.outcome == .unknown)
    #expect(MacUnlockDelivery.received(.expired).outcome == .expired)
    #expect(MacUnlockDelivery.received(.prompt(Data())).outcome == .unknown)
    #expect(MacUnlockDelivery.received(.limited).outcome == .limited)
    #expect(MacUnlockDelivery.received(.unavailable).outcome == .unavailable)
    #expect(MacUnlockDelivery.received(.submitted).outcome == .submitted)
}

@Test func duplicateNotificationsDoNotRearmOrInvalidateALock() {
    var epoch = HostConsole.Epoch()
    var current = StandbySuspension()
    let initial = epoch.id
    current.pause(.locked)
    epoch.update(current)
    let locked = epoch.id
    #expect(initial != locked)
    current.pause(.locked)
    epoch.update(current)
    #expect(epoch.id == locked)
    current.resume(.sleeping)
    epoch.update(current)
    #expect(epoch.id == locked)
    current.pause(.inactiveUser)
    epoch.update(current)
    #expect(epoch.id != locked && !epoch.events.canCheckHealth)
    current.resume(.inactiveUser)
    epoch.update(current)
    let resumed = epoch.id
    #expect(resumed != locked)
    current.resume(.locked)
    epoch.update(current)
    #expect(epoch.id != resumed && !epoch.events.paused)
}

@Test func monitorReportsOnlyWhatTheConsoleActuallyConfirmed() {
    var events = StandbySuspension()
    func report(_ locked: Bool, desktop: Bool, onConsole: Bool = true) -> HostConsole.Report {
        .init(events: events, onConsole: onConsole, systemLocked: locked, hasDesktop: desktop)
    }
    #expect(report(true, desktop: true).locked == true)
    #expect(report(false, desktop: false).locked == nil)
    events.pause(.locked)
    #expect(report(false, desktop: true).locked == nil)
    #expect(report(false, desktop: true).access == .locked)
    #expect(report(true, desktop: false).locked == true)
    #expect(report(true, desktop: false, onConsole: false).locked == nil)
    events.resume(.locked)
    events.pause(.displayAsleep)
    #expect(report(false, desktop: true).locked == false)
    events.pause(.sleeping)
    #expect(report(true, desktop: true).access == .blocked)
    #expect(report(true, desktop: false).locked == nil)
}

@Test @MainActor func lockCheckSeparatesSignInControlsWithoutMakingARequest() {
    typealias Button = LoginButton<Int>
    #expect(Button.absent.compatibility == .fieldOnly)
    #expect(Button.unassociated.compatibility == .unverifiedButton)
    #expect(Button.disabled.compatibility == .disabledButton)
    #expect(Button.ineligible.compatibility == .inactiveButton)
    #expect(Button.verified(5).compatibility == .ready)
    // The check cannot change an associated but unusable button to a field submission.
    for button in [Button.disabled, .ineligible] {
        guard case .unavailable = button.submission else {
            Issue.record("An unavailable control must stop sign-in")
            continue
        }
    }
}

@Test @MainActor func lockCheckNeverInspectsAnUnlockedSleepingOrUntrustedConsole() async {
    for (valid, trusted, awake, result) in [
        (false, true, true, LockScreenCheck.Result.changed),
        (true, false, true, .permissionRequired), (true, true, false, .asleep)
    ] {
        var reads = 0
        let status = await LockScreenCheck.observe(
            valid: { valid }, trusted: { trusted }, awake: { awake },
            sample: { reads += 1; return .ready }, settle: {})
        #expect(reads == 0)
        #expect(status == result)
    }
}

@Test @MainActor func lockCheckInvalidatesStaleOrCancelledReadings() async {
    var sameLock = true
    let changed = await LockScreenCheck.observe(
        valid: { sameLock }, trusted: { true }, awake: { true },
        sample: { sameLock = false; return .ready }, settle: {})
    #expect(changed == .changed)
    var trusted = true
    let revoked = await LockScreenCheck.observe(
        valid: { true }, trusted: { trusted }, awake: { true },
        sample: { .ready }, settle: { trusted = false })
    #expect(revoked == .permissionRequired)
    let cancelled = await LockScreenCheck.observe(
        valid: { true }, trusted: { true }, awake: { true },
        sample: { .ready }, settle: { throw CancellationError() })
    #expect(cancelled == .changed)
}

@Test @MainActor func lockCheckAllowsTimeForAnUnambiguousSignInButton() async {
    for missing in [LockScreenCheck.Result.fieldOnly, .unverifiedButton, .disabledButton,
                    .inactiveButton, .unsupportedField, .unavailable] {
        var samples = [missing, .ready, missing, .ready, .ready]
        let result = await LockScreenCheck.observe(
            valid: { true }, trusted: { true }, awake: { true },
            sample: { samples.isEmpty ? .unavailable : samples.removeFirst() }, settle: {})
        #expect(result == .ready && samples.isEmpty)
        let noButton = await LockScreenCheck.observe(
            valid: { true }, trusted: { true }, awake: { true }, sample: { missing }, settle: {})
        #expect(noButton == missing)
    }
}

@Test @MainActor func loginRequiresAnUnambiguousFormForAnUnlinkedSystemDefault() {
    func matches(_ children: [Int], button: Int = 2) -> Bool {
        MacUnlockCommit.singleForm(field: 1, defaultButton: button, children: children, same: ==)
    }
    #expect(matches([1, 2]))
    #expect(matches([2, 1]))
    #expect(!matches([1, 2, 3]))
    #expect(!matches([2, 2]))
    #expect(!matches([1, 1], button: 1))
    #expect(!matches([1, 3]))
    #expect(!matches([1]))
    #expect(!matches([]))
}

@Test func loginSurfaceKeepsTheSheetSeparateFromItsParentAndOtherSheets() throws {
    typealias Surface = LoginSurface<Int>
    func resolve(_ window: Int?, _ top: Int?) throws -> Surface? {
        try Surface.resolve(
            window: window, top: top, kind: { $0 < 10 ? .window : .sheet },
            owner: { [10: 1, 11: 1, 12: 2][$0] }, same: ==)
    }
    let sheet = try #require(try resolve(1, 10))
    let button = try #require(try resolve(1, 10))
    let other = try #require(try resolve(1, 11))
    let parent = try #require(try resolve(1, 1))
    let direct = try #require(try resolve(1, nil))
    let topOnly = try #require(try resolve(nil, 1))
    #expect(sheet.window == 1 && sheet.root == 10 && sheet.needsFocusCheck)
    #expect(sheet.matches(button, same: ==))
    #expect(!sheet.matches(parent, same: ==))
    #expect(!sheet.matches(other, same: ==))
    #expect(direct.matches(topOnly, same: ==) && topOnly.needsFocusCheck)
    #expect(try resolve(nil, nil) == nil)
    #expect(throws: Surface.Problem.self) { try resolve(1, 2) }
    #expect(throws: Surface.Problem.self) { try resolve(1, 12) }
    #expect(throws: Surface.Problem.self) { try resolve(1, 13) }
    #expect(throws: Surface.Problem.self) { try resolve(10, nil) }
}

@Test @MainActor func loginWaitsForLateButtonWithoutResubmittingOrExtendingTheTicket() async throws {
    let start = ContinuousClock.now
    var time = start
    var edits = 0
    var fields = 0
    var buttons: [Int] = []
    var target = MacUnlockCommit.Submission<Int>.unavailable
    let receipt = await MacUnlockCommit.perform(
        deadline: start + .seconds(3), eligible: { true }, edit: { edits += 1; return true },
        confirm: {
            target.submit(eligible: { true }, confirm: { fields += 1; return true },
                          press: { buttons.append($0); return true })
        }, clear: { Issue.record("A verified action must not be repeated") },
        settle: {
            target = try await MacUnlockCommit.settle(
                deadline: start + .seconds(3), eligible: { true },
                read: { time - start < .milliseconds(1200) ? .field : .button(5) }, same: ==,
                wait: { time += $0 }, now: { time })
        }, clock: { time })
    #expect(receipt == .sent && edits == 1 && fields == 0 && buttons == [5])
    #expect(time - start == .milliseconds(1450))

    var expired = false
    do {
        let _: MacUnlockCommit.Submission<Int> = try await MacUnlockCommit.settle(
            deadline: time + .milliseconds(300), eligible: { true }, read: { .button(5) },
            same: ==, wait: { time += $0 }, now: { time })
    } catch is CancellationError { expired = true }
    #expect(expired)
}

@Test @MainActor func loginWaitsForAStableSubmitTargetWithoutTryingTwoActions() {
    typealias Target = MacUnlockCommit.Submission<Int>
    func settled(_ sequence: [Target]) -> Int {
        var form = MacUnlockCommit.Form<Int>()
        for (index, item) in sequence.enumerated() {
            switch form.observe(item, final: index == sequence.count - 1, same: ==) {
            case .button(let id): return id
            case .field: return 0
            case .unavailable: return -1
            case nil: continue
            }
        }
        return -2
    }
    #expect(settled([.field, .field, .field]) == 0)
    #expect(settled([.field, .unavailable, .button(7), .button(7)]) == 7)
    #expect(settled([.button(7), .button(8)]) == -1)
    #expect(settled([.unavailable, .field, .field]) == -1)
    #expect(settled([.button(7), .field, .button(7)]) == -1)
    #expect(settled([.unavailable, .unavailable]) == -1)
}

@Test @MainActor func loginUsesOnlyOneExplicitConfirmationAndNeverRetriesAnUncertainAction() {
    typealias Target = MacUnlockCommit.Submission<Int>
    func attempt(_ target: Target, allowed: Bool = true, succeeds: Bool = true) -> [Int] {
        var actions: [Int] = []
        let sent = target.submit(
            eligible: { allowed },
            confirm: { actions.append(0); return succeeds },
            press: { actions.append($0); return succeeds })
        #expect(sent == (succeeds && !actions.isEmpty))
        return actions
    }
    #expect(attempt(.field) == [0])
    #expect(attempt(.button(7)) == [7])
    #expect(attempt(.button(7), succeeds: false) == [7])
    #expect(attempt(.field, succeeds: false) == [0])
    #expect(attempt(.unavailable).isEmpty)
    #expect(attempt(.button(7), allowed: false).isEmpty)
    #expect(attempt(.field, allowed: false).isEmpty)
}

@Test @MainActor func unlockWaitsForThePromptAndRevalidatesExactlyOnce() async {
    var trace: [String] = []
    let result = await MacUnlockCommit.perform(
        deadline: .now + .seconds(5),
        eligible: {
            trace.append("validate")
            return true
        },
        edit: {
            trace.append("edit")
            return true
        },
        confirm: {
            trace.append("confirm")
            return true
        },
        clear: { trace.append("clear") },
        settle: { trace.append("settle") })
    #expect(result == .sent)
    #expect(trace == ["validate", "edit", "settle", "validate", "confirm"])
}

@Test @MainActor func unlockStopsOnPermissionOrFocusLossDuringSettlement() async {
    var allowed = true
    var attempts = 0
    let result = await MacUnlockCommit.perform(
        deadline: .now + .seconds(5), eligible: { allowed },
        edit: {
            attempts += 1
            return true
        },
        confirm: {
            attempts += 1
            return true
        },
        clear: { attempts += 1 },
        settle: { allowed = false })
    #expect(result == .changed)
    #expect(attempts == 1)
}

@Test @MainActor func expiredOrCancelledUnlockNeverConfirms() async {
    for scenario in 0..<3 {
        var now = ContinuousClock.now
        let deadline = now + (scenario == 0 ? .milliseconds(100) : .seconds(3))
        var edits = 0
        var cleared = 0
        var confirmed = 0
        let result = await MacUnlockCommit.perform(
            deadline: deadline, eligible: { true },
            edit: {
                edits += 1
                return true
            },
            confirm: {
                confirmed += 1
                return true
            },
            clear: { cleared += 1 },
            settle: {
                if scenario == 1 { throw CancellationError() }
                now = deadline
            }, clock: { now })
        #expect(confirmed == 0)
        #expect(edits == (scenario == 0 ? 0 : 1))
        #expect(cleared == edits)
        #expect(result == (scenario == 0 ? .expired : .changed))
    }
}

@Test @MainActor func refusedEditOrConfirmationCannotReplay() async {
    for editAccepted in [true, false] {
        var edits = 0
        var cleared = 0
        var confirmed = 0
        let result = await MacUnlockCommit.perform(
            deadline: .now + .seconds(3), eligible: { true },
            edit: {
                edits += 1
                return editAccepted
            },
            confirm: {
                confirmed += 1
                return false
            },
            clear: { cleared += 1 }, settle: {})
        #expect(edits == 1)
        #expect(confirmed == (editAccepted ? 1 : 0))
        #expect(cleared == confirmed)
        #expect(result == (editAccepted ? .unconfirmed : .declined))
    }
}

@Test @MainActor func lockCheckReceiptIsShortLivedAndPrivateToTheGrant() {
    let grant = UUID()
    let start = ContinuousClock.now
    LockScreenCheck.note(.locked, grant: grant, at: start)
    #expect(LockScreenCheck.lastAttempt(for: UUID(), at: start) == nil)
    #expect(LockScreenCheck.lastAttempt(for: grant, at: start + .seconds(599)) == .locked)
    #expect(LockScreenCheck.lastAttempt(for: grant, at: start + .seconds(600)) == nil)
}
