import Foundation

// Local QR payloads only. The MAC initiator never needs to advertise its address.
// The receiver's QR includes its private address, and only the Mac QR has a secret.
public struct Invitation: Sendable {
    public let pin: String
    public let address: String?
    public let phrase: String?
    public let macInitiates: Bool

    public static func payload(
        pin: String, address: String? = nil, phrase: String? = nil,
        macInitiates: Bool = false
    ) -> String {
        if macInitiates {
            if let phrase { return "HZ4|mac|\(pin)|\(phrase)" }
            return "HZ4|viewer|\(pin)|\(address ?? "")"
        }
        if let address, let phrase { return "HZ3|mac|\(pin)|\(address)|\(phrase)" }
        return "HZ3|viewer|\(pin)"
    }

    public init(scanned value: String, expectMac: Bool) throws {
        guard value.utf8.count < 200 else { throw Failure.invalid("Not a Horizon code.") }
        let pieces = value.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
        macInitiates = pieces.first == "HZ4"
        guard macInitiates || pieces.first == "HZ3",
            pieces.count == (macInitiates ? 4 : (expectMac ? 5 : 3)),
            pieces[1] == (expectMac ? "mac" : "viewer"), pieces[2].utf8.count == 64,
            pieces[2].allSatisfy({ $0.isHexDigit })
        else { throw Failure.invalid("Scan the other device’s Horizon code. Check which device is sharing.") }
        pin = pieces[2]
        if expectMac != macInitiates {
            let ip = try privateIP(pieces[3])
            guard ip.rawValue.first != 127, ip.debugDescription == pieces[3] else {
                throw Failure.invalid("Choose a private Wi-Fi or Ethernet address.")
            }
            address = pieces[3]
        } else {
            address = nil
        }
        if expectMac, let credential = pieces.last {
            _ = try PairSecret(phrase: credential)
            phrase = credential
        } else {
            phrase = nil
        }
    }
}

/// Two short-lived frames. A single photo cannot reconstruct the invitation.
/// The browsing Mac enforces expiry with its monotonic clock. Neither frame is
/// used as a saved credential. Manual entry has its own, separate invitation.
public struct OpticalCode: Sendable {
    private let token = UUID().uuidString
    public let secret = PairSecret()
    public init() {}
    public func frame(pin: String, second: Bool) -> String {
        let part = second ? secret.phrase.suffix(24) : secret.phrase.prefix(24)
        return "HZ5|\(token)|\(second ? 1 : 0)|\(pin)|\(part)"
    }
}

public struct OpticalReader: Sendable {
    private var pending: (UUID, String, String, String, ContinuousClock.Instant)?
    public init() {}
    public func waitingForSecondPart(at now: ContinuousClock.Instant = .now) -> Bool {
        pending.map { $0.4 > now } ?? false
    }
    public mutating func read(_ value: String, now: ContinuousClock.Instant = .now) -> String? {
        guard value.utf8.count < 150 else { return nil }
        let parts = value.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 5, parts[0] == "HZ5", let token = UUID(uuidString: parts[1]),
            ["0", "1"].contains(parts[2]), parts[3].utf8.count == 64, parts[3].allSatisfy(\.isHexDigit),
            parts[4].utf8.count == 24,
            parts[4].utf8.allSatisfy({
                (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || $0 == 45 || $0 == 95
            })
        else { return nil }
        if let (id, index, pin, fragment, expiry) = pending, id == token, pin == parts[3], index != parts[2],
            now < expiry
        {
            pending = nil
            let phrase = index == "0" ? fragment + parts[4] : parts[4] + fragment
            guard (try? PairSecret(phrase: phrase)) != nil else { return nil }
            return Invitation.payload(pin: pin, phrase: phrase, macInitiates: true)
        }
        pending = (token, parts[2], parts[3], parts[4], now.advanced(by: .seconds(4)))
        return nil
    }
}
