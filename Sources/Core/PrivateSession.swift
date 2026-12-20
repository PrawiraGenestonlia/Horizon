import CoreGraphics
import CryptoKit
import Foundation
import Network
import os

func privateIP(_ text: String) throws -> IPv4Address {
    guard let address = IPv4Address(text), address.rawValue.count == 4 else {
        throw Failure.invalid("Enter a private IPv4 address.")
    }
    let b = Array(address.rawValue)
    guard
        b[0] == 10 || (b[0] == 172 && (16...31).contains(b[1])) || (b[0] == 192 && b[1] == 168)
            || (b[0] == 100 && (64...127).contains(b[1])) || b == [127, 0, 0, 1]
    else { throw Failure.invalid("Only LAN, private VPN or loopback addresses are supported.") }
    return address
}

// Single-use, host-approved session. All mutable connection state belongs to io.
// Each endpoint authenticates both channels with the same pinned certificate.
// The second path also has to prove receipt of the first path's random ticket.
public final class PrivateSession: @unchecked Sendable {
    public enum Phase: Equatable, Sendable {
        case waiting, requesting, approval, active
        case ended(String)
    }
    private static let owner = OSAllocatedUnfairLock<UUID?>(initialState: nil)
    private let id = UUID()
    private let pairStatus = OSAllocatedUnfairLock(initialState: PairStatus.idle)
    public var pairing: PairStatus { pairStatus.withLock { $0 } }
    private let savedKey = OSAllocatedUnfairLock<SymmetricKey?>(initialState: nil)
    public func pairedWith(_ stored: PairSecret) -> Bool {
        stored.rememberedPeer == pin && stored.key == pairedKey
    }
    var pairedKey: SymmetricKey { savedKey.withLock { $0 } ?? secret.key }
    private var pairingDraft: (PairSecret, ViewerSettings)?
    private let replacingMac: PairSecret?
    private var pendingRecord = false
    private var acknowledgedPair = false
    private let standby: RemoteStandby?
    private let prompt = OSAllocatedUnfairLock(initialState: 0)
    public var passphraseAttempts: Int { prompt.withLock { $0 } }
    private var passphraseSalt: Data?
    private var checkingStandby = false
    private let routeAllowed: Bool
    private let nearbyEnabled: Bool
    private let expectedServicePort: UInt16?
    private var alternate: NWListener?
    private let privateReady = OSAllocatedUnfairLock(initialState: false)
    public var hasPrivateListener: Bool { privateReady.withLock { $0 } }
    private var alternateRoute = false
    private var routedChannel: Bool { routeAllowed || alternateRoute }
    public var nearbyDiscovery: Bool { nearbyEnabled }
    private let canRecover = OSAllocatedUnfairLock(initialState: false)
    public var interrupted: Bool { canRecover.withLock { $0 } }

    private let io = DispatchQueue(label: "Horizon.control", qos: .userInitiated)
    private let media = DispatchQueue(label: "Horizon.frames", qos: .userInteractive)
    private let state = OSAllocatedUnfairLock(initialState: Phase.waiting)
    public var phase: Phase { state.withLock { $0 } }
    private let metrics = OSAllocatedUnfairLock(initialState: LinkMetrics())
    public var statistics: LinkMetrics { metrics.withLock { $0 } }
    private var report: NWConnection.PendingDataTransferReport?
    private var bytesInWindow = 0
    private var windowStart: UInt64 = 0
    private var frameTotal = 0.0
    private var frameCount = 0
    private let deviceType: String?
    public let returning: ViewerSettings
    public let quality: StreamQuality
    private let counts = OSAllocatedUnfairLock(initialState: (0, 0.0))
    public var frames: Int { counts.withLock { $0.0 } }
    public var level: Double { counts.withLock { $0.1 } }
    let identity: DeviceIdentity
    let pin: String
    let host, testing: Bool
    private let synthetic: Bool
    private let hint = OSAllocatedUnfairLock<String?>(initialState: nil)
    public var connectionHint: String? { hint.withLock { $0 } }
    private let comparison = OSAllocatedUnfairLock<String?>(initialState: nil)
    public var confirmationCode: String? { comparison.withLock { $0 } }
    private let macInitiates: Bool
    private var listening: Bool { host != macInitiates }
    let secret: PairSecret
    private var sender: HPKE.Sender?
    private var recipient: HPKE.Recipient?
    private var reply = Data()
    public func saveVerifiedRoute() throws {
        guard phase == .active, routeAllowed, case .hostPort(.ipv4(let ip), _) = endpoint else { return }
        try secret.rememberRoute(ip.debugDescription, host: host, owner: identity.fingerprint)
    }
    private let endpoint: NWEndpoint
    private let sink: Pipeline.Sink?
    private let liveVideo: LiveVideo?
    private let display = OSAllocatedUnfairLock<Frame?>(initialState: nil)
    private let live = OSAllocatedUnfairLock(initialState: false)
    public var showingDisplay: Bool { live.withLock { $0 } }
    var canChooseDisplay: Bool { host && !testing && phase == .active && !showingDisplay }
    func updateDisplay(_ frame: Frame) {
        guard host, !testing, phase == .active else { return }
        display.withLock { $0 = frame }
    }
    private var removal: NSObjectProtocol?
    private let chosenPort = OSAllocatedUnfairLock<UInt16?>(initialState: nil)
    public var waitingPort: UInt16? { chosenPort.withLock { $0 } }
    private var listener: NWListener?
    private var control, stream: NWConnection?
    private var ticket = Data()
    private var stopped = false
    private var lastActivity = now()
    private var sequence: UInt64 = 0
    private var nextFrame: UInt64 = 0
    // Only accessed on the media queue.
    private var encoder: Encoder?
    private var scene: Scene?
    private let decoder = Decoder()

    public init(
        identity: DeviceIdentity, peer: String, address: String, host: Bool, secret: PairSecret,
        port: UInt16 = 49183, macInitiates: Bool = false, deviceType: String? = nil, simulateDisplay: Bool = true,
        quality: StreamQuality = .hd, routed: Bool = false, nearby: NearbyService? = nil, recovering: Bool = false,
        standby: RemoteStandby? = nil, replacingMac: PairSecret? = nil, liveVideo: LiveVideo? = nil,
        sink: Pipeline.Sink? = nil
    ) throws {
        guard port != 0 else { throw Failure.invalid("Invalid port") }
        #if os(iOS)
            guard !host else { throw Failure.invalid("Only a Mac can host.") }
        #endif
        self.macInitiates = macInitiates
        self.testing = address == "127.0.0.1"
        self.synthetic = testing && simulateDisplay
        self.quality = synthetic ? .hd : quality
        self.secret = secret
        self.deviceType = host ? nil : deviceType
        if let replacingMac {
            guard !host, macInitiates, !testing, !routed, !secret.isStored, nearby == nil, standby == nil,
                replacingMac.canRescan(peer: peer),
                let current = try PairSecret.restore(host: false), current.0 == peer,
                replacingMac.matches(current.1)
            else {
                throw Failure.invalid("The saved Mac changed. Scan the current code again.")
            }
        }
        self.replacingMac = replacingMac
        var returning = ViewerSettings()
        if let stored = secret.rememberedPeer {
            guard let current = try PairSecret.restore(host: host), current.0 == stored,
                current.1.key == secret.key, stored == peer
            else { throw Failure.invalid("Pairing changed.") }
            if host && !testing && macInitiates {
                returning = current.1.settings(for: identity.fingerprint)
            }
        } else if !testing {
            let ip = try privateIP(address)
            guard
                LANInterface.current.contains(where: {
                    (host != macInitiates) ? $0.address.rawValue == ip.rawValue : $0.contains(ip)
                })
            else {
                throw Failure.invalid("Pair first on the same Wi-Fi or Ethernet subnet.")
            }
        }
        if let standby {
            guard host, macInitiates,
                testing
                    ? synthetic && standby.matchesFixture(peer: peer, secret: secret)
                    : standby.allows(secret, peer: peer, settings: returning)
            else { throw Failure.invalid("Remote standby is no longer available.") }
        }
        self.standby = standby
        let permitted = host ? returning.remote : secret.acceptsRemote
        guard !routed || (permitted && secret.isStored && macInitiates && !testing && port == 49183) else {
            throw Failure.invalid("Enable remote access when pairing on the same network.")
        }
        let canUseNearby = permitted && secret.isStored && macInitiates && !testing && !routed
        if let nearby {
            guard canUseNearby, host, nearby.pin == peer, nearby.address == secret.privateAddress,
                nearby.address == address
            else { throw Failure.invalid("Nearby pairing changed.") }
        }
        self.expectedServicePort = nearby?.port
        self.nearbyEnabled = canUseNearby && (!host || nearby != nil)
        self.routeAllowed = routed
        self.returning = returning
        self.identity = identity
        self.pin = peer.uppercased()
        self.host = host
        if let nearby {
            self.endpoint = nearby.endpoint
        } else if nearbyEnabled && !host {
            // The paired viewer listens on the local link, including Wi-Fi
            // peer interfaces that do not have a private IPv4 address.
            self.endpoint = .hostPort(host: .ipv6(.any), port: .any)
        } else {
            self.endpoint = .hostPort(host: .ipv4(try privateIP(address)), port: NWEndpoint.Port(rawValue: port)!)
        }
        self.sink = sink
        self.liveVideo = liveVideo
        let parameters = try identity.parameters(peer: pin, queue: io)
        if nearbyEnabled {
            parameters.includePeerToPeer = true
            parameters.prohibitedInterfaceTypes = [.cellular]
            if listening { parameters.acceptLocalOnly = true }
        }
        removal = NotificationCenter.default.addObserver(
            forName: PairSecret.revocation(host: host), object: nil, queue: nil
        ) { [weak self] _ in
            self?.stop()
        }
        // Desktop ownership and socket direction are independent. A Mac
        // initiating both connections must hold the same exclusive host slot.
        if host {
            guard
                Self.owner.withLock({ [id] current in
                    guard current == nil else { return false }
                    current = id
                    return true
                })
            else { throw Failure.invalid("Stop the other sharing session first.") }
        }
        if listening {
            let advertiseViewer = !host && macInitiates && !testing && !routed
            if !nearbyEnabled {
                parameters.requiredLocalEndpoint =
                    advertiseViewer ? .hostPort(host: .ipv4(try privateIP(address)), port: .any) : endpoint
            }
            parameters.allowLocalEndpointReuse = !advertiseViewer
            let service = try NWListener(using: parameters)
            listener = service
            if host && !testing && secret.rememberedPeer == nil {
                service.service = .init(
                    name: "Horizon " + String(id.uuidString.prefix(6)), type: Nearby.service, domain: "local.",
                    txtRecord: NWTXTRecord(["address": address]))
            }
            service.stateUpdateHandler = { [weak self] status in
                guard let self, !self.stopped else { return }
                switch status {
                case .ready where routed:
                    self.chosenPort.withLock { $0 = self.listener?.port?.rawValue }
                case .ready where advertiseViewer:
                    self.hint.withLock { $0 = nil }
                    guard let port = self.listener?.port?.rawValue, port >= 1024 else {
                        self.finish("No local port available.")
                        return
                    }
                    do {
                        let name = "Horizon " + String(self.id.uuidString.prefix(16))
                        var records = [String: String]()
                        if self.nearbyEnabled {
                            records["nearby"] = try NearbyService.seal(
                                name: name, pin: identity.fingerprint, port: port, secret: secret, mac: self.pin)
                        }
                        if !self.nearbyEnabled || Nearby.addresses.contains(address) {
                            records["reply"] = try ViewerReply.seal(
                                pin: identity.fingerprint, address: address,
                                port: port, secret: secret, mac: self.pin)
                        }
                        self.chosenPort.withLock { $0 = port }
                        self.listener?.service = .init(
                            name: name, type: Nearby.service, domain: "local.", txtRecord: NWTXTRecord(records))
                    } catch { self.finish("Could not start local discovery.") }
                case .failed(let error):
                    self.lost(
                        "Can’t wait on this address (\(error.errorCode)). Check Wi-Fi and Horizon’s Local Network access."
                    )
                case .waiting(.dns):
                    self.hint.withLock { $0 = "Discovery unavailable. Check Horizon’s Local Network access." }
                default: break
                }
            }
            service.newConnectionHandler = { [weak self] connection in
                guard let self else {
                    connection.cancel()
                    return
                }
                self.accept(connection, alternate: false)
            }
            // During recovery, keep nearby discovery alive in parallel with
            // the one private address this pair has already authenticated.
            if recovering, nearbyEnabled, let saved = secret.lastRoute,
                (Nearby.tunnelAddresses + Nearby.addresses).contains(saved)
            {
                do {
                    let config = try identity.parameters(peer: pin, queue: io)
                    config.requiredLocalEndpoint = .hostPort(host: .ipv4(try privateIP(saved)), port: 49183)
                    config.allowLocalEndpointReuse = true
                    let standby = try NWListener(using: config)
                    alternate = standby
                    standby.stateUpdateHandler = { [weak self] state in
                        let ready: Bool
                        if case .ready = state { ready = true } else { ready = false }
                        self?.privateReady.withLock { $0 = ready }
                    }
                    standby.newConnectionHandler = { [weak self] connection in
                        guard let self else {
                            connection.cancel()
                            return
                        }
                        self.accept(connection, alternate: true)
                    }
                    standby.start(queue: io)
                } catch {
                    hint.withLock { $0 = "Saved route unavailable. Still looking nearby." }
                }
            }
            service.start(queue: io)
        } else {
            state.withLock { $0 = .requesting }
            io.async { [self] in start(NWConnection(to: endpoint, using: parameters), bulk: false) }
        }
        io.asyncAfter(deadline: .now() + 90) { [weak self] in
            self?.expireSetup()
        }
    }

    // Expire the transport, not the user's original standby period. The next
    // transport needs a fresh ticket and shares the remaining attempt budget.
    func expireSetup() {
        io.async { [self] in
            guard !stopped, phase != .active else { return }
            if checkingStandby, standby?.automatic == true, standby?.available == true {
                lost("Passphrase request expired.")
            } else if passphraseAttempts != 0 {
                finish("Passphrase request expired. Choose Connect to try again.")
            } else if secret.isStored {
                finish(
                    connectionHint ?? "Your saved connection timed out. Check Horizon on the Mac and try again.")
            } else {
                finish(
                    connectionHint
                        ?? "Pairing timed out. Keep both devices open on the same Wi-Fi and scan a fresh code.")
            }
        }
    }

    private func accept(_ connection: NWConnection, alternate: Bool) {
        guard !stopped, LANInterface.accepts(connection.endpoint, nearby: nearbyEnabled && !alternate) else {
            connection.cancel()
            return
        }
        if control == nil {
            alternateRoute = alternate
            if !host { state.withLock { $0 = .requesting } }
            start(connection, bulk: false)
        } else if alternateRoute == alternate && stream == nil && ticket.count == 32 {
            start(connection, bulk: true)
        } else {
            connection.cancel()
        }
    }

    private func configureMedia(_ tls: NWParameters) {
        if nearbyEnabled {
            tls.includePeerToPeer = true
            tls.prohibitedInterfaceTypes = [.cellular]
        }
    }

    public func approve() {
        io.async { [self] in
            guard host, phase == .approval, let control, ticket.isEmpty else { return }
            ticket = SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }
            state.withLock { $0 = .requesting }
            do {
                let binding = try MediaProtection.binding(control)
                let message = ticket + reply
                send(control, message + MediaProtection.proof("host", binding, message, key: secret.key))
                if macInitiates {
                    // The viewer acknowledges only after installing the ticket.
                    // This prevents a media socket racing the approval message.
                    read(control, 1) { session, acknowledgment in
                        guard acknowledgment == Data([1]) else { throw Failure.invalid("Viewer not ready") }
                        if let standby = session.standby {
                            guard standby.available else { throw Failure.invalid("Standby expired.") }
                            session.checkingStandby = true
                            try session.sendChallenge(standby)
                        } else {
                            try session.openMedia()
                        }
                        session.monitor(control)
                    }
                }
            } catch { finish("Cannot verify the control channel.") }
        }
    }
    private func openMedia() throws {
        guard host, stream == nil, !checkingStandby, ticket.count == 32,
            standby?.available != false
        else { throw Failure.invalid("Media access unavailable.") }
        let tls = try identity.parameters(peer: pin, queue: io)
        configureMedia(tls)
        start(NWConnection(to: endpoint, using: tls), bulk: true)
    }

    private func sendChallenge(_ grant: RemoteStandby) throws {
        guard let control, let data = try channel?.seal(.standbyChallenge(grant.salt, grant.remaining))
        else { throw Failure.invalid("No protected control connection.") }
        prompt.withLock { $0 = grant.remaining }
        send(control, data)
    }

    public func submitPassphrase(_ text: String) {
        io.async { [self] in
            guard !host, !stopped, phase == .requesting, let salt = passphraseSalt, let control,
                !text.isEmpty, text.utf8.count <= 256
            else { return }
            passphraseSalt = nil
            prompt.withLock { $0 = -1 }
            do {
                let proof = try RemoteStandby.proof(text, salt: salt, ticket: ticket)
                guard let record = try channel?.seal(.standbyProof(proof)) else {
                    throw Failure.invalid("Missing connection.")
                }
                send(control, record)
            } catch { finish("Couldn’t verify the passphrase.") }
        }
    }

    /// A foreground viewer interrupted by the app switcher must not keep
    /// receiving media. Close without the explicit Disconnect command so
    /// a saved quick-connect host can enter its bounded recovery window.
    public func suspendViewer() {
        io.async { [self] in
            guard !host, !stopped else { return }
            lost("Viewer paused.")
        }
    }
    // A view disappearing, its task being cancelled, or a listener being
    // refreshed is not a viewer request to end standby on the other device.
    public func detach() {
        if host { stop() } else { suspendViewer() }
    }

    public func stop() {
        io.async { [self] in
            guard !stopped else { return }
            // Send intentional teardown over the authenticated control channel.
            // Revoke locally before waiting for either socket to drain.
            let answering = phase == .requesting && macInitiates && !host && passphraseAttempts != 0
            if phase == .active || answering, let c = control, let data = try? channel?.seal(.disconnect) {
                control = nil
                let video = stream
                stream = nil
                c.send(content: data, completion: .contentProcessed { _ in })
                // A completed local write is not delivery. Give the peer time to
                // consume the stop before a media EOF can trigger recovery.
                io.asyncAfter(deadline: .now() + 0.5) {
                    c.cancel()
                    video?.cancel()
                }
            }
            finish("Sharing stopped.")
        }
    }

    private func lost(_ reason: String) {
        guard !stopped else { return }
        canRecover.withLock { $0 = true }
        finish(reason)
    }

    private func finish(_ reason: String) {
        guard !stopped else { return }
        stopped = true
        discardPendingPair()
        #if os(macOS)
            desktopInput.release()
        #endif
        permissions.withLock { $0 = Permissions() }
        voiceSink.withLock { $0 }?(nil)
        voiceSink.withLock { $0 = nil }
        soundSink.withLock { $0 = nil }
        releaseHost()
        state.withLock { $0 = .ended(reason) }
        display.withLock { $0 = nil }
        listener?.cancel()
        alternate?.cancel()
        control?.cancel()
        stream?.cancel()
        ticket.removeAll()
    }
    private func releaseHost() {
        if host { Self.owner.withLock { [id] in if $0 == id { $0 = nil } } }
    }
    deinit {
        #if os(macOS)
            desktopInput.release()
        #endif
        if let removal { NotificationCenter.default.removeObserver(removal) }
        releaseHost()
        listener?.cancel()
        alternate?.cancel()
        control?.cancel()
        stream?.cancel()
    }

    private func start(_ connection: NWConnection, bulk: Bool) {
        guard !stopped else {
            connection.cancel()
            return
        }
        if bulk { stream = connection } else { control = connection }
        connection.stateUpdateHandler = { [weak self, weak connection] status in
            guard let self, let connection, !self.stopped else { return }
            switch status {
            case .ready:
                self.hint.withLock { $0 = nil }
                if self.listening {
                    do { try self.ready(connection, bulk: bulk) } catch { self.finish(String(describing: error)) }
                } else {
                    connection.requestEstablishmentReport(queue: self.io) { [weak self, weak connection] report in
                        guard let self, let connection, !self.stopped else { return }
                        guard let report, !report.usedProxy, report.proxyEndpoint == nil else {
                            self.finish("Direct connection unavailable. Proxy routes are disabled.")
                            return
                        }
                        do { try self.ready(connection, bulk: bulk) } catch {
                            self.finish(String(describing: error))
                        }
                    }
                }
            case .waiting(let reason):
                if connection.currentPath?.unsatisfiedReason == .localNetworkDenied {
                    self.hint.withLock {
                        $0 = "Allow Horizon to use the Local Network on this device. The firewall can stay on."
                    }
                } else if case .posix(.ECONNREFUSED) = reason {
                    self.lost("The other device is not listening. Start waiting there first.")
                }
            case .failed(.tls):
                self.finish("Couldn’t verify the secure connection. Check the pairing on both devices.")
            case .failed(let reason):
                self.lost(
                    "Connection failed (\(reason.errorCode)). Check the route and Local Network access on both devices."
                )
            case .cancelled: self.lost("Disconnected.")
            default: break
            }
        }
        connection.start(queue: io)
    }
    private func send(_ c: NWConnection, _ data: Data) {
        c.send(
            content: data,
            completion: .contentProcessed { [weak self] error in
                if error != nil { self?.lost("Send failed.") }
            })
    }
    private func read(
        _ c: NWConnection, _ n: Int, _ body: @escaping @Sendable (PrivateSession, Data) throws -> Void
    ) {
        c.receive(minimumIncompleteLength: n, maximumLength: n) { [weak self] data, _, complete, error in
            guard let self, !self.stopped else { return }
            guard error == nil, let data, data.count == n else {
                self.lost("Peer disconnected.")
                return
            }
            do { try body(self, data) } catch { self.finish("Invalid session message.") }
        }
    }
    private func ready(_ c: NWConnection, bulk: Bool) throws {
        if let expectedServicePort {
            guard case .hostPort(_, let port) = c.currentPath?.remoteEndpoint, port.rawValue == expectedServicePort
            else {
                throw Failure.invalid("The nearby address changed. Start a new connection.")
            }
        }
        if routedChannel {
            guard LANInterface.routed(c) else {
                lost("No private route between these devices.")
                return
            }
            c.pathUpdateHandler = { [weak self, weak c] _ in
                guard let c, LANInterface.routed(c) else {
                    self?.lost("Direct route lost.")
                    return
                }
            }
        }
        if !testing && !routedChannel {
            let nearby = nearbyEnabled
            guard nearby ? LANInterface.nearby(c) : LANInterface.verify(c) else {
                if secret.isStored {
                    lost("Local network changed.")
                    return
                }
                throw Failure.invalid("Use the same local network to pair these devices.")
            }
            c.pathUpdateHandler = { [weak self, weak c] _ in
                guard let c, nearby ? LANInterface.nearby(c) : LANInterface.verify(c) else {
                    self?.lost("Local network changed.")
                    return
                }
            }
        }
        let binding = try MediaProtection.binding(c)
        if !bulk {
            let tag = MediaProtection.proof("compare-v1", binding, Data(), key: secret.key)
            let number: UInt32 = try tag.read(0)
            comparison.withLock { $0 = String(format: "%06u", number % 1_000_000) }
        }
        let prefix = Data([72, 90, 3, macInitiates ? 1 : 0])
        if host && !bulk {
            read(c, 4 + MediaProtection.publicSize + 48) { session, data in
                let message = try MediaProtection.verify(
                    data, role: "viewer", binding: binding, key: session.secret.key)
                guard message.starts(with: prefix) else { throw Failure.invalid("Version") }
                let key = try XWingMLKEM768X25519.PublicKey(rawRepresentation: Data(message.dropFirst(4)))
                let context = try HPKE.Sender(
                    recipientKey: key, ciphersuite: MediaProtection.suite, info: prefix + binding)
                session.channel = try ControlChannel(host: true) {
                    try context.exportSecret(context: $0, outputByteCount: $1)
                }
                session.sender = context
                session.reply = context.encapsulatedKey
                session.state.withLock { $0 = .approval }
                if session.returning.fastConnect { session.approve() }
                if !session.macInitiates { session.monitor(c) }
            }
        } else if host {
            read(c, 48) { session, data in
                guard
                    HMAC<SHA384>.isValidAuthenticationCode(
                        data, authenticating: Data("media".utf8) + binding + session.ticket,
                        using: session.secret.key)
                else {
                    throw Failure.invalid("Binding")
                }
                session.listener?.cancel()
                session.ticket.removeAll()
                session.activate()
                session.produce()
            }
        } else if !bulk {
            let key = try XWingMLKEM768X25519.PrivateKey.generate()
            let message = prefix + key.publicKey.rawRepresentation
            send(c, message + MediaProtection.proof("viewer", binding, message, key: secret.key))
            read(c, 32 + MediaProtection.encapsulatedSize + 48) { session, data in
                let answer = try MediaProtection.verify(
                    data, role: "host", binding: binding, key: session.secret.key)
                if session.secret.isStored { session.comparison.withLock { $0 = nil } }
                session.ticket = Data(answer.prefix(32))
                session.recipient = try HPKE.Recipient(
                    privateKey: key, ciphersuite: MediaProtection.suite,
                    info: prefix + binding, encapsulatedKey: Data(answer.dropFirst(32)))
                guard let rx = session.recipient else { throw Failure.invalid("Missing HPKE") }
                session.channel = try ControlChannel(host: false) {
                    try rx.exportSecret(context: $0, outputByteCount: $1)
                }
                if session.macInitiates {
                    session.send(c, Data([1]))
                } else {
                    let tls = try session.identity.parameters(peer: session.pin, queue: session.io)
                    session.start(NWConnection(to: session.endpoint, using: tls), bulk: true)
                }
                session.monitor(c)
            }
        } else {
            listener?.cancel()
            send(c, MediaProtection.proof("media", binding, ticket, key: secret.key))
            ticket.removeAll()
            activate()
            receiveFrame()
        }
    }
    private var channel: ControlChannel?
    private let permissions = OSAllocatedUnfairLock(initialState: Permissions())
    private let demoPointer = OSAllocatedUnfairLock<CGPoint?>(initialState: nil)
    private let receivedInputs = OSAllocatedUnfairLock(initialState: 0)
    private let soundSink = OSAllocatedUnfairLock<(@Sendable (Data) -> Void)?>(initialState: nil)
    private let voiceSink = OSAllocatedUnfairLock<(@Sendable (Data?) -> Void)?>(initialState: nil)
    private var queuedAudio = 0, queuedCommands = 0
    private var lastFrame = now()
    private var inDisplayMode = false
    #if os(macOS)
        private let desktopInput = DesktopInput()
        func shareAudio(_ enabled: Bool) {
            io.async { [self] in
                guard host, inDisplayMode, showingDisplay, phase == .active else { return }
                var grants = permissions.withLock { $0 }
                grants.sound = enabled
                setGrants(grants)
            }
        }
        func selectDisplay(_ id: CGDirectDisplayID, sound: Bool) {
            io.async { [self] in
                guard host, !testing, phase == .active else { return }
                desktopInput.release()
                desktopInput.display = id
                inDisplayMode = true
                setGrants(Permissions(sound: sound))
            }
        }
    #endif
    public var autoStandbyReported: Bool { permissions.withLock { $0.autoStandby == true } }
    public func reportAutoStandby(_ enabled: Bool) {
        io.async { [self] in
            guard host, phase == .active, enabled != autoStandbyReported else { return }
            var value = permissions.withLock { $0 }
            value.autoStandby = enabled
            setGrants(value)
        }
    }
    public var controlEnabled: Bool { permissions.withLock { $0.control != nil } }
    public var voiceEnabled: Bool { permissions.withLock { $0.voice != nil } }
    public var soundEnabled: Bool { permissions.withLock { $0.sound } }
    public var inputCount: Int { receivedInputs.withLock { $0 } }
    public func receiveSound(_ sink: (@Sendable (Data) -> Void)?) { soundSink.withLock { $0 = sink } }
    public func receiveVoice(_ sink: (@Sendable (Data?) -> Void)?) {
        io.async { [self] in
            guard host, phase == .active else { return }
            voiceSink.withLock { $0 }?(nil)
            voiceSink.withLock { $0 = sink }
            var value = permissions.withLock { $0 }
            value.voice = sink == nil ? nil : UUID()
            setGrants(value)
        }
    }
    public func sendSound(_ pcm: Data) {
        guard host, soundEnabled, !pcm.isEmpty, pcm.count <= 3840 else { return }
        io.async { [self] in if soundEnabled { write(.sound(pcm), audio: true) } }
    }
    public func sendVoice(_ pcm: Data?) {
        guard !host, let grant = permissions.withLock({ $0.voice }) else { return }
        io.async { [self] in
            guard permissions.withLock({ $0.voice }) == grant else { return }
            if let pcm {
                if !pcm.isEmpty, pcm.count <= 3840 { write(.voice(grant, pcm), audio: true) }
            } else {
                write(.mute(grant))
            }
        }
    }
    private func setGrants(_ value: Permissions) {
        permissions.withLock { $0 = value }
        write(.permissions(value))
    }
    public func allowControl(_ enabled: Bool, forDisplay: Bool = false) {
        io.async { [self] in
            guard host, phase == .active else { return }
            // A stale demo button may still be visible while the picker completes.
            // Only the separate, explicit desktop confirmation grants system input.
            guard !enabled || (forDisplay == inDisplayMode && (inDisplayMode || synthetic)) else { return }
            #if os(macOS)
                desktopInput.release()
                if enabled && inDisplayMode && (!showingDisplay || !desktopInput.available) { return }
            #endif
            var value = permissions.withLock { $0 }
            value.control = enabled ? UUID() : nil
            setGrants(value)
        }
    }
    public func input(_ value: RemoteInput) {
        guard !host, value.valid, let grant = permissions.withLock({ $0.control }) else { return }
        let timestamp = now()
        event("Input dispatch", timestamp)
        io.async { [self] in
            guard permissions.withLock({ $0.control }) == grant else { return }
            if case .pointer(.move, _, _) = value, ms(timestamp) > 24 || queuedCommands > 8 { return }
            write(.input(grant, value))
        }
    }
    private func write(_ value: Command, audio: Bool = false) {
        guard !stopped, let control, phase == .active else { return }
        if audio && queuedAudio >= 3 { return }
        guard queuedCommands < 64 else {
            lost("Slow control channel.")
            return
        }
        do {
            guard let data = try channel?.seal(value) else { throw Failure.invalid("Missing control protection") }
            bytesInWindow += data.count
            queuedCommands += 1
            if audio { queuedAudio += 1 }
            control.send(
                content: data,
                completion: .contentProcessed { [weak self] error in
                    guard let self else { return }
                    self.queuedCommands -= 1
                    if audio { self.queuedAudio -= 1 }
                    if error != nil { self.lost("Control channel disconnected.") }
                })
        } catch { finish("Cannot send command.") }
    }
    private func monitor(_ c: NWConnection) {
        read(c, 2) { session, header in
            let n = Int(try header.read(0) as UInt16)
            guard (29...ControlChannel.maximum).contains(n) else { throw Failure.invalid("Command size") }
            session.read(c, n) { peer, record in
                guard let message = try peer.channel?.open(record) else {
                    throw Failure.invalid("Control channel")
                }
                try peer.handle(message)
                guard !peer.stopped else { return }
                peer.lastActivity = now()
                peer.monitor(c)
            }
        }
    }
    private func handle(_ message: Command) throws {
        if phase == .requesting && macInitiates {
            switch message {
            case .disconnect where host && standby != nil:
                finish("The viewer cancelled remote access.")
                return
            case .standbyChallenge(let salt, let count) where !host:
                // A LAN-only pairing may answer the saved Mac on the same
                // verified subnet. It never authorizes nearby or routed access.
                let localPair =
                    secret.isStored && !testing && !routedChannel && !nearbyEnabled
                    && control.map(LANInterface.verify) == true
                guard secret.acceptsRemote || localPair || synthetic, passphraseSalt == nil, ticket.count == 32,
                    salt.count == 32,
                    (1...3).contains(count)
                else { throw Failure.invalid("Unexpected passphrase request.") }
                passphraseSalt = salt
                prompt.withLock { $0 = count }
                return
            case .standbyProof(let proof) where host:
                guard checkingStandby, let standby, standby.available, ticket.count == 32 else {
                    throw Failure.invalid("Unexpected response.")
                }
                if standby.verify(proof, ticket: ticket) {
                    checkingStandby = false
                    prompt.withLock { $0 = 0 }
                    try openMedia()
                } else if standby.available {
                    try sendChallenge(standby)
                } else {
                    checkingStandby = false
                    if let control, let record = try channel?.seal(.standbyDenied) {
                        control.send(
                            content: record,
                            completion: .contentProcessed { [weak self] _ in
                                self?.finish("Remote standby stopped after three failed attempts.")
                            })
                    } else {
                        finish("Remote standby stopped.")
                    }
                }
                return
            case .standbyDenied where !host && passphraseAttempts == -1:
                finish("Remote standby ended. Set it up again on the Mac.")
                return
            default: break
            }
        }
        if case .heartbeat(let device) = message {
            if host, let device, ["iPhone", "iPad", "Mac"].contains(device) {
                metrics.withLock { if $0.device == "Viewer" { $0.device = device } }
            }
            return
        }
        guard phase == .active else { throw Failure.invalid("No active session") }
        let grants = permissions.withLock { $0 }
        switch message {
        case .disconnect: finish("The other device ended the session.")
        case .pairing(let step): try handlePair(step)
        case .permissions(let value) where !host:
            permissions.withLock { $0 = value }
        case .input(let grant, let action) where host:
            guard grant == grants.control, action.valid else { return }
            let id = receivedInputs.withLock {
                $0 += 1
                return $0
            }
            event("Host input", UInt64(id))
            if inDisplayMode {
                #if os(macOS)
                    guard showingDisplay, !testing, desktopInput.available else {
                        allowControl(false)
                        return
                    }
                    desktopInput.handle(action)
                #endif
            } else if case .pointer(_, let x, let y) = action {
                demoPointer.withLock { $0 = CGPoint(x: x, y: y) }
            }
        case .sound(let data) where !host:
            guard grants.sound, data.count <= 3840, data.count % 2 == 0 else { return }
            soundSink.withLock { $0 }?(data)
        case .voice(let grant, let data) where host:
            guard grants.voice == grant, data.count <= 3840, data.count % 2 == 0 else { return }
            voiceSink.withLock { $0 }?(data)
        case .mute(let grant) where host:
            if grants.voice == grant { voiceSink.withLock { $0 }?(nil) }
        default: throw Failure.invalid("Unexpected control message")
        }
    }
    public func offerPairing(_ preferences: ViewerSettings) {
        io.async { [self] in
            guard host, canPair, pairing == .idle, preferences.fastConnect else { return }
            let fresh = PairSecret()
            pairingDraft = (fresh, preferences.normalized())
            pairStatus.withLock { $0 = .waiting }
            write(.pairing(.offer(fresh.phrase, preferences.remote)))
            expirePairing()
        }
    }
    private var canPair: Bool {
        phase == .active && !synthetic && !secret.isStored && macInitiates && !routeAllowed && !showingDisplay
    }
    private func expirePairing() {
        io.asyncAfter(deadline: .now() + 45) { [weak self] in
            guard let self, self.phase == .active, self.pairingDraft != nil else { return }
            self.finish("Pairing timed out. Start again on both devices.")
        }
    }
    public func respondToPairing(accept: Bool) {
        io.async { [self] in
            guard !host, canPair, case .offer = pairing, let (fresh, settings) = pairingDraft else { return }
            guard accept else {
                discardPendingPair()
                pairStatus.withLock { $0 = .once }
                write(.pairing(.decline))
                return
            }
            do {
                if let replacingMac {
                    try replacingMac.replaceViewerPair(peer: pin, with: fresh, remote: settings.remote)
                } else if !testing {
                    try fresh.persist(peer: pin, host: false, acceptsRemote: settings.remote)
                }
                pendingRecord = true
                pairStatus.withLock { $0 = .waiting }
                write(.pairing(.stored))
            } catch { failPairing() }
        }
    }
    private func failPairing() {
        discardPendingPair()
        pairStatus.withLock { $0 = .failed }
        write(.pairing(.abort))
    }
    private func discardPendingPair() {
        defer {
            pairingDraft = nil
            pendingRecord = false
        }
        guard !testing, pendingRecord, let (fresh, _) = pairingDraft,
            let record = try? PairSecret.restore(host: host), record.0 == pin, record.1.key == fresh.key
        else { return }
        if let replacingMac {
            try? replacingMac.undoViewerReplacement(peer: pin, pending: fresh)
        } else {
            try? PairSecret.discard(host: host)
        }
    }
    private func completePairing() {
        savedKey.withLock { $0 = pairingDraft?.0.key }
        pendingRecord = false
        pairingDraft = nil
        pairStatus.withLock { $0 = .saved }
    }
    private func handlePair(_ step: PairMessage) throws {
        guard canPair else { throw Failure.invalid("Pair locally before sharing.") }
        switch (host, pairing, step) {
        case (false, .idle, .offer(let phrase, let remote)):
            var settings = ViewerSettings()
            settings.remote = remote
            let fresh = try PairSecret(phrase: phrase)
            guard fresh.key != secret.key else { throw Failure.invalid("New pairing required.") }
            pairingDraft = (fresh, settings)
            pairStatus.withLock { $0 = .offer(remote) }
            expirePairing()
        case (true, .waiting, .decline) where !pendingRecord:
            discardPendingPair()
            pairStatus.withLock { $0 = .once }
        case (true, .waiting, .stored) where !pendingRecord:
            guard let (fresh, _) = pairingDraft else { throw Failure.invalid("Missing pairing offer") }
            do {
                // Stage only a local identity. A crash or interrupted commit
                // must never leave an automatic display or input grant.
                if !testing { try fresh.persist(peer: pin, host: true) }
                pendingRecord = true
                write(.pairing(.commit))
            } catch { failPairing() }
        case (false, .waiting, .commit) where pendingRecord && !acknowledgedPair:
            acknowledgedPair = true
            write(.pairing(.confirmed))
        case (true, .waiting, .confirmed) where pendingRecord:
            guard let (fresh, settings) = pairingDraft else { throw Failure.invalid("Missing pairing offer") }
            do {
                if !testing { try fresh.update(peer: pin, owner: identity.fingerprint, settings: settings) }
                completePairing()
                write(.pairing(.saved))
            } catch { failPairing() }
        case (false, .waiting, .saved) where pendingRecord && acknowledgedPair:
            completePairing()
        case (_, .waiting, .abort):
            discardPendingPair()
            pairStatus.withLock { $0 = .failed }
        default: throw Failure.invalid("Unexpected pairing step.")
        }
    }
    private func activate() {
        guard !checkingStandby, passphraseSalt == nil, standby?.available != false else {
            finish("Remote access expired.")
            return
        }
        prompt.withLock { $0 = 0 }
        alternate?.cancel()
        lastActivity = now()
        lastFrame = now()
        state.withLock { $0 = .active }
        heartbeat()
    }
    private func heartbeat() {
        guard !stopped else { return }
        if let standby, !standby.available {
            stop()
            return
        }
        #if os(macOS)
            if host && inDisplayMode && controlEnabled && !desktopInput.available {
                desktopInput.release()
                var value = permissions.withLock { $0 }
                value.control = nil
                setGrants(value)
            }
        #endif
        // The system display picker can stay open without transmitting frames.
        // Control heartbeats still enforce liveness while the user decides.
        let choosing = !synthetic && frames == 0 && !showingDisplay
        guard ms(lastActivity) < 3500, ms(lastFrame) < (choosing ? 120_000 : 4000) else {
            lost("Peer timed out.")
            return
        }
        if host, let stream {
            let stamp = now()
            if let report {
                let duration = Double(stamp - windowStart) / 1e9
                let rate = Double(bytesInWindow) * 8 / max(0.001, duration) / 1e6
                let delay = frameCount > 0 ? frameTotal / Double(frameCount) : nil
                let path = stream.currentPath
                let interface =
                    routedChannel
                    ? "Private route"
                    : nearbyEnabled && path?.usesInterfaceType(.wifi) == true
                        && path.map({ path in
                            if case .hostPort(.ipv6(let peer), _) = path.remoteEndpoint { return peer.isLinkLocal }
                            return false
                        }) == true
                        ? "Nearby Wi-Fi"
                        : path?.usesInterfaceType(.wifi) == true
                            ? "Wi-Fi"
                            : path?.usesInterfaceType(.wiredEthernet) == true
                                ? "Ethernet"
                                : path?.usesInterfaceType(.loopback) == true
                                    ? "Loopback"
                                    : path?.usesInterfaceType(.cellular) == true ? "Cellular" : "Network"
                metrics.withLock {
                    $0.interface = interface
                    $0.megabits = rate
                    $0.frameDelay = delay
                }
                report.collect(queue: io) { [weak self] value in
                    let rtt = value.aggregatePathReport.transportSmoothedRTT * 1000
                    self?.metrics.withLock { $0.rtt = rtt.isFinite && rtt > 0 ? rtt : nil }
                }
            }
            report = stream.startDataTransferReport()
            windowStart = stamp
            bytesInWindow = 0
            frameCount = 0
            frameTotal = 0
        }
        write(.heartbeat(device: deviceType))
        io.asyncAfter(deadline: .now() + 1) { [weak self] in self?.heartbeat() }
    }

    // One frame in flight. An ACK after decode or native rendering submission limits queued work independently
    // of TCP buffering. This intentionally trades throughput for a bounded LAN demo.
    private func produce() {
        guard !stopped else { return }
        if !synthetic && display.withLock({ $0 == nil }) {
            io.asyncAfter(deadline: .now() + 0.05) { [weak self] in self?.produce() }
            return
        }
        sequence += 1
        nextFrame = now() + 16_666_666
        media.async { [weak self, id = sequence] in
            guard let self, self.phase == .active else { return }
            do {
                let data = try autoreleasepool {
                    if self.encoder == nil {
                        self.encoder = try Encoder(quality: self.quality)
                        if self.synthetic { self.scene = try Scene() }
                    }
                    let stamp = now()
                    let selected = self.display.withLock { $0 }
                    let frame: Frame
                    if let selected {
                        frame = selected
                    } else if self.synthetic, let scene = self.scene {
                        frame = try scene.draw(
                            id: id, stamp: stamp, speed: 2, pointer: self.demoPointer.withLock { $0 })
                    } else {
                        throw Failure.invalid("Choose a display before streaming.")
                    }
                    let firstDisplay = selected != nil && !self.showingDisplay
                    let audio = selected == nil ? Tone.samples(id) : Data(count: Packet.audioBytes)
                    var packet = try self.encoder!.compress(
                        frame.buffer, id: id, stamp: stamp, force: id == 1 || firstDisplay, audio: audio)
                    packet.display = selected != nil
                    if firstDisplay { self.live.withLock { $0 = true } }
                    return try packet.framed()
                }
                self.io.async {
                    guard !self.stopped, let c = self.stream else { return }
                    do {
                        guard let ciphertext = try self.sender?.seal(data) else {
                            throw Failure.invalid("Missing sender")
                        }
                        var record = Data()
                        record.put(UInt32(ciphertext.count))
                        record.append(ciphertext)
                        self.bytesInWindow += record.count
                        self.send(c, record)
                    } catch {
                        self.finish("Media protection failed.")
                        return
                    }
                    let sentAt = now()
                    self.read(c, 1) { session, ack in
                        guard ack.first == 1 else { throw Failure.invalid("ACK") }
                        session.frameTotal += ms(sentAt)
                        session.frameCount += 1
                        session.lastFrame = now()
                        session.counts.withLock { $0.0 += 1 }
                        session.io.asyncAfter(deadline: DispatchTime(uptimeNanoseconds: session.nextFrame)) {
                            [weak session] in
                            session?.produce()
                        }
                    }
                }
            } catch { self.io.async { self.finish("Video encoder failed.") } }
        }
    }
    private func receiveFrame() {
        guard !stopped, let c = stream else { return }
        read(c, 4) { session, header in
            let length = Int(try header.read(0) as UInt32)
            try Packet.validate(length - 20)
            session.read(c, length) { viewer, data in
                guard let plaintext = try viewer.recipient?.open(data),
                    Int(try plaintext.read(0) as UInt32) == plaintext.count - 4
                else { throw Failure.invalid("Invalid record") }
                let packet = try Packet.parse(plaintext.dropFirst(4))
                guard viewer.synthetic || packet.display else {
                    throw Failure.invalid("Expected a shared display.")
                }
                guard packet.id == viewer.sequence + 1 else { throw Failure.invalid("Sequence") }
                viewer.lastFrame = now()
                viewer.sequence = packet.id
                if let video = viewer.liveVideo {
                    Task { @MainActor in
                        guard viewer.phase == .active else { return }
                        do {
                            let submitted = try video.enqueue(packet)
                            viewer.acknowledge(packet, on: c, displayed: submitted)
                        } catch {
                            viewer.io.async { viewer.finish("Invalid video format.") }
                        }
                    }
                } else {
                    viewer.media.async {
                        guard viewer.phase == .active else { return }
                        do {
                            guard let frame = try viewer.decoder.decode(packet) else {
                                throw Failure.invalid("Decoder")
                            }
                            guard viewer.phase == .active else { return }
                            _ = viewer.sink?(Frame(buffer: frame.buffer, id: frame.id, stamp: 0))
                            viewer.acknowledge(packet, on: c, displayed: true)
                        } catch { viewer.io.async { viewer.finish("Invalid video.") } }
                    }
                }
            }
        }
    }

    private func acknowledge(_ packet: Packet, on connection: NWConnection, displayed: Bool) {
        io.async { [self] in
            guard !stopped, phase == .active else { return }
            if displayed {
                live.withLock { $0 = packet.display }
                let rms = Tone.rms(packet.audio)
                counts.withLock { $0 = ($0.0 + 1, rms) }
            }
            send(connection, Data([1]))
            receiveFrame()
        }
    }
}
