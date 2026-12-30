#if os(macOS)
    import Foundation
    import Synchronization

    /// A short-lived diagnostic marker, never an authorization mechanism.
    /// Only events delivered to the focused, visible diagnostic can count.
    /// No text, key code, pointer location or device identifier is retained.
    public final class ControlDelivery: Sendable {
        public enum Step: Sendable { case idle, click, type, confirmed, expired }
        public enum Input: Sendable { case click, type }

        private struct Attempt: Sendable {
            let marker: Int64
            let deadline: ContinuousClock.Instant
            var step: Step = .click
        }
        private let current = Mutex<Attempt?>(nil)
        public init() {}

        public func begin(at now: ContinuousClock.Instant = .now) -> Int64 {
            let id = Int64.random(in: 1...Int64.max)
            current.withLock { $0 = Attempt(marker: id, deadline: now + .seconds(60)) }
            return id
        }

        public func end(_ id: Int64) {
            current.withLock { if $0?.marker == id { $0 = nil } }
        }

        func marker(at now: ContinuousClock.Instant = .now) -> Int64? {
            current.withLock { attempt in
                guard let attempt, now < attempt.deadline, attempt.step != .confirmed else { return nil }
                return attempt.marker
            }
        }

        public func step(_ id: Int64, at now: ContinuousClock.Instant = .now) -> Step {
            current.withLock { attempt in
                guard let attempt, attempt.marker == id else { return .idle }
                return now < attempt.deadline ? attempt.step : .expired
            }
        }

        public func receive(_ input: Input, marker: Int64, at now: ContinuousClock.Instant = .now) {
            current.withLock { attempt in
                guard let check = attempt, marker == check.marker, now < check.deadline else { return }
                switch (check.step, input) {
                case (.click, .click): attempt?.step = .type
                case (.type, .type): attempt?.step = .confirmed
                default: break
                }
            }
        }
    }
#endif
