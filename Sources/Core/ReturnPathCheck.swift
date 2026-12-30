import CryptoKit
import Foundation
import Network

/// A fresh, direction-specific check for the authenticated discovery exchange.
/// A packet carries two 16-byte challenges and a 32-byte authentication tag.
/// No address, device identifier or pairing material is placed in the packet.
struct ProbeCredentials: Sendable {
    private let sending, receiving: SymmetricKey
    let legacySend, legacyReceive: Data

    init(key: MeetingKey, host: Bool, viewer: Data, answer: Data) {
        sending = key.pathKey(host: host, viewer: viewer, answer: answer)
        receiving = key.pathKey(host: !host, viewer: viewer, answer: answer)
        legacySend = key.proof(host: host, viewer: viewer, answer: answer)
        legacyReceive = key.proof(host: !host, viewer: viewer, answer: answer)
    }

    func packet(challenge: Data, echo: Data) -> Data {
        let payload = challenge + echo
        return payload + Data(HMAC<SHA256>.authenticationCode(for: payload, using: sending))
    }

    func authenticates(_ packet: Data) -> Bool {
        packet.count == 64
            && HMAC<SHA256>.isValidAuthenticationCode(
                packet.suffix(32), authenticating: packet.prefix(32), using: receiving)
    }
}

/// STUN can see a different source address or port than the peer does.
/// Validate both directions on the actual endpoint before handing it to QUIC.
/// Never dial an address suggested by payload data.
struct ReturnPathCheck {
    private let offered, local, server: NWEndpoint
    private let credentials: ProbeCredentials
    private(set) var destination: NWEndpoint
    private var challenge = Self.nonce()
    private var echo = Data(count: 16)
    private var sawPeer = false
    private var rejectedReply = false
    private var replyPending = false
    private let initial: Data

    init(offered: NWEndpoint, local: NWEndpoint, server: NWEndpoint, credentials: ProbeCredentials) {
        self.offered = offered
        destination = offered
        self.local = local
        self.server = server
        self.credentials = credentials
        initial = credentials.packet(challenge: challenge, echo: Data(count: 16))
    }

    private static func nonce() -> Data {
        SymmetricKey(size: .bits128).withUnsafeBytes { Data($0) }
    }

    var outbound: Data { credentials.packet(challenge: challenge, echo: echo) }
    var failure: DirectError {
        if sawPeer { return .oneWay }
        return rejectedReply ? .unverified : .blocked
    }

    private func eligible(_ source: NWEndpoint) -> Bool {
        guard case .hostPort(let ip, let port) = source, port.rawValue >= 1024,
            case .hostPort(let original, _) = offered, case .hostPort(let own, _) = local,
            case .hostPort(let service, _) = server
        else { return false }
        // A previously validated address may be system-synthesized for NAT64.
        if ip == original { return true }
        guard ip != own, ip != service else { return false }
        switch (original, ip) {
        case (.ipv4, .ipv4(let v4)):
            guard let raw: UInt32 = try? v4.rawValue.read(0) else { return false }
            return DirectAddress(ip: raw, port: port.rawValue).isPublic
        case (.ipv6, .ipv6(let v6)):
            return NativeAddress(ip: v6, port: port.rawValue).isPublic
        default: return false
        }
    }

    /// Limit replies to a newly observed address to one same-size packet
    /// per authenticated input until the peer has proved return reachability.
    mutating func nextTransmission() -> (data: Data, endpoint: NWEndpoint) {
        if !DirectPath.same(destination, offered), !replyPending { return (initial, offered) }
        replyPending = false
        return (outbound, destination)
    }

    /// A result is the final packet to repeat to the verified partner. The
    /// caller sends at most one packet per tick until verification succeeds.
    mutating func receive(_ packet: Data, from source: NWEndpoint) -> Data? {
        if packet.count == 32, !sawPeer,
            DirectProbe.verifiedOrigin(source, offered: offered, bytes: packet, proof: credentials.legacyReceive)
        {
            // An older peer can only use the original same-IP rule.
            return credentials.legacySend
        }
        guard credentials.authenticates(packet) else {
            // Only count proof-sized traffic from the exact advertised endpoint.
            // Other traffic (including late STUN responses) says nothing about the peer.
            if packet.count == 64 || packet.count == 32, DirectPath.same(source, offered) {
                rejectedReply = true
            }
            return nil
        }
        if !DirectPath.same(source, destination) {
            // At most one new endpoint per attempt. An authenticated packet
            // alone cannot authorize a redirect. Require a fresh round trip.
            guard DirectPath.same(destination, offered), eligible(source) else { return nil }
            destination = source
            challenge = Self.nonce()
        }
        sawPeer = true
        replyPending = true
        echo = Data(packet.prefix(16))
        guard packet.dropFirst(16).prefix(16) == challenge else { return nil }
        return outbound
    }
}
