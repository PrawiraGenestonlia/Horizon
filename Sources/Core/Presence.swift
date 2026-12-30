import CryptoKit
import Foundation

/// Discovery hints only. Never an authorization, address or substitute for the session handshake.
/// The label changes every ten seconds. Neither a peer name nor a device ID is public.
public enum PairPresence {
    public static let service = "_hz-ready._tcp"
    private static func name(_ pair: PairSecret, slot: Int64) -> String {
        let context = Data("Horizon/host-presence/v1/\(slot)".utf8)
        let tag = HMAC<SHA256>.authenticationCode(for: context, using: pair.key)
        return "hz-" + tag.prefix(16).map { String(format: "%02x", $0) }.joined()
    }
    public static func label(for pair: PairSecret, now: Date = .now) -> String? {
        guard pair.isStored else { return nil }
        return name(pair, slot: Int64(now.timeIntervalSince1970 / 10))
    }
    public static func seen(_ labels: Set<String>, by pair: PairSecret, now: Date = .now) -> Bool {
        guard pair.isStored, !labels.isEmpty else { return false }
        let tick = Int64(now.timeIntervalSince1970 / 10)
        return (tick - 1...tick + 1).contains { labels.contains(name(pair, slot: $0)) }
    }

    // A foreground viewer answers only a host it recognizes. Direction and
    // lifetime are distinct so our own advertisement can never park a listener.
    // Bonjour can cache an old record long after a phone leaves Wi-Fi.
    private static func reply(_ pair: PairSecret, slot: Int64) -> String {
        let context = Data("Horizon/viewer-presence/v1/\(slot)".utf8)
        let tag = HMAC<SHA256>.authenticationCode(for: context, using: pair.key)
        return "hv-" + tag.prefix(16).map { String(format: "%02x", $0) }.joined()
    }

    public static func viewerLabel(for pair: PairSecret, recognizing names: Set<String>,
                                   now: Date = .now) -> String? {
        guard seen(names, by: pair, now: now) else { return nil }
        return reply(pair, slot: Int64(now.timeIntervalSince1970 / 5))
    }

    public static func viewerNearby(_ names: Set<String>, for pair: PairSecret, now: Date = .now) -> Bool {
        guard pair.isStored, !names.isEmpty else { return false }
        let tick = Int64(now.timeIntervalSince1970 / 5)
        return (tick - 1...tick + 1).contains { names.contains(reply(pair, slot: $0)) }
    }
}

/// Only allow coarse, typed values into an export. Never stringify errors, preferences or session objects.
public struct SupportSummary: Sendable {
    public enum Platform: String, Sendable { case macOS, iOS }
    public enum State: String, Sendable { case idle, searching, reconnecting, streaming }
    /// Only milestones. Never put a raw service error or a peer label in a report.
    public enum Milestone: String, Sendable {
        case waiting = "Waiting for a reply"
        case answered = "Mac replied"
        case opening = "Opening the encrypted connection"
        case noLink = "Mac replied but no link opened"
        case nearby = "Checking nearby"

        public init(_ step: DiscoveryStep) {
            switch step {
            case .checking, .waiting, .retry: self = .waiting
            case .replied, .retryingLink: self = .answered
            case .opening: self = .opening
            case .linkFailed: self = .noLink
            case .failed: self = .nearby
            }
        }
        public var hasReply: Bool { self == .answered || self == .opening || self == .noLink }
    }

    public static func report(
        _ platform: Platform, state: State, local: Bool, tunnel: Bool, paired: Bool, discovery: Bool,
        fallback: Bool, milestone: Milestone? = nil
    )
        -> String
    {
        // Limit diagnostics to version components, even in a development bundle.
        let info = Bundle.main.infoDictionary
        func version(_ field: String) -> String {
            guard let text = info?[field] as? String, !text.isEmpty, text.utf8.count <= 24,
                text.allSatisfy({ $0.isASCII && ($0.isNumber || $0 == ".") })
            else { return "dev" }
            return text
        }
        let release = version("CFBundleShortVersionString")
        let build = version("CFBundleVersion")
        var lines = [
            "Horizon · \(release) (\(build))", "Platform: \(platform.rawValue)", "State: \(state.rawValue)",
            "Local address detected: \(local ? "Yes" : "No")",
            "Private tunnel interface: \(tunnel ? "Detected" : "Not detected")",
            "Saved pairing: \(paired ? "Yes" : "No")",
            "Discovery configured: \(discovery ? "Yes" : "No")",
            "Fallback preference: \(fallback ? "On" : "Off")",
        ]
        if paired, state == .searching, let milestone {
            lines.append("Last step: \(milestone.rawValue)")
        }
        return lines.joined(separator: "\n")
    }
}
