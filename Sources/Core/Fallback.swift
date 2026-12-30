import CryptoKit
import Foundation
import Network
import os

/// Local estimate based on both directions of the encrypted connection.
/// The service enforces its own wall clock, frame count and traffic budget.
public struct FallbackUsage: Equatable, Sendable {
    public static let bytes = 512 * 1024 * 1024
    public static let messages = 240_000
    public static let seconds = 1800
    var began = ContinuousClock.now
    var transferred = 0
    var packets = 0
    mutating func record(_ count: Int) {
        transferred += count
        packets += 1
    }
    public var remainingMiB: Int { max(0, Self.bytes - transferred) / (1024 * 1024) }
    public func remainingSeconds(at now: ContinuousClock.Instant = .now) -> Int {
        max(0, Self.seconds - max(0, Int(began.duration(to: now).components.seconds)))
    }
    public var messagePercent: Int { max(0, Self.messages - packets) * 100 / Self.messages }

    // Budget for the legacy per-frame PCM only when it will be sent. Live Mac audio travels separately as base64 PCM.
    // Reclaim spare capacity after quiet periods, within the old 5 Mbps cap.
    static let fps = 30
    func videoKilobits(sound: Bool, compactDesktop: Bool = false, at now: ContinuousClock.Instant = .now) -> Int {
        let seconds = max(1, remainingSeconds(at: now))
        let available = max(0, Self.bytes - transferred) * 8 / seconds / 1000
        let overhead = (compactDesktop ? 0 : Self.fps * Packet.audioBytes * 8 / 1000) + 180
        let audio = sound ? 1080 : 0
        return min(5000, max(500, (available - overhead - audio) / 100 * 100))
    }

    public func estimatedSeconds(at now: ContinuousClock.Instant = .now) -> Int {
        let left = remainingSeconds(at: now)
        let elapsed = Self.seconds - left
        if transferred >= Self.bytes || packets >= Self.messages { return 0 }
        guard elapsed >= 15 else { return left }
        let data = (Self.bytes - transferred) * elapsed / max(1, transferred)
        let count = (Self.messages - packets) * elapsed / max(1, packets)
        return min(left, data, count)
    }

    public func nearLimit(at now: ContinuousClock.Instant = .now) -> Bool {
        remainingMiB <= 100 || messagePercent <= 15 || estimatedSeconds(at: now) <= 180
    }
    public var likelyExhausted: Bool { remainingMiB < 2 || remainingSeconds() < 3 || messagePercent == 0 }
}

// Each fallback WebSocket message counts toward the same allowance. Combine
// short PCM blocks for up to 40 ms without crossing a mute or grant change.
struct FallbackAudio {
    static let limit = 3840
    private var pending = Data()
    private(set) var generation: UInt64 = 0
    var empty: Bool { pending.isEmpty }
    mutating func append(_ samples: Data) -> Data? {
        pending.append(samples)
        guard pending.count >= Self.limit else { return nil }
        let packet = Data(pending.prefix(Self.limit))
        pending.removeFirst(Self.limit)
        if pending.isEmpty { generation &+= 1 }
        return packet
    }
    mutating func take() -> Data {
        defer {
            pending = Data()
            generation &+= 1
        }
        return pending
    }
}

/// A direct-first, paired fallback. The Worker can only join two outbound
/// connections. Both sides still run the normal pinned TLS and session checks.
public struct FallbackOffer: Sendable {
    let room: Data
    let offer: Data
    let service: URL
    let host: Bool
    let credential: SymmetricKey
    let fixture: Bool
    let signingKey: P256.Signing.PrivateKey?
    let created = ContinuousClock.now

    public static var enabled: Bool {
        isEnabled(in: .standard)
    }

    static func isEnabled(in defaults: UserDefaults) -> Bool {
        // Only an unset preference inherits the default. Never override a prior opt-out.
        defaults.object(forKey: "allowEncryptedFallback") == nil
            || defaults.bool(forKey: "allowEncryptedFallback")
    }

    struct Registration: Decodable {
        let fingerprint: Data
        let until: Int
        let alert: Bool
        func allowsAlerts(at now: Date) -> Bool { alert && Double(until) > now.timeIntervalSince1970 }
    }

    public enum Enrollment: Equatable {
        case none, legacy, active, expired, invalid
        public var available: Bool { self == .legacy || self == .active }
        public var issue: String? {
            switch self {
            case .none: "This Mac isn’t registered for fallback."
            case .expired: "This Mac’s registration expired. Renew it to use fallback and phone alerts."
            case .invalid: "This Mac’s registration needs repair. Check the setup on the Mac."
            case .active, .legacy: nil
            }
        }
    }

    struct HostCredential {
        var state: Enrollment = .none
        var signer: P256.Signing.PrivateKey?
        var alerts = false
        var account: String?
        #if os(macOS)
            // Only a missing marker permits the original personal registration.
            // Malformed, mismatched or expired enrollments must never fall back
            // to another kind of authority, even if a legacy key still exists.
            static func load(_ directory: URL, now: Date) -> Self {
                do {
                    guard let bytes = try read(directory.appending(path: ".env"), secret: true) else { return Self() }
                    let prefix = Data("BRIDGE_SIGNING_KEY=".utf8)
                    guard bytes.starts(with: prefix), let raw = Data(base64Encoded: Data(bytes.dropFirst(prefix.count)))
                    else { return Self(state: .invalid) }
                    let key = try P256.Signing.PrivateKey(rawRepresentation: raw)
                    guard let record = try read(directory.appending(path: "registration"), secret: false)
                    else { return Self(state: .legacy, signer: key) }
                    let approval = try JSONDecoder().decode(Registration.self, from: record)
                    guard approval.fingerprint == Data(SHA256.hash(data: key.publicKey.x963Representation)) else {
                        return Self(state: .invalid)
                    }
                    guard Double(approval.until) > now.timeIntervalSince1970 else { return Self(state: .expired) }
                    return Self(state: .active, signer: key, alerts: approval.allowsAlerts(at: now))
                } catch { return Self(state: .invalid) }
            }

            private static func read(_ url: URL, secret: Bool) throws -> Data? {
                let fd = open(url.path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK)
                guard fd >= 0 else {
                    if errno == ENOENT { return nil }
                    throw DirectError.invalid
                }
                let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
                defer { try? handle.close() }
                var info = stat()
                guard fstat(fd, &info) == 0, info.st_uid == getuid(), info.st_mode & S_IFMT == S_IFREG,
                    info.st_mode & (secret ? 0o077 : 0o022) == 0, info.st_nlink == 1, (1...1024).contains(info.st_size),
                    let data = try handle.read(upToCount: 1025), data.count == info.st_size else {
                    throw DirectError.invalid
                }
                return data
            }
        #endif
    }

    private static var credential: HostCredential {
        #if os(macOS)
            StoreHosting.credential ?? HostCredential.load(
                URL.applicationSupportDirectory.appending(path: "Horizon/Connection"), now: Date())
        #else
            HostCredential()
        #endif
    }
    public static var enrollment: Enrollment { credential.state }
    static var serviceKey: P256.Signing.PrivateKey? {
        let current = credential
        return current.state.available ? current.signer : nil
    }
    static var alertKey: P256.Signing.PrivateKey? {
        let current = credential
        return current.alerts ? current.signer : nil
    }
    static var taskAlertsEnabled: Bool { credential.alerts }
    public static var canHost: Bool { enrollment.available }

    static func attachRegistration(to request: inout URLRequest, signer: P256.Signing.PrivateKey) throws {
        let current = credential
        guard current.signer?.publicKey.x963Representation == signer.publicKey.x963Representation else {
            throw DirectError.unavailable
        }
        if let account = current.account {
            guard request.url?.host == "horizon.x-dream.tech",
                request.url?.path == "/alert" ? current.alerts : current.state.available
            else { throw DirectError.unavailable }
            request.setValue(account, forHTTPHeaderField: "X-HZ-Account")
        }
        if current.state == .active || current.account != nil {
            request.setValue(signer.publicKey.x963Representation.base64EncodedString(),
                             forHTTPHeaderField: "X-HZ-Registration")
        }
    }

    func request() throws -> URLRequest {
        guard service.scheme == "wss" || (fixture && service.scheme == "ws" && service.host == "127.0.0.1"),
            room.count == 32, offer.count == 64
        else { throw DirectError.invalid }
        var request = URLRequest(url: service, timeoutInterval: 25)
        let name = room.base64EncodedString()
        let challenge = offer.base64EncodedString()
        request.setValue(name, forHTTPHeaderField: "X-HZ-Room")
        request.setValue(challenge, forHTTPHeaderField: "X-HZ-Offer")
        request.setValue(host ? "host" : "viewer", forHTTPHeaderField: "X-HZ-Side")
        if host {
            guard let signingKey else { throw DirectError.invalid }
            if !fixture { try Self.attachRegistration(to: &request, signer: signingKey) }
            let bytes = Data(("Horizon/bridge/1/" + name + "/" + challenge).utf8)
            request.setValue(
                try signingKey.signature(for: bytes).rawRepresentation.base64EncodedString(),
                forHTTPHeaderField: "X-HZ-Host")
        }
        return request
    }
}

/// Only the owner queue touches the listener and its two connections. The
/// localhost endpoint carries TLS, never plaintext. Read the next chunk
/// only after the previous write completes, with at most one per direction/lane.
final class FallbackBridge: @unchecked Sendable {
    /// The service closes an unanswered invitation at 22 seconds. A Mac
    /// coming back online may have missed that one wake-up. A new viewer
    /// can also arrive while its previous socket still owns this room.
    enum End: Sendable, Equatable {
        case unanswered, occupied, denied, limited, failed, joined

        init(joined: Bool, normalClose: Bool, age: Duration, httpStatus: Int? = nil) {
            if joined { self = .joined }
            else if httpStatus == 409 { self = .occupied }
            else if httpStatus == 401 || httpStatus == 403 { self = .denied }
            else if httpStatus == 429 || httpStatus == 503 { self = .limited }
            else if normalClose && age >= .seconds(20) && (httpStatus == nil || httpStatus == 101) {
                self = .unanswered
            } else { self = .failed }
        }

        func canReinvite(host: Bool, alreadyRetried: Bool, hasPeer: Bool) -> Bool {
            (self == .unanswered || self == .occupied) && !host && !alreadyRetried && !hasPeer
        }
    }
    private var openedAt: ContinuousClock.Instant?
    private let queue: DispatchQueue
    private let server: NWListener
    private let carrier: URLSessionWebSocketTask
    private let usage: OSAllocatedUnfairLock<FallbackUsage?>
    private let host: Bool
    private let opened: @Sendable (NWEndpoint) -> Void
    private let accept: @Sendable (NWConnection, Bool) -> Void
    private let failure: @Sendable (End) -> Void
    private var streams: [NWConnection] = []
    private var count = 0
    private var running = false
    private var ready = false
    private var closed = false
    private var started = false
    private var endpoint: NWEndpoint?
    init(
        usage: OSAllocatedUnfairLock<FallbackUsage?>, offer: FallbackOffer, identity: DeviceIdentity, peer: String,
        queue: DispatchQueue,
        opened: @escaping @Sendable (NWEndpoint) -> Void,
        accept: @escaping @Sendable (NWConnection, Bool) -> Void,
        failure: @escaping @Sendable (End) -> Void
    ) throws {
        self.usage = usage
        host = offer.host
        self.queue = queue
        self.opened = opened
        self.accept = accept
        self.failure = failure
        let tls = try identity.parameters(peer: peer, queue: queue)
        let parameters = host ? NWParameters.tcp : tls
        parameters.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: .any)
        parameters.requiredInterfaceType = .loopback
        parameters.acceptLocalOnly = true
        server = try NWListener(using: parameters)
        carrier = InternetDiscovery.bridgeClient.webSocketTask(with: try offer.request())
        carrier.maximumMessageSize = 65537
    }

    func start() {
        server.stateUpdateHandler = { [weak self] state in
            guard let self, !self.closed else { return }
            switch state {
            case .ready:
                guard !self.started, let port = self.server.port else { return }
                self.started = true
                self.endpoint = .hostPort(host: .ipv4(.loopback), port: port)
                self.openedAt = .now
                self.carrier.resume()
                self.readRemote()
            case .failed: self.fail()
            default: break
            }
        }
        server.newConnectionHandler = { [weak self] connection in
            guard let self, !self.closed, self.ready, self.count < 2,
                case .hostPort(.ipv4(let ip), _) = connection.endpoint, ip.isLoopback
            else {
                connection.cancel()
                return
            }
            let lane = self.count
            self.count += 1
            if self.host {
                self.attach(connection, lane: lane)
            } else {
                guard self.streams.count > lane else {
                    connection.cancel()
                    self.fail()
                    return
                }
                self.accept(connection, lane == 1)
            }
        }
        server.start(queue: queue)
        queue.asyncAfter(deadline: .now() + 25) { [weak self] in
            if let self, !self.ready { self.fail() }
        }
    }
    private func attach(_ connection: NWConnection, lane: Int) {
        guard streams.count == lane, lane < 2 else {
            connection.cancel()
            fail()
            return
        }
        streams.append(connection)
        connection.start(queue: queue)
        readLocal(connection, lane: lane)
    }
    // A lane byte prefixes every chunk. Leave headroom below 64 KiB even
    // for a full read during a keyframe. Older senders can still use 65,537.
    static let payloadLimit = 60 * 1024

    private func readLocal(_ connection: NWConnection, lane: Int) {
        guard !closed else { return }
        connection.receive(minimumIncompleteLength: 1, maximumLength: Self.payloadLimit) {
            [weak self] data, _, _, error in
            guard let self, !self.closed else { return }
            guard error == nil, let data, !data.isEmpty else {
                self.fail()
                return
            }
            self.usage.withLock { $0?.record(data.count + 1) }
            self.carrier.send(.data(Data([UInt8(lane)]) + data)) { [weak self] error in
                guard let self else { return }
                self.queue.async {
                    if error != nil { self.fail() } else { self.readLocal(connection, lane: lane) }
                }
            }
        }
    }

    private func readRemote() {
        guard !closed, !running else { return }
        running = true
        carrier.receive { [weak self] result in
            guard let self else { return }
            self.queue.async { [self] in
                self.running = false
                guard !self.closed else { return }
                guard case .success(.data(let packet)) = result, let endpoint = self.endpoint else {
                    self.fail()
                    return
                }
                if !self.ready {
                    guard packet == Data([2]) else {
                        self.fail()
                        return
                    }
                    self.usage.withLock { $0 = FallbackUsage() }
                    self.ready = true
                    if self.host { self.opened(endpoint) }
                    self.readRemote()
                    return
                }
                guard (2...65537).contains(packet.count), packet[0] < 2 else {
                    self.fail()
                    return
                }
                self.usage.withLock { $0?.record(packet.count) }
                let lane = Int(packet[0])
                if !self.host, self.streams.count == lane {
                    let params = NWParameters.tcp
                    params.requiredInterfaceType = .loopback
                    self.attach(NWConnection(to: endpoint, using: params), lane: lane)
                }
                guard lane < self.streams.count else {
                    self.fail()
                    return
                }
                self.streams[lane].send(
                    content: Data(packet.dropFirst()),
                    completion: .contentProcessed { [weak self] error in
                        if error != nil { self?.fail() } else { self?.readRemote() }
                    })
            }
        }
    }
    private func fail() {
        guard !closed else { return }
        let outcome = End(
            joined: ready, normalClose: carrier.closeCode == .normalClosure,
            age: openedAt.map { $0.duration(to: .now) } ?? .zero,
            httpStatus: (carrier.response as? HTTPURLResponse)?.statusCode)
        stop()
        failure(outcome)
    }
    func stop() {
        guard !closed else { return }
        closed = true
        server.cancel()
        carrier.cancel(with: .goingAway, reason: nil)
        for stream in streams { stream.cancel() }
        streams.removeAll()
    }
    deinit {
        server.cancel()
        carrier.cancel(with: .goingAway, reason: nil)
        for stream in streams { stream.cancel() }
    }
}
