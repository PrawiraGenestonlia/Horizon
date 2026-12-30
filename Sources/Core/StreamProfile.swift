import Foundation

// The sender controls the budget and only uses native dimensions with a capable viewer.
// Preserve explicit resolutions from earlier installations.
public enum StreamProfile: String, CaseIterable, Sendable {
    case automatic = "Automatic"
    case responsive = "Responsive"
    case balanced = "1080p"
    case fidelity = "4K"
    case maximum = "Max"
    public var label: String {
        switch self {
        case .automatic: "Automatic"
        case .responsive: "Responsive · 1080p"
        case .balanced: "Balanced · 1080p"
        case .fidelity: "High Fidelity · 4K"
        case .maximum: "Max · Native up to 4K"
        }
    }
    public var explanation: String {
        switch self {
        case .automatic: "Adapts to your connection"
        case .responsive: "Faster response"
        case .balanced: "Sharp text, less data"
        case .fidelity: "More detail on larger screens"
        case .maximum: "Sharpest on fast local networks"
        }
    }
    public var initial: StreamQuality { self == .fidelity || self == .maximum ? .uhd : .hd }
}

public struct StreamPolicy: Sendable {
    public private(set) var profile: StreamProfile
    public private(set) var resolution: StreamQuality
    public private(set) var targetMbps: Int
    private var good = 0, poor = 0, cooldown = 0

    public init(_ mode: StreamProfile) {
        profile = mode
        resolution = mode.initial
        switch mode {
        case .automatic: targetMbps = 10
        case .responsive: targetMbps = 6
        case .balanced: targetMbps = 14
        case .fidelity: targetMbps = 40
        case .maximum: targetMbps = Self.localLimit
        }
    }

    public static let localLimit = 120

    // At 60 fps two outstanding frames can stall the encoder on a 30 ms
    // Wi-Fi link. Permit one extra frame only while the oldest is fresh.
    static func frameWindow(localMax: Bool, smoothLocal: Bool = false, oldestAge: Double?) -> Int {
        guard localMax else {
            return smoothLocal && (oldestAge ?? 0) < 42 ? 2 : 1
        }
        guard let oldestAge else { return 3 }
        return oldestAge < 42 ? 3 : oldestAge < 67 ? 2 : 1
    }

    static func nextDeadline(previous: UInt64, now: UInt64, interval: UInt64) -> UInt64 {
        guard previous > 0, previous <= now, now - previous < interval / 2 else { return now + interval }
        return previous + interval
    }

    // The extra budget applies only on a confirmed local path. A manual ceiling
    // always wins and the former 4K preset stays available for private routes.
    public func target(cap: Int, local: Bool) -> Int {
        let allowed = local && profile == .maximum ? Self.localLimit : 40
        return min(targetMbps, allowed, cap > 0 ? cap : allowed)
    }

    // Automatic earns the native capture only after its existing upgrade
    // checks. A fixed resolution, older viewer or nonlocal path keeps its preset.
    public func captureQuality(local: Bool, supported: Bool, native: @autoclosure () -> StreamQuality)
        -> StreamQuality
    {
        guard local, supported, resolution == .uhd, profile == .automatic || profile == .maximum else {
            return resolution
        }
        return native()
    }

    // Feed once per transfer window. Idle or missing samples cannot trigger an upgrade.
    public mutating func observe(
        delay: Double?, framesPerSecond: Double, cap: Int = 0, traffic: Double? = nil,
        local: Bool = false
    ) {
        guard profile == .automatic || profile == .maximum else { return }
        guard let delay, delay.isFinite, delay > 0, framesPerSecond.isFinite else {
            good = 0
            poor = 0
            return
        }
        if profile == .maximum {
            // Keep text at 4K. Relieve pressure on a congested link before
            // increasing the budget again, with hysteresis to avoid oscillation.
            // Sparse desktop updates can have slow acknowledgements even
            // on a fast network. Cut the budget only under real load.
            let limit = cap > 0 ? min(cap, targetMbps) : targetMbps
            let sparse = traffic.map { $0.isFinite && $0 >= 0 && $0 < Double(limit) * 0.25 } ?? false
            if delay > 34 && !sparse {
                targetMbps = max(16, targetMbps * 2 / 3)
                good = 0
            } else if (delay < 25 || sparse && delay < 42) && framesPerSecond >= 24 {
                good += 1
                if good >= 3 {
                    targetMbps = min(Self.localLimit, targetMbps + 12)
                    good = 0
                }
            } else {
                good = 0
            }
            return
        }
        cooldown = max(0, cooldown - 1)
        let constrained = delay > 48 || framesPerSecond < 18 || (cap > 0 && cap < 21 && resolution == .uhd)
        poor = constrained ? poor + 1 : 0
        // A consistently smooth local stream can sustain a higher resolution
        // even when each acknowledgement takes more than a single 60 Hz tick.
        let smooth = local && delay < 30 && framesPerSecond >= 45
        good = !constrained && (smooth || (delay < 17 && framesPerSecond > 27)) ? good + 1 : 0
        if poor >= 2 {
            resolution = .hd
            targetMbps = max(4, min(targetMbps / 2, 10))
            poor = 0
            cooldown = 30
        } else if good >= 8 {
            if cooldown == 0 && (cap == 0 || cap >= 21) {
                resolution = .uhd
                targetMbps = min(40, max(24, targetMbps + 4))
            } else {
                targetMbps = min(14, targetMbps + 2)
            }
            good = 0
        }
    }
}
