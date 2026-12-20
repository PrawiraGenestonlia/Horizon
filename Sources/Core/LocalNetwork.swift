import CryptoKit
import Foundation
import Network
import os

struct LANInterface {
    let name: String
    let address: IPv4Address
    let mask: UInt32
    func contains(_ other: IPv4Address) -> Bool {
        let a = address.rawValue.withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) }
        let b = other.rawValue.withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) }
        return a & mask == b & mask
    }
    static var current: [Self] { interfaces(tunnels: false) }
    static func interfaces(tunnels: Bool) -> [Self] {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0, let list else { return [] }
        defer { freeifaddrs(list) }
        var result: [Self] = []
        for p in sequence(first: list, next: { $0.pointee.ifa_next }) {
            let item = p.pointee
            let name = String(cString: item.ifa_name)
            guard tunnels ? name.hasPrefix("utun") : (name.hasPrefix("en") || name.hasPrefix("bridge")),
                item.ifa_flags & UInt32(IFF_UP | IFF_RUNNING) == UInt32(IFF_UP | IFF_RUNNING),
                let addr = item.ifa_addr, addr.pointee.sa_family == AF_INET,
                let mask = item.ifa_netmask
            else { continue }
            var ip = addr.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee.sin_addr.s_addr }
            let bits = mask.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee.sin_addr.s_addr }
            guard tunnels || bits != 0, let value = IPv4Address(Data(bytes: &ip, count: 4)),
                let local = try? privateIP(value.debugDescription)
            else { continue }
            result.append(Self(name: name, address: local, mask: bits))
        }
        return result.sorted { $0.name < $1.name }
    }
    static func routed(_ connection: NWConnection) -> Bool {
        guard let path = connection.currentPath, path.status == .satisfied, !path.usesInterfaceType(.loopback),
            case .hostPort(.ipv4(let local), _) = path.localEndpoint,
            case .hostPort(.ipv4(let remote), _) = path.remoteEndpoint,
            let ip = IPv4Address(remote.rawValue), (try? privateIP(ip.debugDescription)) != nil,
            ip.rawValue.first != 127
        else { return false }
        return (current + interfaces(tunnels: true)).contains { $0.address.rawValue == local.rawValue }
    }
    static func linked(_ local: IPv6Address, _ remote: IPv6Address) -> Bool {
        local.isLinkLocal && remote.isLinkLocal && local.rawValue != remote.rawValue
    }
    static func nearby(_ connection: NWConnection) -> Bool {
        if verify(connection) { return true }
        guard physicalPath(connection), let path = connection.currentPath,
            path.usesInterfaceType(.wifi) || path.usesInterfaceType(.wiredEthernet),
            case .hostPort(.ipv6(let local), _) = path.localEndpoint,
            case .hostPort(.ipv6(let remote), _) = path.remoteEndpoint
        else { return false }
        return linked(local, remote)
    }
    static func accepts(_ endpoint: NWEndpoint, nearby: Bool) -> Bool {
        switch endpoint {
        case .hostPort(.ipv4(let ip), _):
            return (try? privateIP(ip.debugDescription.components(separatedBy: "%")[0])) != nil
        case .hostPort(.ipv6(let ip), _) where nearby:
            return ip.isLinkLocal
        default: return false
        }
    }
    static func physicalPath(_ connection: NWConnection) -> Bool {
        guard let path = connection.currentPath, path.status == .satisfied,
            !path.usesInterfaceType(.other), !path.usesInterfaceType(.loopback)
        else { return false }
        return path.usesInterfaceType(.wifi) || path.usesInterfaceType(.wiredEthernet)
            || path.usesInterfaceType(.cellular)
    }
    static func verify(_ connection: NWConnection) -> Bool {
        guard physicalPath(connection), let path = connection.currentPath, path.status == .satisfied,
            path.usesInterfaceType(.wifi) || path.usesInterfaceType(.wiredEthernet),
            case .hostPort(.ipv4(let local), _) = path.localEndpoint,
            case .hostPort(.ipv4(let remote), _) = path.remoteEndpoint
        else { return false }
        return current.contains { nic in
            nic.address.rawValue == local.rawValue && nic.contains(remote)
                && path.availableInterfaces.contains { $0.name == nic.name }
        }
    }
}

public enum Nearby {
    public static var addresses: [String] { LANInterface.current.map { $0.address.debugDescription } }
    public static var tunnelAddresses: [String] {
        LANInterface.interfaces(tunnels: true).map { $0.address.debugDescription }
    }
    public static func local(_ text: String) -> Bool {
        guard let ip = try? privateIP(text), ip.rawValue.first != 127 else { return false }
        return LANInterface.current.contains { $0.contains(ip) }
    }
    public static let service = "_horizon-rd._tcp"
}

extension PairSecret {
    /// In-app address scoped to this pair. Never publish it as a DNS name or
    /// transmit it outside the encrypted discovery payload.
    public var privateAddress: String? {
        guard isStored else { return nil }
        let id = HKDF<SHA384>.deriveKey(
            inputKeyMaterial: key, info: Data("Horizon/private-address/v1".utf8), outputByteCount: 8)
        return "hz-" + id.withUnsafeBytes { $0.map { String(format: "%02x", $0) }.joined() }
    }
}

/// Opaque service lookup, only created from a verified advertisement.
/// Both sockets resolve the same Bonjour service, preserving its IPv6 scope.
public struct NearbyService: Sendable, Equatable {
    let endpoint: NWEndpoint
    let address: String
    let pin: String
    let port: UInt16
    private init(endpoint: NWEndpoint, address: String, pin: String, port: UInt16) {
        self.port = port
        self.endpoint = endpoint
        self.address = address
        self.pin = pin
    }
    static func seal(name: String, pin: String, port: UInt16, secret: PairSecret, mac: String, now: Date = Date())
        throws -> String
    {
        guard secret.acceptsRemote, secret.rememberedPeer == mac, let address = secret.privateAddress,
            pin.utf8.count == 64, pin.allSatisfy(\.isHexDigit), name.utf8.count <= 25, port >= 1024
        else {
            throw Failure.invalid("Nearby access requires a saved pairing.")
        }
        var payload = Data()
        payload.put(UInt64(now.timeIntervalSince1970))
        payload.put(port)
        payload.append(contentsOf: "\(address)|\(name)|\(pin)".utf8)
        guard let box = try AES.GCM.seal(payload, using: key(secret, mac)).combined else {
            throw Failure.invalid("Unable to prepare nearby discovery.")
        }
        return box.base64EncodedString()
    }
    static func open(_ text: String, endpoint: NWEndpoint, secret: PairSecret, mac: String, now: Date = Date())
        throws -> ViewerReply
    {
        guard secret.settings(for: mac).remote, let address = secret.privateAddress,
            let pin = secret.rememberedPeer, text.utf8.count <= 240, let data = Data(base64Encoded: text),
            case .service(let name, let type, let domain, _) = endpoint,
            type == Nearby.service || type == Nearby.service + ".", domain == "local." || domain == "local",
            name.hasPrefix("Horizon "), name.utf8.count <= 25
        else {
            throw Failure.invalid("Invalid nearby address.")
        }
        let payload = try AES.GCM.open(AES.GCM.SealedBox(combined: data), using: key(secret, mac))
        let timestamp: UInt64 = try payload.read(0)
        let port: UInt16 = try payload.read(8)
        guard (-30...120).contains(now.timeIntervalSince1970 - Double(timestamp)), port >= 1024,
            payload.dropFirst(10).elementsEqual("\(address)|\(name)|\(pin)".utf8)
        else {
            throw Failure.invalid("Unexpected nearby device.")
        }
        return ViewerReply(
            pin: pin, address: address, port: port,
            nearby: Self(endpoint: endpoint, address: address, pin: pin, port: port))
    }
    private static func key(_ secret: PairSecret, _ mac: String) -> SymmetricKey {
        HKDF<SHA384>.deriveKey(
            inputKeyMaterial: secret.key, salt: Data(mac.utf8),
            info: Data("Horizon/Bonjour/nearby/1".utf8), outputByteCount: 32)
    }
}

// The viewer publishes only a short-lived, authenticated encrypted reply.
// No account, stable ID, fingerprint or pairing code goes in cleartext TXT.
public struct ViewerReply: Equatable, Sendable {
    public let pin: String
    public let address: String
    public let port: UInt16
    public internal(set) var nearby: NearbyService?

    private static func key(_ secret: PairSecret, _ mac: String) -> SymmetricKey {
        HKDF<SHA384>.deriveKey(
            inputKeyMaterial: secret.key, salt: Data(mac.utf8),
            info: Data("Horizon/Bonjour/viewer/1".utf8), outputByteCount: 32)
    }

    static func seal(
        pin: String, address: String, port: UInt16 = 49183, secret: PairSecret, mac: String,
        now: Date = Date()
    ) throws -> String {
        let reply = Invitation.payload(pin: pin, address: address, macInitiates: true)
        var raw = Data()
        raw.put(UInt64(now.timeIntervalSince1970))
        raw.put(port)
        raw.append(contentsOf: reply.utf8)
        guard let sealed = try AES.GCM.seal(raw, using: key(secret, mac)).combined else {
            throw Failure.invalid("Cannot prepare local discovery.")
        }
        return sealed.base64EncodedString()
    }

    static func open(_ record: String, secret: PairSecret, mac: String, now: Date = Date()) throws -> Self {
        guard record.utf8.count <= 240, let data = Data(base64Encoded: record) else {
            throw Failure.invalid("Invalid discovery record.")
        }
        let raw = try AES.GCM.open(AES.GCM.SealedBox(combined: data), using: key(secret, mac))
        let time: UInt64 = try raw.read(0)
        let port: UInt16 = try raw.read(8)
        let age = now.timeIntervalSince1970 - Double(time)
        let reply = try Invitation(scanned: String(decoding: raw.dropFirst(10), as: UTF8.self), expectMac: false)
        guard port >= 1024, (-30...120).contains(age), let ip = reply.address, reply.macInitiates,
            secret.rememberedPeer == nil || secret.rememberedPeer == reply.pin
        else {
            throw Failure.invalid("Unexpected viewer.")
        }
        return Self(pin: reply.pin, address: ip, port: port)
    }
}

// Only an explicit Share This Mac sheet starts browsing. TLS pinning and
// the full per-session proof remain mandatory after finding a match.
public final class ViewerBrowser: @unchecked Sendable {
    private let browser: NWBrowser
    private let result = OSAllocatedUnfairLock<ViewerReply?>(initialState: nil)
    private let problem = OSAllocatedUnfairLock<String?>(initialState: nil)
    public var match: ViewerReply? { result.withLock { $0 } }
    public var error: String? { problem.withLock { $0 } }
    public init(secret: PairSecret, mac: String, preferNearby: Bool = false) {
        let params = NWParameters.tcp
        let nearby = secret.settings(for: mac).remote
        params.includePeerToPeer = nearby
        params.prohibitedInterfaceTypes = [.cellular]
        browser = NWBrowser(for: .bonjourWithTXTRecord(type: Nearby.service, domain: "local."), using: params)
        browser.browseResultsChangedHandler = { [weak self] results, _ in
            guard let self else { return }
            var local: ViewerReply?
            var direct: ViewerReply?
            var mismatch = false
            for item in results {
                guard case .bonjour(let record) = item.metadata else { continue }
                if nearby, let text = record.dictionary["nearby"],
                    let reply = try? NearbyService.open(text, endpoint: item.endpoint, secret: secret, mac: mac)
                {
                    direct = reply
                }
                if let encoded = record.dictionary["reply"],
                    let reply = try? ViewerReply.open(encoded, secret: secret, mac: mac)
                {
                    if Nearby.local(reply.address) { local = reply } else { mismatch = true }
                }
            }
            let match = preferNearby ? (direct ?? local) : (local ?? direct)
            self.result.withLock { $0 = match }
            self.problem.withLock { [mismatch] in
                $0 = match == nil && mismatch ? "Join the same network or enable nearby access when pairing." : nil
            }
        }
        browser.stateUpdateHandler = { [weak self] state in
            switch state {
            case .waiting, .failed:
                self?.problem.withLock {
                    $0 = "Can’t find devices. Check Horizon’s Local Network access on this Mac."
                }
            case .ready: self?.problem.withLock { $0 = nil }
            default: break
            }
        }
        browser.start(queue: DispatchQueue(label: "Horizon.local.viewer"))
    }
    public func stop() { browser.cancel() }
    deinit { browser.cancel() }
}

/// Start with Bonjour, then try only a previously authenticated private route.
/// The session initializer checks the current Keychain record a second time.
public enum RecoveryPlan {
    /// A manual search has its own deadline. A saved private address may
    /// take a full 20-second polling interval before the Mac contacts us.
    public static func searchDeadline(routed: Bool, now: ContinuousClock.Instant = .now) -> ContinuousClock.Instant
    {
        now.advanced(by: .seconds(routed ? 35 : 20))
    }

    public static func deadline(remote: Bool, now: ContinuousClock.Instant = .now) -> ContinuousClock.Instant {
        now.advanced(by: .seconds(remote ? 120 : 45))
    }

    public static func refreshViewer(advertised: String, current: [String], age: Duration) -> Bool {
        if age >= .seconds(55) { return true }
        guard age >= .seconds(2) else { return false }
        return advertised.hasPrefix("hz-") ? !current.isEmpty : !current.contains(advertised)
    }

    public static func route(
        host: Bool, allowed: Bool, saved: String?, available: [String],
        secondsLeft: Int, wasRouted: Bool, window: Int = 45
    ) -> String? {
        guard allowed, let saved, let ip = try? privateIP(saved), ip.rawValue.first != 127,
            secondsLeft > 0, secondsLeft <= window, host || available.contains(saved)
        else { return nil }
        if secondsLeft > window - 9 && !wasRouted { return nil }
        return saved
    }
}
