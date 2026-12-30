import CryptoKit
import Foundation
import Network
import Synchronization
import os

private final class NoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession, task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
        completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) { completionHandler(nil) }
}

struct Candidates: Sendable, Equatable {
    var v4: DirectAddress?
    var v6: NativeAddress?

    /// The Mac nominates exactly one mutually available family. Only the
    /// nominated socket may be handed to QUIC.
    func selection(for offer: Candidates) throws -> DirectProbe.Mapping {
        if let v6, offer.v6 != nil { return .v6(v6) }
        if let v4, offer.v4 != nil { return .v4(v4) }
        throw DirectError.incompatible
    }
}

/// A lookup's UDP sockets are bound to the route that produced its offer.
/// Compare usable paths only, ignoring changes to cost and signal quality.
public struct DiscoveryNetwork: Equatable, Sendable {
    let interfaces: Set<Int>
    let ipv4, ipv6: Bool

    public static func active(_ path: NWPath) -> Self? {
        guard path.status == .satisfied else { return nil }
        let interfaces = path.availableInterfaces.filter { path.usesInterfaceType($0.type) }
        return Self(interfaces: Set(interfaces.map(\.index)), ipv4: path.supportsIPv4, ipv6: path.supportsIPv6)
    }

    public struct Watch: Sendable {
        public init() {}
        private var previous: DiscoveryNetwork?
        private var started = false

        public mutating func changed(to network: DiscoveryNetwork?, includeLoss: Bool = false) -> Bool {
            defer {
                started = true
                previous = network
            }
            // Discovery needs a usable replacement route before rebinding.
            // An established session can lose its socket during the gap.
            return started && (includeLoss || network != nil) && previous != network
        }
    }
}

/// A retry after a verified reply can nominate IPv4 instead of a failed
/// native route. Before a reply we don't know what the Mac supports.
enum DirectAttempt: Sendable, Equatable {
    case initial, alternate, preferIPv4

    var ipv4Routes: [(translated: Bool, alternate: Bool)] {
        self == .initial
            ? [(false, false), (true, false), (false, true)] : [(true, true), (false, true), (false, false)]
    }

    func nativeRoutes(hasIPv4: Bool) -> [Bool] {
        if self == .preferIPv4 && hasIPv4 { return [] }
        if self != .initial { return [true, false] }
        // Don't hold up a usable IPv4 offer on an unresponsive IPv6 network.
        return hasIPv4 ? [false] : [false, true]
    }
}

private struct MappedSockets {
    var v4: DirectProbe?
    var v6: DirectProbe?
    var addresses = Candidates()

    func maintainMapping() throws {
        try Task.checkCancellation()
        try? v4?.keepMapping()
        try? v6?.keepMapping()
    }

    static func gather(ipv4: Bool, native: Bool, attempt: DirectAttempt, interface: UInt32? = nil) async throws
        -> Self
    {
        var result = Self()
        if ipv4 {
            // On a phone with both a compatibility IPv4 interface and
            // native IPv6, retry via the system-synthesized route first.
            // Use the alternate STUN service port on retry. Preserve a
            // standard-port fallback on networks that block UDP/443.
            for (translated, alternate) in attempt.ipv4Routes {
                try Task.checkCancellation()
                guard
                    let socket = try? DirectProbe(
                        translated: translated, alternate: alternate, interface: interface),
                    let mapped = try? await socket.reflected()
                else { continue }
                result.v4 = socket
                result.addresses.v4 = mapped
                break
            }
        }
        try Task.checkCancellation()
        if native {
            for alternate in attempt.nativeRoutes(hasIPv4: result.v4 != nil) {
                try Task.checkCancellation()
                guard let socket = try? DirectProbe(native: true, alternate: alternate, interface: interface),
                    let mapped = try? await socket.binding(), case .v6(let address) = mapped
                else { continue }
                result.v6 = socket
                result.addresses.v6 = address
                break
            }
        }
        try Task.checkCancellation()
        guard result.v4 != nil || result.v6 != nil else { throw DirectError.mappingUnavailable }
        #if os(macOS)
            ServerNetwork.observed(result.addresses)
        #endif
        return result
    }
    func socket(for selected: DirectProbe.Mapping) throws -> DirectProbe {
        switch selected {
        case .v4: if let v4 { return v4 }
        case .v6: if let v6 { return v6 }
        }
        throw DirectError.incompatible
    }
}

struct MeetingKey: Sendable {
    let room: Data
    private let key: SymmetricKey

    init(pair: PairSecret, time: UInt64) {
        var slot = Data("Horizon/direct/setup/v1".utf8)
        slot.put(time / 300)
        key = HKDF<SHA256>.deriveKey(
            inputKeyMaterial: pair.key, salt: slot,
            info: Data("candidates".utf8), outputByteCount: 32)
        room = Data(HMAC<SHA256>.authenticationCode(for: Data("lookup".utf8), using: key))
    }

    func fallbackRequest(at time: UInt64) -> Data {
        var body = Data()
        body.put(time)
        body.append(SymmetricKey(size: .bits256).withUnsafeBytes { Data($0.prefix(24)) })
        return body
            + Data(HMAC<SHA256>.authenticationCode(for: Data("Horizon/fallback/v1".utf8) + body, using: key))
    }

    func verifyFallback(_ data: Data, now: UInt64) throws {
        guard data.count == 64, let at: UInt64 = try? data.read(0),
            max(now, at) - min(now, at) <= 25,
            HMAC<SHA256>.isValidAuthenticationCode(
                data.suffix(32),
                authenticating: Data("Horizon/fallback/v1".utf8) + data.prefix(32), using: key)
        else { throw DirectError.invalid }
    }

    func offer(_ address: DirectAddress, at time: UInt64, answering challenge: Data? = nil) -> Data {
        offer(Candidates(v4: address), at: time, answering: challenge)
    }

    func offer(
        _ addresses: Candidates, at time: UInt64, answering challenge: Data? = nil,
        checkOnly: Bool = false
    ) -> Data {
        var value = Data()
        value.put(time)
        value.put(addresses.v4?.ip ?? 0)
        value.put(addresses.v4?.port ?? 0)
        value.append(SymmetricKey(size: .bits128).withUnsafeBytes { Data($0) })
        value.append(challenge ?? Data(count: 16))
        if let v6 = addresses.v6 {
            value.append(v6.ip.rawValue)
            value.put(v6.port)
        }
        let tag = HMAC<SHA256>.authenticationCode(
            for: Data([challenge == nil ? (checkOnly ? 5 : 1) : 2]) + value, using: key)
        value.append(contentsOf: tag)
        return value
    }

    func verify(_ value: Data, now: UInt64, answering challenge: Data? = nil) throws -> DirectAddress {
        let candidates = try verifyCandidates(value, now: now, answering: challenge)
        guard let peer = candidates.v4, candidates.v6 == nil else { throw DirectError.invalid }
        return peer
    }

    func verifyCandidates(
        _ value: Data, now: UInt64, answering challenge: Data? = nil,
        checkOnly: Bool = false
    ) throws -> Candidates {
        guard value.startIndex == 0, value.count == 78 || value.count == 96,
            HMAC<SHA256>.isValidAuthenticationCode(
                value.suffix(32),
                authenticating: Data([challenge == nil ? (checkOnly ? 5 : 1) : 2]) + value.dropLast(32), using: key
            ),
            value[30..<46] == (challenge ?? Data(count: 16))
        else { throw DirectError.invalid }
        let time: UInt64 = try value.read(0)
        guard max(now, time) - min(now, time) <= 20 else { throw DirectError.invalid }
        let peer = try DirectAddress(ip: value.read(8), port: value.read(12))
        var result = Candidates()
        if peer.ip != 0 || peer.port != 0 {
            guard peer.isPublic else { throw DirectError.invalid }
            result.v4 = peer
        }
        if value.count == 96 {
            guard let ip = IPv6Address(Data(value[46..<62])) else { throw DirectError.invalid }
            let v6 = try NativeAddress(ip: ip, port: value.read(62))
            guard v6.isPublic, challenge == nil || result.v4 == nil else { throw DirectError.invalid }
            result.v6 = v6
        }
        guard result.v4 != nil || result.v6 != nil else { throw DirectError.invalid }
        return result
    }

    /// Per-direction, per-attempt authentication keys for the return-path
    /// check. These never go on the wire. Keep legacy proof purposes separate.
    func pathKey(host: Bool, viewer: Data, answer: Data) -> SymmetricKey {
        let context = Data([host ? 6 : 7]) + viewer + answer
        return SymmetricKey(data: HMAC<SHA256>.authenticationCode(for: context, using: key))
    }

    func proof(host: Bool, viewer: Data, answer: Data) -> Data {
        Data(HMAC<SHA256>.authenticationCode(for: Data([host ? 3 : 4]) + viewer + answer, using: key))
    }
}

extension DirectError {
    var permitsFallback: Bool {
        switch self {
        case .blocked, .oneWay, .mappingUnavailable, .timeout, .network, .incompatible: true
        case .invalid, .unverified, .capacity, .busy, .unavailable: false
        }
    }
    var pathFailure: Bool {
        self == .blocked || self == .unverified || self == .oneWay
    }

    /// Preserve the most specific evidence when a second route fails earlier.
    func afterRetry(previous: DirectError?) -> DirectError {
        // A more informative routing error must never turn a refusal,
        // invalid proof or service limit into permission to open a bridge.
        guard permitsFallback, let previous, previous.pathFailure else { return self }
        return self == .oneWay && previous != .unverified ? self : previous
    }

    var message: String {
        switch self {
        case .mappingUnavailable:
            "Couldn’t reach your device on this network. Try another network or join the same Wi-Fi."
        case .blocked:
            "Your devices found each other, but no direct traffic arrived. Try another network. Your pairing is saved."
        case .unverified:
            "Your Mac answered, but the direct replies couldn’t be verified. No session opened. Try connecting again."
        case .oneWay: "Your Mac answered, but we couldn’t confirm a two-way connection. Try a different network."
        case .busy: "The previous request is expiring. Retry in 15 seconds."
        case .invalid: "Couldn’t verify this request. Check the time on both devices and try again."
        case .timeout:
            "No reply. Keep your Mac awake and signed in. Check access for this device in Horizon."
        case .network: "Check your network connection and try again."
        case .capacity: "Too many requests. Try again later or connect nearby."
        case .incompatible: "Your devices couldn’t connect directly. Update both apps or try another network."
        case .unavailable: "Can’t find devices right now. Try again or join the same Wi-Fi."
        }
    }
}

public enum DiscoveryStep: Sendable, Equatable {
    case checking, waiting, replied, retryingLink, opening
    case retry(String)
    case failed(String)
    case linkFailed(String)
    public var message: String {
        switch self {
        case .checking: "Finding your Mac…"
        case .waiting: "Waiting for your Mac to answer…"
        case .replied: "Your Mac replied. Checking the connection…"
        case .retryingLink: "Your Mac answered. Trying the connection again…"
        case .opening: "Opening the encrypted connection…"
        case .retry(let message), .failed(let message), .linkFailed(let message): message
        }
    }
    public var failure: String? {
        switch self {
        case .failed(let text), .linkFailed(let text): text
        default: nil
        }
    }
    public var timeoutMessage: String {
        switch self {
        case .failed(let reason), .linkFailed(let reason): reason
        case .checking: DirectError.mappingUnavailable.message
        case .waiting, .retry: DirectError.timeout.message
        case .replied, .retryingLink:
            "Your Mac answered, but the direct connection timed out. Try another network."
        case .opening: "Your Mac replied, but the encrypted session did not open. Try another network."
        }
    }
    public var foundMac: Bool {
        switch self {
        case .replied, .retryingLink, .opening, .linkFailed: true
        default: false
        }
    }

    static func failure(_ error: Error, previous: DirectError?) -> Self {
        if let issue = error as? DirectError {
            let result = issue.afterRetry(previous: previous)
            return result.pathFailure || previous?.pathFailure == true
                ? .linkFailed(result.message) : .failed(result.message)
        }
        if let previous, previous.pathFailure, error is URLError { return .linkFailed(previous.message) }
        return .failed(InternetDiscovery.explanation(error))
    }
}

public enum IncomingRoute: Sendable {
    case direct(DirectPath)
    case fallback(FallbackOffer)
}
public enum InternetDiscovery {
    // A websocket can last half an hour. Purchase and alert checks need a
    // hard resource deadline even if a server is still trickling bytes.
    static let bridgeClient = privateClient(seconds: 1900)
    static let serviceClient = privateClient(seconds: 20)

    private static func privateClient(seconds: TimeInterval) -> URLSession {
        let c = URLSessionConfiguration.ephemeral
        c.httpShouldSetCookies = false
        c.httpCookieStorage = nil
        c.urlCache = nil
        c.urlCredentialStorage = nil
        c.timeoutIntervalForResource = seconds
        c.waitsForConnectivity = false
        return URLSession(configuration: c, delegate: NoRedirect(), delegateQueue: nil)
    }
    static var bridgeURL: URL? {
        guard let hostname = service?.host else { return nil }
        return URL(string: "wss://" + hostname + "/bridge")
    }
    static func fallbackViewer(_ pair: PairSecret, after error: Error) -> FallbackOffer? {
        guard let issue = error as? DirectError, issue.permitsFallback else { return nil }
        return freshFallback(pair)
    }

    // A mode change from an authenticated fallback session still needs a new
    // room offer, TLS connection and biometric challenge. Never carry over a
    // transport, a ticket or any host authorization.
    static func freshFallback(_ pair: PairSecret) -> FallbackOffer? {
        guard FallbackOffer.enabled, canFindHost(pair), let url = bridgeURL else { return nil }
        let time = timestamp
        let key = MeetingKey(pair: pair, time: time)
        return FallbackOffer(
            room: key.room, offer: key.fallbackRequest(at: time), service: url, host: false, credential: pair.key,
            fixture: false, signingKey: nil)
    }

    public static func isOverloaded(_ error: Error) -> Bool {
        (error as? DirectError) == .capacity
    }

    /// Only a failing rendezvous service should slow down standby. In particular,
    /// a phone that just tried a direct link may already be requesting fallback.
    public struct StandbyRetry: Sendable {
        private var failures = 0
        public init() {}
        public mutating func answered() { failures = 0 }

        public mutating func wait(after error: Error, jitter: Int = .random(in: 0...12)) -> Duration {
            let busy = isOverloaded(error)
            let reason = error as? DirectError
            guard busy || reason == .unavailable || reason == .network || error is URLError else {
                answered()
                return retryInterval(for: error)
            }
            let scale = 1 << failures
            failures = min(6, failures + 1)
            let seconds = min(300, (busy ? 60 : 6) * scale)
            // Spread large fleets out even when they have reached the cap.
            let spread = min(12, max(0, jitter))
            return .seconds(seconds + min(seconds / 5, spread))
        }
    }

    public static func retryInterval(for error: Error) -> Duration {
        switch error as? DirectError {
        case .capacity: .seconds(60)
        // We already posted our answer. The service won't give this direct
        // offer out again and the viewer may already be waiting on fallback.
        case .blocked, .oneWay: .milliseconds(400)
        default: .seconds(6)
        }
    }
    public static func hostExplanation(_ error: Error) -> String {
        switch error as? DirectError {
        case .capacity: "Device discovery is busy. Retrying automatically…"
        case .blocked:
            "The request arrived, but no direct traffic reached this Mac. Try a different network on the other device."
        case .unverified: "This Mac couldn’t verify the direct replies. No session opened."
        case .oneWay: "The device reached this Mac, but the return path failed. Try a different network."
        default: "Can’t check for requests away from home. Retrying automatically…"
        }
    }
    public static func explanation(_ error: Error) -> String {
        (error as? DirectError ?? .unavailable).message
    }

    // The configured service only helps locate an already approved peer.
    // Caller eligibility is still checked before gathering any addresses.
    public static var configured: Bool { service != nil }

    /// A fresh invitation is never a reason to contact the service. The
    /// saved permission is set only when both parties accept a local offer.
    public static func canFindHost(_ pair: PairSecret) -> Bool {
        permitsLookup(pair, configured: configured)
    }

    static func permitsLookup(_ pair: PairSecret, configured: Bool) -> Bool {
        configured && pair.isStored && pair.acceptsRemote
    }
    // Keep this allowlist in sync with Tools/config.py. Only a signed build
    // setting selects a host. An unconfigured build stays local.
    static func serviceURL(for host: String?) -> URL? {
        guard let host else { return nil }
        if host != "horizon.x-dream.tech" {
            let labels = host.split(separator: ".", omittingEmptySubsequences: false)
            guard labels.count == 4, labels[2] == "workers", labels[3] == "dev",
                labels.prefix(2).allSatisfy({
                    $0.wholeMatch(of: /[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?/) != nil
                })
            else { return nil }
        }
        return URL(string: "https://" + host + "/v1")
    }
    private static let service = serviceURL(for: Bundle.main.object(forInfoDictionaryKey: "HorizonSetupHost") as? String)
    public static var privacyURL: URL? { service?.deletingLastPathComponent().appendingPathComponent("privacy") }

    private static let client: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpShouldSetCookies = false
        configuration.httpCookieStorage = nil
        configuration.urlCredentialStorage = nil
        configuration.urlCache = nil
        configuration.timeoutIntervalForResource = 5
        configuration.waitsForConnectivity = false
        return URLSession(configuration: configuration, delegate: NoRedirect(), delegateQueue: nil)
    }()
    private static var timestamp: UInt64 { UInt64(max(0, Date().timeIntervalSince1970)) }

    private static func exchange(_ key: MeetingKey, role: UInt8, record: Data = Data()) async throws -> Data? {
        try Task.checkCancellation()
        guard let service else { throw CancellationError() }
        return try await send(key, role: role, record: record, service: service)
    }

    static func send(_ key: MeetingKey, role: UInt8, record: Data = Data(), service: URL) async throws -> Data? {
        var request = URLRequest(url: service)
        request.httpMethod = "POST"
        request.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
        request.setValue("Horizon/1", forHTTPHeaderField: "User-Agent")
        // A supporting service answers this existing request as soon as
        // the host replies. Older services keep the normal polling cadence.
        if role == 1 { request.setValue("1", forHTTPHeaderField: "X-HZ-Reply") }
        request.httpBody = Data([role]) + key.room + record
        let (bytes, response) = try await client.bytes(for: request)
        guard let http = response as? HTTPURLResponse else { throw DirectError.unavailable }
        if http.statusCode == 429 || http.statusCode == 503 { throw DirectError.capacity }
        if http.statusCode == 400 && (role == 3 || role == 6 || record.count == 96) {
            throw DirectError.incompatible
        }
        if http.statusCode == 409 { throw DirectError.busy }
        if http.statusCode == 204 { return nil }
        guard http.statusCode == 200, role != 2, http.mimeType == "application/octet-stream" else {
            throw DirectError.unavailable
        }
        var result = Data()
        for try await byte in bytes {
            guard result.count < 96 else { throw DirectError.invalid }
            result.append(byte)
        }
        guard result.count == 78 || result.count == 96 || (role == 6 && result.count == 64) else {
            throw DirectError.invalid
        }
        return result
    }

    /// A request remains in its original five-minute room until it expires.
    /// During a rollover check both rooms, with the current one taking priority.
    static func rooms(at now: UInt64) -> [UInt64] {
        var slots = [now]
        let offset = now % 300
        if offset < 20 && now >= 300 { slots.append(now - 300) }
        if offset >= 280 && now <= UInt64.max - 300 { slots.append(now + 300) }
        return slots
    }

    #if os(macOS)
        // Re-evaluate exactly when the set of rooms changes. Overlap both sides
        // of a rollover so skewed clocks still find each other.
        static func waitSeconds(at now: UInt64) -> Int {
            let offset = Int(now % 300)
            return (offset < 20 ? 20 : offset < 280 ? 280 : 300) - offset
        }

        public struct ListenerRetry: Sendable {
            private(set) var failures = 0
            private var earliest: ContinuousClock.Instant?
            public init() {}

            public func ready(at now: ContinuousClock.Instant = .now) -> Bool {
                earliest.map { $0 <= now } ?? true
            }

            public mutating func failed(at now: ContinuousClock.Instant = .now, listening: Duration) {
                // A previously stable socket can disappear during a route
                // change. Try parking again soon, back off if the proxy
                // repeatedly rejects WebSockets. Direct polling continues.
                if listening >= .seconds(30) { failures = 0 }
                failures = min(failures + 1, 6)
                let seconds = min(300, 10 << (failures - 1))
                earliest = now.advanced(by: .seconds(seconds))
            }
        }

        // Prefer the low-latency socket and stream. A buffering proxy can
        // still deliver a completed HTTPS response. Keep the direct lookup
        // for older deployments or when none of these transports work.
        public struct WaitingRoutes: Sendable {
            private var socket = ListenerRetry()
            private var stream = ListenerRetry()
            private var buffered = ListenerRetry()
            private var held = ListenerRetry()
            private var short = ListenerRetry()
            private var tryBuffered = false
            private var retryLegacyHold = false
            private var tryShort = false
            public enum Route: Sendable { case socket, stream, buffered, held, short, poll }
            public init() {}
            public func next(at tick: ContinuousClock.Instant = .now) -> Route {
                if tryShort && short.ready(at: tick) { return .short }
                if retryLegacyHold && held.ready(at: tick) { return .held }
                if tryBuffered && buffered.ready(at: tick) { return .buffered }
                if socket.ready(at: tick) { return .socket }
                if stream.ready(at: tick) { return .stream }
                return held.ready(at: tick) ? .held : .poll
            }
            public mutating func failed(_ route: Route, listening: Duration, at tick: ContinuousClock.Instant = .now) {
                switch route {
                case .socket: socket.failed(at: tick, listening: listening)
                case .stream:
                    stream.failed(at: tick, listening: listening)
                    // A proxy may collect every byte before forwarding any of
                    // them. Try a finite response with keepalives once, before
                    // retrying an already rejected socket. Skip fast denials.
                    tryBuffered = listening >= .seconds(8) && listening < .seconds(30)
                case .buffered:
                    tryBuffered = false
                    buffered.failed(at: tick, listening: listening)
                    retryLegacyHold = listening < .seconds(10)
                    // A hard request deadline still needs the shorter route.
                    tryShort = listening >= .seconds(10) && listening < .seconds(68)
                case .held:
                    retryLegacyHold = false
                    held.failed(at: tick, listening: listening)
                    // A gateway may cut off an idle response before 55s.
                    // Don't add a fourth request when the endpoint itself
                    // rejected /wait or a previous hold lasted many minutes.
                    tryShort = listening >= .seconds(10) && listening < .seconds(68)
                case .short:
                    tryShort = false
                    short.failed(at: tick, listening: listening)
                case .poll: break
                }
            }
        }

        // Each rotating room has one listener for its whole life, including
        // both 20-second overlaps. A wall clock jump starts a fresh lookup.
        struct WaitSchedule {
            private(set) var open: Set<UInt64> = []
            private var lastTime: UInt64?

            mutating func advance(to time: UInt64) throws -> [UInt64] {
                if let lastTime, time < lastTime || time - lastTime > 20 { throw DirectError.unavailable }
                lastTime = time
                let needed = InternetDiscovery.rooms(at: time).map { $0 / 300 }
                let new = needed.filter { !open.contains($0) }
                open = Set(needed)
                return new
            }
        }

        // A short-lived proxy failure used to pin a Mac to a new HTTPS
        // request every 25 seconds indefinitely. Try the socket only in the
        // advance window of a new room, while the current room stays live.
        struct WaitUpgrade {
            private var next: ContinuousClock.Instant
            private var promoted = false
            init(at tick: ContinuousClock.Instant = .now) {
                next = tick.advanced(by: .seconds(3600))
            }
            mutating func shouldTry(slot: UInt64, time: UInt64, at tick: ContinuousClock.Instant = .now) -> Bool {
                guard slot == time / 300 + 1, (280...285).contains(time % 300),
                    promoted || tick >= next else { return false }
                promoted = false
                next = tick.advanced(by: .seconds(3600))
                return true
            }
            mutating func accepted() { promoted = true }
            mutating func failed(at tick: ContinuousClock.Instant = .now) {
                promoted = false
                next = tick.advanced(by: .seconds(3600))
            }
        }

        public static var canWaitForRequest: Bool {
            bridgeURL != nil && FallbackOffer.enabled && FallbackOffer.canHost
        }

        public static func waitForRequest(
            pair: PairSecret, route: WaitingRoutes.Route, keepWaiting: @MainActor @Sendable () -> Bool
        ) async throws {
            try Task.checkCancellation()
            guard route != .poll, let url = bridgeURL?.deletingLastPathComponent().appendingPathComponent("wait"),
                pair.isStored, FallbackOffer.enabled, let signer = FallbackOffer.serviceKey
            else {
                try await Task.sleep(for: .seconds(6))
                return
            }
            do {
                let upgrade = Mutex(WaitUpgrade())
                try await waitAcrossRooms(keepWaiting: {
                    // A lease renewal for the same Mac can continue. Never wait
                    // with a withdrawn grant or a previous Apple Account's key.
                    guard keepWaiting() else { return false }
                    if let current = StoreHosting.credential {
                        return current.state.available
                            && current.signer?.publicKey.x963Representation == signer.publicKey.x963Representation
                    }
                    return true
                }) { slot in
                    let key = MeetingKey(pair: pair, time: slot * 300)
                    if route != .socket {
                        let mode: HTTPWait = switch route {
                        case .short: .short
                        case .held: .held
                        case .buffered: .buffered
                        default: .stream
                        }
                        if mode != .stream, upgrade.withLock({ $0.shouldTry(slot: slot, time: timestamp) }) {
                            do {
                                try await listen(room: key.room, service: url, signer: signer) {
                                    upgrade.withLock { $0.accepted() }
                                }
                                return
                            } catch {
                                try Task.checkCancellation()
                                if isOverloaded(error) { throw error }
                                upgrade.withLock { $0.failed() }
                                // Resume the proven HTTP transport for this
                                // room. A failed probe is never a viewer hint.
                            }
                        }
                        try await streamHints(room: key.room, service: url, signer: signer, mode: mode)
                    } else {
                        try await listen(room: key.room, service: url, signer: signer)
                    }
                }
            } catch DirectError.capacity {
                throw DirectError.capacity
            } catch {
                // Old deployments and proxies may not accept WebSockets.
                try Task.checkCancellation()
                throw DirectError.unavailable
            }
        }

        private enum WaitResult {
            case tick, expired, hint
            case disconnected(UInt64, any Error)
        }

        static func waitAcrossRooms(
            clock: @Sendable () -> UInt64 = { timestamp },
            sleep: @escaping @Sendable (Int) async throws -> Void = { try await Task.sleep(for: .seconds($0)) },
            keepWaiting: @MainActor @Sendable () -> Bool,
            listener: @escaping @Sendable (UInt64) async throws -> Void
        ) async throws {
            try await withThrowingTaskGroup(of: WaitResult.self) { group in
                defer { group.cancelAll() }
                var schedule = WaitSchedule()
                scheduling: while true {
                    try Task.checkCancellation()
                    guard await keepWaiting() else { return }
                    let now = clock()
                    for slot in try schedule.advance(to: now) {
                        let remaining = 320 - (Int(now / 300) - Int(slot)) * 300 - Int(now % 300)
                        group.addTask {
                            try await withThrowingTaskGroup(of: WaitResult.self) { race in
                                defer { race.cancelAll() }
                                race.addTask {
                                    do {
                                        try await listener(slot)
                                        return .hint
                                    } catch {
                                        return .disconnected(slot, error)
                                    }
                                }
                                race.addTask { try await sleep(remaining); return .expired }
                                guard let first = try await race.next() else { throw CancellationError() }
                                return first
                            }
                        }
                    }
                    let delay = min(10, waitSeconds(at: now))
                    group.addTask { try await sleep(delay); return .tick }
                    // A proxy can close the retiring listener just before its
                    // timer fires. Do not drop the current room in that race.
                    while let result = try await group.next() {
                        try Task.checkCancellation()
                        switch result {
                        case .hint: return
                        case .tick: continue scheduling
                        case .expired: continue
                        case .disconnected(let slot, let error):
                            let time = clock()
                            let retired = time >= 320 && slot <= (time - 320) / 300
                            if !retired || isOverloaded(error) { throw error }
                        }
                    }
                }
            }
        }

        // Fixed messages only. No room, device, connection or account
        // identifiers. A ready signal means discovery, never desktop access.
        private static let listenerLog = Logger(
            subsystem: Bundle.main.bundleIdentifier ?? "org.example.Horizon", category: "Discovery")

        struct HintReader {
            private var ready = false
            private var remaining = 72
            mutating func read(_ byte: UInt8) throws -> Bool {
                guard remaining > 0 else { throw DirectError.invalid }
                remaining -= 1
                switch (ready,byte) {
                case (false,1): ready = true
                case (true,0): break
                case (true,2): remaining = 0; return true
                default: throw DirectError.invalid
                }
                return false
            }
        }

        private static let streamClient = privateClient(seconds: 350)
        private static let heldClient = privateClient(seconds: 68)

        // An empty interval must take real time. Reject a premature response
        // instead of looping on a misconfigured endpoint or replayed cache.
        enum HTTPWait: String, Sendable {
            case stream = "1", held = "2", short = "3", buffered = "4"

            var purpose: String {
                switch self {
                case .stream: "Horizon/stream/1/"
                case .held: "Horizon/hold/1/"
                case .short: "Horizon/hold/2/"
                case .buffered: "Horizon/hold/3/"
                }
            }
            var timeout: TimeInterval {
                switch self {
                case .stream: 11
                case .held, .buffered: 65
                case .short: 30
                }
            }
        }
        // The whole response may arrive in one packet. Never interpret an
        // incomplete, reordered or oversized body as a signal to connect.
        static func bufferedHint(_ bytes: [UInt8], elapsed: Duration) throws -> Bool {
            guard (2...13).contains(bytes.count), bytes.first == 1,
                bytes.dropFirst().dropLast().allSatisfy({ $0 == 0 })
            else { throw DirectError.invalid }
            return try completedHint(bytes.last, elapsed: elapsed, mode: .buffered)
        }
        static func completedHint(_ byte: UInt8?, elapsed: Duration, mode: HTTPWait = .held) throws -> Bool {
            guard mode != .stream else { throw DirectError.invalid }
            if byte == 2 { return true }
            if byte == 3 && elapsed >= .seconds(mode == .short ? 22 : 50) { return false }
            throw DirectError.invalid
        }

        static func streamHints(room: Data, service: URL, signer: P256.Signing.PrivateKey, mode: HTTPWait = .stream)
            async throws
        {
            repeat {
                try Task.checkCancellation()
                if try await nextHint(room: room, service: service, signer: signer, mode: mode) { return }
            } while mode != .stream
        }

        private static func nextHint(room: Data, service: URL, signer: P256.Signing.PrivateKey, mode: HTTPWait)
            async throws -> Bool
        {
            guard room.count == 32, service.path == "/wait",
                service.scheme == "wss" || (service.scheme == "ws" && service.host == "127.0.0.1"),
                var url = URLComponents(url: service, resolvingAgainstBaseURL: false)
            else { throw DirectError.invalid }
            url.scheme = service.scheme == "wss" ? "https" : "http"
            guard let target = url.url else { throw DirectError.invalid }
            let issued = String(timestamp)
            let name = room.base64EncodedString()
            let held = mode != .stream
            let proof = try signer.signature(for: Data((mode.purpose + name + "/" + issued).utf8))
            var request = URLRequest(url: target, timeoutInterval: mode.timeout)
            request.httpMethod = "POST"
            if held { request.setValue(mode.rawValue, forHTTPHeaderField: "X-HZ-Wait") }
            request.setValue(name, forHTTPHeaderField: "X-HZ-Room")
            request.setValue(issued, forHTTPHeaderField: "X-HZ-Time")
            request.setValue(proof.rawRepresentation.base64EncodedString(), forHTTPHeaderField: "X-HZ-Host")
            if url.scheme == "https" { try FallbackOffer.attachRegistration(to: &request, signer: signer) }
            try Task.checkCancellation()
            let started = ContinuousClock.now
            let (bytes, response) = try await (held ? heldClient : streamClient).bytes(for: request)
            defer { bytes.task.cancel() }
            if let reply = response as? HTTPURLResponse, [429,503].contains(reply.statusCode) {
                throw DirectError.capacity
            }
            guard let reply = response as? HTTPURLResponse, reply.statusCode == 200,
                reply.mimeType == "application/octet-stream",
                reply.value(forHTTPHeaderField: "X-HZ-Wait") == mode.rawValue
            else { throw DirectError.unavailable }
            if mode == .buffered {
                var result: [UInt8] = []
                for try await byte in bytes {
                    try Task.checkCancellation()
                    guard result.count < 13 else { throw DirectError.invalid }
                    result.append(byte)
                }
                return try bufferedHint(result, elapsed: started.duration(to: .now))
            }
            if held {
                var result: UInt8?
                for try await byte in bytes {
                    try Task.checkCancellation()
                    guard result == nil else { throw DirectError.invalid }
                    result = byte
                }
                return try completedHint(result, elapsed: started.duration(to: .now), mode: mode)
            }
            var hints = HintReader()
            for try await byte in bytes {
                try Task.checkCancellation()
                if try hints.read(byte) { return true }
            }
            throw DirectError.unavailable
        }

        // A signal only shortens the delay until checkHost. It is never an
        // identity, a credential, a permission or a connection request.
        static func listen(room: Data, service: URL, signer: P256.Signing.PrivateKey,
                           onReady: @escaping @Sendable () -> Void = {}) async throws {
            guard room.count == 32,
                service.scheme == "wss" || (service.scheme == "ws" && service.host == "127.0.0.1")
            else { throw DirectError.invalid }
            let issued = String(timestamp)
            let name = room.base64EncodedString()
            let proof = try signer.signature(for: Data(("Horizon/wait/1/" + name + "/" + issued).utf8))
            var request = URLRequest(url: service, timeoutInterval: 360)
            request.setValue(name, forHTTPHeaderField: "X-HZ-Room")
            request.setValue(issued, forHTTPHeaderField: "X-HZ-Time")
            request.setValue(proof.rawRepresentation.base64EncodedString(), forHTTPHeaderField: "X-HZ-Host")
            if service.scheme == "wss" { try FallbackOffer.attachRegistration(to: &request, signer: signer) }
            let socket = bridgeClient.webSocketTask(with: request)
            let ready = Mutex(false)
            socket.maximumMessageSize = 16
            try Task.checkCancellation()
            socket.resume()
            defer { socket.cancel(with: .goingAway, reason: nil) }
            try await withTaskCancellationHandler {
                try await withThrowingTaskGroup(of: Void.self) { group in
                    defer {
                        group.cancelAll()
                        socket.cancel(with: .goingAway, reason: nil)
                    }
                    group.addTask {
                        guard case .string("ready") = try await socket.receive() else { throw DirectError.invalid }
                        ready.withLock { $0 = true }
                        onReady()
                        listenerLog.notice("Waiting service acknowledged the listener.")
                        guard case .string("check") = try await socket.receive() else { throw DirectError.invalid }
                        listenerLog.notice("Waiting service requested a fresh lookup.")
                    }
                    // A silent path loss must not strand a waiting Mac for a
                    // whole rotation. Ping control frames carry no session data.
                    group.addTask {
                        while true {
                            try await Task.sleep(for: .seconds(6))
                            let pong = Mutex(false)
                            socket.sendPing { error in
                                if error == nil { pong.withLock { $0 = true } }
                            }
                            try await Task.sleep(for: .seconds(4))
                            guard ready.withLock({ $0 }), pong.withLock({ $0 }) else { throw DirectError.unavailable }
                        }
                    }
                    _ = try await group.next()
                }
            } onCancel: {
                socket.cancel()
            }
        }
    #endif

    private static func pending(pair: PairSecret) async throws -> (MeetingKey, Data)? {
        let acceptsBackup = FallbackOffer.enabled && FallbackOffer.canHost
        for time in rooms(at: timestamp) {
            let key = MeetingKey(pair: pair, time: time)
            do {
                if let viewer = try await exchange(key, role: acceptsBackup ? 6 : 3) {
                    return (key, viewer)
                }
            } catch DirectError.incompatible {
                if let viewer = try await exchange(key, role: 0) { return (key, viewer) }
            }
        }
        return nil
    }

    /// Only an active, saved device approval can poll from the Mac.
    public static func checkHost(
        pair: PairSecret, identity: DeviceIdentity, peer: String,
        gate: RemoteStandby, checking: @MainActor @Sendable () -> Void = {}
    ) async throws -> IncomingRoute? {
        guard configured, pair.isStored, !gate.localOnly, pair.settings(for: identity.fingerprint).remote,
            gate.available,
            gate.allows(pair, peer: peer, settings: pair.settings(for: identity.fingerprint))
        else { throw DirectError.invalid }
        guard let (key, viewer) = try await pending(pair: pair) else { return nil }
        if viewer.count == 64 {
            try key.verifyFallback(viewer, now: timestamp)
            try Task.checkCancellation()
            guard gate.saved, gate.available, FallbackOffer.enabled, let service = bridgeURL,
                let signer = FallbackOffer.serviceKey
            else { return nil }
            return .fallback(
                FallbackOffer(
                    room: key.room, offer: viewer, service: service, host: true,
                    credential: pair.key, fixture: false, signingKey: signer))
        }
        let offered: Candidates
        let checkOnly: Bool
        if let regular = try? key.verifyCandidates(viewer, now: timestamp) {
            checkOnly = false
            offered = regular
        } else {
            offered = try key.verifyCandidates(viewer, now: timestamp, checkOnly: true)
            checkOnly = true
        }
        try Task.checkCancellation()
        guard gate.available, configured else { return nil }
        await checking()
        try Task.checkCancellation()
        guard gate.available, configured else { return nil }
        let sockets = try await MappedSockets.gather(
            ipv4: offered.v4 != nil, native: offered.v6 != nil, attempt: .initial)
        let chosen = try sockets.addresses.selection(for: offered)
        let local: Candidates
        switch chosen {
        case .v4(let address): local = Candidates(v4: address)
        case .v6(let address): local = Candidates(v6: address)
        }
        let destination = try offered.selection(for: local)
        let answer = key.offer(local, at: timestamp, answering: Data(viewer[14..<30]))
        guard gate.available, configured else { return nil }
        _ = try await exchange(key, role: 2, record: answer)
        guard gate.available else { throw CancellationError() }
        let path = try await confirm(
            sockets.socket(for: chosen), peer: destination, host: true, key: key, pair: pair,
            viewer: viewer, answer: answer)
        // Check-only offers use a separate authenticated purpose. Never
        // hand them to the session, prompt for unlock or open capture.
        guard !checkOnly, gate.available else { return nil }
        return .direct(path)
    }

    enum ViewerRoutePlan: Sendable, Equatable {
        case directWithRetry, directOnce, fallbackHandoff

        init(cellular: Bool, switchingFromFallback: Bool, fallbackAllowed: Bool) {
            guard fallbackAllowed else {
                self = .directWithRetry
                return
            }
            if switchingFromFallback { self = .fallbackHandoff }
            else { self = cellular ? .directOnce : .directWithRetry }
        }
    }

    // Fresh sessions always try a direct connection first. When fallback is
    // available on cellular, don't spend a second offer window probing UDP.
    static func tryRoutes<Value: Sendable>(
        singleProbe: Bool = false,
        progress: @escaping @Sendable (DiscoveryStep) -> Void,
        pause: @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) },
        resolve: (DirectAttempt, @Sendable (DiscoveryStep) -> Void) async throws -> Value
    ) async throws -> Value {
        try Task.checkCancellation()
        let started = ContinuousClock.now
        let previous: DirectError?
        let delay: Duration
        do {
            return try await resolve(.initial, progress)
        } catch let issue as DirectError where issue != .invalid && issue != .capacity && issue != .busy {
            if singleProbe && issue.permitsFallback { throw issue }
            previous = issue.pathFailure ? issue : nil
            // A new offer needs a fresh nonce, socket and free 15-second slot.
            delay =
                issue == .mappingUnavailable || issue == .network || issue == .unavailable
                ? .seconds(2) : max(.seconds(1), .seconds(16) - (ContinuousClock.now - started))
        } catch let error as URLError where error.code != .cancelled {
            previous = nil
            delay = .seconds(2)
        }
        try Task.checkCancellation()
        progress(previous == nil ? .retry("Still looking for your Mac…") : .retryingLink)
        try await pause(delay)
        try Task.checkCancellation()
        do {
            return try await resolve(previous == nil ? .alternate : .preferIPv4) { step in
                progress(previous != nil && !step.foundMac ? .retryingLink : step)
            }
        } catch {
            try Task.checkCancellation()
            // Report the furthest verified stage, even if a second setup
            // exchange times out. Never hide a validation or capacity error.
            progress(.failure(error, previous: previous))
            if let issue = error as? DirectError {
                throw issue.afterRetry(previous: previous)
            }
            if let previous, let url = error as? URLError, url.code != .cancelled { throw previous }
            throw error
        }
    }

    static func findHost(
        pair: PairSecret, singleProbe: Bool, progress: @escaping @Sendable (DiscoveryStep) -> Void
    ) async throws -> DirectPath {
        try await tryRoutes(singleProbe: singleProbe && FallbackOffer.enabled, progress: progress) {
            attempt, report in
            try await resolveHost(pair: pair, attempt: attempt, checkInterface: nil, progress: report)
        }
    }

    #if os(iOS)
        /// The test's paired proof is scoped to a check, never to a desktop session.
        /// Never accept a LAN success in place of a cellular path.
        public static func checkCellular(pair: PairSecret, progress: @escaping @Sendable (DiscoveryStep) -> Void)
            async throws
        {
            guard canFindHost(pair) else { throw DirectError.invalid }
            let monitor = NWPathMonitor(requiredInterfaceType: .cellular)
            defer { monitor.cancel() }
            monitor.start(queue: DispatchQueue(label: "Horizon.cellular.check"))
            for _ in 0..<30 {
                try await Task.sleep(for: .milliseconds(100))
                let path = monitor.currentPath
                guard path.status == .satisfied, path.usesInterfaceType(.cellular),
                    let cell = path.availableInterfaces.first(where: { $0.type == .cellular }),
                    let index = UInt32(exactly: cell.index), index > 0
                else { continue }
                _ = try await tryRoutes(progress: progress) { attempt, report in
                    try await resolveHost(pair: pair, attempt: attempt, checkInterface: index, progress: report)
                }
                return
            }
            throw DirectError.network
        }
    #endif

    private static func resolveHost(
        pair: PairSecret, attempt: DirectAttempt, checkInterface: UInt32?,
        progress: @Sendable (DiscoveryStep) -> Void
    ) async throws -> DirectPath {
        guard canFindHost(pair) else { throw DirectError.invalid }
        progress(.checking)
        var sockets = try await MappedSockets.gather(
            ipv4: true, native: true, attempt: attempt, interface: checkInterface)
        // Never replace a pending request or reuse a previous challenge.
        let started = ContinuousClock.now
        var nextRefresh = started.advanced(by: .seconds(4))
        func refreshIfNeeded() throws {
            if ContinuousClock.now >= nextRefresh {
                try sockets.maintainMapping()
                nextRefresh = .now.advanced(by: .seconds(4))
            }
        }
        while true {
            try refreshIfNeeded()
            try Task.checkCancellation()
            let now = timestamp
            let key = MeetingKey(pair: pair, time: now)
            let viewer = key.offer(sockets.addresses, at: now, checkOnly: checkInterface != nil)
            let deadline = ContinuousClock.now.advanced(by: .seconds(14))
            let first: Data?
            do {
                first = try await exchange(key, role: 1, record: viewer)
            } catch DirectError.busy where ContinuousClock.now - started < .seconds(15) {
                progress(.retry("Finishing the previous request. Retrying automatically…"))
                try await Task.sleep(for: .seconds(2))
                // A rejected request owns no slot. Rebind on the current
                // route before publishing a fresh authenticated offer.
                sockets = try await MappedSockets.gather(
                    ipv4: true, native: true, attempt: attempt, interface: checkInterface)
                nextRefresh = .now.advanced(by: .seconds(4))
                continue
            }
            progress(.waiting)
            let answer = try await waitForReply(first: first, until: deadline) {
                try refreshIfNeeded()
                return try await exchange(key, role: 1, record: viewer)
            }
            let verified = try key.verifyCandidates(answer, now: timestamp, answering: Data(viewer[14..<30]))
            let peer = try verified.selection(for: sockets.addresses)
            progress(.replied)
            return try await confirm(
                sockets.socket(for: peer), peer: peer, host: false, key: key, pair: pair,
                viewer: viewer, answer: answer)
        }
    }

    /// The deadline limits new polls. A poll started in time can finish on
    /// the deadline. Its answer must still pass the normal freshness and identity checks.
    static func waitForReply(
        first: Data?, until: ContinuousClock.Instant, poll: () async throws -> Data?
    ) async throws -> Data {
        var response = first
        while true {
            try Task.checkCancellation()
            if let response { return response }
            guard ContinuousClock.now < until else { throw DirectError.timeout }
            try await Task.sleep(for: .milliseconds(750))
            guard ContinuousClock.now < until else { throw DirectError.timeout }
            response = try await poll()
        }
    }

    private static func confirm(
        _ socket: DirectProbe, peer: DirectProbe.Mapping, host: Bool, key: MeetingKey,
        pair: PairSecret, viewer: Data, answer: Data
    ) async throws -> DirectPath {
        guard configured else { throw CancellationError() }
        let verified = try await socket.confirm(
            peer: peer, credentials: ProbeCredentials(key: key, host: host, viewer: viewer, answer: answer))
        try Task.checkCancellation()
        guard configured else { throw CancellationError() }
        return DirectPath(
            local: socket.local, remote: verified, credential: pair.key,
            host: host, fixture: false)
    }
}
