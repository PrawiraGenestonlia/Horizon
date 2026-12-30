import CryptoKit
import Foundation
import os

/// The Mac stores only the viewer’s public verification key.
/// Decode old password grants solely to retire them without losing a pair.
struct SavedAccess: Codable, Equatable, Sendable {
    var id: UUID
    let owner: String
    let peer: String
    let binding: Data
    let display: UUID?
    let localOnly: Bool
    let route: String?
    let salt: Data
    var publicKey: Data?
    var validKey: Bool {
        guard let publicKey, publicKey.count == 65 else { return false }
        return (try? P256.Signing.PublicKey(x963Representation: publicKey)) != nil
    }
    var remaining: Int
    var enabled: Bool
    // Only local Resume can restore live monitoring and opted-in app
    // sync. Never carry power or a one-time reading to a fresh ID.
    enum MonitorScope: String, Codable, Sendable { case off, unlocked, awake }
    var resumeMonitor: MonitorScope?
    // Local to this exact desktop grant. No viewer setting or network
    // message may select an additional display.
    var backupDisplay: UUID?

    func retained(for settings: ViewerSettings, owner: String, route: String?) -> Self? {
        guard self.owner == owner, settings.fastConnect, settings.display == display,
            settings.monitorOnly == (display == nil),
            display != nil || (settings.remote && !settings.control && !settings.voice && !settings.sound),
            settings.remote == !localOnly, self.route == nil || (!localOnly && route == self.route),
            salt.count == 32, validKey, (1...3).contains(remaining)
        else { return nil }
        var retained = self
        if !settings.control || display == nil || settings.usesWorkspace || backupDisplay == display {
            retained.backupDisplay = nil
        }
        return retained
    }

    func matches(_ pair: PairSecret, owner: String) -> Bool {
        peer == pair.rememberedPeer && binding == Self.tag(pair)
            && retained(for: pair.settings(for: owner), owner: owner, route: pair.lastRoute) == self
    }

    static func tag(_ pair: PairSecret) -> Data {
        pair.key.withUnsafeBytes { Data(SHA256.hash(data: Data($0))) }
    }
}

/// Timed grants stay in memory. A saved grant must still prove possession
/// on a new ticket for every transport, including after an app restart.
public final class RemoteStandby: Sendable {
    public let automatic: Bool
    public let useSavedRoute: Bool
    public let localOnly: Bool
    public let id = UUID()
    public let expires: ContinuousClock.Instant?
    public var whileOpen: Bool { expires == nil }
    let salt: Data
    private let key: P256.Signing.PublicKey
    private let peer: String
    private let pairing: PairSecret
    private let display: UUID?
    private let attempts: OSAllocatedUnfairLock<Int>
    private let persistent: SavedAccess?
    public var saved: Bool { persistent != nil }
    public var backupDisplay: UUID? { persistent?.backupDisplay }
    // A fresh authenticated connection can resolve the current topology.
    // An interrupted one may only resume its original approved surface.
    private let selected = OSAllocatedUnfairLock<UUID?>(initialState: nil)
    public var pinnedDisplay: UUID? { selected.withLock { $0 } }

    func pinDisplay(_ candidate: UUID) -> Bool {
        guard available, let display, candidate == display || candidate == backupDisplay else { return false }
        return selected.withLock {
            guard $0 == nil || $0 == candidate else { return false }
            $0 = candidate
            return true
        }
    }

    public static let durations = [1, 4, 8, 24, 72, 168]
    public init(
        publicKey: Data, peer: String, pairing: PairSecret, display: UUID, hours: Int?,
        useSavedRoute: Bool = false, automatic: Bool = false, localOnly: Bool = false
    ) throws {
        guard publicKey.count == 65, hours.map(Self.durations.contains) ?? automatic,
            pairing.rememberedPeer == peer, !localOnly || !useSavedRoute
        else { throw Failure.invalid("Check the paired device and its biometric key.") }
        persistent = nil
        attempts = OSAllocatedUnfairLock(initialState: 3)
        self.expires = hours.map { ContinuousClock.now.advanced(by: .seconds(3600 * $0)) }
        self.automatic = automatic
        self.localOnly = localOnly
        self.useSavedRoute = useSavedRoute && pairing.lastRoute != nil
        self.peer = peer
        self.pairing = pairing
        self.display = display
        salt = SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }
        key = try P256.Signing.PublicKey(x963Representation: publicKey)
    }

    private init(pair: PairSecret, access: SavedAccess) throws {
        automatic = true
        expires = nil
        persistent = access
        peer = access.peer
        display = access.display
        localOnly = access.localOnly
        useSavedRoute = access.route != nil
        pairing = pair
        key = try P256.Signing.PublicKey(x963Representation: access.publicKey ?? Data())
        salt = access.salt
        attempts = OSAllocatedUnfairLock(initialState: access.remaining)
    }

    func record(owner: String) throws -> SavedAccess {
        guard automatic, whileOpen, available, persistent == nil else {
            throw Failure.invalid("Only continuous access can be saved.")
        }
        let value = SavedAccess(
            id: UUID(), owner: owner, peer: peer, binding: SavedAccess.tag(pairing),
            display: display, localOnly: localOnly, route: useSavedRoute ? pairing.lastRoute : nil,
            salt: salt, publicKey: key.x963Representation, remaining: remaining, enabled: true)
        guard value.matches(pairing, owner: owner) else { throw Failure.invalid("Check the saved display.") }
        return value
    }

    public func save(owner: String, firstBinding: Bool = false) throws -> RemoteStandby {
        let value = try record(owner: owner)
        try pairing.modifyAccess(owner: owner, firstBinding: firstBinding) { current, settings, route in
            guard current == nil, settings == pairing.settings(for: owner),
                value.retained(for: settings, owner: owner, route: route) != nil
            else { throw Failure.invalid("Review your saved permissions.") }
            return value
        }
        let saved = try RemoteStandby(pair: pairing, access: value)
        #if os(macOS)
            if pairing.settings(for: owner).monitorOnEnrollment == true {
                HealthSharing.approveMonitor(value.id)
            }
        #endif
        return saved
    }

    static func saveMonitor(pair: PairSecret, owner: String, peer: String, key: Data) throws -> UUID {
        let value = SavedAccess(
            id: UUID(), owner: owner, peer: peer, binding: SavedAccess.tag(pair),
            display: nil, localOnly: false, route: nil,
            salt: SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) },
            publicKey: key, remaining: 3, enabled: true)
        guard !pair.hasBiometricGrant, value.matches(pair, owner: owner) else {
            throw Failure.invalid("Check the monitoring approval.")
        }
        try pair.modifyAccess(owner: owner) { current, settings, route in
            guard current == nil, settings.monitorOnly,
                value.retained(for: settings, owner: owner, route: route) != nil
            else { throw Failure.invalid("The monitoring approval changed.") }
            return value
        }
        #if os(macOS)
            HealthSharing.approveMonitor(value.id)
        #endif
        return value.id
    }

    public static func restore(_ pair: PairSecret, owner: String) -> RemoteStandby? {
        guard let access = pair.savedAccess, access.enabled, access.matches(pair, owner: owner) else { return nil }
        return try? RemoteStandby(pair: pair, access: access)
    }

    /// Explicit local action, never called by discovery.
    public static func enable(_ pair: PairSecret, owner: String) throws -> RemoteStandby {
        guard var access = pair.savedAccess, !access.enabled, access.matches(pair, owner: owner)
        else { throw Failure.invalid("Check your device and display.") }
        access.resumeMonitor = nil
        access.id = UUID()
        access.enabled = true
        try pair.modifyAccess(owner: owner) { current, settings, route in
            guard current == pair.savedAccess, settings == pair.settings(for: owner),
                access.retained(for: settings, owner: owner, route: route) != nil
            else { throw Failure.invalid("Check this device’s access.") }
            return access
        }
        return try RemoteStandby(pair: pair, access: access)
    }

    /// Stop listening immediately. Keep the key for explicit reactivation.
    public func turnOff() throws {
        cancel()
        guard let persistent else { return }
        try pairing.modifyAccess(owner: persistent.owner) { current, _, _ in
            guard var current, current.id == persistent.id, current.enabled else { return current }
            #if os(macOS)
                current.resumeMonitor = .off
                if HealthSharing.monitoring(current.id) {
                    current.resumeMonitor = HealthSharing.whileLocked(current.id) ? .awake : .unlocked
                }
            #endif
            current.enabled = false
            return current
        }
    }

    public func allows(_ secret: PairSecret, peer: String, settings: ViewerSettings) -> Bool {
        if let persistent {
            guard let current = secret.savedAccess, current.enabled, persistent.id == current.id,
                current.backupDisplay == persistent.backupDisplay,
                current.remaining == remaining, current.matches(secret, owner: persistent.owner)
            else { return false }
        }
        return available && self.peer == peer && pairing.matches(secret) && settings.fastConnect
            && settings.remote == !localOnly && settings.display == display
            && (!useSavedRoute || pairing.lastRoute == secret.lastRoute)
    }

    /// Never slide the expiry or replace the attempt budget on a retry.
    /// Once armed, a rejected scope must not fall back to quick connect.
    public func retryDeadline(
        afterInterruption interrupted: Bool, secret: PairSecret, peer: String,
        settings: ViewerSettings, selectedDisplay: UUID?, now: ContinuousClock.Instant = .now
    ) -> ContinuousClock.Instant? {
        guard display != nil, interrupted, available(at: now), allows(secret, peer: peer, settings: settings),
            !automatic || selectedDisplay == (pinnedDisplay ?? display)
        else { return nil }
        let retry = RecoveryPlan.deadline(remote: settings.remote, now: now)
        guard let expires else { return retry }
        return automatic ? expires : min(expires, retry)
    }

    // The loopback-only video fixture has disposable endpoints and no
    // Keychain record, display picker, real audio or system input.
    func matchesFixture(peer: String, secret: PairSecret) -> Bool {
        !secret.isStored && self.peer == peer && pairing.key == secret.key && available
    }

    public var available: Bool { available(at: .now) }
    public func available(at now: ContinuousClock.Instant) -> Bool {
        remaining > 0 && (expires.map { now < $0 } ?? true)
    }

    /// Discovery may span days. Every discovered endpoint still gets a
    /// bounded connection attempt, separate from the lifetime of the grant.
    public func canDiscover(until deadline: ContinuousClock.Instant, now: ContinuousClock.Instant = .now) -> Bool {
        available(at: now) && (whileOpen || now < deadline)
    }
    public func connectionDeadline(
        until deadline: ContinuousClock.Instant, now: ContinuousClock.Instant = .now
    ) -> ContinuousClock.Instant {
        whileOpen ? RecoveryPlan.deadline(remote: true, now: now) : min(expires ?? deadline, deadline)
    }

    public var remaining: Int { attempts.withLock { $0 } }
    public func cancel() { attempts.withLock { $0 = 0 } }

    static func challenge(_ ticket: Data, salt: Data, statusOnly: Bool = false) -> Data {
        let purpose = statusOnly ? "Horizon/status/biometric/1" : "Horizon/standby/biometric/2"
        return Data(purpose.utf8) + salt + ticket
    }

    static func enrollmentChallenge(_ ticket: Data, salt: Data) -> Data {
        Data("Horizon/pair/first-biometric/1".utf8) + salt + ticket
    }

    static func validateEnrollment(
        key: Data, signature: Data, ticket: Data, salt: Data
    ) -> Bool {
        guard ticket.count == 32, salt.count == 32, key.count == 65, signature.count == 64,
            let verifier = try? P256.Signing.PublicKey(x963Representation: key),
            let proof = try? P256.Signing.ECDSASignature(rawRepresentation: signature)
        else { return false }
        return verifier.isValidSignature(proof, for: enrollmentChallenge(ticket, salt: salt))
    }

    func verify(_ proof: Data, ticket: Data, statusOnly: Bool = false) -> Bool {
        guard statusOnly || display != nil else { return false }
        return attempts.withLock { remaining in
            guard remaining > 0, expires.map({ ContinuousClock.now < $0 }) ?? true else { return false }
            if let persistent {
                guard let (_, current) = try? PairSecret.restore(host: true, peer: peer),
                    let grant = current.savedAccess, grant.id == persistent.id, grant.enabled,
                    grant.backupDisplay == persistent.backupDisplay,
                    grant.remaining == remaining, grant.matches(current, owner: persistent.owner)
                else {
                    remaining = 0
                    return false
                }
            }
            guard ticket.count == 32, proof.count == 64,
                let signature = try? P256.Signing.ECDSASignature(rawRepresentation: proof),
                key.isValidSignature(signature, for: Self.challenge(ticket, salt: salt, statusOnly: statusOnly))
            else {
                remaining -= 1
                if let persistent {
                    do {
                        try pairing.modifyAccess(owner: persistent.owner) { current, _, _ in
                            guard var current, current.enabled, current.id == persistent.id,
                                current.backupDisplay == persistent.backupDisplay, current.remaining == remaining + 1
                            else { throw Failure.invalid("Access changed.") }
                            guard remaining > 0 else { return nil }
                            current.remaining = remaining
                            return current
                        }
                    } catch {
                        // Never issue another challenge from stale state.
                        remaining = 0
                    }
                }
                return false
            }
            return true
        }
    }
}

/// Display sleep alone has no effect on server availability. Lock removes
/// desktop access. Sleep and a user switch block even read-only monitoring.
public struct StandbySuspension: Sendable, Equatable {
    public enum Reason: Sendable, Hashable { case locked, sleeping, displayAsleep, inactiveUser, unavailable }
    private var reasons: Set<Reason> = []
    public init() {}
    public var paused: Bool { !reasons.isEmpty && (reasons.count > 1 || !reasons.contains(.displayAsleep)) }
    public var canCheckHealth: Bool { reasons.isSubset(of: [.locked, .displayAsleep]) }
    public func admission(onConsole: Bool, unlocked: Bool) -> Admission {
        guard canCheckHealth, onConsole else { return .blocked }
        return !paused && unlocked ? .desktop : .locked
    }
    public enum Admission: Sendable { case blocked, locked, desktop }
    public mutating func pause(_ reason: Reason) { reasons.insert(reason) }
    public mutating func resume(_ reason: Reason) { reasons.remove(reason) }
}

#if os(macOS)
    import AppKit

    /// Reject other console sessions even if the login session is still running.
    /// Notifications can race the session dictionary in either direction.
    public enum HostConsole {
        struct Epoch: Sendable {
            private(set) var events = StandbySuspension()
            private(set) var id = UUID()
            mutating func update(_ value: StandbySuspension) {
                // A repeated notification for an unchanged lock must neither
                // invalidate an active challenge nor reset a consumed attempt.
                guard events != value else { return }
                events = value
                id = UUID()
            }
        }
        private static let epoch = OSAllocatedUnfairLock(initialState: Epoch())
        static var lifetime: UUID { epoch.withLock { $0.id } }
        public static func update(_ value: StandbySuspension) {
            epoch.withLock { $0.update(value) }
        }
        static var desktopPaused: Bool { epoch.withLock { $0.events.paused } }
        private static var currentSession: [String: Any]? {
            guard let state = CGSessionCopyCurrentDictionary() as? [String: Any],
                state[kCGSessionOnConsoleKey as String] as? Bool == true,
                state[kCGSessionLoginDoneKey as String] as? Bool == true,
                state[kCGSessionUserIDKey as String] as? Int == Int(getuid())
            else { return nil }
            return state
        }

        public static var isCurrentSessionLocked: Bool {
            currentSession?["CGSSessionScreenIsLocked"] as? Bool == true
        }

        /// A monitor-only admission can also mean that the desktop is
        /// transitioning. Do not report a lock without a positive observation.
        struct Report: Sendable {
            let access: StandbySuspension.Admission
            let locked: Bool?

            init(events: StandbySuspension, onConsole: Bool, systemLocked: Bool, hasDesktop: Bool) {
                access = events.admission(onConsole: onConsole, unlocked: !systemLocked && hasDesktop)
                switch access {
                case .blocked: locked = nil
                case .desktop: locked = false
                case .locked: locked = systemLocked ? true : nil
                }
            }
        }

        static var report: Report {
            let state = currentSession
            let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
            let desktop = front != nil && front != "com.apple.loginwindow" && front != "com.apple.ScreenSaver.Engine"
            let onConsole = state != nil
            let systemLocked = state?["CGSSessionScreenIsLocked"] as? Bool == true
            return epoch.withLock {
                Report(events: $0.events, onConsole: onConsole, systemLocked: systemLocked, hasDesktop: desktop)
            }
        }

        public static var access: StandbySuspension.Admission { report.access }
    }
#endif
