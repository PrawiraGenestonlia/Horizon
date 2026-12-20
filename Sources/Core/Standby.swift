import CommonCrypto
import CryptoKit
import Foundation
import os

/// An explicit, in-memory grant for one paired viewer and one saved display.
/// A timed grant expires even during use. An open-ended grant lasts only
/// while Horizon runs and never authorizes media without a fresh proof.
public final class RemoteStandby: Sendable {
    public let automatic: Bool
    public let useSavedRoute: Bool
    public let localOnly: Bool
    public let id = UUID()
    public let expires: ContinuousClock.Instant?
    public var whileOpen: Bool { expires == nil }
    let salt: Data
    private let key: SymmetricKey
    private let peer: String
    private let pairing: PairSecret
    private let display: UUID
    private let attempts = OSAllocatedUnfairLock(initialState: 3)

    public static let durations = [1, 4, 8, 24, 72, 168]
    public enum Validation: Equatable, Sendable {
        case empty
        case tooShort(Int)
        case tooLong, tooSimilar, confirm, mismatch, ready
    }

    public static func validation(_ text: String, confirmation: String) -> Validation {
        if text.isEmpty { return .empty }
        if text.utf8.count > 256 { return .tooLong }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.count < 15 { return .tooShort(15 - trimmed.count) }
        if Set(trimmed).count < 6 { return .tooSimilar }
        if confirmation.isEmpty { return .confirm }
        if text != confirmation || confirmation.utf8.count > 256 { return .mismatch }
        return .ready
    }

    public static func acceptable(_ text: String) -> Bool {
        validation(text, confirmation: text) == .ready
    }

    public init(
        passphrase: String, peer: String, pairing: PairSecret, display: UUID, hours: Int?,
        useSavedRoute: Bool = false, automatic: Bool = false, localOnly: Bool = false
    ) throws {
        guard Self.acceptable(passphrase), hours.map(Self.durations.contains) ?? automatic,
            pairing.rememberedPeer == peer, !localOnly || !useSavedRoute
        else { throw Failure.invalid("Check passphrase and paired viewer.") }
        self.expires = hours.map { ContinuousClock.now.advanced(by: .seconds(3600 * $0)) }
        self.automatic = automatic
        self.localOnly = localOnly
        self.useSavedRoute = useSavedRoute && pairing.lastRoute != nil
        self.peer = peer
        self.pairing = pairing
        self.display = display
        salt = SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }
        key = try Self.derive(passphrase, salt: salt)
    }

    public func allows(_ secret: PairSecret, peer: String, settings: ViewerSettings) -> Bool {
        available && self.peer == peer && pairing.matches(secret) && settings.fastConnect
            && settings.remote == !localOnly && settings.display == display
            && (!useSavedRoute || pairing.lastRoute == secret.lastRoute)
    }

    /// Never slide the expiry or replace the attempt budget on a retry.
    /// Once armed, a rejected scope must not fall back to quick connect.
    public func retryDeadline(
        afterInterruption interrupted: Bool, secret: PairSecret, peer: String,
        settings: ViewerSettings, selectedDisplay: UUID?, now: ContinuousClock.Instant = .now
    ) -> ContinuousClock.Instant? {
        guard interrupted, available(at: now), allows(secret, peer: peer, settings: settings),
            !automatic || selectedDisplay == display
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

    private static func derive(_ passphrase: String, salt: Data) throws -> SymmetricKey {
        guard salt.count == 32, !passphrase.isEmpty, passphrase.utf8.count <= 256 else {
            throw Failure.invalid("Check the passphrase.")
        }
        let password = passphrase.precomposedStringWithCanonicalMapping
        var bytes = Data(count: 32)
        defer { bytes.resetBytes(in: 0..<32) }
        let status = bytes.withUnsafeMutableBytes { output in
            salt.withUnsafeBytes { input in
                password.withCString { value in
                    CCKeyDerivationPBKDF(
                        CCPBKDFAlgorithm(kCCPBKDF2), value, password.utf8.count,
                        input.bindMemory(to: UInt8.self).baseAddress!, salt.count,
                        CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), 600_000,
                        output.bindMemory(to: UInt8.self).baseAddress!, 32)
                }
            }
        }
        guard status == kCCSuccess else { throw Failure.invalid("Passphrase setup failed.") }
        return SymmetricKey(data: bytes)
    }

    private static func challenge(_ ticket: Data) -> Data {
        Data("Horizon/standby/1".utf8) + ticket
    }

    static func proof(_ passphrase: String, salt: Data, ticket: Data) throws -> Data {
        guard ticket.count == 32 else { throw Failure.invalid("Missing session ticket.") }
        return Data(
            HMAC<SHA384>.authenticationCode(
                for: challenge(ticket),
                using: try derive(passphrase, salt: salt)))
    }

    func verify(_ proof: Data, ticket: Data) -> Bool {
        attempts.withLock { remaining in
            guard remaining > 0, expires.map({ ContinuousClock.now < $0 }) ?? true else { return false }
            guard ticket.count == 32, proof.count == 48,
                HMAC<SHA384>.isValidAuthenticationCode(proof, authenticating: Self.challenge(ticket), using: key)
            else {
                remaining -= 1
                return false
            }
            return true
        }
    }
}

/// No standby work is allowed until every observed system suspension has
/// cleared. A display waking up alone does not unlock a Mac.
public struct StandbySuspension: Sendable, Equatable {
    public enum Reason: Sendable, Hashable { case locked, sleeping, displayAsleep, inactiveUser, unavailable }
    private var reasons: Set<Reason> = []
    public init() {}
    public var paused: Bool { !reasons.isEmpty }
    public mutating func pause(_ reason: Reason) { reasons.insert(reason) }
    public mutating func resume(_ reason: Reason) { reasons.remove(reason) }
}
