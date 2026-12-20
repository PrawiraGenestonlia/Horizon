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

/// Automatic PiP is asynchronous. Hold the current authenticated transport
/// while AVKit makes its decision. An expired transition can only suspend.
public enum ViewerContinuity: Equatable, Sendable {
    case inline, transitioning, floating, suspend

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
}
