/// The callback belongs to the attempt that scheduled it. Its replacement
/// can have a new ID, peer route and deadline. A stale callback must never
/// revive a cancelled connection or overwrite a newer one.
public enum ConnectionFlow<Attempt: Identifiable> {
    case idle
    case session(Attempt)
    case recovering(Attempt)

    public var current: Attempt? {
        guard case .session(let value) = self else { return nil }
        return value
    }

    public var recovery: Attempt? {
        guard case .recovering(let value) = self else { return nil }
        return value
    }

    @discardableResult
    public mutating func interrupt(from source: Attempt, retry: Attempt) -> Bool {
        guard case .session(let active) = self, active.id == source.id else { return false }
        self = .recovering(retry)
        return true
    }

    @discardableResult
    public mutating func finish(from source: Attempt) -> Bool {
        guard case .session(let active) = self, active.id == source.id else { return false }
        self = .idle
        return true
    }

    @discardableResult
    public mutating func resume(from source: Attempt, next: Attempt?) -> Bool {
        guard case .recovering(let pending) = self, pending.id == source.id else { return false }
        self = next.map(Self.session) ?? .idle
        return true
    }
}

/// Copies of one request share this single-use claim. Only a new authenticated
/// connection attempt gets another claim. Never hand an old session to a snapshot.
@MainActor public final class ViewerPresentation {
    private var started = false
    public nonisolated init() {}

    public func begin(foreground: Bool) -> Bool {
        guard foreground, !started else { return false }
        started = true
        return true
    }
}

/// One trip through the app switcher. UIKit may suspend us at any point.
/// A foreground transition must check the clock even if no timer fired.
public struct ViewerReturnWindow: Sendable, Equatable {
    public enum Action: Equatable, Sendable { case wait, resume, rejoin, end }
    public static let duration = Duration.seconds(300)
    public let deadline: ContinuousClock.Instant

    public init(now: ContinuousClock.Instant = .now) {
        deadline = now + Self.duration
    }

    public func action(
        foreground: Bool, protected: Bool, interrupted: Bool, saved: Bool,
        now: ContinuousClock.Instant = .now
    ) -> Action {
        guard now < deadline, !interrupted || saved else { return .end }
        // Locking a phone pauses an established trusted viewer. A protected
        // data notification alone never resumes it. Foreground must agree.
        guard protected else { return saved ? .wait : .end }
        guard foreground else { return .wait }
        return interrupted ? .rejoin : .resume
    }
}

public enum ViewerContinuity: Equatable, Sendable {
    case inline, transitioning, floating, suspend

    /// A network transition can generate several loss events. Do not
    /// repeatedly open Face ID on an unstable route or retry an explicit stop.
    public static func retryMonitor(
        live: Bool, foreground: Bool, interrupted: Bool, changedNetwork: Bool,
        fallback: Bool, exhausted: Bool, lastAttempt: ContinuousClock.Instant?,
        now: ContinuousClock.Instant = .now
    ) -> Bool {
        guard live, foreground, interrupted, !exhausted else { return false }
        // A dead socket can leave the Wi-Fi path unchanged. Allow one fresh
        // authentication, but back off longer on a flapping local connection.
        let interval: Duration = changedNetwork || fallback ? .seconds(30) : .seconds(60)
        return lastAttempt.map { now - $0 >= interval } ?? true
    }

    public static func state(
        background: Bool, live: Bool, canPresent: Bool, presenting: Bool, active: Bool,
        elapsed: Duration, protectedDataAvailable: Bool
    ) -> Self {
        guard protectedDataAvailable else { return .suspend }
        guard background else { return .inline }
        guard live else { return .suspend }
        if active { return .floating }
        if presenting && elapsed < .seconds(4) { return .transitioning }
        if canPresent && elapsed < .seconds(2) { return .transitioning }
        return .suspend
    }

    /// The background may last longer than a network retry. Defer the
    /// first retry budget until foreground only for an established desktop.
    /// Never extend the deadline of a handshake that's already in progress.
    public static func suspendedDeadline(
        wasConnected: Bool, prior: ContinuousClock.Instant?
    ) -> ContinuousClock.Instant? {
        wasConnected ? nil : prior
    }
}

/// Discovery, opening the connection and proving a saved identity are
/// separate stages. A slow first stage must not exhaust the next one.
/// The caller still enforces the original end-to-end deadline.
public struct ConnectionProgress: Sendable {
    private var since: ContinuousClock.Instant
    private var phase = PrivateSession.Phase.waiting
    private var fallback = false

    public init(now: ContinuousClock.Instant = .now) { since = now }

    public mutating func age(
        in current: PrivateSession.Phase, fallback: Bool, now: ContinuousClock.Instant = .now
    ) -> Duration {
        if current != phase || self.fallback != fallback {
            since = now
            phase = current
            self.fallback = fallback
        }
        return now - since
    }
}

#if os(macOS)
    /// Supervise discovery per peer. A busy service may explicitly ask us to
    /// back off. A stalled request must not silently disable future check-ins.
    /// The lease is unrelated to the approval, connection and session lifetimes.
    public struct DiscoveryLease: Sendable {
        public private(set) var deadline: ContinuousClock.Instant
        public init(now: ContinuousClock.Instant = .now) {
            deadline = now.advanced(by: .seconds(45))
        }
        public mutating func progress(wait: Duration = .zero, now: ContinuousClock.Instant = .now) {
            deadline = now.advanced(by: max(wait, .zero) + .seconds(45))
        }
        public func stalled(at now: ContinuousClock.Instant = .now) -> Bool { now >= deadline }
    }

    /// A saved address is a hint, never proof that a viewer is still there.
    /// Survives a rebuild of the listener list, but never a change of peer.
    public struct RouteSchedule: Sendable {
        private var next: [String: ContinuousClock.Instant] = [:]
        public init() {}
        public mutating func attempted(_ peer: String, now: ContinuousClock.Instant = .now) {
            next = next.filter { $0.value > now }
            next[peer] = now.advanced(by: .seconds(20))
        }
        public func nextAttempt(for peer: String) -> ContinuousClock.Instant? { next[peer] }
    }

    /// Follow a verified request independently of any window. Only a desktop
    /// can leave the host service. A Monitor stays read-only for its lifetime.
    public enum HostChannel: Equatable, Sendable {
        case waiting, monitoring, desktop, ended

        // Do not monopolize the one host slot for a stale Bonjour record or
        // an unreachable saved route. Keep the biometric prompt's full budget.
        static func setupExpired(age: Duration, verified: Bool, fallback: Bool) -> Bool {
            if verified { return age >= .seconds(85) }
            return age >= .seconds(fallback ? 32 : 12)
        }

        public static func next(
            phase: PrivateSession.Phase, checkingStatus: Bool, live: Bool,
            wasMonitoring: Bool, canMonitor: Bool, canOpenDesktop: Bool
        ) -> Self {
            if case .ended = phase { return .ended }
            if checkingStatus {
                guard phase != .active else { return .ended }
                if live { return canMonitor ? .monitoring : .ended }
                // Allow a desktop-capable host to return an explicit denial
                // for an initial unapproved status request.
                return !wasMonitoring && (canMonitor || canOpenDesktop) ? .waiting : .ended
            }
            guard !wasMonitoring, !live else { return .ended }
            if phase == .active { return canOpenDesktop ? .desktop : .ended }
            return canMonitor || canOpenDesktop ? .waiting : .ended
        }

        @MainActor public static func follow(
            _ link: PrivateSession, approval: RemoteStandby,
            access: () -> (monitor: Bool, desktop: Bool), monitoring: () -> Void
        ) async -> Self {
            let started = ContinuousClock.now
            var reported = false
            while !Task.isCancelled && approval.available {
                let grants = access()
                let decision = next(
                    phase: link.phase, checkingStatus: link.checkingStatus, live: link.reading?.live == true,
                    wasMonitoring: reported, canMonitor: grants.monitor, canOpenDesktop: grants.desktop)
                switch decision {
                case .ended, .desktop: return decision
                case .monitoring:
                    if !reported {
                        monitoring()
                        reported = true
                    }
                case .waiting:
                    if setupExpired(
                        age: ContinuousClock.now - started, verified: link.verifiedControl,
                        fallback: link.usingFallback
                    ) {
                        return .ended
                    }
                }
                do { try await Task.sleep(for: .milliseconds(reported ? 350 : 80)) } catch { return .ended }
            }
            return .ended
        }
    }
#endif
