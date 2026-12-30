import Darwin
import Foundation

enum LabError: String, Error {
    case badFixture, unavailable, unsafeEndpoint, setupTimeout, noProof, interrupted, badMedia
}

private let loopback: UInt32 = 0x7f00_0001

private func address(_ port: UInt16) -> sockaddr_in {
    var addr = sockaddr_in()
    addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
    addr.sin_family = sa_family_t(AF_INET)
    addr.sin_addr.s_addr = loopback.bigEndian
    addr.sin_port = port.bigEndian
    return addr
}

private func withAddress<T>(_ addr: inout sockaddr_in, _ body: (UnsafeMutablePointer<sockaddr>) -> T) -> T {
    withUnsafeMutablePointer(to: &addr) {
        $0.withMemoryRebound(to: sockaddr.self, capacity: 1, body)
    }
}

func randomBytes(_ count: Int) -> Data {
    var bytes = Data(count: count)
    bytes.withUnsafeMutableBytes { arc4random_buf($0.baseAddress!, count) }
    return bytes
}

// A single port throughout binding discovery, rendezvous, proof and media.
// No hostnames, routes or arbitrary send destinations are exposed to the caller.
final class TrialSocket {
    private let fd: Int32
    private var connected = false
    private let size = socklen_t(MemoryLayout<sockaddr_in>.size)
    private let localPort: UInt16

    init() throws {
        let sock = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        guard sock >= 0 else { throw LabError.unavailable }
        var addr = address(0)
        var len = socklen_t(MemoryLayout<sockaddr_in>.size)
        let n = len
        var buffer: Int32 = 512 * 1024
        _ = setsockopt(sock, SOL_SOCKET, SO_RCVBUF, &buffer, socklen_t(MemoryLayout.size(ofValue: buffer)))
        guard withAddress(&addr, { bind(sock, $0, n) }) == 0,
            withAddress(&addr, { getsockname(sock, $0, &len) }) == 0
        else {
            close(sock)
            throw LabError.unavailable
        }
        fd = sock
        localPort = UInt16(bigEndian: addr.sin_port)
    }

    deinit { close(fd) }

    private func receive(wait: Int32, from expected: UInt16? = nil) throws -> Data? {
        var item = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
        let status = poll(&item, 1, wait)
        if status == 0 || (status < 0 && errno == EINTR) { return nil }
        guard status > 0 else { throw LabError.interrupted }
        var from = sockaddr_in()
        var len = size
        var bytes = Data(count: 1201)
        let count = bytes.withUnsafeMutableBytes { data in
            withAddress(&from) { recvfrom(fd, data.baseAddress, data.count, MSG_DONTWAIT, $0, &len) }
        }
        if count < 0 && (errno == EAGAIN || errno == EINTR) { return nil }
        guard count >= 0 else { throw LabError.interrupted }
        guard count <= 1200, from.sin_addr.s_addr == loopback.bigEndian,
            expected == nil || expected == UInt16(bigEndian: from.sin_port)
        else { return nil }
        return bytes.prefix(count)
    }

    private func lookup(_ port: UInt16, request: Data, prefix: Data, length: Int) throws -> Data {
        var dst = address(port)
        let deadline = ContinuousClock.now.advanced(by: .seconds(3))
        while ContinuousClock.now < deadline {
            let count = request.withUnsafeBytes { data in
                withAddress(&dst) { sendto(fd, data.baseAddress, data.count, 0, $0, size) }
            }
            guard count == request.count else { throw LabError.unavailable }
            let retry = ContinuousClock.now.advanced(by: .milliseconds(80))
            while ContinuousClock.now < retry {
                if let reply = try receive(wait: 20, from: port), reply.count == length, reply.starts(with: prefix)
                {
                    return reply
                }
            }
        }
        throw LabError.setupTimeout
    }

    func discover(setup: UInt16, role: UInt8, deriveTicket: (Data) -> Data) throws -> Data {
        guard !connected, setup >= 1024, setup != localPort, role <= 1 else {
            throw LabError.unsafeEndpoint
        }
        let tx = randomBytes(12)
        let request = Data([0, 1, 0, 0, 0x21, 0x12, 0xa4, 0x42]) + tx
        let expected = Data([1, 1, 0, 12, 0x21, 0x12, 0xa4, 0x42]) + tx + Data([0, 32, 0, 8, 0, 1])
        let mapped = try lookup(setup, request: request, prefix: expected, length: 32)
        let reflectedPort = try (mapped.read(26) as UInt16) ^ 0x2112
        guard reflectedPort == localPort, try (mapped.read(28) as UInt32) ^ 0x2112_a442 == loopback else {
            throw LabError.unsafeEndpoint
        }
        let requestID = randomBytes(12)
        let context = try lookup(
            setup, request: Data("HZQ1".utf8) + requestID,
            prefix: Data("HZS1".utf8) + requestID, length: 32)
        let ticket = deriveTicket(Data(context.suffix(16)))
        guard ticket.count == 32 else { throw LabError.badFixture }
        let attempt = randomBytes(12)
        var meet = Data("HZM1".utf8) + Data([role]) + ticket
        meet.put(reflectedPort)
        meet.append(attempt)
        let offer = try lookup(setup, request: meet, prefix: Data("HZR1".utf8) + attempt, length: 22)
        let port: UInt16 = try offer.read(20)
        guard try offer.read(16) == loopback, port >= 1024, port != localPort, port != setup else {
            throw LabError.unsafeEndpoint
        }
        var peer = address(port)
        guard withAddress(&peer, { Darwin.connect(fd, $0, size) }) == 0 else { throw LabError.unavailable }
        connected = true
        return ticket
    }

    func write(_ bytes: Data) throws {
        guard connected, bytes.count <= 1200 else { throw LabError.unsafeEndpoint }
        let n = bytes.withUnsafeBytes { send(fd, $0.baseAddress, $0.count, 0) }
        guard n == bytes.count else { throw LabError.interrupted }
    }

    func read(wait: Int32) throws -> Data? {
        guard connected else { throw LabError.unsafeEndpoint }
        return try receive(wait: wait)
    }
}
