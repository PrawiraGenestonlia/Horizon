import CryptoKit
import Darwin
import Foundation
import Network

/// IPv4 on the wire, including IPv4 reached via system NAT64. The temporary UDP socket and QUIC must use the same local endpoint.
struct DirectAddress: Sendable, Equatable {
    let ip: UInt32
    let port: UInt16

    var isPublic: Bool { port >= 1024 && isPublicIP }
    var isPublicIP: Bool {
        let a = ip >> 24
        let b = ip >> 16 & 255
        let c = ip >> 8 & 255
        guard a > 0, a < 224, a != 127, a != 10 else { return false }
        switch (a, b, c) {
        case (100, 64...127, _), (169, 254, _), (172, 16...31, _), (192, 168, _),
            (192, 0, 0), (192, 0, 2), (192, 88, 99), (198, 18...19, _),
            (198, 51, 100), (203, 0, 113):
            return false
        default: return true
        }
    }

    var endpoint: NWEndpoint {
        var bytes = Data()
        bytes.put(ip)
        return .hostPort(host: .ipv4(IPv4Address(bytes)!), port: NWEndpoint.Port(rawValue: port)!)
    }

    func withSocket<T>(_ operation: (UnsafePointer<sockaddr>, socklen_t) -> T) -> T {
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = ip.bigEndian
        address.sin_port = port.bigEndian
        return withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                operation($0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
    }

}

enum DirectError: Error {
    case network, unavailable, invalid, timeout, blocked, unverified, oneWay, busy, mappingUnavailable, capacity,
        incompatible
}

struct NativeAddress: Sendable, Equatable {
    let ip: IPv6Address
    let port: UInt16

    /// Global unicast only. Exclude special-use space, translation, documentation
    /// and address formats with embedded IPv4 destinations.
    var isPublic: Bool { port >= 1024 && isPublicIP }
    var isPublicIP: Bool {
        let b = ip.rawValue
        guard b.count == 16, b[0] & 0xe0 == 0x20 else { return false }
        if b[0] == 0x20 {
            if b[1] == 2 { return false }
            if b[1] == 1, b[2] < 2 || (b[2] == 0x0d && b[3] == 0xb8) { return false }
        }
        return !(b[0] == 0x3f && b[1] == 0xff && b[2] < 0x10)
    }
    var endpoint: NWEndpoint {
        .hostPort(host: .ipv6(ip), port: NWEndpoint.Port(rawValue: port)!)
    }
}

extension IPv6Address {
    fileprivate init?(from pointer: UnsafePointer<sockaddr>) {
        let data = pointer.withMemoryRebound(to: sockaddr_in6.self, capacity: 1) {
            withUnsafeBytes(of: $0.pointee.sin6_addr) { Data($0) }
        }
        self.init(data)
    }
}

final class DirectProbe {
    private var fd: Int32
    let local: NWEndpoint
    let server: NWEndpoint
    private let family: Int32

    /// Ask the system for the route to an IPv4 candidate. On IPv6-only links
    /// Darwin can synthesize the network's NAT64 address. Never guess a prefix.
    static func resolve(_ target: DirectAddress, family: Int32) throws -> NWEndpoint {
        guard case .hostPort(.ipv4(let v4), let port) = target.endpoint else { throw DirectError.invalid }
        if family == AF_INET { return target.endpoint }
        var hints = addrinfo()
        hints.ai_family = AF_UNSPEC
        hints.ai_socktype = SOCK_DGRAM
        var result: UnsafeMutablePointer<addrinfo>?
        guard getaddrinfo(v4.debugDescription, nil, &hints, &result) == 0, let result else {
            throw DirectError.network
        }
        defer { freeaddrinfo(result) }
        for ptr in sequence(first: result, next: { $0.pointee.ai_next }) {
            guard ptr.pointee.ai_family == AF_INET6, let addr = ptr.pointee.ai_addr,
                let v6 = IPv6Address(from: addr), !v6.isLinkLocal, !v6.isMulticast
            else { continue }
            return .hostPort(host: .ipv6(v6), port: port)
        }
        throw DirectError.network
    }

    private static func at<T>(_ endpoint: NWEndpoint, _ body: (UnsafePointer<sockaddr>, socklen_t) -> T) throws
        -> T
    {
        switch endpoint {
        case .hostPort(.ipv4(let ip), let port):
            return try DirectAddress(ip: ip.rawValue.read(0), port: port.rawValue).withSocket(body)
        case .hostPort(.ipv6(let ip), let port):
            var a = sockaddr_in6()
            a.sin6_len = UInt8(MemoryLayout<sockaddr_in6>.size)
            a.sin6_family = sa_family_t(AF_INET6)
            a.sin6_addr = ip.rawValue.withUnsafeBytes { $0.loadUnaligned(as: in6_addr.self) }
            a.sin6_port = port.rawValue.bigEndian
            return withUnsafePointer(to: &a) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    body($0, socklen_t(MemoryLayout<sockaddr_in6>.size))
                }
            }
        default: throw DirectError.invalid
        }
    }

    private static func endpoint(_ address: UnsafePointer<sockaddr>) throws -> NWEndpoint {
        if address.pointee.sa_family == AF_INET6, let ip = IPv6Address(from: address) {
            let raw = address.withMemoryRebound(to: sockaddr_in6.self, capacity: 1) { $0.pointee.sin6_port }
            return .hostPort(host: .ipv6(ip), port: NWEndpoint.Port(rawValue: raw.bigEndian)!)
        }
        guard address.pointee.sa_family == AF_INET else { throw DirectError.invalid }
        let addr = address.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee }
        return DirectAddress(ip: addr.sin_addr.s_addr.bigEndian, port: addr.sin_port.bigEndian).endpoint
    }

    private static func bound(_ sock: Int32) throws -> NWEndpoint {
        var a = sockaddr_storage()
        var n = socklen_t(MemoryLayout<sockaddr_storage>.size)
        return try withUnsafeMutablePointer(to: &a) {
            try $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                guard getsockname(sock, $0, &n) == 0 else { throw DirectError.network }
                return try endpoint($0)
            }
        }
    }

    private static func restrictSocket(_ fd: Int32, family: Int32, to interface: UInt32?) throws {
        guard var index = interface else { return }
        let level = family == AF_INET ? IPPROTO_IP : IPPROTO_IPV6
        let option = family == AF_INET ? IP_BOUND_IF : IPV6_BOUND_IF
        var length = socklen_t(MemoryLayout<UInt32>.size)
        var selected: UInt32 = 0
        guard index > 0, setsockopt(fd, level, option, &index, length) == 0,
            getsockopt(fd, level, option, &selected, &length) == 0, selected == index
        else { throw DirectError.network }
    }

    private static func open(_ destination: NWEndpoint, family: Int32, interface: UInt32? = nil) throws -> (
        Int32, NWEndpoint
    ) {
        let route = socket(family, SOCK_DGRAM, IPPROTO_UDP)
        guard route >= 0 else { throw DirectError.network }
        defer { close(route) }
        try restrictSocket(route, family: family, to: interface)
        guard try at(destination, { Darwin.connect(route, $0, $1) }) == 0,
            case .hostPort(let ip, _) = try bound(route)
        else { throw DirectError.network }
        let sock = socket(family, SOCK_DGRAM, IPPROTO_UDP)
        guard sock >= 0 else { throw DirectError.network }
        do {
            try restrictSocket(sock, family: family, to: interface)
            guard try at(.hostPort(host: ip, port: .any), { Darwin.bind(sock, $0, $1) }) == 0,
                fcntl(sock, F_SETFL, O_NONBLOCK) >= 0
            else { throw DirectError.network }
            return (sock, try bound(sock))
        } catch {
            close(sock)
            throw error
        }
    }

    init(native: Bool = false, translated: Bool = false, alternate: Bool = false, interface: UInt32? = nil) throws
    {
        let service: UInt16 = alternate ? 443 : 3478
        var hints = addrinfo()
        hints.ai_family = native ? AF_INET6 : AF_INET
        hints.ai_socktype = SOCK_DGRAM
        var result: UnsafeMutablePointer<addrinfo>?
        guard getaddrinfo("stun.cloudflare.com", String(service), &hints, &result) == 0, let result else {
            throw DirectError.network
        }
        defer { freeaddrinfo(result) }
        for ptr in sequence(first: result, next: { $0.pointee.ai_next }) {
            guard let a = ptr.pointee.ai_addr, let target = try? Self.endpoint(a) else { continue }
            let destination: NWEndpoint
            let domain: Int32
            switch target {
            case .hostPort(.ipv6(let ip), _) where native:
                guard NativeAddress(ip: ip, port: service).isPublicIP else { continue }
                destination = target
                domain = AF_INET6
            case .hostPort(.ipv4(let ip), _) where !native:
                let v4 = DirectAddress(ip: try ip.rawValue.read(0), port: service)
                guard v4.isPublicIP else { continue }
                if !translated, let (sock, ep) = try? Self.open(target, family: AF_INET, interface: interface) {
                    fd = sock
                    local = ep
                    server = target
                    family = AF_INET
                    return
                }
                guard let mapped = try? Self.resolve(v4, family: AF_INET6) else { continue }
                destination = mapped
                domain = AF_INET6
            default: continue
            }
            guard let (sock, ep) = try? Self.open(destination, family: domain, interface: interface) else {
                continue
            }
            fd = sock
            local = ep
            family = domain
            server = destination
            return
        }
        throw DirectError.network
    }

    deinit { releaseSocket() }

    /// QUIC binds this exact endpoint. Do not rely on ARC to release a
    /// socket retained by the candidate list across an async return.
    private func releaseSocket() {
        guard fd >= 0 else { return }
        close(fd)
        fd = -1
    }

    private func send(_ data: Data, to target: NWEndpoint) throws {
        try Task.checkCancellation()
        let count = try data.withUnsafeBytes { raw in
            try Self.at(target) { sendto(fd, raw.baseAddress, raw.count, 0, $0, $1) }
        }
        guard count == data.count else { throw DirectError.network }
    }

    private func read() -> (Data, NWEndpoint)? {
        var peer = sockaddr_storage()
        var length = socklen_t(MemoryLayout<sockaddr_storage>.size)
        var bytes = Data(count: 1025)
        return withUnsafeMutablePointer(to: &peer) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { a in
                let n = bytes.withUnsafeMutableBytes { recvfrom(fd, $0.baseAddress, $0.count, 0, a, &length) }
                guard n > 0, n <= 1024, let endpoint = try? Self.endpoint(a) else { return nil }
                return (bytes.prefix(n), endpoint)
            }
        }
    }

    static func mapping(_ data: Data, transaction: Data) throws -> DirectAddress {
        guard case .v4(let address) = try decodeMapping(data, transaction: transaction) else {
            throw DirectError.invalid
        }
        return address
    }

    enum Mapping: Equatable, Sendable {
        case v4(DirectAddress)
        case v6(NativeAddress)
    }
    static func decodeMapping(_ data: Data, transaction: Data) throws -> Mapping {
        guard transaction.count == 12, data.count >= 32, data.count <= 1024,
            try data.read(0) == UInt16(0x0101), try data.read(2) == UInt16(data.count - 20),
            try data.read(4) == UInt32(0x2112_a442), data[8..<20] == transaction
        else { throw DirectError.invalid }
        var offset = 20
        var mapped: Mapping?
        while offset < data.count {
            let kind: UInt16 = try data.read(offset)
            let n = Int(try data.read(offset + 2) as UInt16)
            offset += 4
            let next = offset + ((n + 3) & ~3)
            guard next <= data.count else { throw DirectError.invalid }
            if kind == 32 {
                guard mapped == nil, n == 8 || n == 20 else { throw DirectError.invalid }
                let port = try data.read(offset + 2) ^ UInt16(0x2112)
                switch (n, try data.read(offset) as UInt16) {
                case (8, 1):
                    let v4 = try DirectAddress(ip: data.read(offset + 4) ^ UInt32(0x2112_a442), port: port)
                    guard v4.isPublicIP else { throw DirectError.invalid }
                    mapped = .v4(v4)
                case (20, 2):
                    let bytes = Data(zip(data[(offset + 4)..<(offset + 20)], data[4..<20]).map { $0 ^ $1 })
                    guard let ip = IPv6Address(bytes) else { throw DirectError.invalid }
                    let v6 = NativeAddress(ip: ip, port: port)
                    guard v6.isPublic else { throw DirectError.invalid }
                    mapped = .v6(v6)
                default: throw DirectError.invalid
                }
            }
            offset = next
        }
        guard let mapped else { throw DirectError.invalid }
        return mapped
    }

    func reflected() async throws -> DirectAddress {
        guard case .v4(let ip) = try await binding() else { throw DirectError.mappingUnavailable }
        return ip
    }

    /// Keep the original mapping active only while a setup request is pending.
    /// An indication has no response and carries no peer or account information.
    func keepMapping() throws {
        let tx = SymmetricKey(size: .bits128).withUnsafeBytes { Data($0.prefix(12)) }
        try send(Data([0, 0x11, 0, 0, 0x21, 0x12, 0xa4, 0x42]) + tx, to: server)
    }

    func binding() async throws -> Mapping {
        let tx = SymmetricKey(size: .bits128).withUnsafeBytes { Data($0.prefix(12)) }
        let request = Data([0, 1, 0, 0, 0x21, 0x12, 0xa4, 0x42]) + tx
        let stun = server
        for _ in 0..<4 {
            try send(request, to: stun)
            for _ in 0..<12 {
                try await Task.sleep(for: .milliseconds(40))
                if let (packet, origin) = read(), DirectPath.same(origin, stun),
                    let mapped = try? Self.decodeMapping(packet, transaction: tx)
                {
                    return mapped
                }
            }
        }
        throw DirectError.mappingUnavailable
    }

    /// Only probe the candidate authenticated with the local pairing. Repeat
    /// briefly after receiving a proof to tolerate loss during NAT traversal.
    static func verifiedOrigin(_ source: NWEndpoint, offered: NWEndpoint, bytes: Data, proof: Data) -> Bool {
        guard case .hostPort(let from, let port) = source, case .hostPort(let trusted, _) = offered,
            from == trusted, port.rawValue >= 1024, proof.count == 32
        else { return false }
        return bytes == proof
    }

    func confirm(peer: Mapping, credentials: ProbeCredentials) async throws -> NWEndpoint {
        let offered: NWEndpoint
        switch peer {
        case .v4(let address) where address.isPublic:
            offered = try Self.resolve(address, family: family)
        case .v6(let address) where address.isPublic && family == AF_INET6:
            offered = address.endpoint
        default: throw DirectError.invalid
        }
        guard case .hostPort(let remoteIP, _) = offered, case .hostPort(let localIP, _) = local,
            case .hostPort(let serverIP, _) = server, remoteIP != localIP, remoteIP != serverIP
        else { throw DirectError.invalid }
        return try await exchangeProofs(offered: offered, credentials: credentials)
    }

    #if os(macOS) && SWIFT_PACKAGE
        /// A loopback fixture exercises the same socket lifetime and NAT probe
        /// exchange as a real session. It never supplies an internet candidate.
        init(loopback: Void) throws {
            server = .hostPort(host: "127.0.0.1", port: 3478)
            family = AF_INET
            (fd, local) = try Self.open(server, family: family)
        }

        func checkLoopback(_ peer: NWEndpoint, credentials: ProbeCredentials) async throws -> NWEndpoint {
            guard case .hostPort(.ipv4(let ip), _) = peer, ip == .loopback,
                case .hostPort(.ipv4(let own), _) = local, own == .loopback
            else { throw DirectError.invalid }
            return try await exchangeProofs(offered: peer, credentials: credentials)
        }

    #endif

    private func exchangeProofs(offered: NWEndpoint, credentials: ProbeCredentials) async throws -> NWEndpoint {
        defer { releaseSocket() }
        var check = ReturnPathCheck(offered: offered, local: local, server: server, credentials: credentials)
        let end = ContinuousClock.now.advanced(by: .seconds(8))
        while ContinuousClock.now < end {
            try Task.checkCancellation()
            let next = check.nextTransmission()
            try send(next.data, to: next.endpoint)
            try await Task.sleep(for: .milliseconds(90))
            // Bound work per round, including when unrelated datagrams arrive.
            for _ in 0..<16 {
                guard let (packet, origin) = read() else { break }
                if let reply = check.receive(packet, from: origin) {
                    // Give the other end time to verify our return traffic
                    // before either process replaces the socket with QUIC.
                    for _ in 0..<6 {
                        try send(reply, to: origin)
                        try await Task.sleep(for: .milliseconds(50))
                    }
                    return origin
                }
            }
        }
        throw check.failure
    }
}
