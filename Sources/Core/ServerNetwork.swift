#if os(macOS)
    import Darwin
    import Foundation
    import Network
    import os

    struct ByteCounters: Sendable {
        var upload, download: UInt64
        func rates(since earlier: Self, seconds: Double) -> (up: Int, down: Int)? {
            guard (0.25...15).contains(seconds), upload >= earlier.upload, download >= earlier.download else {
                return nil
            }
            let up = Double(upload - earlier.upload) / seconds
            let down = Double(download - earlier.download) / seconds
            guard up <= 100_000_000_000, down <= 100_000_000_000 else { return nil }
            return (Int(up), Int(down))
        }
    }

    public struct AppTraffic: Identifiable, Sendable {
        public let id: String
        public let name: String
        public let up, down: Int
    }

    public enum ServerNetwork {
        // In-memory hint from the existing setup path. Never initiate discovery for the monitor.
        private static let observation = OSAllocatedUnfairLock<(String, ContinuousClock.Instant)?>(
            initialState: nil)
        static func observed(_ endpoints: Candidates) {
            var addresses = [String]()
            if let v4 = endpoints.v4, v4.isPublicIP {
                var bytes = Data()
                bytes.put(v4.ip)
                if let ip = IPv4Address(bytes) { addresses.append(ip.debugDescription) }
            }
            if let v6 = endpoints.v6, v6.isPublicIP { addresses.append(v6.ip.debugDescription) }
            if !addresses.isEmpty {
                let result = addresses.joined(separator: "\n")
                observation.withLock { $0 = (result, .now) }
            }
        }
        public static var recentPublicAddress: String? {
            observation.withLock { current in
                guard let (value, when) = current, when.duration(to: .now) < .seconds(120) else {
                    current = nil
                    return nil
                }
                return value
            }
        }
        public static func localAddresses() -> [String] {
            var list: UnsafeMutablePointer<ifaddrs>?
            guard getifaddrs(&list) == 0, let head = list else { return [] }
            defer { freeifaddrs(head) }
            var values = Set<String>()
            for node in sequence(first: head, next: { $0.pointee.ifa_next }) {
                let entry = node.pointee
                guard let addr = entry.ifa_addr, entry.ifa_flags & UInt32(IFF_UP) != 0,
                    String(cString: entry.ifa_name).hasPrefix("en"),
                    [AF_INET, AF_INET6].contains(Int32(addr.pointee.sa_family))
                else { continue }
                var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                guard
                    getnameinfo(
                        addr, socklen_t(addr.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST)
                        == 0
                else { continue }
                let ip = String(decoding: host.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
                if !ip.hasPrefix("fe80:") && !ip.hasPrefix("169.254.") { values.insert(ip) }
            }
            return values.sorted()
        }

        // Kernel 64-bit link counters, one sample per physical Wi-Fi/Ethernet interface.
        // Exclude tunnels, bridges and loopback to avoid counting the same bytes twice.
        static func counters() -> [UInt16: ByteCounters] {
            var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0]
            var count = 0
            guard sysctl(&mib, 6, nil, &count, nil, 0) == 0, (1...4_194_304).contains(count) else { return [:] }
            var bytes = Data(count: count)
            let result = bytes.withUnsafeMutableBytes { sysctl(&mib, 6, $0.baseAddress, &count, nil, 0) }
            guard result == 0, count <= bytes.count else { return [:] }
            return bytes.withUnsafeBytes { raw in
                var index = 0
                var values = [UInt16: ByteCounters]()
                while index + 4 <= count {
                    let size = Int(raw.loadUnaligned(fromByteOffset: index, as: UInt16.self))
                    guard size >= 4, index + size <= count else { break }
                    defer { index += size }
                    guard raw[index + 3] == RTM_IFINFO2, size >= MemoryLayout<if_msghdr2>.size else { continue }
                    let info = raw.loadUnaligned(fromByteOffset: index, as: if_msghdr2.self)
                    var name = [CChar](repeating: 0, count: Int(IFNAMSIZ))
                    guard info.ifm_flags & IFF_UP != 0, if_indextoname(UInt32(info.ifm_index), &name) != nil,
                        name[0] == 101 && name[1] == 110
                    else { continue }
                    values[info.ifm_index] = ByteCounters(
                        upload: info.ifm_data.ifi_obytes, download: info.ifm_data.ifi_ibytes)
                }
                return values
            }
        }
    }

    // Only instantiated while the Mac user has revealed per-process totals.
    // Per-process mode never asks for connections, destinations or packet data.
    public actor ProcessTraffic {
        private var previous = [String: ByteCounters]()
        private var time = ContinuousClock.now
        public init() {}

        static func parse(_ text: String) -> [String: ByteCounters] {
            var values = [String: ByteCounters]()
            for line in text.split(whereSeparator: \.isNewline) {
                let columns = line.split(separator: ",", omittingEmptySubsequences: false)
                guard columns.count >= 3, let down = UInt64(columns[1]), let up = UInt64(columns[2]),
                    let dot = columns[0].lastIndex(of: "."), dot != columns[0].startIndex,
                    Int(columns[0][columns[0].index(after: dot)...]) != nil
                else { continue }
                let key = String(columns[0])
                values[key] = ByteCounters(upload: up, download: down)
            }
            return values
        }
        public func sample() -> [AppTraffic]? {
            let task = Process()
            let pipe = Pipe()
            task.executableURL = URL(fileURLWithPath: "/usr/bin/nettop")
            task.arguments = ["-P", "-L", "1", "-n", "-x", "-J", "bytes_in,bytes_out"]
            task.standardOutput = pipe
            task.standardError = FileHandle.nullDevice
            task.environment = ["LC_ALL": "C", "PATH": "/usr/bin:/bin"]
            do { try task.run() } catch { return nil }
            let timeout = DispatchWorkItem { if task.isRunning { task.terminate() } }
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 4, execute: timeout)
            defer { timeout.cancel() }
            let bytes = pipe.fileHandleForReading.readDataToEndOfFile()
            task.waitUntilExit()
            guard task.terminationStatus == 0 else { return nil }
            let values = Self.parse(String(decoding: bytes, as: UTF8.self))
            guard !values.isEmpty else { return nil }
            let now = ContinuousClock.now
            let elapsed = time.duration(to: now).secondsValue
            defer {
                previous = values
                time = now
            }
            var rows = [AppTraffic]()
            for (id, count) in values {
                guard let old = previous[id], let rate = count.rates(since: old, seconds: elapsed),
                    rate.up + rate.down > 0, let dot = id.lastIndex(of: ".")
                else { continue }
                rows.append(
                    AppTraffic(id: id, name: DeskRow.clean(String(id[..<dot]), 64), up: rate.up, down: rate.down))
            }
            return Array(rows.sorted { $0.up + $0.down > $1.up + $1.down }.prefix(8))
        }
    }

    extension Duration {
        var secondsValue: Double { Double(components.seconds) + Double(components.attoseconds) / 1e18 }
    }
#endif
