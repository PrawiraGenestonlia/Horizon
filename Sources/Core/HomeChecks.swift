import Foundation

/// Aggregate sharing remains independent from optional named check updates.
public struct CheckCounts: Codable, Equatable, Sendable {
    public let apps, running, services, responding, pending: Int
    public init(apps: Int, running: Int, services: Int, responding: Int, pending: Int) {
        self.apps = apps
        self.running = running
        self.services = services
        self.responding = responding
        self.pending = pending
    }
    public var total: Int { apps + services }
    public var available: Int { running + responding }
    public var failed: Int { total - available - pending }
    public var valid: Bool {
        guard (0...12).contains(apps), (0...12).contains(services), (1...12).contains(total),
            (0...apps).contains(running), (0...services).contains(responding)
        else { return false }
        return (0...(total - available)).contains(pending)
    }
}

/// Only an approved display label can travel. Never send an underlying check target.
public struct SharedCheck: Codable, Equatable, Sendable, Identifiable {
    public enum Kind: String, Codable, Sendable { case app, service, model, drive, container, file }
    public enum State: String, Codable, Sendable { case checking, available, missing }
    public let label: String
    public var id: String { label }
    public let kind: Kind
    public let state: State
    public let lastGood: Date?

    public static func accepts(_ label: String) -> Bool {
        (1...32).contains(label.count) && label.utf8.count <= 96
            && label == label.trimmingCharacters(in: .whitespacesAndNewlines)
            && label.unicodeScalars.contains(where: CharacterSet.letters.contains)
            && label.unicodeScalars.allSatisfy {
                CharacterSet.alphanumerics.contains($0) || " -_".unicodeScalars.contains($0)
            }
    }
    var valid: Bool {
        Self.accepts(label) && (lastGood.map { (0...4_102_444_800).contains($0.timeIntervalSince1970) } ?? true)
    }
    public var condition: String {
        if state == .checking { return "Waiting for a fresh check" }
        let up = state == .available
        switch kind {
        case .app: return up ? "App open" : "App closed. Reopen it on the Mac."
        case .service: return up ? "Service responding" : "No reply. Check that the service is running."
        case .model: return up ? "Model catalog responding" : "Check the model server on your Mac."
        case .drive: return up ? "Drive mounted" : "Check the drive connection in Finder."
        case .container: return up ? "Container running" : "Check the container in Docker."
        case .file: return up ? "Recent file found" : "No recent readable file. Review the job on the Mac."
        }
    }
}

#if os(macOS)
    import Darwin

    public enum CheckTarget: Hashable, Codable, Sendable {
        case app(String)
        case service(UInt16)
        case modelServer(UInt16)
        case drive(UUID)
        case container(String)
        case completionFile(String, Int)

        public static func validContainer(_ id: String) -> Bool {
            id.utf8.count == 64 && id.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
        }
        public static func recentCompletion(_ date: Date, hours: Int, now: Date) -> Bool {
            [24, 48, 168].contains(hours) && (0...Double(hours) * 3600).contains(now.timeIntervalSince(date))
        }

        @concurrent public static func checkCompletion(_ path: String, hours: Int) async -> Bool? {
            let file = URL(fileURLWithPath: path)
            guard file.resolvingSymlinksInPath().path == file.standardizedFileURL.path else { return false }
            guard
                let details = try? file.resourceValues(forKeys: [
                    .isRegularFileKey, .volumeIsLocalKey, .contentModificationDateKey,
                ]),
                details.isRegularFile == true, details.volumeIsLocal == true,
                let date = details.contentModificationDate
            else { return false }
            return recentCompletion(date, hours: hours, now: .now)
        }

        public static func port(_ text: String) -> UInt16? {
            let input = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard (1...5).contains(input.utf8.count), input.utf8.allSatisfy({ (48...57).contains($0) }),
                let value = UInt16(input), value != 0
            else { return nil }
            return value
        }

        var valid: Bool {
            switch self {
            case .app(let id): return (1...255).contains(id.utf8.count) && !id.contains("/")
            case .service(let port): return port != 0
            case .modelServer(let port): return port == 11434 || port == 1234
            case .drive: return true
            case .container(let id): return Self.validContainer(id)
            case .completionFile(let path, let hours):
                return path.hasPrefix("/") && !path.contains("\0") && path.utf8.count <= 1024
                    && [24, 48, 168].contains(hours)
            }
        }
    }

    public struct HomeCheck: Identifiable, Sendable, Equatable {
        public enum State: Equatable, Sendable {
            case checking, available, missing
        }

        private struct Saved: Codable {
            let id: UUID
            let name: String
            let target: CheckTarget
        }

        public static let limit = 12
        public static let storageKey = "savedHomeChecks"

        public var isApp: Bool {
            if case .app = target { return true }
            return false
        }

        /// Use the display name only, never a bundle identifier or a check target.
        /// Keep the existing wire format, even for long or punctuated app names.
        func appLabel(reserving used: [String]) -> String {
            let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
            let words = name.precomposedStringWithCanonicalMapping.components(separatedBy: allowed.inverted)
            let clean = words.filter { !$0.isEmpty }.joined(separator: " ")
            var index = 1
            while true {
                let suffix = index == 1 ? "" : " \(index)"
                var base = String(clean.prefix(32 - suffix.count))
                while base.utf8.count + suffix.utf8.count > 96 { base.removeLast() }
                base = base.trimmingCharacters(in: .whitespaces)
                let candidate = (SharedCheck.accepts(base) ? base : "App") + suffix
                if !used.contains(where: { $0.caseInsensitiveCompare(candidate) == .orderedSame }) {
                    return candidate
                }
                index += 1
            }
        }

        public let id: UUID
        public let name: String
        public let target: CheckTarget
        public private(set) var changed: Date?
        public private(set) var sampled: Date?
        public private(set) var lastGood: Date?
        public func summary(label: String, at date: Date) -> SharedCheck? {
            guard SharedCheck.accepts(label) else { return nil }
            let kind: SharedCheck.Kind =
                switch target {
                case .app: .app
                case .modelServer: .model
                case .service: .service
                case .drive: .drive
                case .container: .container
                case .completionFile: .file
                }
            let state: SharedCheck.State =
                switch current(at: date) {
                case .checking: .checking
                case .available: .available
                case .missing: .missing
                }
            return SharedCheck(label: label, kind: kind, state: state, lastGood: lastGood)
        }
        public private(set) var state = State.checking
        private var firstMiss: Date?

        public init?(id: UUID = UUID(), name: String, target: CheckTarget) {
            let name = DeskRow.clean(name, 80)
            guard !name.isEmpty, target.valid else { return nil }
            self.id = id
            self.name = name
            self.target = target
        }

        /// A missed sample is not proof of an outage. Never infer continuity across sleep.
        public func current(at now: Date) -> State {
            guard let sampled, (0...40).contains(now.timeIntervalSince(sampled)) else { return .checking }
            return state
        }

        public enum Event: Sendable, Equatable { case unavailable, recovered }

        @discardableResult
        public mutating func record(available: Bool?, at now: Date) -> Event? {
            let continuous = sampled.map { (0...40).contains(now.timeIntervalSince($0)) } ?? false
            if !continuous || available == nil {
                firstMiss = nil
                state = .checking
                changed = nil
            }
            sampled = now
            guard let available else { return nil }
            if available {
                lastGood = now
                firstMiss = nil
                let recovered = state == .missing
                if state != .available { changed = now }
                state = .available
                return recovered ? .recovered : nil
            }
            guard state != .missing else { return nil }
            if let firstMiss, now.timeIntervalSince(firstMiss) >= 10 {
                state = .missing
                changed = firstMiss
                return .unavailable
            }
            if firstMiss == nil { firstMiss = now }
            state = .checking
            changed = nil
            return nil
        }

        public static func archive(_ items: [Self]) throws -> Data {
            try JSONEncoder().encode(
                items.prefix(limit).map { Saved(id: $0.id, name: $0.name, target: $0.target) })
        }
        public static func restore(_ data: Data?) -> [Self] {
            guard let data, data.count <= 32_768, let items = try? JSONDecoder().decode([Saved].self, from: data)
            else { return [] }
            var ids = Set<UUID>()
            var targets = Set<CheckTarget>()
            return items.prefix(limit).compactMap {
                guard ids.insert($0.id).inserted, targets.insert($0.target).inserted else { return nil }
                return Self(id: $0.id, name: $0.name, target: $0.target)
            }
        }
        public static func counts(_ items: [Self], share: Bool, now: Date) -> CheckCounts? {
            guard share else { return nil }
            var apps = 0
            var running = 0
            var services = 0
            var responding = 0
            var pending = 0
            for item in items {
                let state = item.current(at: now)
                switch item.target {
                case .app:
                    apps += 1
                    if state == .available { running += 1 }
                case .service, .modelServer:
                    services += 1
                    if state == .available { responding += 1 }
                case .drive, .completionFile, .container: continue
                }
                if state == .checking { pending += 1 }
            }
            let value = CheckCounts(
                apps: apps, running: running, services: services, responding: responding, pending: pending)
            return value.valid ? value : nil
        }
    }

    /// Generic checks only connect. A separate opt-in model check uses one fixed
    /// read-only request on loopback. No hostname lookup, redirects, credentials or cookies.
    public enum LocalServiceCheck {
        public static func acceptsConnection(port: UInt16) async -> Bool? {
            guard port != 0 else { return nil }
            return await withCheckedContinuation { continuation in
                DispatchQueue.global(qos: .utility).async {
                    continuation.resume(returning: probe(port: port))
                }
            }
        }

        @concurrent public static func modelServer(port: UInt16) async -> Bool? {
            guard port == 11434 || port == 1234 else { return nil }
            return probe(port: port, models: true)
        }
        static func modelResponse(_ response: Data) -> Bool {
            guard response.count <= 64 * 1024,
                let split = response.range(of: Data("\r\n\r\n".utf8)), split.lowerBound <= 8192,
                let header = String(data: response[..<split.lowerBound], encoding: .utf8)
            else { return false }
            let lines = header.components(separatedBy: "\r\n")
            let status = lines[0].split(separator: " ")
            guard status.count >= 2, ["HTTP/1.0", "HTTP/1.1"].contains(status[0]), status[1] == "200" else {
                return false
            }
            let body = response[split.upperBound...]
            var json = false
            for line in lines.dropFirst() {
                guard let colon = line.firstIndex(of: ":") else { return false }
                let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces).lowercased()
                switch line[..<colon].lowercased() {
                case "content-type": json = value.split(separator: ";").first == "application/json"
                case "content-length": guard Int(value) == body.count else { return false }
                case "transfer-encoding", "content-encoding", "location": return false
                default: continue
                }
            }
            struct Catalog: Decodable {
                struct Model: Decodable { let id: String }
                let data: [Model]
            }
            guard json, let catalog = try? JSONDecoder().decode(Catalog.self, from: body) else { return false }
            return catalog.data.allSatisfy { !$0.id.isEmpty }
        }

        private static func catalog(fd: Int32, port: UInt16) -> Bool {
            var enabled: Int32 = 1
            guard setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &enabled, socklen_t(MemoryLayout<Int32>.size)) == 0
            else { return false }
            let request = Data(
                "GET /v1/models HTTP/1.0\r\nHost: 127.0.0.1:\(port)\r\nConnection: close\r\nAccept: application/json\r\n\r\n"
                    .utf8)
            let sent = request.withUnsafeBytes { Darwin.send(fd, $0.baseAddress, $0.count, 0) }
            guard sent == request.count else { return false }
            let deadline = ContinuousClock.now.advanced(by: .seconds(1))
            var response = Data()
            var bytes = [UInt8](repeating: 0, count: 4096)
            while response.count <= 65536 && ContinuousClock.now < deadline {
                var item = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
                let ready = Darwin.poll(&item, 1, 100)
                if ready == 0 { continue }
                guard ready > 0 else { return false }
                let n = bytes.withUnsafeMutableBytes { Darwin.recv(fd, $0.baseAddress, $0.count, 0) }
                if n == 0 { return modelResponse(response) }
                guard n > 0 else { return false }
                response.append(contentsOf: bytes.prefix(n))
            }
            return false
        }
        private static func probe(port: UInt16, models: Bool = false) -> Bool? {
            let fd = socket(AF_INET, SOCK_STREAM, IPPROTO_TCP)
            guard fd >= 0 else { return nil }
            defer { Darwin.close(fd) }
            guard fcntl(fd, F_SETFL, O_NONBLOCK) == 0 else { return nil }
            var address = sockaddr_in()
            address.sin_family = sa_family_t(AF_INET)
            address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
            address.sin_addr.s_addr = INADDR_LOOPBACK.bigEndian
            address.sin_port = port.bigEndian
            let result = withUnsafePointer(to: &address) { ptr in
                ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    Darwin.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
                }
            }
            if result == 0 { return !models || catalog(fd: fd, port: port) }
            guard errno == EINPROGRESS else { return errno == ECONNREFUSED ? false : nil }
            var item = pollfd(fd: fd, events: Int16(POLLOUT), revents: 0)
            let ready = Darwin.poll(&item, 1, 500)
            guard ready > 0 else { return ready == 0 ? false : nil }
            var code: Int32 = 0
            var size = socklen_t(MemoryLayout.size(ofValue: code))
            guard getsockopt(fd, SOL_SOCKET, SO_ERROR, &code, &size) == 0 else { return nil }
            if code == 0 { return !models || catalog(fd: fd, port: port) }
            return code == ECONNREFUSED || code == ETIMEDOUT ? false : nil
        }
    }
#endif
