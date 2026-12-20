import Foundation

enum Failure: Error, CustomStringConvertible {
    case invalid(String)
    case status(String, Int32)
    var description: String {
        switch self {
        case .invalid(let reason): reason
        case .status(let step, let code): "\(step) (\(code))"
        }
    }
}

extension Data {
    mutating func put<T: FixedWidthInteger>(_ value: T) {
        Swift.withUnsafeBytes(of: value.bigEndian) { append(contentsOf: $0) }
    }
    func read<T: FixedWidthInteger>(_ offset: Int) throws -> T {
        guard offset >= 0, count - offset >= MemoryLayout<T>.size else { throw Failure.invalid("Short header") }
        return withUnsafeBytes { $0.loadUnaligned(fromByteOffset: offset, as: T.self).bigEndian }
    }
}

public enum StreamQuality: String, CaseIterable, Codable, Sendable {
    case hd = "1080p"
    case uhd = "4K"
    public var width: Int { self == .hd ? 1920 : 3840 }
    public var height: Int { self == .hd ? 1080 : 2160 }
    var bitrate: Int { self == .hd ? 14_000_000 : 40_000_000 }
}

// Each access unit carries its own H.264 configuration and a 1/60 second
// block of 48 kHz mono signed little-endian PCM. All header fields are BE.
struct Packet: Sendable {
    static let maximum = 4 * 1024 * 1024
    static let audioBytes = 1600
    let id, stamp: UInt64
    let key: Bool
    let sps, pps, video, audio: Data

    var display = false
    var quality: StreamQuality = .hd

    func framed() throws -> Data {
        guard sps.count <= 1024, pps.count <= 1024, video.count < Self.maximum,
            audio.count == Self.audioBytes
        else { throw Failure.invalid("Invalid payload size") }
        var d = Data()
        let size = 32 + sps.count + pps.count + video.count + audio.count
        try Self.validate(size)
        d.reserveCapacity(size + 4)
        d.put(UInt32(size))
        d.put(UInt16(0x485A))
        d.append(1)
        d.append((key ? 1 : 0) | (display ? 2 : 0))
        d.put(id)
        d.put(stamp)
        d.put(UInt16(quality.width))
        d.put(UInt16(quality.height))
        d.put(UInt16(sps.count))
        d.put(UInt16(pps.count))
        d.put(UInt32(video.count))
        for section in [sps, pps, video, audio] { d.append(section) }
        return d
    }

    static func validate(_ length: Int) throws {
        guard (32 + audioBytes...maximum).contains(length) else { throw Failure.invalid("Frame outside limits") }
    }

    static func parse(_ d: Data) throws -> Self {
        try validate(d.count)
        guard try d.read(0) == UInt16(0x485A), d[d.startIndex + 2] == 1, d[d.startIndex + 3] <= 3,
            let quality = try StreamQuality.allCases.first(where: {
                try d.read(20) == UInt16($0.width) && d.read(22) == UInt16($0.height)
            })
        else {
            throw Failure.invalid("Unsupported format")
        }
        let a = Int(try d.read(24) as UInt16)
        let b = Int(try d.read(26) as UInt16)
        let n = Int(try d.read(28) as UInt32)
        guard (1...1024).contains(a), (1...1024).contains(b), n > 4,
            32 + a + b + n + audioBytes == d.count
        else { throw Failure.invalid("Inconsistent lengths") }
        var i = d.startIndex + 32
        func take(_ count: Int) -> Data {
            defer { i += count }
            return d.subdata(in: i..<i + count)
        }
        return try Self(
            id: d.read(4), stamp: d.read(12), key: d[d.startIndex + 3] & 1 == 1,
            sps: take(a), pps: take(b), video: take(n), audio: take(audioBytes),
            display: d[d.startIndex + 3] & 2 != 0, quality: quality)
    }
}

// The listener exists only during construction. Check the peer port so a
// racing local process cannot substitute its own data for the synthetic feed.
final class Loopback: Sendable {
    private let tx, rx: Int32
    init() throws {
        var owned: [Int32] = []
        defer { for fd in owned { close(fd) } }
        func valid(_ value: Int32) throws -> Int32 {
            guard value >= 0 else { throw Failure.status("Loopback", errno) }
            return value
        }
        func address(_ addr: inout sockaddr_in, _ body: (UnsafeMutablePointer<sockaddr>, inout socklen_t) -> Int32)
            throws -> Int32
        {
            var length = socklen_t(MemoryLayout<sockaddr_in>.size)
            return try withUnsafeMutablePointer(to: &addr) { p in
                try p.withMemoryRebound(to: sockaddr.self, capacity: 1) { try valid(body($0, &length)) }
            }
        }
        let listener = try valid(socket(AF_INET, SOCK_STREAM, 0))
        owned.append(listener)
        var local = sockaddr_in()
        local.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        local.sin_family = sa_family_t(AF_INET)
        local.sin_addr.s_addr = INADDR_LOOPBACK.bigEndian
        _ = try address(&local) { bind(listener, $0, $1) }
        _ = try valid(listen(listener, 1))
        _ = try address(&local) { getsockname(listener, $0, &$1) }
        let sender = try valid(socket(AF_INET, SOCK_STREAM, 0))
        owned.append(sender)
        _ = try address(&local) { connect(sender, $0, $1) }
        var peer = sockaddr_in()
        var origin = sockaddr_in()
        _ = try address(&origin) { getsockname(sender, $0, &$1) }
        let receiver = try address(&peer) { accept(listener, $0, &$1) }
        owned.append(receiver)
        guard peer.sin_port == origin.sin_port, peer.sin_addr.s_addr == local.sin_addr.s_addr else {
            throw Failure.invalid("Unexpected endpoint")
        }
        var one: Int32 = 1
        _ = try valid(setsockopt(sender, SOL_SOCKET, SO_NOSIGPIPE, &one, 4))
        _ = try valid(setsockopt(sender, IPPROTO_TCP, TCP_NODELAY, &one, 4))
        tx = sender
        rx = receiver
        owned.removeLast(2)
    }
    deinit {
        close(tx)
        close(rx)
    }
    func stop() {
        shutdown(tx, SHUT_RDWR)
        shutdown(rx, SHUT_RDWR)
    }
    func sendPacket(_ packet: Packet) throws {
        try packet.framed().withUnsafeBytes { buffer in
            var offset = 0
            while offset < buffer.count {
                let n = send(tx, buffer.baseAddress! + offset, buffer.count - offset, 0)
                if n < 0 && errno == EINTR { continue }
                guard n > 0 else { throw Failure.invalid("Sender disconnected") }
                offset += n
            }
        }
    }
    func receive() throws -> Packet {
        func bytes(_ count: Int) throws -> Data {
            var data = Data(count: count)
            try data.withUnsafeMutableBytes { buffer in
                var offset = 0
                while offset < count {
                    let n = recv(rx, buffer.baseAddress! + offset, count - offset, 0)
                    if n < 0 && errno == EINTR { continue }
                    guard n > 0 else { throw Failure.invalid("Receiver disconnected") }
                    offset += n
                }
            }
            return data
        }
        let length = Int(try bytes(4).read(0) as UInt32)
        try Packet.validate(length)
        return try Packet.parse(bytes(length))
    }
}
