import Foundation

/// A saved Monitor request can move through several SwiftUI screens and
/// network paths. Only its first live reading ends this one measurement.
@MainActor public final class MonitorOpening {
    private var began: ContinuousClock.Instant?
    public init(at now: ContinuousClock.Instant = .now) { began = now }

    public func finish(at now: ContinuousClock.Instant = .now) -> Duration? {
        guard let began, now >= began else { return nil }
        self.began = nil
        return now - began
    }
}

/// Observations from an authenticated stream on this viewer. This is deliberately
/// in memory only. A paired device, a route probe and permission are not observations.
public struct AwayCheck: Sendable, Equatable {
    public enum Route: Sendable {
        case cellular, fallbackOnMobile

        public static func observed(fallback: Bool, cellularPath: Bool, mobileDefault: Bool) -> Self? {
            if fallback { return mobileDefault ? .fallbackOnMobile : nil }
            return cellularPath ? .cellular : nil
        }

        public var title: String {
            switch self {
            case .cellular: "Direct · Cellular"
            case .fallbackOnMobile: "Encrypted fallback · Cellular default"
            }
        }
    }

    public struct Sample: Sendable, Equatable {
        public let at: Date
        public let route: Route
        public init(at: Date, route: Route) {
            self.at = at
            self.route = route
        }
    }

    // A live stream that happens to run past the threshold is not a new connection.
    // A fallback over a mobile default route is not proof of direct cellular traffic.
    public struct Opening: Sendable, Equatable {
        public let reading: Sample
        public let elapsed: Duration
        public let locked: Bool?
    }

    private var opening: Opening?
    public func recentOpening(at now: Date = .now) -> Opening? {
        guard let opening, (0..<86400).contains(now.timeIntervalSince(opening.reading.at)) else { return nil }
        return opening
    }

    public private(set) var overnight: Sample?
    public mutating func openedMonitor(
        afterDay: Bool, route: Route?, at date: Date, now: Date = .now, elapsed: Duration? = nil,
        locked: Bool? = nil
    ) {
        guard let route, (0..<10).contains(now.timeIntervalSince(date)) else { return }
        if let elapsed, elapsed >= .zero, recentOpening(at: now).map({ $0.reading.at < date }) ?? true {
            opening = Opening(reading: Sample(at: date, route: route), elapsed: elapsed, locked: locked)
        }
        guard afterDay,
            overnight.map({ $0.at < date || $0.at > now }) ?? true
        else { return }
        overnight = Sample(at: date, route: route)
    }
    public func recentOvernight(at now: Date = .now) -> Sample? {
        guard let overnight, (0..<86400).contains(now.timeIntervalSince(overnight.at)) else { return nil }
        return overnight
    }

    public enum Kind: Sendable { case monitor, desktop }
    private var readings: [Kind: Sample] = [:]
    public init() {}

    /// Only an explicit retest replaces evidence. A failed attempt must
    /// never inherit the previous attempt's check mark.
    public mutating func beginTest(_ kind: Kind) {
        readings[kind] = nil
        if kind == .monitor {
            opening = nil
            overnight = nil
        }
    }

    public mutating func record(_ kind: Kind, route: Route?, at date: Date, now: Date = .now) {
        guard let route, (0..<10).contains(now.timeIntervalSince(date)),
            readings[kind].map({ $0.at < date || $0.at > now }) ?? true
        else { return }
        readings[kind] = Sample(at: date, route: route)
    }

    public func recent(_ kind: Kind, at now: Date = .now) -> Sample? {
        guard let sample = readings[kind], (0..<86400).contains(now.timeIntervalSince(sample.at)) else {
            return nil
        }
        return sample
    }
}

/// ContinuousClock includes sleep. Discard the whole interval on any missed
/// sampling window so time asleep cannot count toward an overnight reading.
public struct SamplingContinuity: Sendable {
    private var first: ContinuousClock.Instant?
    private var last: ContinuousClock.Instant?
    public init() {}
    public mutating func sample(at now: ContinuousClock.Instant = .now) -> Bool {
        if let last, now < last || now - last > .seconds(15) { first = nil }
        if first == nil { first = now }
        last = now
        return first.map { now - $0 >= .seconds(86400) } ?? false
    }
}
