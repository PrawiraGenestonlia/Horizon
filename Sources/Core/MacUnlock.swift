import CryptoKit
import Foundation

/// A separate purpose and one fresh signature for one attempt. No desktop
/// grant is issued here. macOS alone decides whether the session unlocks.
public enum MacUnlockReply: Codable, Sendable, Equatable {
    case prompt(Data)
    case unavailable
    case expired
    case submitted
    case limited
}

/// Which action the Mac acknowledged, never a claim that sign-in worked.
/// Transient, visible only to the device that made this specific request.
public enum MacSignInAction: String, Codable, Sendable {
    case field, defaultButton
}

/// Optional advice inside the existing authenticated response. It can
/// narrow what the viewer does, never turn a refusal into an approval.
public enum MacSignInNotice: String, Codable, Sendable {
    case fieldOnly, confirmationUnknown
}

/// Local transport outcome. An authenticated refusal and a lost reply are
/// different facts. This wrapper never changes an existing peer's wire format.
public enum MacUnlockDelivery: Sendable, Equatable {
    case notSent
    case noReply
    case received(MacUnlockReply)
    case submittedVia(MacSignInAction)
    case fieldPrompt(Data)
    case unconfirmedAction

    static func response(
        _ reply: MacUnlockReply, action: MacSignInAction?, notice: MacSignInNotice? = nil
    ) -> Self {
        switch (reply, notice) {
        case (.prompt(let nonce), .fieldOnly): return .fieldPrompt(nonce)
        case (.unavailable, .confirmationUnknown): return .unconfirmedAction
        case (.submitted, .none):
            if let action { return .submittedVia(action) }
        case (.submitted, .some): return .unconfirmedAction
        default: break
        }
        return .received(reply)
    }

    public var challenge: (nonce: Data, fieldOnly: Bool)? {
        switch self {
        case .fieldPrompt(let nonce) where nonce.count == 32: (nonce, true)
        case .received(.prompt(let nonce)) where nonce.count == 32: (nonce, false)
        default: nil
        }
    }

    public enum Outcome: Sendable, Equatable {
        case submitted, unknown, notSent, expired, unavailable, limited
    }
    public var outcome: Outcome {
        switch self {
        case .notSent: .notSent
        case .noReply, .received(.prompt), .fieldPrompt, .unconfirmedAction: .unknown
        case .received(.expired): .expired
        case .received(.limited): .limited
        case .received(.unavailable): .unavailable
        case .received(.submitted), .submittedVia: .submitted
        }
    }
}

/// Submission acknowledges an action, not a login. Only a newer observation
/// on the same live connection can confirm the current desktop state.
public enum MacUnlockObservation: Sendable, Equatable {
    case waiting, unlocked, stillLocked, noUpdate

    public static func resolve(
        since submitted: ContinuousClock.Instant, received: ContinuousClock.Instant?,
        locked: Bool?, live: Bool, now: ContinuousClock.Instant = .now
    ) -> Self {
        guard live else { return .noUpdate }
        let overdue = now - submitted >= .seconds(12)
        guard let received, received > submitted, received <= now,
            now - received <= .seconds(6), let locked
        else { return overdue ? .noUpdate : .waiting }
        if !locked { return .unlocked }
        // A final locked verdict needs a sample from the end of the
        // verification window. An earlier poll may predate the transition.
        guard overdue else { return .waiting }
        if received - submitted >= .seconds(12) { return .stillLocked }
        // Give the next three-second Monitor poll time to arrive. This
        // does not extend the authorization window for opening a desktop.
        return now - submitted < .seconds(16) ? .waiting : .noUpdate
    }
}

/// A sign-in offer belongs to one live Monitor. The Mac still checks the
/// saved control grant and lock lifetime for both types of request.
public enum MacUnlockMode: Equatable, Sendable {
    case unlockOnly, unlockAndOpen

    public init?(live: Bool, locked: Bool?, hold: ServerVitals.DesktopHold?, offered: Bool) {
        guard live, locked == true, offered else { return nil }
        switch hold {
        case nil: self = .unlockAndOpen
        case .display: self = .unlockOnly
        case .busy, .recording, .mirror, .workspace: return nil
        }
    }

    public func allows(openDesktop: Bool) -> Bool {
        !openDesktop || self == .unlockAndOpen
    }
}

/// Keep a live confirmation sheet through a transition. Opening the desktop
/// always requires an explicit, fresh unlock from this same Monitor.
public enum MacUnlockHandoff {
    public static func canObserve(
        live: Bool, permitted: Bool, hasSample: Bool, hold: ServerVitals.DesktopHold?
    ) -> Bool {
        live && permitted && hasSample && (hold == nil || hold == .display)
    }

    public static func canOpen(
        observing: Bool, active: Bool, samePair: Bool, live: Bool, locked: Bool?, held: Bool,
        received: ContinuousClock.Instant?, now: ContinuousClock.Instant = .now
    ) -> Bool {
        guard observing, active, samePair, live, locked == false, !held,
            let received, received <= now, now - received <= .seconds(6)
        else { return false }
        return true
    }
}

/// A late reading is useful as a label. It cannot save a password or
/// authorize automatically continuing to another session.
extension MacUnlockObservation {
    public func permitsContinuation(
        acknowledged: Bool, foreground: Bool, captured: Bool, since submission: ContinuousClock.Instant,
        now: ContinuousClock.Instant = .now
    ) -> Bool {
        self == .unlocked && acknowledged && foreground && !captured && submission <= now
            && now - submission < .seconds(12)
    }
}

/// One combined unlock and open gesture. This does not replace verification
/// of the new desktop challenge, pairing and signing key.
public struct DesktopConsent: Sendable {
    private var deadline: ContinuousClock.Instant?
    public init(openDesktop: Bool, now: ContinuousClock.Instant = .now) {
        deadline = openDesktop ? now + .seconds(25) : nil
    }
    public mutating func consume(
        verified: Bool, sameDevice: Bool, now: ContinuousClock.Instant = .now
    ) -> Bool {
        defer { deadline = nil }
        guard verified, sameDevice, let deadline else { return false }
        return now < deadline
    }
}

public enum MacUnlock {
    // Fixed-length envelope so packet size doesn't disclose password length.
    public static let length = 512
    public static func envelope(_ text: String) -> Data? {
        let count = text.utf8.count
        guard count > 0, count < length, !text.utf8.contains(0) else { return nil }
        return Data(text.utf8) + Data(count: length - count)
    }

    static func password(_ envelope: Data) -> String? {
        guard envelope.count == length, let end = envelope.firstIndex(of: 0),
            end > envelope.startIndex, envelope[end...].allSatisfy({ $0 == 0 })
        else { return nil }
        return String(data: envelope[..<end], encoding: .utf8)
    }

    public static func challenge(nonce: Data, envelope: Data) -> Data {
        Data("Horizon/console-unlock/1/".utf8) + nonce + envelope
    }
}

struct MacUnlockTicket: Sendable {
    let grant: UUID
    let lifetime: UUID
    let nonce: Data
    let deadline: ContinuousClock.Instant

    init(grant: UUID, lifetime: UUID, now: ContinuousClock.Instant = .now) {
        self.grant = grant
        self.lifetime = lifetime
        nonce = SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }
        deadline = now.advanced(by: .seconds(60))
    }

    static func consume(
        _ pending: inout Self?, grant: UUID, lifetime: UUID, publicKey: Data, proof: Data, envelope: Data,
        now: ContinuousClock.Instant = .now
    ) -> Bool {
        defer { pending = nil }
        guard let ticket = pending, ticket.grant == grant, ticket.lifetime == lifetime,
            now < ticket.deadline, proof.count == 64, envelope.count == MacUnlock.length,
            let key = try? P256.Signing.PublicKey(x963Representation: publicKey),
            let signature = try? P256.Signing.ECDSASignature(rawRepresentation: proof)
        else { return false }
        return key.isValidSignature(signature, for: MacUnlock.challenge(nonce: ticket.nonce, envelope: envelope))
    }
}

#if os(macOS)
    import AppKit
    import ApplicationServices
    import IOKit.pwr_mgt
    import Security

    /// Local compatibility only. No input, challenge, credential or stored result.
    /// The regular settings check waits for a lock without waking the display.
    public enum LockScreenCheck {
        /// Local and ephemeral, scoped to one existing approval. No input,
        /// usernames, field data or network identifiers are retained.
        public enum Attempt: String, Sendable {
            case expired = "The approval expired or changed before sign-in."
            case changed = "The lock screen or access changed before confirmation."
            case declined = "macOS did not accept the secure field edit."
            case unconfirmed = "macOS did not confirm the sign-in action."
            case uncertain = "The sign-in action was requested. Its result is unknown. No second request was sent."
            case sent = "The request reached the macOS login screen. Sign-in is unconfirmed."
            case locked = "macOS accepted the sign-in button action. The Mac was still locked 12 seconds later."
            case fieldOnly = "macOS confirmed the password field but the Mac remained locked. No sign-in button was verified."
            case unlocked = "The Mac reported an unlocked desktop after the request."
        }

        @MainActor private static var recent: (grant: UUID, at: ContinuousClock.Instant, step: Attempt)?
        @MainActor static func note(_ step: Attempt, grant: UUID, at now: ContinuousClock.Instant = .now) {
            recent = (grant, now, step)
        }
        @MainActor public static func lastAttempt(
            for grant: UUID, at now: ContinuousClock.Instant = .now
        ) -> Attempt? {
            guard let recent, now >= recent.at, now - recent.at < .seconds(600) else {
                self.recent = nil
                return nil
            }
            guard recent.grant == grant else { return nil }
            return recent.step
        }

        public enum Result: String, Sendable {
            case ready, fieldOnly, unverifiedButton, disabledButton, inactiveButton, unsupportedField
            case unavailable, timedOut, changed, permissionRequired, asleep
        }

        /// Wait for the owner's next lock. A transition or an account switch
        /// invalidates the entire observation, even if a prior sample was good.
        @MainActor public static func checkNextLock() async -> Result {
            guard AXIsProcessTrusted() else { return .permissionRequired }
            let deadline = ContinuousClock.now.advanced(by: .seconds(60))
            while !Task.isCancelled && ContinuousClock.now < deadline {
                if HostConsole.report.locked == true {
                    return await inspectCurrentLock()
                }
                do { try await Task.sleep(for: .milliseconds(400)) } catch { break }
            }
            return .timedOut
        }

        #if HORIZON_LOCK_CHECK && !HORIZON_APP_STORE
            /// Local development only. Check this lock once, never a future one.
            /// A short remote display wake is the only permitted side effect.
            @MainActor public static func checkCurrentLock() async -> Result {
                let epoch = HostConsole.lifetime
                func sameLock() -> Bool {
                    !Task.isCancelled && epoch == HostConsole.lifetime && HostConsole.report.locked == true
                }
                guard sameLock() else { return .changed }
                guard AXIsProcessTrusted() else { return .permissionRequired }
                var wake: IOPMAssertionID = 0
                defer { if wake != 0 { IOPMAssertionRelease(wake) } }
                if !LockDisplayActivity.awake {
                    guard sameLock(), AXIsProcessTrusted(),
                        IOPMAssertionDeclareUserActivity(
                            "Check lock screen compatibility" as CFString, kIOPMUserActiveRemote, &wake
                        ) == kIOReturnSuccess
                    else { return .asleep }
                    for _ in 0..<40 {
                        guard sameLock() else { return .changed }
                        guard AXIsProcessTrusted() else { return .permissionRequired }
                        if LockDisplayActivity.awake { break }
                        do { try await Task.sleep(for: .milliseconds(125)) } catch { return .changed }
                    }
                }
                guard sameLock() else { return .changed }
                return await inspectCurrentLock()
            }
        #endif

        @MainActor static func inspectCurrentLock() async -> Result {
            let lifetime = HostConsole.lifetime
            return await observe(
                valid: { HostConsole.lifetime == lifetime && HostConsole.report.locked == true },
                trusted: { AXIsProcessTrusted() }, awake: { LockDisplayActivity.awake },
                sample: { MacLockPrompt.compatibility(lifetime) })
        }

        // Only coarse results cross the async boundary. Report the latest
        // observation, never a button or field from a previous screen.
        @MainActor static func observe(
            valid: () -> Bool, trusted: () -> Bool, awake: () -> Bool,
            sample: () -> Result,
            settle: () async throws -> Void = { try await Task.sleep(for: .milliseconds(250)) }
        ) async -> Result {
            var previous: Result?
            for index in 0..<12 {
                guard !Task.isCancelled, valid() else { return .changed }
                guard trusted() else { return .permissionRequired }
                let current = awake() ? sample() : .asleep
                guard !Task.isCancelled, valid() else { return .changed }
                guard trusted() else { return .permissionRequired }
                if current == .ready && previous == .ready { return .ready }
                if index == 11 { return current == .ready ? .changed : current }
                previous = current
                do { try await settle() } catch { return .changed }
            }
            return .unavailable
        }
    }

    enum MacUnlockPermission {
        // The session checks the stored pairing and biometric key first. Re-evaluate
        // these grants for each request so revocation takes effect immediately.
        static func permitted(grant: UUID, settings: ViewerSettings, access: StandbySuspension.Admission) -> Bool {
            access == .locked && settings.fastConnect && settings.control && settings.display != nil
                && !settings.monitorOnly && HealthSharing.whileLocked(grant)
        }
    }

    /// Only used for an explicit, authorized unlock request. The power manager
    /// also bounds the lifetime in case the viewer disappears without cancelling.
    private final class LockDisplayActivity {
        private var hold: IOPMAssertionID = 0
        private var wake: IOPMAssertionID = 0
        private let reason = "Show the macOS unlock prompt" as CFString

        init() {
            var assertion: IOPMAssertionID = 0
            if IOPMAssertionCreateWithDescription(
                kIOPMAssertPreventUserIdleDisplaySleep as CFString, reason, nil, nil, nil, 60,
                kIOPMAssertionTimeoutActionTurnOff as CFString, &assertion) == kIOReturnSuccess
            {
                hold = assertion
            }
        }

        @MainActor static var awake: Bool {
            let display = CGMainDisplayID()
            return display == kCGNullDirectDisplay || CGDisplayIsAsleep(display) == 0
        }

        @MainActor func ensureAwake(allowed: () -> Bool) async -> Bool {
            guard !Task.isCancelled, allowed() else { return false }
            if Self.awake { return true }
            guard IOPMAssertionDeclareUserActivity(reason, kIOPMUserActiveRemote, &wake) == kIOReturnSuccess
            else { return false }
            for _ in 0..<40 {
                do { try await Task.sleep(for: .milliseconds(125)) } catch { return false }
                guard allowed() else { return false }
                if Self.awake { return true }
            }
            return false
        }

        deinit {
            if wake != 0 { IOPMAssertionRelease(wake) }
            if hold != 0 { IOPMAssertionRelease(hold) }
        }
    }

    /// A successful edit can return before the system prompt has processed
    /// the change. Let it settle, then revalidate the same field and approval.
    /// Neither the field edit nor the confirmation may ever be replayed.
    @MainActor enum MacUnlockCommit {
        enum Submission<Button> {
            case field, button(Button), unavailable

            /// Select exactly one system action. A failed action may already
            /// have reached the OS, so a second action is never safe.
            func submit(eligible: () -> Bool, confirm: () -> Bool, press: (Button) -> Bool) -> Bool {
                guard eligible() else { return false }
                switch self {
                case .field: return confirm()
                case .button(let button): return press(button)
                case .unavailable: return false
                }
            }
        }

        /// The window can designate a default button without the field
        /// listing it as a child or link. Accept only an unambiguous pair.
        /// Callers must also verify the signed process, window and actions.
        static func singleForm<Element>(
            field: Element, defaultButton: Element, children: [Element],
            same: (Element, Element) -> Bool
        ) -> Bool {
            guard children.count == 2, !same(field, defaultButton) else { return false }
            return children.contains { same($0, field) } && children.contains { same($0, defaultButton) }
        }

        /// The login form may install or enable its default button after
        /// the edit. Observe only, with no further edits or submissions.
        /// Once a linked button has appeared, never switch back to Confirm.
        struct Form<Button> {
            private var previous: Button?
            private var sawButton = false
            init() {}

            mutating func observe(
                _ target: Submission<Button>, final: Bool, same: (Button, Button) -> Bool
            ) -> Submission<Button>? {
                switch target {
                case .field:
                    previous = nil
                    return final ? (sawButton ? .unavailable : .field) : nil
                case .unavailable:
                    sawButton = true
                    previous = nil
                case .button(let button):
                    sawButton = true
                    if let previous, same(previous, button) { return .button(button) }
                    previous = button
                }
                return final ? .unavailable : nil
            }
        }

        // Some forms add their button only after processing the field edit.
        // Poll for at most 1.85s of scheduled waits, bounded by the original
        // ticket. A stable button is used as soon as it can be verified.
        static func settle<Button>(
            deadline: ContinuousClock.Instant, eligible: () -> Bool,
            read: () -> Submission<Button>, same: (Button, Button) -> Bool,
            wait: (Duration) async throws -> Void = { try await Task.sleep(for: $0) },
            now: () -> ContinuousClock.Instant = { .now }
        ) async throws -> Submission<Button> {
            var form = Form<Button>()
            for tick in 0...11 {
                let delay = Duration.milliseconds(tick == 0 ? 250 : tick <= 6 ? 100 : 200)
                guard !Task.isCancelled, now() + delay < deadline else { throw CancellationError() }
                try await wait(delay)
                guard !Task.isCancelled, now() < deadline, eligible() else { throw CancellationError() }
                if let target = form.observe(read(), final: tick == 11, same: same) { return target }
            }
            return .unavailable
        }

        static func perform(
            deadline: ContinuousClock.Instant,
            eligible: () -> Bool,
            edit: () -> Bool,
            confirm: () -> Bool,
            clear: () -> Void,
            settle: () async throws -> Void = { try await Task.sleep(for: .milliseconds(250)) },
            clock: () -> ContinuousClock.Instant = { .now }
        ) async -> LockScreenCheck.Attempt {
            guard !Task.isCancelled, eligible() else { return .changed }
            guard clock() + .milliseconds(250) < deadline else { return .expired }
            guard edit() else { return .declined }
            // Only clear the original field if it is still eligible. Never edit
            // another field after the OS switches accounts or dismisses login.
            do { try await settle() } catch {
                if eligible() { clear() }
                return .changed
            }
            guard eligible() else { return .changed }
            guard !Task.isCancelled, clock() < deadline else {
                clear()
                return .changed
            }
            guard confirm() else {
                if eligible() { clear() }
                return .unconfirmed
            }
            return .sent
        }
    }

    /// AXWindow can point behind a sheet. Use only the default declared on
    /// the secure field's own surface, never a button on an underlying window.
    struct LoginSurface<Element> {
        enum Kind { case window, sheet }
        enum Problem: Error { case invalid }
        let window: Element
        let root: Element
        let needsFocusCheck: Bool

        static func resolve(
            window: Element?, top: Element?, kind: (Element) throws -> Kind,
            owner: (Element) throws -> Element?, same: (Element, Element) -> Bool
        ) throws -> Self? {
            guard let top else {
                guard let window else { return nil }
                guard try kind(window) == .window else { throw Problem.invalid }
                return Self(window: window, root: window, needsFocusCheck: false)
            }
            switch try kind(top) {
            case .window:
                if let window, !same(window, top) { throw Problem.invalid }
                return Self(window: top, root: top, needsFocusCheck: window == nil)
            case .sheet:
                guard let parent = try owner(top), try kind(parent) == .window,
                    window.map({ same($0, parent) }) ?? true
                else { throw Problem.invalid }
                return Self(window: parent, root: top, needsFocusCheck: true)
            }
        }

        func matches(_ other: Self, same: (Element, Element) -> Bool) -> Bool {
            same(root, other.root) && same(window, other.window)
        }
    }

    /// The compatibility check reports the default action separately. It
    /// cannot submit anything and never treats field support as a button.
    @MainActor enum LoginButton<Button> {
        case absent, unassociated, disabled, ineligible, verified(Button)

        var compatibility: LockScreenCheck.Result {
            switch self {
            case .absent: .fieldOnly
            case .unassociated: .unverifiedButton
            case .disabled: .disabledButton
            case .ineligible: .inactiveButton
            case .verified: .ready
            }
        }

        // Keep the existing one-action policy, including refusal when an
        // associated default button is ineligible. Never try a second action.
        var submission: MacUnlockCommit.Submission<Button> {
            switch self {
            case .absent, .unassociated: .field
            case .disabled, .ineligible: .unavailable
            case .verified(let button): .button(button)
            }
        }
    }

    /// Only a system-owned, focused, editable secure field that explicitly
    /// supports Confirm is eligible. Never fall back to keyboard events, a
    /// pasteboard, or another application's field when Accessibility declines.
    @MainActor final class MacLockPrompt {
        private static var submitted: UUID?
        private let field: AXUIElement
        private let ticket: MacUnlockTicket
        private let pid: pid_t
        private let activity: LockDisplayActivity
        private var consumed = false
        private(set) var acceptedAction: MacSignInAction?
        private(set) var notice: MacSignInNotice?

        private init(field: AXUIElement, pid: pid_t, ticket: MacUnlockTicket, activity: LockDisplayActivity) {
            self.field = field
            self.pid = pid
            self.ticket = ticket
            self.activity = activity
            if case .field = Self.defaultButton(field: field, pid: pid).submission {
                notice = .fieldOnly
            }
        }

        private static func signedLoginWindow(_ pid: pid_t) -> Bool {
            guard pid > 0 else { return false }
            var code: SecCode?
            var requirement: SecRequirement?
            let attributes = [kSecGuestAttributePid: NSNumber(value: pid)] as CFDictionary
            let rule = "anchor apple and identifier \"com.apple.loginwindow\"" as CFString
            guard SecCodeCopyGuestWithAttributes(nil, attributes, [], &code) == errSecSuccess, let code,
                SecRequirementCreateWithString(rule, [], &requirement) == errSecSuccess, let requirement
            else { return false }
            return SecCodeCheckValidity(code, [], requirement) == errSecSuccess
        }

        private static func locked(_ lifetime: UUID) -> Bool {
            guard HostConsole.lifetime == lifetime, HostConsole.access == .locked,
                let state = CGSessionCopyCurrentDictionary() as? [String: Any],
                state[kCGSessionUserIDKey as String] as? Int == Int(getuid()),
                state["CGSSessionScreenIsLocked"] as? Bool == true
            else { return false }
            return AXIsProcessTrusted()
        }

        private static func read(_ item: AXUIElement, _ attribute: String) -> CFTypeRef? {
            var value: CFTypeRef?
            guard AXUIElementCopyAttributeValue(item, attribute as CFString, &value) == .success else {
                return nil
            }
            return value
        }

        private static func element(_ item: AXUIElement, _ attribute: String) -> AXUIElement? {
            guard let result = read(item, attribute), CFGetTypeID(result) == AXUIElementGetTypeID() else {
                return nil
            }
            return (result as! AXUIElement)
        }

        private static func secureField(_ lifetime: UUID) -> (AXUIElement, pid_t)? {
            guard locked(lifetime) else { return nil }
            guard let focus = read(AXUIElementCreateSystemWide(), kAXFocusedUIElementAttribute),
                CFGetTypeID(focus) == AXUIElementGetTypeID()
            else { return nil }
            let item = focus as! AXUIElement
            var pid: pid_t = 0
            guard AXUIElementGetPid(item, &pid) == .success, signedLoginWindow(pid),
                read(item, kAXRoleAttribute) as? String == kAXTextFieldRole,
                read(item, kAXSubroleAttribute) as? String == kAXSecureTextFieldSubrole,
                read(item, kAXFocusedAttribute) as? Bool == true
            else { return nil }
            return (item, pid)
        }

        // Query capabilities only. Never read the secure field's value.
        private static func supportsEntry(_ item: AXUIElement) -> Bool {
            var settable = DarwinBoolean(false)
            var actions: CFArray?
            return read(item, kAXEnabledAttribute) as? Bool == true
                && AXUIElementIsAttributeSettable(item, kAXValueAttribute as CFString, &settable) == .success
                && settable.boolValue && AXUIElementCopyActionNames(item, &actions) == .success
                && (actions as? [String])?.contains(kAXConfirmAction) == true
        }

        private static func focusedField(_ lifetime: UUID) -> (AXUIElement, pid_t)? {
            guard let (field, pid) = secureField(lifetime), supportsEntry(field) else { return nil }
            return (field, pid)
        }

        private typealias Surface = LoginSurface<AXUIElement>

        // A missing optional relationship is different from an AX timeout,
        // malformed reference or a reference outside the signed login process.
        private static func relationship(
            _ item: AXUIElement, _ attribute: String, pid: pid_t
        ) throws -> AXUIElement? {
            var result: CFTypeRef?
            let error = AXUIElementCopyAttributeValue(item, attribute as CFString, &result)
            if error == .attributeUnsupported || error == .noValue { return nil }
            guard error == .success, let result, CFGetTypeID(result) == AXUIElementGetTypeID()
            else { throw Surface.Problem.invalid }
            let linked = result as! AXUIElement
            var owner: pid_t = 0
            guard AXUIElementGetPid(linked, &owner) == .success, owner == pid else { throw Surface.Problem.invalid }
            return linked
        }

        private static func surface(of item: AXUIElement, pid: pid_t) throws -> Surface? {
            try Surface.resolve(
                window: relationship(item, kAXWindowAttribute, pid: pid),
                top: relationship(item, kAXTopLevelUIElementAttribute, pid: pid),
                kind: {
                    switch read($0, kAXRoleAttribute) as? String {
                    case kAXWindowRole: return .window
                    case kAXSheetRole: return .sheet
                    default: throw Surface.Problem.invalid
                    }
                },
                owner: { try relationship($0, kAXWindowAttribute, pid: pid) },
                same: { CFEqual($0, $1) })
        }

        private static func hasFocus(field: AXUIElement, pid: pid_t, surface: Surface) -> Bool {
            let app = AXUIElementCreateApplication(pid)
            guard let active = element(app, kAXFocusedWindowAttribute),
                CFEqual(active, surface.window) || CFEqual(active, surface.root),
                let focused = element(app, kAXFocusedUIElementAttribute)
            else { return false }
            return CFEqual(focused, field)
        }

        // Some native forms use a window default with no AX link on the
        // field. Require both controls to be the only direct children of
        // one focused login form. Never infer an action from labels or order.
        private static func sharesLoginForm(
            field: AXUIElement, pid: pid_t, button: AXUIElement, surface: Surface
        ) -> Bool {
            guard hasFocus(field: field, pid: pid, surface: surface),
                let parent = Self.element(field, kAXParentAttribute),
                let other = Self.element(button, kAXParentAttribute), CFEqual(parent, other),
                let role = Self.read(parent, kAXRoleAttribute) as? String,
                role == kAXGroupRole || CFEqual(parent, surface.root),
                let children = Self.read(parent, kAXChildrenAttribute) as? [CFTypeRef],
                children.count == 2, children.allSatisfy({ CFGetTypeID($0) == AXUIElementGetTypeID() })
            else { return false }
            var owner: pid_t = 0
            guard AXUIElementGetPid(parent, &owner) == .success, owner == pid else { return false }
            return MacUnlockCommit.singleForm(
                field: field, defaultButton: button, children: children, same: { CFEqual($0, $1) })
        }

        // Confirming a field edit need not submit the form. Prefer the
        // verified system default and never try a second action.
        private static func defaultButton(
            field: AXUIElement, pid: pid_t
        ) -> LoginButton<AXUIElement> {
            let form: Surface
            let button: AXUIElement
            do {
                guard let context = try surface(of: field, pid: pid),
                    let candidate = try relationship(context.root, kAXDefaultButtonAttribute, pid: pid)
                else { return .absent }
                guard let other = try surface(of: candidate, pid: pid),
                    context.matches(other, same: { CFEqual($0, $1) }),
                    !(context.needsFocusCheck || other.needsFocusCheck)
                        || hasFocus(field: field, pid: pid, surface: context)
                else { return .ineligible }
                for root in CFEqual(context.root, context.window) ? [context.root] : [context.root, context.window] {
                    if let cancel = try relationship(root, kAXCancelButtonAttribute, pid: pid),
                        CFEqual(cancel, candidate)
                    { return .ineligible }
                }
                form = context
                button = candidate
            } catch {
                return .ineligible
            }
            func contains(_ owner: AXUIElement, _ attribute: String, _ target: AXUIElement) -> Bool {
                guard let items = Self.read(owner, attribute) as? [CFTypeRef] else { return false }
                return items.contains { CFGetTypeID($0) == AXUIElementGetTypeID() && CFEqual($0, target) }
            }
            guard contains(field, kAXChildrenAttribute, button)
                || contains(field, kAXLinkedUIElementsAttribute, button)
                || contains(button, kAXLinkedUIElementsAttribute, field)
                || sharesLoginForm(field: field, pid: pid, button: button, surface: form)
            else { return .unassociated }
            var actions: CFArray?
            guard Self.read(button, kAXRoleAttribute) as? String == kAXButtonRole,
                let enabled = Self.read(button, kAXEnabledAttribute) as? Bool,
                AXUIElementCopyActionNames(button, &actions) == .success,
                (actions as? [String])?.contains(kAXPressAction) == true
            else { return .ineligible }
            return enabled ? .verified(button) : .disabled
        }

        static func compatibility(_ lifetime: UUID) -> LockScreenCheck.Result {
            guard let (field, pid) = secureField(lifetime) else { return .unavailable }
            guard supportsEntry(field) else { return .unsupportedField }
            return defaultButton(field: field, pid: pid).compatibility
        }

        private func submission() -> MacUnlockCommit.Submission<AXUIElement> {
            Self.defaultButton(field: field, pid: pid).submission
        }

        static func prepare(grant: UUID, allowed: () -> Bool) async -> (MacLockPrompt?, MacUnlockReply) {
            let lifetime = HostConsole.lifetime
            guard submitted != lifetime else { return (nil, .limited) }
            guard allowed(), locked(lifetime) else { return (nil, .unavailable) }
            let activity = LockDisplayActivity()
            guard await activity.ensureAwake(allowed: { locked(lifetime) && allowed() })
            else { return (nil, .unavailable) }
            // A sleeping external display can take several seconds to return.
            // Keep wake + focus under the viewer's ten-second prepare deadline.
            let readyBy = ContinuousClock.now + .seconds(3)
            while ContinuousClock.now < readyBy {
                guard !Task.isCancelled, locked(lifetime), allowed() else { break }
                guard LockDisplayActivity.awake else {
                    try? await Task.sleep(for: .milliseconds(125))
                    continue
                }
                if let (field, pid) = focusedField(lifetime) {
                    let ticket = MacUnlockTicket(grant: grant, lifetime: lifetime)
                    let prompt = MacLockPrompt(field: field, pid: pid, ticket: ticket, activity: activity)
                    return (prompt, .prompt(ticket.nonce))
                }
                try? await Task.sleep(for: .milliseconds(250))
            }
            return (nil, .unavailable)
        }

        func confirm(
            grant: UUID, key: Data, proof: Data, envelope: Data, allowed: () -> Bool
        ) async -> MacUnlockReply {
            guard !consumed else { return .expired }
            consumed = true
            notice = nil
            guard
                await activity.ensureAwake(allowed: {
                    ContinuousClock.now < self.ticket.deadline && Self.locked(self.ticket.lifetime) && allowed()
                })
            else {
                LockScreenCheck.note(.changed, grant: grant)
                return .unavailable
            }
            var pending: MacUnlockTicket? = ticket
            guard
                MacUnlockTicket.consume(
                    &pending, grant: grant, lifetime: HostConsole.lifetime,
                    publicKey: key, proof: proof, envelope: envelope),
                let text = MacUnlock.password(envelope)
            else {
                LockScreenCheck.note(.expired, grant: grant)
                return .expired
            }
            guard Self.submitted != ticket.lifetime else { return .limited }
            func current() -> Bool {
                guard LockDisplayActivity.awake, let (target, process) = Self.focusedField(ticket.lifetime)
                else { return false }
                return pid == process && CFEqual(field, target) && allowed() && Self.locked(ticket.lifetime)
            }
            var target = MacUnlockCommit.Submission<AXUIElement>.unavailable
            var requestedAction = false
            let step = await MacUnlockCommit.perform(
                deadline: ticket.deadline, eligible: current,
                edit: {
                    // Reserve the only attempt before the first side effect.
                    // The next await can admit another request on the main actor.
                    Self.submitted = ticket.lifetime
                    return AXUIElementSetAttributeValue(field, kAXValueAttribute as CFString, text as CFString)
                        == .success
                },
                confirm: {
                    // Verify the target again after the final grant check.
                    switch (target, submission()) {
                    case (.field, .field): break
                    case (.button(let prior), .button(let current)) where CFEqual(prior, current): break
                    default: return false
                    }
                    return target.submit(
                        eligible: { current() && !Task.isCancelled && .now < ticket.deadline },
                        confirm: {
                            requestedAction = true
                            return AXUIElementPerformAction(field, kAXConfirmAction as CFString) == .success
                        },
                        press: {
                            requestedAction = true
                            return AXUIElementPerformAction($0, kAXPressAction as CFString) == .success
                        })
                },
                clear: { _ = AXUIElementSetAttributeValue(field, kAXValueAttribute as CFString, "" as CFString) },
                settle: {
                    target = try await MacUnlockCommit.settle(
                        deadline: ticket.deadline, eligible: current, read: submission, same: { CFEqual($0, $1) })
                })
            // Even a failed return can follow an action that already ran.
            // Allow observation only. Never retry or grant continuation.
            if requestedAction && step == .unconfirmed {
                notice = .confirmationUnknown
                LockScreenCheck.note(.uncertain, grant: grant)
                return .unavailable
            }
            LockScreenCheck.note(step, grant: grant)
            guard step == .sent else { return step == .expired ? .expired : .unavailable }

            let action: MacSignInAction
            switch target {
            case .field: action = .field
            case .button: action = .defaultButton
            case .unavailable: return .unavailable
            }
            acceptedAction = action

            // Watch the desktop state only. Never retain a field or credential
            // in this task, and never treat a console switch as authentication.
            Task { @MainActor [activity, lifetime = ticket.lifetime] in
                defer { withExtendedLifetime(activity) {} }
                let deadline = ContinuousClock.now + .seconds(12)
                while ContinuousClock.now < deadline {
                    guard LockScreenCheck.lastAttempt(for: grant) == .sent else { return }
                    let state = HostConsole.access
                    if state == .desktop {
                        LockScreenCheck.note(.unlocked, grant: grant)
                        return
                    }
                    guard state != .blocked, HostConsole.lifetime == lifetime else { return }
                    do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
                }
                guard HostConsole.lifetime == lifetime, HostConsole.report.locked == true,
                    LockScreenCheck.lastAttempt(for: grant) == .sent
                else { return }
                LockScreenCheck.note(action == .field ? .fieldOnly : .locked, grant: grant)
            }
            return .submitted
        }
    }
#endif
