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

/// Preserve the original two presets. A negotiated Max stream may also
/// carry the actual Mac backing size within the same 4K decoder budget.
public struct StreamQuality: Hashable, CaseIterable, Sendable {
    public let width, height: Int
    private init(_ w: Int, _ h: Int) {
        width = w
        height = h
    }
    public static let hd = Self(1920, 1080)
    public static let uhd = Self(3840, 2160)
    public static let phone = Self(1280, 2768)
    // Stable wire indices. Match a viewer to a tested, bounded Retina canvas.
    // Only a preset index crosses the link, never a hardware identifier.
    public static let workspaceFormats: [Self] = [
        .phone, Self(1176, 2556), Self(1320, 2868), Self(1080, 1920),
        Self(1640, 2360), Self(1668, 2388), Self(2048, 2732),
        Self(2768, 1280), Self(2556, 1176), Self(2868, 1320), Self(1920, 1080),
        Self(2360, 1640), Self(2388, 1668), Self(2732, 2048),
    ]
    public static func workspaceIndex(for pixels: CGSize) -> Int? {
        guard pixels.width.isFinite, pixels.height.isFinite,
            pixels.width > 0, pixels.height > 0
        else { return nil }
        func distance(_ format: Self) -> Double {
            let w = Double(format.width) / pixels.width
            let h = Double(format.height) / pixels.height
            return abs(log(w / h)) * 4 + abs(log(w)) + abs(log(h))
        }
        return workspaceFormats.indices.min { distance(workspaceFormats[$0]) < distance(workspaceFormats[$1]) }
    }
    static func workspace(_ index: Int?) -> Self {
        guard let index, workspaceFormats.indices.contains(index) else { return .phone }
        return workspaceFormats[index]
    }
    static func forWindow(size: CGSize, viewer: Int?, fallback: Self) -> Self {
        guard let viewer, workspaceFormats.indices.contains(viewer), size.width.isFinite, size.height.isFinite,
            size.width > 0, size.height > size.width else { return fallback }
        let preset = workspaceFormats[viewer]
        return preset.height > preset.width ? preset : fallback
    }
    public static let allCases = [hd, uhd]
    public var rawValue: String {
        self == .hd ? "1080p" : self == .uhd ? "4K" : width < height ? "Portrait" : "Native"
    }
    public var dimensions: String { "\(width) × \(height)" }
    var bitrate: Int { self == .hd ? 14_000_000 : 40_000_000 }

    static func format(width: Int, height: Int) -> Self? {
        if let known = workspaceFormats.first(where: { $0.width == width && $0.height == height }) { return known }
        guard (1920...3840).contains(width), (1080...2160).contains(height),
            width.isMultiple(of: 2), height.isMultiple(of: 2),
            width * 4 >= height * 5, width <= height * 3
        else { return nil }
        return Self(width, height)
    }

    /// Avoid resizing glyphs twice. If the saved display is smaller than HD,
    /// oversized, rotated or has a different logical aspect, retain the preset.
    public static func bestLocal(width: Int, height: Int, logical: CGSize) -> Self {
        guard let size = format(width: width, height: height),
            logical.width > 0, logical.height > 0,
            abs(CGFloat(width) - logical.width * CGFloat(height) / logical.height) < 1
        else { return .uhd }
        return size
    }
}

// Each access unit carries its own H.264 configuration and a 1/60 second
// block of 48 kHz mono signed little-endian PCM. All header fields are BE.
struct Packet: Sendable {
    static let maximum = 4 * 1024 * 1024
    static let audioBytes = 1600
    static let silence = Data(count: audioBytes)
    var id: UInt64
    let stamp: UInt64
    let key: Bool
    let sps, pps, video, audio: Data

    var display = false
    var quality: StreamQuality = .hd

    var payloadSize: Int { 32 + sps.count + pps.count + video.count + audio.count }

    // V1 includes fixed PCM for the synthetic feed. A real screen has a
    // separate audio channel. V2 represents the identical silent field implicitly.
    func framed(compactDesktop: Bool = false) throws -> Data {
        guard sps.count <= 1024, pps.count <= 1024, video.count < Self.maximum,
            audio.count == Self.audioBytes
        else { throw Failure.invalid("Invalid payload size") }
        var d = Data()
        let compact = compactDesktop && display && audio == Self.silence
        let size = payloadSize - (compact ? Self.audioBytes : 0)
        try Self.validate(size, compactDesktop: compact)
        d.reserveCapacity(size + 4)
        d.put(UInt32(size))
        d.put(UInt16(0x485A))
        d.append(compact ? 2 : 1)
        d.append((key ? 1 : 0) | (display ? 2 : 0))
        d.put(id)
        d.put(stamp)
        d.put(UInt16(quality.width))
        d.put(UInt16(quality.height))
        d.put(UInt16(sps.count))
        d.put(UInt16(pps.count))
        d.put(UInt32(video.count))
        for section in [sps, pps, video] { d.append(section) }
        if !compact { d.append(audio) }
        return d
    }

    static func validate(_ length: Int, compactDesktop: Bool = false) throws {
        let minimum = 32 + (compactDesktop ? 0 : audioBytes)
        guard (minimum...maximum).contains(length) else { throw Failure.invalid("Frame outside limits") }
    }

    static func parse(_ d: Data, compactDesktop: Bool = false) throws -> Self {
        try validate(d.count, compactDesktop: compactDesktop)
        let version = d[d.startIndex + 2]
        let compact = version == 2 && compactDesktop && d[d.startIndex + 3] & 2 != 0
        let tail = compact ? 0 : audioBytes
        guard try d.read(0) == UInt16(0x485A), version == 1 || compact, d[d.startIndex + 3] <= 3,
            let quality = try StreamQuality.format(
                width: Int(d.read(20) as UInt16), height: Int(d.read(22) as UInt16))
        else {
            throw Failure.invalid("Unsupported format")
        }
        let a = Int(try d.read(24) as UInt16)
        let b = Int(try d.read(26) as UInt16)
        let n = Int(try d.read(28) as UInt32)
        guard (1...1024).contains(a), (1...1024).contains(b), n > 4,
            32 + a + b + n + tail == d.count
        else { throw Failure.invalid("Inconsistent lengths") }
        var i = d.startIndex + 32
        func take(_ count: Int) -> Data {
            defer { i += count }
            return d.subdata(in: i..<i + count)
        }
        return try Self(
            id: d.read(4), stamp: d.read(12), key: d[d.startIndex + 3] & 1 == 1,
            sps: take(a), pps: take(b), video: take(n), audio: compact ? silence : take(audioBytes),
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
