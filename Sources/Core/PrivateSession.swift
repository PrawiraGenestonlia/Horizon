import CoreGraphics
import CoreVideo
import CryptoKit
import Foundation
import Network
import os

/// Owned by the session’s serial I/O queue. Only the first pending read
/// can claim a stream. Cancellation invalidates callbacks before closing it.
struct PendingDirectStreams {
    private var streams = [NWConnection]()

    mutating func insert(_ stream: NWConnection) -> Bool {
        guard streams.count < 3, !contains(stream) else { return false }
        streams.append(stream)
        return true
    }

    func contains(_ stream: NWConnection) -> Bool { streams.contains { $0 === stream } }

    @discardableResult mutating func take(_ stream: NWConnection) -> Bool {
        guard let index = streams.firstIndex(where: { $0 === stream }) else { return false }
        streams.remove(at: index)
        return true
    }

    mutating func discard() {
        let abandoned = streams
        streams.removeAll()
        for stream in abandoned { stream.cancel() }
    }
}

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
    private let monitorPaired = OSAllocatedUnfairLock(initialState: false)
    public var monitorPairComplete: Bool { monitorPaired.withLock { $0 } }
    private var offeredMonitor = false
    private let preview = OSAllocatedUnfairLock<PairingPreview?>(initialState: nil)
    public var proposedAccess: PairingPreview? { preview.withLock { $0 } }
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
    private let firstBinding: Bool
    private let monitorOnlyHost: Bool
    private let bindingPrompt = OSAllocatedUnfairLock(initialState: false)
    public var needsBindingKey: Bool { bindingPrompt.withLock { $0 } }
    private var bindingSalt: Data?
    private let prompt = OSAllocatedUnfairLock(initialState: 0)
    public var unlockAttempts: Int { prompt.withLock { $0 } }
    private var unlockSalt: Data?
    private let currentSalt = OSAllocatedUnfairLock<Data?>(initialState: nil)
    public let viewerRoute: String?
    public var unlockChallenge: Data? { currentSalt.withLock { $0 } }
    private let enrollment = OSAllocatedUnfairLock<Data?>(initialState: nil)
    public var enrollmentKey: Data? { enrollment.withLock { $0 } }

    // The host can only approve a public key from this active local
    // pairing. Receipt never grants access or changes stored preferences.
    private var canEnroll: Bool {
        phase == .active && !stopped && !testing && !routedChannel && standby == nil
            && control.map(LANInterface.verify) == true && stream.map(LANInterface.verify) == true
    }
    #if os(macOS)
        /// Run on the transport queue so the verified path, approved source and
        /// saved peer must all still match when the first local share is committed.
        public func rememberConnection(settings: ViewerSettings, selected: UUID) async throws -> RemoteStandby {
            try await withCheckedThrowingContinuation { continuation in
                io.async { [self] in
                    do {
                        guard host, canEnroll, !windowOnly,
                            firstBinding
                                ? (!inDisplayMode && !showingDisplay && returning == settings)
                                : (inDisplayMode && showingDisplay),
                            let publicKey = enrollmentKey,
                            let (_, pair) = try PairSecret.restore(host: true, peer: pin),
                            pairedWith(pair), pair.settings(for: identity.fingerprint) == settings,
                            settings.canRememberConnection(
                                selected: selected, localApproval: true, alreadyBound: pair.hasBiometricGrant)
                        else { throw Failure.invalid("Reconnect on the same Wi-Fi to save this device.") }
                        let gate = try RemoteStandby(
                            publicKey: publicKey, peer: pin, pairing: pair, display: selected,
                            hours: nil, automatic: true, localOnly: !settings.remote
                        ).save(owner: identity.fingerprint, firstBinding: firstBinding)
                        continuation.resume(returning: gate)
                    } catch { continuation.resume(throwing: error) }
                }
            }
        }
    #endif

    public func offerBiometricKey(_ publicKey: Data) {
        io.async { [self] in
            guard !host, canEnroll, publicKey.count == 65 else { return }
            enrollment.withLock { $0 = publicKey }
        }
    }
    private var checkingStandby = false
    private let controlProof = OSAllocatedUnfairLock(initialState: false)
    var verifiedControl: Bool { controlProof.withLock { $0 } }
    // The control queue owns this request. No transition to media or input is allowed.
    private var statusOnly = false
    private var snapshotSent = false
    private let check = OSAllocatedUnfairLock(initialState: false)
    public struct MonitorReading: Sendable {
        public let sample: ServerVitals
        public let received: Date
        public let live: Bool
        public let awayRoute: AwayCheck.Route?
        public let observedAt = ContinuousClock.now
        fileprivate var taskAlert: TaskAlertOffer?
    }
    public var currentTaskAlert: TaskAlertOffer? {
        guard let reading, reading.live, reading.sample.task?.canRemind == true,
            let offer = reading.taskAlert,
            offer.isCurrent(for: TaskAlerts.production, age: reading.observedAt.duration(to: .now))
        else { return nil }
        return offer
    }
    public func followTask(_ id: UUID, token: Data?) {
        io.async { [weak self] in
            guard let self, !self.host, self.monitoring, self.statusOnly, !self.stopped, !self.holding,
                !self.testing, self.currentTaskAlert?.id == id, let control = self.control,
                token.map({ (16...128).contains($0.count) && self.currentTaskAlert?.atCapacity != true }) ?? true,
                let bytes = try? self.channel?.seal(.alertOnce(id, token, production: TaskAlerts.production))
            else { return }
            self.send(control, bytes)
        }
    }
    private let statusReply = OSAllocatedUnfairLock<MonitorReading?>(initialState: nil)
    public var checkingStatus: Bool { check.withLock { $0 } }
    private let pathDescription = OSAllocatedUnfairLock(initialState: "")
    public var readingRoute: String { pathDescription.withLock { $0 } }
    private let mobileVideo = OSAllocatedUnfairLock<AwayCheck.Sample?>(initialState: nil)
    public var lastMobileVideo: AwayCheck.Sample? { mobileVideo.withLock { $0 } }

    // Run on io with the channel which delivered this sample. The WebSocket
    // carrier hides its actual interface. Only label its observed default.
    private func awayRoute(_ connection: NWConnection?) -> AwayCheck.Route? {
        guard !host, !testing, secret.isStored else { return nil }
        let path = connection?.currentPath
        let network = mobilePath?.currentPath
        return .observed(
            fallback: usingFallback,
            cellularPath: path?.status == .satisfied && path?.usesInterfaceType(.cellular) == true
                && path?.usesInterfaceType(.wifi) == false,
            mobileDefault: network?.status == .satisfied && network?.usesInterfaceType(.cellular) == true
                && network?.usesInterfaceType(.wifi) == false
                && network?.usesInterfaceType(.wiredEthernet) == false)
    }
    public var reading: MonitorReading? { statusReply.withLock { $0 } }
    public var snapshot: ServerVitals? { reading?.sample }
    // Owned by io. A live reader has exactly one request in flight. Status
    // channels never enter .active or get a media, input or file grant.
    private var monitoring = false
    private var nextPending = false
    private var monitorSequence = 0

    // Both ends keep the original authenticated sockets. A pause never
    // outlives the channel, transfers to a new route or changes any grant.
    // All transitions are serialized with control messages on io.
    private var pauseSupported = false
    private var pause: (id: UUID, window: ViewerReturnWindow)?
    private var returningID: UUID?
    private let parked = OSAllocatedUnfairLock(initialState: false)
    public var viewerPaused: Bool { parked.withLock { $0 } }
    private var holding: Bool { pause != nil || returningID != nil }

    private let routeAllowed: Bool
    private let nearbyEnabled: Bool
    private let expectedServicePort: UInt16?
    private var alternate: NWListener?
    private let privateReady = OSAllocatedUnfairLock(initialState: false)
    public var hasPrivateListener: Bool { privateReady.withLock { $0 } }
    private var alternateRoute = false
    private var bridge: FallbackBridge?
    private var bridgeEndpoint: NWEndpoint?
    private let viaBridge = OSAllocatedUnfairLock(initialState: false)
    private let fallbackMeter = OSAllocatedUnfairLock<FallbackUsage?>(initialState: nil)
    private let reachedLimit = OSAllocatedUnfairLock(initialState: false)
    public var fallbackEndedAtLimit: Bool { reachedLimit.withLock { $0 } }
    public var fallbackUsage: FallbackUsage? { fallbackMeter.withLock { $0 } }
    public var usingFallback: Bool { viaBridge.withLock { $0 } }
    private var routedChannel: Bool { routeAllowed || alternateRoute || direct != nil || bridge != nil }
    private var direct: DirectPath?
    private var group: NWConnectionGroup?
    private var pendingDirect = PendingDirectStreams()
    private var internetListener: NWListener?
    private var lookup: Task<Void, Never>?
    private var lookupMonitor: NWPathMonitor?
    private var lookupNetwork = DiscoveryNetwork.Watch()
    private var mobilePath: NWPathMonitor?
    private var currentNetwork = DiscoveryNetwork.Watch()
    private let switched = OSAllocatedUnfairLock(initialState: false)
    public var changedNetwork: Bool { switched.withLock { $0 } }
    private var lastRouteChange: ContinuousClock.Instant?
    private func observeMobilePath() {
        #if os(iOS)
            guard !host, !testing, secret.isStored, mobilePath == nil else { return }
            let watch = NWPathMonitor()
            mobilePath = watch
            watch.pathUpdateHandler = { [weak self] path in
                guard let self, !self.stopped,
                    self.currentNetwork.changed(to: DiscoveryNetwork.active(path), includeLoss: true)
                else { return }
                self.lastRouteChange = .now
            }
            watch.start(queue: io)
        #endif
    }
    private var recentlyChanged: Bool {
        lastRouteChange.map { $0.duration(to: .now) < .seconds(25) } ?? false
    }
    private let usingInternet = OSAllocatedUnfairLock(initialState: false)
    public var internetConnected: Bool { usingInternet.withLock { $0 } }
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
    private var compactDesktop = false
    private var frameCount = 0
    private var startedWindowWithVideo = false
    private let deviceType: String?
    private let deviceName: String?
    private var nameAnnouncements = 0
    private let viewerPreset: Int?
    private let selectedPreset = OSAllocatedUnfairLock<Int?>(initialState: nil)
    var workspaceQuality: StreamQuality { selectedPreset.withLock { StreamQuality.workspace($0) } }
    func privateWindowQuality(for size: CGSize) -> StreamQuality {
        selectedPreset.withLock { StreamQuality.forWindow(size: size, viewer: $0, fallback: quality) }
    }
    public let returning: ViewerSettings
    public let quality: StreamQuality
    private let tuning = OSAllocatedUnfairLock(initialState: (cap: 0, fps: 60, maximum: false, smooth: false))
    public func tuneVideo(cap: Int, fps: Int, maximum: Bool = false, smoothLocal: Bool = false) {
        tuning.withLock {
            $0 = (min(StreamPolicy.localLimit, max(0, cap)), fps == 30 ? 30 : 60, maximum, smoothLocal)
        }
    }
    // All path validation and scheduling run on io. Loopback is restricted
    // to the synthetic benchmark. A private routed session never gets Max.
    private var localVideoPath: Bool {
        if direct != nil || bridge != nil { return false }
        if testing { return true }
        guard !routedChannel, let path = stream?.currentPath, path.status == .satisfied,
            !path.isExpensive, !path.isConstrained, !path.usesInterfaceType(.cellular),
            !path.usesInterfaceType(.other)
        else { return false }
        return path.usesInterfaceType(.wifi) || path.usesInterfaceType(.wiredEthernet)
    }
    private let counts = OSAllocatedUnfairLock(initialState: (0, 0.0))
    public var frames: Int { counts.withLock { $0.0 } }
    public var level: Double { counts.withLock { $0.1 } }
    let identity: DeviceIdentity
    let pin: String
    let host, testing: Bool
    private let synthetic: Bool
    private let hint = OSAllocatedUnfairLock<String?>(initialState: nil)
    private let discovery = OSAllocatedUnfairLock<DiscoveryStep?>(initialState: nil)
    public var discoveryStep: DiscoveryStep? { discovery.withLock { $0 } }
    public var connectionHint: String? { discoveryStep?.message ?? hint.withLock { $0 } }
    private let comparison = OSAllocatedUnfairLock<String?>(initialState: nil)
    public var confirmationCode: String? { comparison.withLock { $0 } }
    private let macInitiates: Bool
    private var localLinkOnly: Bool {
        if case .hostPort(.ipv6(let ip), _) = endpoint { return ip.isLinkLocal && !routeAllowed }
        return false
    }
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
    #if os(macOS)
        @MainActor var displayWake: SavedScreen.Wake?
        @MainActor var canProbeMissingDisplay: Bool {
            guard canChooseDisplay, !checkingStatus, !firstBinding, !returning.monitorOnly,
                let standby, standby.saved, standby.available, secret.remoteAccessOn,
                HostConsole.access == .desktop, let grant = secret.statusApproval
            else { return false }
            return HealthSharing.permitted(grant, access: .desktop)
        }
        @MainActor public func waitingForDisplay(_ id: UUID?) -> Bool {
            canChooseDisplay && displayWake?.pending(for: id) == true
        }

        private let frameGap = OSAllocatedUnfairLock<UUID?>(initialState: nil)
        var workspacePaused: Bool { frameGap.withLock { $0 != nil } }
        func pauseWorkspaceFrames(virtual: Bool = true) {
            let token = UUID()
            guard
                frameGap.withLock({ value in
                    guard value == nil else { return false }
                    value = token
                    return true
                })
            else { return }
            display.withLock { $0 = nil }
            io.async { [self] in
                guard !stopped else { return }
                videoOutput.interruptCapture()
                media.async { [weak self] in
                    // A pipelined encoder can be waiting for the next frame,
                    // which won't arrive while the display is paused.
                    try? self?.encoder?.drain()
                }
                desktopInput.release()
                pendingWorkspaceAction.withLock { $0 = nil }
                voiceSink.withLock { $0 }?(nil)
            }
            // Stay below the normal four-second media liveness deadline.
            io.asyncAfter(deadline: .now() + 2) { [weak self] in
                guard let self, self.frameGap.withLock({ $0 }) == token else { return }
                self.finish(
                    virtual
                        ? "The phone display stopped updating. Reconnect to create a new display."
                        : "The saved display stopped updating. Reconnect to try again.")
            }
        }
        func resumeWorkspaceFrames() {
            frameGap.withLock { $0 = nil }
            io.async { [weak self] in self?.refreshRequested = true }
        }
    #endif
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
        port: UInt16 = 49183, macInitiates: Bool = false, deviceType: String? = nil, deviceName: String? = nil,
        simulateDisplay: Bool = true,
        quality: StreamQuality = .hd, routed: Bool = false, nearby: NearbyService? = nil, recovering: Bool = false,
        searching: Bool = false, standby: RemoteStandby? = nil, replacingMac: PairSecret? = nil,
        directPath: DirectPath? = nil, fallback: FallbackOffer? = nil, firstBinding: Bool = false,
        liveVideo: LiveVideo? = nil,
        viewerPreset: Int? = nil, statusOnly: Bool = false, monitorOnlyHost: Bool = false,
        afterFallback: Bool = false, sink: Pipeline.Sink? = nil
    ) throws {
        self.monitorOnlyHost = monitorOnlyHost
        guard !monitorOnlyHost || (host && macInitiates && standby != nil && !firstBinding)
        else { throw Failure.invalid("Monitor needs an approved device.") }
        // A loopback listener can ask the OS to bind a free port atomically.
        // Never permit a zero port for an outbound connection or a network listener.
        guard port != 0 || (address == "127.0.0.1" && host != macInitiates)
        else { throw Failure.invalid("Invalid port") }
        #if os(iOS)
            guard !host else { throw Failure.invalid("Only a Mac can host.") }
        #endif
        self.macInitiates = macInitiates
        self.testing = address == "127.0.0.1"
        self.synthetic = testing && simulateDisplay
        if statusOnly {
            guard !host, macInitiates, !firstBinding, replacingMac == nil,
                secret.isStored || (address == "127.0.0.1" && simulateDisplay)
            else {
                throw Failure.invalid("Pair the device before checking status.")
            }
            self.statusOnly = true
        }
        self.quality = quality
        self.secret = secret
        self.deviceType = host ? nil : deviceType
        self.deviceName = DeviceLabel.clean(deviceName)
        self.viewerPreset = host ? nil : viewerPreset
        if let replacingMac {
            guard !host, macInitiates, !testing, !routed, !secret.isStored, nearby == nil, standby == nil,
                replacingMac.canRescan(peer: peer),
                let current = try PairSecret.restore(host: false, peer: peer), current.0 == peer,
                replacingMac.matches(current.1)
            else {
                throw Failure.invalid("The saved Mac changed. Scan the current code again.")
            }
        }
        self.replacingMac = replacingMac
        var returning = ViewerSettings()
        if let stored = secret.rememberedPeer {
            guard let current = try PairSecret.restore(host: host, peer: stored), current.0 == stored,
                current.1.key == secret.key, stored == peer
            else { throw Failure.invalid("Pairing changed.") }
            if host && !testing && macInitiates {
                returning = current.1.settings(for: identity.fingerprint)
            }
        } else if !testing, Nearby.localV6(address) != nil {
            guard macInitiates, !routed, host || Nearby.pairingAddresses.contains(address) else {
                throw Failure.invalid("Pair on this local Wi-Fi or Ethernet link.")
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
        if returning.monitorOnly && !monitorOnlyHost {
            throw Failure.invalid("This device can only use Monitor. Pair again to share a screen.")
        }
        if let standby {
            guard host, macInitiates,
                testing
                    ? synthetic && standby.matchesFixture(peer: peer, secret: secret)
                    : standby.allows(secret, peer: peer, settings: returning)
            else { throw Failure.invalid("This device can no longer connect.") }
        }
        if firstBinding {
            guard host, !testing, macInitiates, standby == nil, !routed, directPath == nil, nearby == nil,
                secret.canEnrollLocally(owner: identity.fingerprint),
                returning == secret.settings(for: identity.fingerprint)
            else { throw Failure.invalid("Connect on the same Wi-Fi to approve this device.") }
        }
        self.firstBinding = firstBinding
        self.standby = standby
        let permitted = host ? returning.remote : secret.acceptsRemote
        guard !routed || (permitted && secret.isStored && macInitiates && !testing && port == 49183) else {
            throw Failure.invalid("Pair again on the same Wi-Fi.")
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
        self.viewerRoute = RecoveryPlan.viewerRoute(
            saved: secret.lastRoute,
            available: Nearby.tunnelAddresses + Nearby.addresses, permitted: self.nearbyEnabled && !host,
            searching: searching, recovering: recovering)
        self.returning = returning
        self.identity = identity
        self.pin = peer.uppercased()
        self.host = host
        if let fallback {
            guard macInitiates, !routed, nearby == nil, directPath == nil, !firstBinding,
                fallback.host == host, fallback.credential == secret.key,
                fallback.created.duration(to: .now) < .seconds(12),
                testing
                    ? synthetic && fallback.fixture
                    : host && !fallback.fixture && FallbackOffer.enabled && InternetDiscovery.configured
                        && permitted && secret.isStored && standby?.saved == true && standby?.available == true
            else { throw Failure.invalid("Fallback is unavailable for this device.") }
            self.endpoint = .hostPort(host: .ipv4(.loopback), port: .any)
        } else if let directPath {
            // A saved pairing ID is an opaque name, never an IP address.
            self.endpoint = directPath.remote
        } else if let nearby {
            self.endpoint = nearby.endpoint
        } else if nearbyEnabled && !host {
            // The paired viewer listens on the local link, including Wi-Fi
            // peer interfaces that do not have a private IPv4 address.
            self.endpoint = .hostPort(host: .ipv6(.any), port: .any)
        } else if !routed, let ip = Nearby.localV6(address) {
            self.endpoint = .hostPort(host: .ipv6(ip), port: NWEndpoint.Port(rawValue: port)!)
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
        ) { [weak self] notice in
            if let peer = notice.object as? String, peer != self?.pin { return }
            self?.stop()
        }
        // A monitor-only host rejects desktop acknowledgments and cannot
        // open media. All desktop-capable handshakes still need exclusivity.
        if host && !monitorOnlyHost {
            guard
                Self.owner.withLock({ [id] current in
                    guard current == nil else { return false }
                    current = id
                    return true
                })
            else { throw Failure.invalid("Stop the other sharing session first.") }
        }
        if let fallback {
            io.async { [weak self] in self?.installBridge(fallback) }
        } else if let directPath {
            guard macInitiates, !routed, nearby == nil, directPath.host == host,
                directPath.credential == secret.key, directPath.created.duration(to: .now) < .seconds(12),
                testing
                    ? synthetic && directPath.fixture
                    : !directPath.fixture && InternetDiscovery.configured && permitted && secret.isStored
                        && (!host || standby?.available == true)
            else { throw Failure.invalid("Direct access is unavailable for this device.") }
            try openDirect(directPath)
        } else if listening {
            let advertiseViewer = !host && macInitiates && !testing && !routed
            if advertiseViewer, !nearbyEnabled, let link = Nearby.localV6(address) {
                parameters.requiredLocalEndpoint = .hostPort(host: .ipv6(link), port: .any)
                parameters.acceptLocalOnly = true
                parameters.prohibitedInterfaceTypes = [.cellular, .other]
            } else if !nearbyEnabled {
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
                case .ready where routed || self.testing:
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
                        if !self.nearbyEnabled || Nearby.pairingAddresses.contains(address) {
                            records["reply"] = try ViewerReply.seal(
                                pin: identity.fingerprint, address: address,
                                port: port, secret: secret, mac: self.pin)
                        }
                        self.chosenPort.withLock { $0 = port }
                        self.listener?.service = .init(
                            name: name, type: Nearby.service, domain: "local.", txtRecord: NWTXTRecord(records))
                    } catch { self.finish("Could not start local discovery.") }
                case .failed(let error):
                    if self.nearbyEnabled, !self.host, InternetDiscovery.canFindHost(self.secret), !self.testing {
                        if self.control == nil {
                            self.hint.withLock { $0 = "Still looking for your Mac…" }
                        }
                        return
                    }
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
            // A deliberate Connect and recovery both use the previously approved
            // address alongside nearby discovery, never during first pairing.
            if let saved = viewerRoute {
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
                    hint.withLock { $0 = "Still looking for your Mac…" }
                }
            }
            service.start(queue: io)
            if nearbyEnabled, !host, InternetDiscovery.canFindHost(secret) {
                io.async { [weak self] in self?.findInternet(afterFallback: afterFallback) }
            }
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
            guard !stopped, phase != .active, !monitoring else { return }
            if checkingStandby, standby?.automatic == true, standby?.available == true {
                lost("Unlock request expired.")
            } else if unlockAttempts != 0 {
                finish("Unlock request expired. Choose Connect to try again.")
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
        guard !stopped, direct == nil, bridge == nil,
            LANInterface.accepts(connection.endpoint, nearby: !alternate && (nearbyEnabled || localLinkOnly))
        else {
            connection.cancel()
            return
        }
        if control == nil {
            lookup?.cancel()
            lookupMonitor?.cancel()
            discovery.withLock { $0 = nil }
            internetListener?.cancel()
            alternateRoute = alternate
            if !host { state.withLock { $0 = .requesting } }
            start(connection, bulk: false)
        } else if !statusOnly && alternateRoute == alternate && stream == nil && ticket.count == 32 {
            start(connection, bulk: true)
        } else {
            connection.cancel()
        }
    }

    private func findInternet(afterFallback: Bool) {
        guard !stopped, control == nil, !testing, !host, nearbyEnabled, InternetDiscovery.canFindHost(secret)
        else { return }
        // A new default route can have the same LAN address, or no LAN
        // address at all. Restart through the saved-pair recovery flow so it
        // rechecks access, binds fresh sockets and keeps the original deadline.
        let monitor = NWPathMonitor()
        lookupMonitor = monitor
        monitor.pathUpdateHandler = { [weak self] path in
            guard let self, !self.stopped, self.phase == .waiting, self.control == nil,
                self.group == nil, self.direct == nil,
                self.lookupNetwork.changed(to: DiscoveryNetwork.active(path))
            else { return }
            self.lost("Network changed. Checking the new connection…")
        }
        monitor.start(queue: io)
        lookup = Task.detached { [weak self, secret] in
            do {
                // Give a nearby Mac priority without making the viewer select a route.
                try await Task.sleep(for: .seconds(2))
                try Task.checkCancellation()
                let report: @Sendable (DiscoveryStep) -> Void = { [weak self] step in
                    // Publish a terminal error only after we know there is no fallback.
                    // Otherwise the UI may detach this session before the catch runs.
                    guard !Task.isCancelled, step.failure == nil else { return }
                    self?.discovery.withLock { if !Task.isCancelled { $0 = step } }
                }
                let path = monitor.currentPath
                let plan = InternetDiscovery.ViewerRoutePlan(
                    cellular: path.status == .satisfied && path.usesInterfaceType(.cellular)
                        && !path.usesInterfaceType(.wifi) && !path.usesInterfaceType(.wiredEthernet),
                    switchingFromFallback: afterFallback, fallbackAllowed: FallbackOffer.enabled)
                if plan == .fallbackHandoff, let offer = InternetDiscovery.freshFallback(secret) {
                    try Task.checkCancellation()
                    self?.io.async { [weak self] in self?.installBridge(offer) }
                    return
                }
                let result = try await InternetDiscovery.findHost(
                    pair: secret, singleProbe: plan == .directOnce, progress: report)
                try Task.checkCancellation()
                report(.opening)
                self?.installDirect(result)
            } catch {
                guard !Task.isCancelled else { return }
                if let offer = InternetDiscovery.fallbackViewer(secret, after: error) {
                    self?.io.async { [weak self] in self?.installBridge(offer) }
                    return
                }
                self?.discovery.withLock {
                    if !Task.isCancelled, $0?.failure == nil { $0 = .failure(error, previous: nil) }
                }
            }
        }
    }

    private func installBridge(_ offer: FallbackOffer, reinvited: Bool = false) {
        guard !stopped, control == nil, group == nil, direct == nil, bridge == nil else { return }
        guard offer.host == host, offer.credential == secret.key,
            testing
                ? synthetic && offer.fixture
                : !offer.fixture && FallbackOffer.enabled && InternetDiscovery.bridgeURL == offer.service
                    && secret.isStored && (host ? standby?.available == true : secret.acceptsRemote)
        else {
            finish("Fallback is unavailable for this device.")
            return
        }
        if !testing {
            guard let pair = try? PairSecret.restore(host: host, peer: pin), pair.1.matches(secret),
                host
                    ? standby?.allows(pair.1, peer: pin, settings: pair.1.settings(for: identity.fingerprint))
                        == true : pair.1.acceptsRemote
            else {
                finish("Check this device’s approval.")
                return
            }
        }
        do {
            let tunnel = try FallbackBridge(
                usage: fallbackMeter, offer: offer, identity: identity, peer: pin, queue: io,
                opened: { [weak self] local in
                    guard let self, !self.stopped, self.host, self.standby?.available == true else { return }
                    self.bridgeEndpoint = local
                    do {
                        let tls = try self.identity.parameters(peer: self.pin, queue: self.io)
                        tls.requiredInterfaceType = .loopback
                        self.state.withLock { $0 = .requesting }
                        self.start(NWConnection(to: local, using: tls), bulk: false)
                    } catch { self.finish("Couldn’t start the encrypted connection.") }
                },
                accept: { [weak self] connection, bulk in
                    guard let self, !self.stopped, !self.host,
                        bulk
                            ? !self.statusOnly && self.control != nil && self.ticket.count == 32
                                && self.stream == nil : self.control == nil
                    else {
                        connection.cancel()
                        return
                    }
                    self.state.withLock { $0 = .requesting }
                    self.start(connection, bulk: bulk)
                },
                failure: { [weak self] end in
                    guard let self, !self.stopped else { return }
                    let hasPeer = self.control != nil || self.channel != nil || !self.ticket.isEmpty
                        || self.verifiedControl || self.phase != .waiting
                    if !self.testing, !self.recentlyChanged,
                        end.canReinvite(host: self.host, alreadyRetried: reinvited, hasPeer: hasPeer)
                    {
                        // Leave the closed bridge in place to exclude competing
                        // transports. Mint a new invitation only after waiting,
                        // rechecking grants and the current discovery room.
                        let occupied = end == .occupied
                        if occupied {
                            self.discovery.withLock { $0 = .retry("Finishing the previous connection…") }
                        }
                        self.io.asyncAfter(deadline: .now() + (occupied ? 3 : 0)) { [weak self] in
                            guard let self, !self.stopped, self.phase == .waiting, self.control == nil,
                                self.channel == nil, self.ticket.isEmpty, !self.verifiedControl
                            else { return }
                            guard let next = InternetDiscovery.freshFallback(self.secret) else {
                                self.finish("Fallback is unavailable for this device.")
                                return
                            }
                            self.bridge = nil
                            self.installBridge(next, reinvited: true)
                        }
                        return
                    }
                    let ready = end == .joined
                    let reason: String
                    switch end {
                    case .occupied:
                        reason = "The previous connection is still closing. Wait a moment and try again."
                    case .limited:
                        reason = "Encrypted fallback is at capacity. Try again later or use the same Wi-Fi."
                    case .denied:
                        reason = "Encrypted fallback wasn’t authorized. Check the Mac’s registration in Diagnostics."
                    case .joined:
                        reason = self.fallbackUsage?.likelyExhausted == true
                            ? "Fallback limit reached. Try a direct network or reconnect."
                            : "The encrypted fallback ended. Connect again."
                    case .unanswered:
                        reason = "The Mac didn’t join the fallback connection. Check that it’s awake, signed in and allows Monitor while locked."
                    case .failed:
                        reason = "Couldn’t open encrypted fallback on this network. Check the connection and try again."
                    }
                    self.discovery.withLock { $0 = .failed(reason) }
                    // A carrier socket can close before NWPathMonitor posts
                    // an update. Retry a lost live stream, never an exhausted
                    // allowance, rejected setup or authenticated disconnect.
                    if (self.recentlyChanged && (end == .failed || end == .unanswered))
                        || (ready && (self.monitoring || self.phase == .active))
                    {
                        self.lost(reason)
                    } else {
                        self.finish(reason)
                    }
                })
            lookupMonitor?.cancel()
            listener?.cancel()
            alternate?.cancel()
            bridge = tunnel
            observeMobilePath()
            viaBridge.withLock { $0 = true }
            usingInternet.withLock { $0 = true }
            discovery.withLock {
                $0 = .retry(reinvited ? "Trying encrypted fallback once more…" : "Trying encrypted fallback…")
            }
            tunnel.start()
        } catch { finish("Couldn’t start the encrypted fallback.") }
    }

    private func installDirect(_ path: DirectPath) {
        io.async { [weak self] in
            guard let self, !self.stopped, self.control == nil, self.group == nil, InternetDiscovery.configured,
                !self.host, !path.host, !path.fixture, path.credential == self.secret.key,
                let saved = try? PairSecret.restore(host: false, peer: self.pin),
                saved.1.matches(self.secret), saved.1.acceptsRemote
            else { return }
            do {
                try self.openDirect(path)
                self.io.asyncAfter(deadline: .now() + 10) { [weak self] in
                    guard let self, self.control == nil, self.bridge == nil, !self.stopped else { return }
                    self.directOpeningFailed()
                }
            } catch NWError.posix {
                self.directOpeningFailed()
            } catch {
                self.secureConnectionFailed()
            }
        }
    }

    // A successful UDP probe doesn't guarantee QUIC can open on that port.
    // A multiplex group may create streams without sending a stream type.
    // Until a marker arrives these are not a control session. Discard them
    // before changing transports. Never transfer a ticket or an approval.
    private func directOpeningFailed() {
        guard !stopped, !host, control == nil, bridge == nil else { return }
        guard !testing, phase == .waiting, stream == nil, ticket.isEmpty, channel == nil,
            !verifiedControl, !checkingStandby,
            let offer = InternetDiscovery.fallbackViewer(secret, after: DirectError.timeout)
        else {
            discovery.withLock { $0 = .linkFailed("Your Mac replied, but the direct connection timed out.") }
            lost("Direct connection timed out. Try another network.")
            return
        }
        let opening = group
        group = nil
        direct = nil
        internetListener?.cancel()
        internetListener = nil
        pendingDirect.discard()
        opening?.cancel()
        installBridge(offer)
    }

    private func openDirect(_ path: DirectPath) throws {
        let parameters = try identity.parameters(peer: pin, queue: io, quic: true)
        parameters.requiredLocalEndpoint = path.local
        if host {
            direct = path
            state.withLock { $0 = .requesting }
            attach(NWConnectionGroup(with: NWMultiplexGroup(to: path.remote), using: parameters))
            io.asyncAfter(deadline: .now() + 12) { [weak self] in
                guard let self, !self.stopped, self.phase == .requesting,
                    self.ticket.isEmpty, !self.checkingStandby
                else { return }
                self.lost("The direct path didn’t open. Waiting for your device to reconnect.")
            }
        } else {
            let incoming = try NWListener(using: parameters)
            internetListener = incoming
            incoming.stateUpdateHandler = { [weak self, weak incoming] status in
                guard let self, let incoming, self.internetListener === incoming, !self.stopped else { return }
                if case .ready = status, self.testing {
                    self.chosenPort.withLock { $0 = self.internetListener?.port?.rawValue }
                }
                guard self.control == nil, self.group == nil else { return }
                switch status {
                case .waiting(.tls), .failed(.tls): self.secureConnectionFailed()
                case .failed: self.directOpeningFailed()
                default: break
                }
            }
            incoming.newConnectionGroupHandler = { [weak self, weak incoming] group in
                guard let self, let incoming, self.internetListener === incoming,
                    !self.stopped, self.control == nil, self.group == nil, self.bridge == nil,
                    self.testing || InternetDiscovery.configured
                else {
                    group.cancel()
                    return
                }
                self.lookupMonitor?.cancel()
                self.direct = path
                self.listener?.cancel()
                self.alternate?.cancel()
                self.attach(group)
            }
            incoming.start(queue: io)
        }
    }

    private func directStream(_ group: NWConnectionGroup) -> NWConnection? {
        let stream = NWProtocolQUIC.Options()
        stream.direction = .bidirectional
        return NWConnection(from: group, using: stream)
    }

    private func attach(_ value: NWConnectionGroup) {
        group = value
        value.newConnectionHandler = { [weak self, weak value] stream in
            guard let self, let value, self.group === value,
                !self.host, !self.stopped, self.pendingDirect.insert(stream)
            else {
                stream.cancel()
                return
            }
            self.start(stream, bulk: self.control != nil, incomingStream: true)
        }
        value.stateUpdateHandler = { [weak self, weak value] state in
            guard let self, let value, self.group === value, !self.stopped else { return }
            switch state {
            case .ready:
                self.usingInternet.withLock { $0 = true }
                if self.host {
                    guard let group = self.group, let command = self.directStream(group) else {
                        self.lost("Direct control stream unavailable.")
                        return
                    }
                    self.start(command, bulk: false)
                }
            case .waiting(.tls), .failed(.tls):
                self.secureConnectionFailed()
            case .failed(.posix) where !self.host && self.control == nil,
                .cancelled where !self.host && self.control == nil:
                self.directOpeningFailed()
            case .failed, .cancelled:
                self.lost("Direct connection lost.")
            default: break
            }
        }
        value.start(queue: io)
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
                        if acknowledgment == Data([2]) {
                            guard !session.firstBinding, let grant = session.standby,
                                grant.saved || session.synthetic
                            else { throw Failure.invalid("Health approval required.") }
                            session.statusOnly = true
                            session.check.withLock { $0 = true }
                        } else if acknowledgment != Data([1]) {
                            throw Failure.invalid("Viewer not ready")
                        } else if session.monitorOnlyHost {
                            session.endSession(offerMonitor: true)
                            return
                        }
                        if session.firstBinding {
                            try session.beginLocalBinding(control)
                        } else if let standby = session.standby {
                            guard standby.available else { throw Failure.invalid("Approval expired.") }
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
    private func beginLocalBinding(_ control: NWConnection) throws {
        let salt = SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }
        guard LANInterface.verify(control), let data = try channel?.seal(.firstBinding(salt))
        else { throw Failure.invalid("Use the same Wi-Fi to finish setup.") }
        checkingStandby = true
        bindingSalt = salt
        send(control, data)
    }

    private func openMedia() throws {
        #if os(macOS)
            guard testing || HostConsole.access == .desktop else {
                throw Failure.invalid("Unlock this Mac first.")
            }
        #endif
        guard host, !statusOnly, !monitorOnlyHost, stream == nil, !checkingStandby, ticket.count == 32,
            standby?.available != false
        else { throw Failure.invalid("Media access unavailable.") }
        if let group {
            guard let video = directStream(group) else { throw Failure.invalid("Video unavailable.") }
            start(video, bulk: true)
            return
        }
        let tls = try identity.parameters(peer: pin, queue: io)
        configureMedia(tls)
        if bridge != nil {
            guard let bridgeEndpoint else { throw DirectError.invalid }
            tls.requiredInterfaceType = .loopback
            start(NWConnection(to: bridgeEndpoint, using: tls), bulk: true)
        } else {
            start(NWConnection(to: endpoint, using: tls), bulk: true)
        }
    }

    private func sendChallenge(_ grant: RemoteStandby) throws {
        guard let control, let data = try channel?.seal(.standbyChallenge(grant.salt, grant.remaining))
        else { throw Failure.invalid("No protected control connection.") }
        prompt.withLock { $0 = grant.remaining }
        send(control, data)
    }

    public func submitSignature(_ proof: Data, challenge: Data, bindingKey: Data? = nil) {
        io.async { [self] in
            guard !host, !stopped, phase == .requesting, let salt = unlockSalt, let control,
                proof.count == 64, challenge == unlockChallenge
            else { return }
            let response: Command
            if needsBindingKey {
                guard let bindingKey, bindingKey.count == 65, LANInterface.verify(control),
                    challenge == RemoteStandby.enrollmentChallenge(ticket, salt: salt)
                else {
                    finish("Check your Wi-Fi connection and try again.")
                    return
                }
                response = .bindingResponse(bindingKey, proof)
                bindingPrompt.withLock { $0 = false }
            } else {
                guard bindingKey == nil,
                    challenge == RemoteStandby.challenge(ticket, salt: salt, statusOnly: statusOnly)
                else { return }
                response = .standbyProof(proof)
            }
            unlockSalt = nil
            currentSalt.withLock { $0 = nil }
            prompt.withLock { $0 = -1 }
            do {
                guard let record = try channel?.seal(response) else {
                    throw Failure.invalid("Missing connection.")
                }
                send(control, record)
            } catch { finish("Couldn’t verify your device.") }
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
        io.async { [self] in endSession(offerMonitor: false) }
    }

    private let offeredHealth = OSAllocatedUnfairLock(initialState: false)
    public var canSwitchToMonitor: Bool { offeredHealth.withLock { $0 } }
    public func pauseDesktopForMonitor() {
        io.async { [self] in endSession(offerMonitor: host && !statusOnly && phase == .active) }
    }
    #if os(macOS)
        // The console, heartbeat and lock notification can arrive in any
        // order. Send a signed stop in all cases so a lock isn't treated
        // as packet loss. Monitoring always requires a separate connection.
        private func endForConsoleChange() {
            let canOffer =
                host && !statusOnly && phase == .active && standby?.saved == true
                && secret.remoteAccessOn && HostConsole.access == .locked
                && secret.statusApproval.map { HealthSharing.permitted($0, access: .locked) } == true
            endSession(offerMonitor: canOffer)
        }
    #endif
    private func endSession(offerMonitor: Bool) {
        guard !stopped else { return }
        // Send intentional teardown over the authenticated control channel.
        // Revoke locally before waiting for either socket to drain.
        let answering = phase == .requesting && macInitiates && !host && unlockAttempts != 0
        if phase == .active || answering || offerMonitor || monitoring, let c = control,
            let data = try? channel?.seal(offerMonitor ? .monitorAvailable : .disconnect)
        {
            control = nil
            let video = stream
            let closingGroup = group
            let closingBridge = bridge
            bridge = nil
            group = nil
            stream = nil
            c.send(content: data, completion: .contentProcessed { _ in })
            // A completed local write is not delivery. Give the peer time to
            // consume the stop before a media EOF can trigger recovery.
            io.asyncAfter(deadline: .now() + 0.5) {
                c.cancel()
                video?.cancel()
                closingGroup?.cancel()
                closingBridge?.stop()
            }
        }
        finish("Sharing stopped.")
    }

    private func lost(_ reason: String) {
        guard !stopped else { return }
        // The local socket may close before the WebSocket callback. Both
        // paths must honor the same budget and require an explicit reconnect.
        if usingFallback && fallbackUsage?.likelyExhausted == true {
            reachedLimit.withLock { $0 = true }
            finish("Encrypted fallback ended near its limit.")
            return
        }
        if recentlyChanged { switched.withLock { $0 = true } }
        canRecover.withLock { $0 = true }
        finish(reason)
    }

    private func finish(_ reason: String) {
        endUnlock(.noReply)
        unlockAllowed.withLock { $0 = false }
        #if os(macOS)
            lockPrompt = nil
        #endif
        if monitoring {
            statusReply.withLock { $0 = nil }
            monitoring = false
        }
        enrollment.withLock { $0 = nil }
        currentSalt.withLock { $0 = nil }
        guard !stopped else { return }
        stopped = true
        parked.withLock { $0 = false }
        pause = nil
        returningID = nil
        _ = fallbackAudio.take()
        mobilePath?.cancel()
        mobilePath = nil
        discardPendingPair()
        #if os(macOS)
            desktopInput.release()
        #endif
        clearDesk()
        permissions.withLock { $0 = Permissions() }
        voiceSink.withLock { $0 }?(nil)
        voiceSink.withLock { $0 = nil }
        soundSink.withLock { sink in
            defer { sink = nil }
            return sink
        }?(nil)
        releaseHost()
        state.withLock { $0 = .ended(reason) }
        display.withLock { $0 = nil }
        clearSharedText()
        listener?.cancel()
        alternate?.cancel()
        control?.cancel()
        stream?.cancel()
        bridge?.stop()
        bridge = nil
        lookup?.cancel()
        lookupMonitor?.cancel()
        internetListener?.cancel()
        pendingDirect.discard()
        group?.cancel()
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
        lookup?.cancel()
        lookupMonitor?.cancel()
        internetListener?.cancel()
        pendingDirect.discard()
        group?.cancel()
    }

    private func secureConnectionFailed() {
        let reason = "Couldn’t verify the secure connection. Check the pairing on both devices."
        discovery.withLock { $0 = .linkFailed(reason) }
        finish(reason)
    }

    private func ownsDirectStream(_ connection: NWConnection) -> Bool {
        direct != nil && bridge == nil
            && (control === connection || stream === connection || pendingDirect.contains(connection))
    }

    private func start(_ connection: NWConnection, bulk: Bool, incomingStream: Bool = false) {
        guard !stopped else {
            connection.cancel()
            return
        }
        if !incomingStream {
            if bulk { stream = connection } else { control = connection }
        }
        connection.stateUpdateHandler = { [weak self, weak connection] status in
            guard let self, let connection, !self.stopped,
                !incomingStream || self.ownsDirectStream(connection)
            else { return }
            switch status {
            case .ready:
                self.hint.withLock { $0 = nil }
                // A QUIC group may deliver an empty stream first. Preserve
                // the opening stage until a real control marker is claimed.
                if !incomingStream { self.discovery.withLock { $0 = nil } }
                if let path = self.direct {
                    guard path.matches(connection) else {
                        self.lost("Direct network path changed.")
                        return
                    }
                    connection.pathUpdateHandler = { [weak self, weak connection] _ in
                        guard let self, let connection, !self.stopped, self.ownsDirectStream(connection)
                        else { return }
                        if !path.matches(connection) { self.lost("Direct network path changed.") }
                    }
                    // QUIC streams become visible to the listener on the first write.
                    // This byte only selects the stream. All session proofs still run.
                    let marker = Data([bulk ? 2 : 1])
                    if self.host {
                        self.send(connection, marker)
                        do { try self.ready(connection, bulk: bulk) } catch {
                            self.finish("Couldn’t verify the direct session.")
                        }
                    } else {
                        connection.receive(minimumIncompleteLength: 1, maximumLength: 1) {
                            [weak self, weak connection] data, _, _, error in
                            // A cancellation can leave a receive callback queued.
                            // It must not interpret a late marker on the new transport.
                            guard let self, let connection, !self.stopped,
                                self.pendingDirect.take(connection)
                            else { return }
                            if case .tls? = error {
                                self.secureConnectionFailed()
                                return
                            }
                            guard let data, !data.isEmpty, error == nil else {
                                connection.stateUpdateHandler = nil
                                connection.cancel()
                                return
                            }
                            if data == Data([1]), self.control == nil {
                                // Only the authenticated control stream starts the approval flow.
                                self.discovery.withLock { $0 = nil }
                                self.state.withLock { $0 = .requesting }
                                self.control = connection
                            } else if data == Data([2]), self.control != nil, self.stream == nil,
                                self.ticket.count == 32
                            {
                                self.stream = connection
                            } else {
                                self.finish("Unexpected direct stream.")
                                return
                            }
                            do { try self.ready(connection, bulk: self.stream === connection) } catch {
                                self.finish("Couldn’t verify the direct session.")
                            }
                        }
                    }
                } else if self.listening {
                    do { try self.ready(connection, bulk: bulk) } catch { self.finish(String(describing: error)) }
                } else {
                    connection.requestEstablishmentReport(queue: self.io) { [weak self, weak connection] report in
                        guard let self, let connection, !self.stopped else { return }
                        guard let report, !report.usedProxy, report.proxyEndpoint == nil else {
                            self.finish("Your devices couldn’t connect directly. Try another network.")
                            return
                        }
                        do { try self.ready(connection, bulk: bulk) } catch {
                            self.finish(String(describing: error))
                        }
                    }
                }
            case .waiting(.tls):
                self.secureConnectionFailed()
            case .waiting(let reason):
                if connection.currentPath?.unsatisfiedReason == .localNetworkDenied {
                    self.hint.withLock {
                        $0 = "Allow Horizon to use the Local Network on this device. The firewall can stay on."
                    }
                } else if case .posix(.ECONNREFUSED) = reason {
                    if incomingStream && self.control == nil {
                        self.directOpeningFailed()
                    } else {
                        self.lost("The other device is not listening. Start waiting there first.")
                    }
                }
            case .failed(.tls):
                self.secureConnectionFailed()
            case .failed where incomingStream && self.control !== connection && self.stream !== connection:
                self.pendingDirect.take(connection)
            case .failed(let reason):
                self.lost(
                    "Connection failed (\(reason.errorCode)). Check your connection on both devices."
                )
            case .cancelled:
                self.pendingDirect.take(connection)
                if !incomingStream || self.control === connection || self.stream === connection {
                    self.lost("Disconnected.")
                }
            default: break
            }
        }
        connection.start(queue: io)
    }
    private func send(_ c: NWConnection, _ data: Data, completed: (@Sendable () -> Void)? = nil) {
        c.send(
            content: data, contentContext: direct == nil ? .defaultMessage : .defaultStream,
            isComplete: direct == nil,
            completion: .contentProcessed { [weak self] error in
                if error != nil { self?.lost("Send failed.") }
                completed?()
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
        if bulk && statusOnly { throw Failure.invalid("Status checks cannot open media.") }
        if let expectedServicePort {
            guard case .hostPort(_, let port) = c.currentPath?.remoteEndpoint, port.rawValue == expectedServicePort
            else {
                throw Failure.invalid("The nearby address changed. Start a new connection.")
            }
        }
        if bridge != nil {
            guard c.currentPath?.usesInterfaceType(.loopback) == true,
                case .hostPort(.ipv4(let local), _) = c.currentPath?.remoteEndpoint, local.isLoopback
            else { throw DirectError.invalid }
        } else if routedChannel && direct == nil {
            guard LANInterface.routed(c) else {
                lost("Couldn’t connect directly. Try another network.")
                return
            }
            c.pathUpdateHandler = { [weak self, weak c] _ in
                guard let c, LANInterface.routed(c) else {
                    self?.lost("Connection interrupted.")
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
                session.controlProof.withLock { $0 = true }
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
                session.scheduleFrame()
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
                    session.check.withLock { $0 = session.statusOnly }
                    session.send(c, Data([session.statusOnly ? 2 : 1]))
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
    private let soundSink = OSAllocatedUnfairLock<(@Sendable (Data?) -> Void)?>(initialState: nil)
    private let voiceSink = OSAllocatedUnfairLock<(@Sendable (Data?) -> Void)?>(initialState: nil)
    private var queuedAudio = AudioSendWindow()
    private var queuedCommands = 0
    private var fallbackAudio = FallbackAudio()
    private var lastFrame = now()
    private var inDisplayMode = false
    private var windowOnly = false
    #if os(macOS)
        func selectPrivateWindow() {
            io.async { [self] in
                guard host, !testing, phase == .active, !inDisplayMode, standby == nil else { return }
                windowOnly = true
                desktopInput.release()
                voiceSink.withLock { $0 = nil }
                setGrants(Permissions())
            }
        }
    #endif
    #if os(macOS)
        private let desktopInput = DesktopInput()
        public var controlDelivery: ControlDelivery { desktopInput.delivery }
        func shareAudio(_ enabled: Bool) {
            io.async { [self] in
                guard host, inDisplayMode, showingDisplay, phase == .active else { return }
                var grants = permissions.withLock { $0 }
                grants.sound = enabled
                setGrants(grants)
            }
        }
        func selectDisplay(_ id: CGDirectDisplayID, sound: Bool, workspace: Bool = false) {
            io.async { [self] in
                guard host, !testing, !windowOnly, phase == .active else { return }
                desktopInput.release()
                desktopInput.display = id
                inDisplayMode = true
                setGrants(Permissions(sound: sound, workspace: workspace, tools: true, healthQuery: true,
                                      windowActions: !MacControlAccess.storeHost))
            }
        }
    #endif
    private var transfer = FileExchange()
    private let filePeer = OSAllocatedUnfairLock(initialState: false)
    private let visibleFile = OSAllocatedUnfairLock(initialState: SharedFile())
    public var canShareFiles: Bool { deskGrant != nil && (!host || filePeer.withLock { $0 }) }
    public var fileStatus: SharedFile {
        canShareFiles ? visibleFile.withLock { $0 } : SharedFile()
    }
    private func updateTransfer(_ event: FileEvent?, grant: UUID) {
        guard canShareFiles, deskGrant == grant else { return }
        if let event { write(.file(grant, event)) }
        visibleFile.withLock { $0 = transfer.state }
        pumpTransfer()
    }
    private func pumpTransfer() {
        guard !holding, transfer.state.stage == .sending, canShareFiles, let grant = deskGrant else { return }
        // Always leave room for inputs, audio and permission changes.
        while queuedCommands < 10, let piece = transfer.next() { write(.file(grant, piece)) }
    }
    public func offerFile(_ name: String, bytes: Data) async -> Bool {
        guard canShareFiles, let grant = deskGrant else { return false }
        return await withCheckedContinuation { result in
            io.async { [self] in
                guard grant == deskGrant, canShareFiles, let event = transfer.offer(name, data: bytes)
                else {
                    result.resume(returning: false)
                    return
                }
                updateTransfer(event, grant: grant)
                result.resume(returning: true)
            }
        }
    }
    public func answerFile(_ id: UUID, accept: Bool) {
        guard canShareFiles, let grant = deskGrant else { return }
        io.async { [self] in
            guard grant == deskGrant, canShareFiles else { return }
            let event = accept ? transfer.accept(id) : transfer.dismiss(id)
            updateTransfer(event, grant: grant)
        }
    }
    public func receivedFile(_ id: UUID) async -> Data? {
        guard let grant = deskGrant, canShareFiles else { return nil }
        return await withCheckedContinuation { result in
            io.async { [self] in
                result.resume(returning: deskGrant == grant && transfer.state.id == id ? transfer.received : nil)
            }
        }
    }

    private let deskExchange = OSAllocatedUnfairLock(initialState: DeskExchange())
    #if os(macOS)
        private var powerTicket: PowerTicket?
        private func powerKey(grant: UUID) -> Data? {
            guard !testing, host, !windowOnly, !statusOnly, grant == deskGrant, let standby, standby.saved,
                let pair = try? PairSecret.restore(host: true, peer: pin)?.1, pair.matches(secret),
                let access = pair.savedAccess, access.enabled, pair.settings(for: identity.fingerprint).control,
                UserDefaults.standard.bool(forKey: PowerAction.preference(access.id)),
                standby.allows(pair, peer: pin, settings: pair.settings(for: identity.fingerprint))
            else { return nil }
            return access.publicKey
        }

        private let deskHost = DeskHost()
        private var processingDesk = false
        private var lastDesk = ContinuousClock.now.advanced(by: .seconds(-1))
    #endif
    private func clearDesk() {
        transfer = FileExchange()
        visibleFile.withLock { $0 = SharedFile() }
        deskExchange.withLock { $0 = DeskExchange() }
        #if os(macOS)
            powerTicket = nil
            deskHost.clear()
        #endif
    }
    private var deskGrant: UUID? {
        guard phase == .active, showingDisplay else { return nil }
        return permissions.withLock { $0.tools == true ? $0.control : nil }
    }
    public var hasMacActions: Bool { !host && deskGrant != nil }
    public var hasMacWindowActions: Bool {
        hasMacActions && permissions.withLock { $0.supportsWindowActions }
    }
    public var hasMacHealth: Bool {
        hasMacActions && permissions.withLock { $0.supportsHealthQuery }
    }
    public func runKeys(_ sequence: KeySequence) async -> Bool {
        guard !host, sequence.valid, let grant = deskGrant else { return false }
        for (index, key) in sequence.steps.enumerated() {
            if index != 0 { try? await Task.sleep(for: .milliseconds(190)) }
            guard !Task.isCancelled, deskGrant == grant else { return false }
            let (code, flags) = key.chord
            io.async { [self] in
                guard grant == deskGrant else { return }
                write(.input(grant, .key(code, true, flags)))
                write(.input(grant, .key(code, false, 0)))
            }
        }
        return true
    }
    public func macActions(_ query: DeskQuery) async -> DeskPage? {
        guard !host, let grant = deskGrant, query != .health || hasMacHealth else { return nil }
        guard (query != .menu && query != .windows) || hasMacWindowActions else { return nil }
        var next = query
        var page: DeskPage?
        for _ in 0..<10 {
            guard !Task.isCancelled, grant == deskGrant else { return nil }
            let id = UUID()
            deskExchange.withLock { $0.start(grant, id: id) }
            defer { deskExchange.withLock { $0.cancel(id) } }
            io.async { [self, next] in
                guard deskGrant == grant else { return }
                write(.desk(grant, id, next))
            }
            let deadline = ContinuousClock.now.advanced(by: .seconds(4))
            var item: DeskPage?
            while !Task.isCancelled, grant == deskGrant, .now < deadline {
                item = deskExchange.withLock { $0.take(id) }
                if item != nil { break }
                try? await Task.sleep(for: .milliseconds(40))
            }
            guard !Task.isCancelled, let item, grant == deskGrant else { return nil }
            if item.result != .ready { return item }
            if page == nil { page = item } else { page?.rows.append(contentsOf: item.rows) }
            guard let token = item.next else {
                guard let page, page.rows.count <= 200, Set(page.rows.map(\.id)).count == page.rows.count else {
                    return nil
                }
                return page
            }
            next = .more(token)
        }
        return nil
    }

    private let pendingWorkspaceAction = OSAllocatedUnfairLock<(UUID, WorkspaceAction)?>(initialState: nil)
    public var workspaceAvailable: Bool { permissions.withLock { $0.workspace == true && $0.control != nil } }
    public func requestWorkspace(_ action: WorkspaceAction) {
        guard !host, workspaceAvailable, let token = permissions.withLock({ $0.control }) else { return }
        io.async { [self] in
            guard phase == .active, showingDisplay,
                permissions.withLock({ $0.workspace == true && $0.control == token })
            else { return }
            write(.workspace(token, action))
        }
    }
    public func takeWorkspaceAction() -> WorkspaceAction? {
        let next = pendingWorkspaceAction.withLock { value in
            defer { value = nil }
            return value
        }
        guard host, phase == .active, showingDisplay, let next,
            permissions.withLock({ $0.workspace == true && $0.control == next.0 })
        else { return nil }
        return next.1
    }

    public var autoStandbyReported: Bool { permissions.withLock { $0.autoStandby == true } }
    public func reportAutoStandby(_ enabled: Bool) {
        io.async { [self] in
            guard host, phase == .active, enabled != autoStandbyReported else { return }
            var value = permissions.withLock { $0 }
            value.autoStandby = enabled
            setGrants(value)
        }
    }
    private let textSharing = OSAllocatedUnfairLock(initialState: false)
    private let portraitSupport = OSAllocatedUnfairLock(initialState: false)
    private let inbox = OSAllocatedUnfairLock<String?>(initialState: nil)
    public var supportsPortrait: Bool { portraitSupport.withLock { $0 } }
    public var canShareText: Bool { textSharing.withLock { $0 } && controlEnabled && showingDisplay }
    public var sharedText: String? { controlEnabled && phase == .active ? inbox.withLock { $0 } : nil }
    public func clearSharedText() { inbox.withLock { $0 = nil } }
    public func shareText(_ text: String) {
        guard host, canShareText, RemoteInput.text(text).valid,
            let grant = permissions.withLock({ $0.control })
        else { return }
        io.async { [self] in
            guard !windowOnly, canShareText, permissions.withLock({ $0.control }) == grant else { return }
            write(.sharedText(grant, text))
        }
    }
    public var controlEnabled: Bool { permissions.withLock { $0.control != nil } }
    var voiceGrant: UUID? { permissions.withLock { $0.voice } }
    public var voiceEnabled: Bool { voiceGrant != nil }
    public var soundEnabled: Bool { permissions.withLock { $0.sound } }
    public var inputCount: Int { receivedInputs.withLock { $0 } }
    // nil flushes local playout, never transmitted over the wire.
    public func receiveSound(_ sink: (@Sendable (Data?) -> Void)?) { soundSink.withLock { $0 = sink } }
    public func receiveVoice(_ sink: (@Sendable (Data?) -> Void)?) {
        io.async { [self] in
            guard host, !windowOnly, phase == .active else { return }
            voiceSink.withLock { $0 }?(nil)
            voiceSink.withLock { $0 = sink }
            var value = permissions.withLock { $0 }
            value.voice = sink == nil ? nil : UUID()
            setGrants(value)
        }
    }
    public func sendSound(_ pcm: Data) {
        guard host, soundEnabled, !pcm.isEmpty, pcm.count <= 3840 else { return }
        io.async { [self] in if soundEnabled { sendAudio(pcm, grant: nil) } }
    }

    private func sendAudio(_ pcm: Data, grant: UUID?) {
        guard !stopped, !holding, phase == .active else { return }
        guard bridge != nil else {
            writeAudio(pcm, grant: grant)
            return
        }
        let needsTimer = fallbackAudio.empty
        if let packet = fallbackAudio.append(pcm) { writeAudio(packet, grant: grant) }
        guard needsTimer, !fallbackAudio.empty else { return }
        let generation = fallbackAudio.generation
        io.asyncAfter(deadline: .now() + .milliseconds(40)) { [weak self] in
            guard let self, self.fallbackAudio.generation == generation else { return }
            self.writeAudio(self.fallbackAudio.take(), grant: grant)
        }
    }

    private func writeAudio(_ pcm: Data, grant: UUID?) {
        guard !pcm.isEmpty else { return }
        if let grant {
            guard !host, voiceGrant == grant else { return }
            write(.voice(grant, pcm), audioBytes: pcm.count)
        } else if host && soundEnabled {
            write(.sound(pcm), audioBytes: pcm.count)
        }
    }
    public func sendVoice(_ pcm: Data?) {
        guard let grant = voiceGrant else { return }
        sendVoice(pcm, grant: grant)
    }
    func sendVoice(_ pcm: Data?, grant: UUID) {
        guard !host, voiceGrant == grant else { return }
        io.async { [self] in
            guard permissions.withLock({ $0.voice }) == grant else { return }
            if let pcm {
                if !pcm.isEmpty, pcm.count <= 3840 { sendAudio(pcm, grant: grant) }
            } else {
                _ = fallbackAudio.take()
                write(.mute(grant))
            }
        }
    }
    private func setGrants(_ requested: Permissions) {
        let value = windowOnly ? Permissions() : requested
        if !value.sound { _ = fallbackAudio.take() }
        if value.control != permissions.withLock({ $0.control }) { clearDesk() }
        permissions.withLock { $0 = value }
        write(.permissions(value))
    }
    public func allowControl(_ enabled: Bool, forDisplay: Bool = false) {
        io.async { [self] in
            guard host, phase == .active else { return }
            // A stale demo button may still be visible while the picker completes.
            // Only the separate, explicit desktop confirmation grants system input.
            guard !windowOnly, !enabled || (forDisplay == inDisplayMode && (inDisplayMode || synthetic)) else {
                return
            }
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
    private func write(_ value: Command, audioBytes: Int = 0) {
        guard !stopped, let control, phase == .active else { return }
        if holding {
            // Revocation and file cancellation still need to reach the peer.
            switch value {
            case .permissions, .file: break
            default: return
            }
        }
        if audioBytes > 0 && (queuedCommands >= 48 || !queuedAudio.reserve(audioBytes)) { return }
        guard queuedCommands < 64 else {
            lost("Slow control channel.")
            return
        }
        do {
            guard let data = try channel?.seal(value) else { throw Failure.invalid("Missing control protection") }
            bytesInWindow += data.count
            queuedCommands += 1
            control.send(
                content: data, contentContext: direct == nil ? .defaultMessage : .defaultStream,
                isComplete: direct == nil,
                completion: .contentProcessed { [weak self] error in
                    guard let self else { return }
                    self.queuedCommands -= 1
                    if audioBytes > 0 { self.queuedAudio.complete(audioBytes) }
                    if error != nil { self.lost("Control channel disconnected.") } else { self.pumpTransfer() }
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

    // A live health channel never receives a media or input grant. A separate
    // single-purpose proof can request the native login prompt once.
    private let unlockAllowed = OSAllocatedUnfairLock(initialState: false)
    public var canRequestMacUnlock: Bool {
        !host && phase == .requesting && unlockAllowed.withLock { $0 }
    }
    public var macUnlockMode: MacUnlockMode? {
        guard let current = reading else { return nil }
        return MacUnlockMode(
            live: current.live && checkingStatus, locked: current.sample.desktopLocked,
            hold: current.sample.desktopHold, offered: canRequestMacUnlock)
    }
    private var pendingUnlock: (id: UUID, response: CheckedContinuation<MacUnlockDelivery, Never>)?
    private var initiatedUnlock = false
    private var sentUnlock = false
    private var cancellablePrompt: UUID?

    /// Older hosts do not advertise cancellation. Only cancel this prepared
    /// prompt, never a submission that may already have reached macOS.
    public func cancelMacUnlock() {
        io.async { [self] in
            guard !host, monitoring, !stopped, !sentUnlock, let control,
                let id = cancellablePrompt
            else { return }
            cancellablePrompt = nil
            initiatedUnlock = false
            do {
                if let data = try channel?.seal(.cancelMacUnlock(id)) { send(control, data) }
            } catch { finish("Monitor ended.") }
        }
    }

    public func prepareMacUnlock() async -> MacUnlockDelivery {
        await exchangeUnlock(nil)
    }

    public func requestMacUnlock(envelope: Data, proof: Data) async -> MacUnlockDelivery {
        guard envelope.count == MacUnlock.length, proof.count == 64 else { return .notSent }
        return await exchangeUnlock((envelope, proof))
    }

    private func exchangeUnlock(_ contents: (Data, Data)?) async -> MacUnlockDelivery {
        guard !Task.isCancelled else { return .notSent }
        return await withCheckedContinuation { continuation in
            io.async { [self] in
                if sentUnlock {
                    continuation.resume(returning: .received(.limited))
                    return
                }
                guard canRequestMacUnlock, monitoring, statusOnly, !stopped, !testing, secret.isStored,
                    pendingUnlock == nil, let control
                else {
                    continuation.resume(returning: .notSent)
                    return
                }
                let id = UUID()
                let message: Command
                if let (envelope, proof) = contents, initiatedUnlock {
                    sentUnlock = true
                    cancellablePrompt = nil
                    message = .confirmMacUnlock(id, envelope, proof)
                } else if contents == nil {
                    initiatedUnlock = true
                    message = .prepareMacUnlock(id)
                } else {
                    continuation.resume(returning: .notSent)
                    return
                }
                do {
                    guard let data = try channel?.seal(message) else { throw Failure.invalid("Session ended") }
                    pendingUnlock = (id, continuation)
                    send(control, data)
                    io.asyncAfter(deadline: .now() + 10) { [weak self] in
                        guard self?.pendingUnlock?.id == id else { return }
                        self?.endUnlock(.noReply)
                    }
                } catch { continuation.resume(returning: .notSent) }
            }
        }
    }

    private func endUnlock(_ result: MacUnlockDelivery) {
        let pending = pendingUnlock
        pendingUnlock = nil
        pending?.response.resume(returning: result)
    }

    #if os(macOS)
        private var lockPrompt: MacLockPrompt?
        private var prepareAfter: ContinuousClock.Instant?

        private func unlockApproval() -> (id: UUID, key: Data)? {
            guard !MacControlAccess.storeHost else { return nil }
            guard host, !testing, !viewerPaused, phase == .requesting, let standby, standby.saved,
                standby.available, monitorDisplay.withLock({ $0.allowsUnlock }),
                let pair = try? PairSecret.restore(host: true, peer: pin)?.1, pair.matches(secret),
                let access = pair.savedAccess, access.enabled, let publicKey = access.publicKey,
                access.id == secret.statusApproval
            else { return nil }
            let settings = pair.settings(for: identity.fingerprint)
            guard standby.allows(pair, peer: pin, settings: settings),
                MacUnlockPermission.permitted(grant: access.id, settings: settings, access: HostConsole.access)
            else { return nil }
            return (access.id, publicKey)
        }

        private func sendUnlockResult(
            _ id: UUID, _ reply: MacUnlockReply, prompt: MacLockPrompt? = nil, action: MacSignInAction? = nil,
            notice: MacSignInNotice? = nil
        ) {
            guard monitoring, statusOnly, !stopped, let control else { return }
            do {
                guard
                    let data = try channel?.seal(
                        .macUnlockResponse(
                            id, reply, canCancel: prompt == nil ? nil : true, action: action, notice: notice))
                else {
                    throw Failure.invalid("Session ended")
                }
                lockPrompt = prompt
                cancellablePrompt = prompt == nil ? nil : id
                send(control, data)
            } catch { finish("Mac unlock unavailable.") }
        }

        private func preparePrompt(_ id: UUID) {
            guard !initiatedUnlock, !sentUnlock, prepareAfter.map({ $0 <= .now }) ?? true,
                let approval = unlockApproval()
            else {
                sendUnlockResult(id, .unavailable)
                return
            }
            initiatedUnlock = true
            lockPrompt = nil
            prepareAfter = ContinuousClock.now.advanced(by: .seconds(3))
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.refreshMonitorDisplay()
                let (prompt, reply) = await MacLockPrompt.prepare(grant: approval.id) {
                    self.unlockApproval()?.id == approval.id
                }
                // The explicit request may have woken an external display.
                self.refreshMonitorDisplay()
                let notice = prompt?.notice
                self.io.async {
                    self.initiatedUnlock = false
                    self.sendUnlockResult(id, reply, prompt: prompt, notice: notice)
                }
            }
        }

        private func submitPrompt(_ id: UUID, envelope: Data, proof: Data) {
            guard !sentUnlock, let prompt = lockPrompt, let approval = unlockApproval() else {
                sendUnlockResult(id, .expired)
                return
            }
            lockPrompt = nil
            sentUnlock = true
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.refreshMonitorDisplay()
                let reply = await prompt.confirm(
                    grant: approval.id, key: approval.key, proof: proof, envelope: envelope
                ) {
                    self.unlockApproval()?.id == approval.id
                }
                let action = prompt.acceptedAction
                let notice = prompt.notice
                self.io.async { self.sendUnlockResult(id, reply, action: action, notice: notice) }
            }
        }
    #endif

    /// iOS may suspend execution after the app switch. Only send the new
    /// message when the host advertised support inside this session.
    public func parkViewer(locking: Bool = false, completed: (@Sendable () -> Void)? = nil) {
        io.async { [self] in
            if locking && !host && !stopped && !pauseSupported {
                lost("Update both devices to pause while locked.")
                completed?()
                return
            }
            guard !host, !stopped, pauseSupported, pause == nil,
                monitoring || (phase == .active && !statusOnly)
            else {
                completed?()
                return
            }
            let id = UUID()
            hold(id)
            sendContinuity(.viewerPause(id), completed: completed)
        }
    }

    public func returnViewer() {
        io.async { [self] in
            guard !host, !stopped, let pause else { return }
            guard ContinuousClock.now < pause.window.deadline else {
                endSession(offerMonitor: false)
                return
            }
            self.pause = nil
            returningID = pause.id
            sendContinuity(.viewerReturn(pause.id))
            // A change of network can leave an apparently open socket
            // without a peer. Only a matching, authenticated reply resumes it.
            io.asyncAfter(deadline: .now() + 4) { [weak self] in
                guard let self, !self.stopped, self.returningID == pause.id else { return }
                self.lost("The connection was interrupted while away.")
            }
        }
    }

    private func sendContinuity(_ command: Command, completed: (@Sendable () -> Void)? = nil) {
        do {
            guard let control, let data = try channel?.seal(command) else {
                throw Failure.invalid("No control channel")
            }
            send(control, data, completed: completed)
        } catch {
            completed?()
            finish("Session paused. Connect again.")
        }
    }

    private func hold(_ id: UUID) {
        let window = ViewerReturnWindow()
        pause = (id, window)
        returningID = nil
        parked.withLock { $0 = true }
        monitorSequence += 1
        nextPending = false
        unlockAllowed.withLock { $0 = false }
        _ = fallbackAudio.take()
        #if os(macOS)
            if host {
                lockPrompt = nil
                cancellablePrompt = nil
                desktopInput.release()
                voiceSink.withLock { $0 }?(nil)
            }
        #endif
        io.asyncAfter(deadline: .now() + .seconds(Int(ViewerReturnWindow.duration.components.seconds))) {
            [weak self] in
            guard let self, !self.stopped, self.pause?.id == id else { return }
            self.endSession(offerMonitor: false)
        }
    }

    private func handleContinuity(_ command: Command) throws -> Bool {
        guard !stopped, monitoring || (phase == .active && !statusOnly) else { return false }
        if let pause, ContinuousClock.now >= pause.window.deadline {
            endSession(offerMonitor: false)
            return true
        }
        switch command {
        case .viewerPause(let id) where host && pause == nil:
            hold(id)
            return true
        case .viewerReturn(let id) where host && id == pause?.id:
            guard standby?.available != false else {
                endSession(offerMonitor: false)
                return true
            }
            #if os(macOS)
                if !monitoring && !testing && HostConsole.access != .desktop {
                    endForConsoleChange()
                    return true
                }
                pause = nil
                parked.withLock { $0 = false }
                sendContinuity(.viewerReturn(id))
                if monitoring {
                    // sendReading checks current sharing grants and lock state.
                    try sendReading(initial: false)
                } else {
                    restartFrames()
                }
            #endif
            return true
        case .viewerReturn(let id) where !host:
            // An acknowledgement from a quick previous app switch may
            // have crossed the next pause. Never apply it to a newer visit.
            guard returningID == id else { return true }
            returningID = nil
            if monitoring {
                nextPending = true
                expectMonitorTraffic()
            } else {
                parked.withLock { $0 = false }
                restartFrames()
            }
            return true
        case .disconnect:
            return false
        case .viewerPause, .viewerReturn:
            throw Failure.invalid("Unexpected viewer state")
        default:
            // A paused viewer cannot send input, issue commands or refresh
            // the lease. Consume any in-flight sample without recording it.
            if host && holding { return true }
            if !host && holding {
                switch command {
                case .statusSnapshot, .sound, .sharedText, .deskReply: return true
                default: break
                }
            }
            return false
        }
    }

    private func restartFrames() {
        lastActivity = now()
        lastFrame = lastActivity
        windowStart = lastActivity
        frameCount = 0
        frameTotal = 0
        bytesInWindow = 0
        pumpTransfer()
        if host {
            refreshRequested = true
            nextFrame = lastActivity
            scheduleFrame()
        }
        sendStatus(name: nil)
    }

    private func expectMonitorTraffic() {
        monitorSequence += 1
        let sequence = monitorSequence
        io.asyncAfter(deadline: .now() + 12) { [weak self] in
            guard let self, self.monitoring, self.monitorSequence == sequence, !self.stopped else { return }
            self.lost("Monitor timed out.")
        }
    }

    #if os(macOS)
        private let monitorDisplay = OSAllocatedUnfairLock(initialState: MonitorDisplayCheck.busy)

        /// Bind the surface once, after desktop authentication. Monitor,
        /// attended selection and first enrollment cannot select a backup.
        @MainActor public func approvedDesktop() -> UUID? {
            guard canChooseDisplay, !checkingStatus, let primary = returning.display else { return nil }
            guard let standby, standby.backupDisplay != nil else { return primary }
            guard HostConsole.access == .desktop, let (_, saved) = try? PairSecret.restore(host: true, peer: pin),
                saved.matches(secret), saved.settings(for: identity.fingerprint) == returning,
                standby.allows(saved, peer: pin, settings: returning) else { return nil }
            let candidate = standby.pinnedDisplay
                ?? DisplayPicker.preferredDisplay(primary, backup: standby.backupDisplay)
            if candidate != primary, !SavedScreen.validatesBackup(
                candidate, primary: primary, screens: SavedScreen.inventory,
                workspaceSupported: DisplayPicker.supportsWorkspace) { return nil }
            guard standby.pinDisplay(candidate) else { return nil }
            return candidate
        }

        // Waking a panel or creating a workspace can take several seconds.
        // Re-read the approval before starting a stream on a second display.
        @MainActor func canStartPinnedBackup(_ display: UUID) -> Bool {
            guard let standby, standby.backupDisplay != nil else { return true }
            return standby.pinnedDisplay == display && approvedDesktop() == display
        }

        @MainActor public func checkMonitorDisplay(busy: Bool) {
            guard host, !testing, let display = secret.savedAccess?.display else { return }
            let check = DisplayPicker.monitorDisplay(for: display, busy: busy, backup: secret.backupDisplay)
            monitorDisplay.withLock { $0 = check }
        }

        @MainActor private func refreshMonitorDisplay() {
            checkMonitorDisplay(busy: monitorDisplay.withLock { $0.hold == .busy })
        }

        private func sendReading(initial: Bool, waits: Int = 0) throws {
            guard host, statusOnly, snapshotSent, checkingStandby, let standby, standby.available,
                let control, initial || monitoring
            else { throw Failure.invalid("Monitor unavailable.") }
            let grant = synthetic ? standby.id : secret.statusApproval
            let canContinue = grant.map(HealthSharing.monitoring) == true
            let console = synthetic ? nil : HostConsole.report
            let access = console?.access
            // Recheck the grant and cache freshness for each response. Revoking
            // live access must not silently downgrade to another one-off reading.
            var sample =
                initial || canContinue
                ? HealthSharing.snapshot(for: grant, access: access) : nil
            // After wake the first probe may still be sampling. Recheck the
            // permission and freshness on each tick, within the heartbeat limit.
            if sample == nil, let grant, initial || canContinue,
                HealthSharing.permitted(grant, access: access ?? .desktop)
            {
                guard waits < 8 else {
                    finish("No fresh Mac reading. Try Monitor again.")
                    return
                }
                nextPending = true
                let sequence = monitorSequence
                io.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                    guard let self, !self.stopped, self.nextPending, sequence == self.monitorSequence,
                        !self.holding
                    else { return }
                    self.nextPending = false
                    do { try self.sendReading(initial: initial, waits: waits + 1) } catch {
                        self.finish("Monitor ended.")
                    }
                }
                return
            }
            sample?.desktopLocked = console?.locked
            let live = canContinue && sample != nil
            let display = monitorDisplay.withLock { $0 }
            if live, secret.savedAccess?.display != nil {
                sample?.desktopHold = display.hold
                sample?.desktopBackup = display.backup
                if display.mayTryWake && sample?.desktopLocked == false && !returning.monitorOnly {
                    sample?.mayTryDisplayWake = true
                }
            }
            let available = live && sample?.desktopLocked == true && display.allowsUnlock
                && unlockApproval() != nil
            guard
                let data = try channel?.seal(
                    .statusSnapshot(
                        sample, live: live ? true : nil, macUnlock: available ? true : nil,
                        canPause: live ? true : nil,
                        alert: live && !testing && sample?.task?.canRemind == true
                            ? grant.flatMap { TaskAlerts.offer(for: $0) } : nil))
            else {
                throw Failure.invalid("Monitor unavailable.")
            }
            send(control, data)
            if live, let sample {
                monitoring = true
                // Status is irrevocable on this transport. It cannot become
                // a desktop, even after the screen unlocks.
                if initial { releaseHost() }
                statusReply.withLock {
                    $0 = MonitorReading(sample: sample, received: .now, live: true, awayRoute: nil)
                }
                expectMonitorTraffic()
            } else {
                monitoring = false
                statusReply.withLock { $0 = nil }
                io.asyncAfter(deadline: .now() + 4) { [weak self] in
                    self?.finish("Status check ended.")
                }
            }
        }
    #endif

    private func handle(_ message: Command) throws {
        // Only a paired host can offer a separate check. No health data or
        // challenge crosses this channel. The viewer must authenticate again.
        if case .monitorAvailable = message, !host, macInitiates, !statusOnly,
            secret.isStored || synthetic, phase == .requesting || phase == .active
        {
            offeredHealth.withLock { $0 = true }
            finish("Desktop paused. Monitor is available.")
            return
        }
        if try handleContinuity(message) { return }
        if monitoring {
            guard statusOnly, phase == .requesting, macInitiates else { throw Failure.invalid("Monitor ended.") }
            switch message {
            case .disconnect:
                finish("Monitor ended.")
                return
            #if os(macOS)
                case .alertOnce(let id, let token, let environment) where host && !testing:
                    guard let grant = secret.statusApproval, checkingStandby, standby?.available == true else { return }
                    TaskAlerts.change(task: id, peer: pin, grant: grant, token: token,
                                      production: environment, live: secret.remoteAccessOn)
                    return
                case .prepareMacUnlock(let id) where host && !testing:
                    preparePrompt(id)
                    return
                case .cancelMacUnlock(let id) where host && !testing:
                    if !sentUnlock && cancellablePrompt == id {
                        lockPrompt = nil
                        cancellablePrompt = nil
                    }
                    return
                case .confirmMacUnlock(let id, let envelope, let proof) where host && !testing:
                    submitPrompt(id, envelope: envelope, proof: proof)
                    return
            #endif
            case .macUnlockResponse(let id, let reply, let canCancel, let action, let notice) where !host:
                if pendingUnlock?.id == id {
                    if case .prompt = reply, canCancel == true { cancellablePrompt = id }
                    endUnlock(.response(reply, action: action, notice: notice))
                }
                return
            case .monitorNext where host && !nextPending:
                #if os(macOS)
                    nextPending = true
                    let sequence = monitorSequence
                    io.asyncAfter(deadline: .now() + 3) { [weak self] in
                        guard let self, self.monitoring, !self.stopped, sequence == self.monitorSequence,
                            self.nextPending, !self.holding
                        else { return }
                        self.nextPending = false
                        do { try self.sendReading(initial: false) } catch { self.finish("Monitor ended.") }
                    }
                    return
                #else
                    throw Failure.invalid("Only a Mac can host.")
                #endif
            case .statusSnapshot where !host && nextPending:
                nextPending = false
            default: throw Failure.invalid("Unexpected monitor command.")
            }
        }
        if phase == .requesting && macInitiates {
            switch message {
            case .disconnect where host && standby != nil:
                finish("The viewer cancelled the connection.")
                return
            case .statusSnapshot(let sample, let live, let macUnlock, let canPause, let alert) where !host && statusOnly:
                guard unlockAttempts == -1, unlockSalt == nil, sample?.valid != false else {
                    throw Failure.invalid("Unexpected status reply.")
                }
                guard let sample else {
                    finish("Status unavailable")
                    return
                }
                let away = awayRoute(control)
                let route =
                    away?.title
                    ?? (usingFallback
                        ? "Encrypted fallback" : direct != nil ? "Direct · Internet" : "Direct · Local or private")
                pathDescription.withLock { $0 = route }
                unlockAllowed.withLock { $0 = live == true && sample.desktopLocked == true && macUnlock == true }
                if live == true {
                    pauseSupported = canPause == true
                    observeMobilePath()
                    guard let control, let record = try channel?.seal(.monitorNext) else {
                        throw Failure.invalid("Monitor unavailable.")
                    }
                    monitoring = true
                    nextPending = true
                    statusReply.withLock {
                        $0 = MonitorReading(sample: sample, received: .now, live: true, awayRoute: away, taskAlert: alert)
                    }
                    parked.withLock { $0 = false }
                    send(control, record)
                    expectMonitorTraffic()
                } else {
                    guard !monitoring else { throw Failure.invalid("Monitor ended.") }
                    statusReply.withLock {
                        $0 = MonitorReading(sample: sample, received: .now, live: false, awayRoute: nil)
                    }
                    finish("Status received")
                }
                return
            case .firstBinding(let salt) where !host && !statusOnly:
                guard !testing, !routedChannel, secret.isStored, secret.acceptsRemote,
                    let control, LANInterface.verify(control), ticket.count == 32, salt.count == 32,
                    unlockSalt == nil, unlockAttempts == 0
                else { throw Failure.invalid("Unexpected approval.") }
                unlockSalt = salt
                bindingPrompt.withLock { $0 = true }
                currentSalt.withLock { $0 = RemoteStandby.enrollmentChallenge(ticket, salt: salt) }
                prompt.withLock { $0 = 1 }
                return
            case .bindingResponse(let key, let signature) where host:
                guard firstBinding, checkingStandby, let salt = bindingSalt, let control,
                    LANInterface.verify(control), !routedChannel,
                    RemoteStandby.validateEnrollment(key: key, signature: signature, ticket: ticket, salt: salt)
                else { throw Failure.invalid("Couldn’t approve this device.") }
                bindingSalt = nil
                enrollment.withLock { $0 = key }
                checkingStandby = false
                try openMedia()
                return
            case .standbyChallenge(let salt, let count) where !host:
                // A LAN-only pairing may answer the saved Mac on the same
                // verified subnet. It never authorizes nearby or routed access.
                let localPair =
                    secret.isStored && !testing && !routedChannel && !nearbyEnabled
                    && control.map(LANInterface.verify) == true
                guard secret.acceptsRemote || localPair || synthetic, unlockSalt == nil, ticket.count == 32,
                    salt.count == 32,
                    (1...3).contains(count)
                else { throw Failure.invalid("Unexpected unlock request.") }
                enrollment.withLock { $0 = nil }
                currentSalt.withLock { $0 = RemoteStandby.challenge(ticket, salt: salt, statusOnly: statusOnly) }
                unlockSalt = salt
                prompt.withLock { $0 = count }
                return
            case .standbyProof(let proof) where host:
                guard checkingStandby, let standby, standby.available, ticket.count == 32 else {
                    throw Failure.invalid("Unexpected response.")
                }
                guard !snapshotSent else { throw Failure.invalid("Check already answered.") }
                if standby.verify(proof, ticket: ticket, statusOnly: statusOnly) {
                    if statusOnly {
                        #if os(macOS)
                            snapshotSent = true
                            try sendReading(initial: true)
                            return
                        #else
                            throw Failure.invalid("A Mac is required.")
                        #endif
                    }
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
                                self?.finish(
                                    "Three failed attempts. Connect on the same Wi-Fi to approve this device again."
                                )
                            })
                    } else {
                        finish("Device approval expired.")
                    }
                }
                return
            case .standbyDenied where !host && unlockAttempts == -1:
                finish("Connect on the same Wi-Fi to approve this device again.")
                return
            default: break
            }
        }
        guard !statusOnly else { throw Failure.invalid("Unexpected status command.") }
        if case .heartbeat(let device, let status) = message {
            if let status {
                if !host { pauseSupported = status.canPause == true }
                if phase == .active, let label = DeviceLabel.received(status.deviceName) {
                    metrics.withLock { if $0.deviceName == nil { $0.deviceName = label } }
                }
                if host {
                    if !firstBinding, let offered = status.enrollmentKey, offered.count == 65, canEnroll,
                        (try? P256.Signing.PublicKey(x963Representation: offered)) != nil
                    {
                        enrollment.withLock { if $0 == nil { $0 = offered } }
                    }
                    // Only a viewer with native frame support may receive the new dimensions.
                    metrics.withLock { $0.nativeAllowed = status.native }
                    textSharing.withLock { $0 = status.acceptsText == true }
                    selectedPreset.withLock { $0 = status.portrait == true ? status.workspacePreset : nil }
                    portraitSupport.withLock { $0 = status.portrait == true }
                    filePeer.withLock { $0 = status.files == true }
                    if status.needsKey == true { refreshRequested = true }
                    compactDesktop = status.compactDesktop == true && !synthetic
                } else {
                    metrics.withLock {
                        $0.targetFPS = [30, 60].contains(status.fps ?? 0) ? status.fps : nil
                        $0.targetMbps =
                            (1...StreamPolicy.localLimit).contains(status.budget ?? 0) ? status.budget : nil
                    }
                }
            }
            if host, let device, ["iPhone", "iPad", "Mac"].contains(device) {
                metrics.withLock { if $0.device == "Viewer" { $0.device = device } }
            }
            return
        }
        guard phase == .active else { throw Failure.invalid("No active session") }
        #if os(macOS)
            if host && !testing && HostConsole.desktopPaused {
                endForConsoleChange()
                return
            }
            if host && workspacePaused && message != .disconnect { return }
        #endif
        let grants = permissions.withLock { $0 }
        switch message {
        case .disconnect: finish("The other device ended the session.")
        case .pairing(let step): try handlePair(step)
        case .permissions(let value) where !host:
            if value.voice != grants.voice { _ = fallbackAudio.take() }
            if grants.sound && !value.sound { soundSink.withLock { $0 }?(nil) }
            if value.control != grants.control {
                clearSharedText()
                clearDesk()
            }
            permissions.withLock { $0 = value }
        case .sharedText(let grant, let text) where !host:
            guard grant == grants.control, showingDisplay, RemoteInput.text(text).valid else { return }
            inbox.withLock { $0 = text }
        case .file(let grant, let event):
            guard !windowOnly, grant == deskGrant, canShareFiles, !host || inDisplayMode else { return }
            let response = transfer.handle(event)
            updateTransfer(response, grant: grant)
        case .deskReply(let grant, let id, let page) where !host:
            guard grant == deskGrant else { return }
            deskExchange.withLock { $0.accept(page, grant: grant, id: id) }
        #if os(macOS)
            case .desk(let grant, let id, let query) where host:
                guard !testing, inDisplayMode, !windowOnly, grant == deskGrant,
                    let display = desktopInput.display, desktopInput.available
                else { return }
                guard !processingDesk else {
                    write(.deskReply(grant, id, .init(result: .failed)))
                    return
                }
                if case .power(let action, let proof) = query {
                    let publicKey = powerKey(grant: grant)
                    guard
                        PowerTicket.consume(
                            &powerTicket, grant: grant, action: action, proof: proof, publicKey: publicKey)
                    else {
                        write(.deskReply(grant, id, .init(result: .denied)))
                        return
                    }
                    processingDesk = true
                    let approval = secret.statusApproval
                    Task { @MainActor [weak self] in
                        guard let self else { return }
                        let approved =
                            approval.map { UserDefaults.standard.bool(forKey: PowerAction.preference($0)) } == true
                        let sent = approved && self.deskGrant == grant && HostPower.request(action)
                        self.io.async {
                            self.processingDesk = false
                            guard self.deskGrant == grant else { return }
                            self.write(.deskReply(grant, id, .init(result: sent ? .done : .failed)))
                        }
                    }
                    return
                }
                if query == .menu || query == .windows || query == .apps || query == .focus || query == .health {
                    guard ContinuousClock.now - lastDesk >= .milliseconds(110) else {
                        write(.deskReply(grant, id, .init(result: .failed)))
                        return
                    }
                    lastDesk = .now
                }
                processingDesk = true
                // Only a biometric desktop can use the monitoring grant. An
                // attended guest, a window or a recovery gate cannot inherit it.
                let healthApproval: UUID? =
                    standby?.saved == true && secret.remoteAccessOn
                        && standby?.allows(secret, peer: pin, settings: returning) == true
                    ? secret.statusApproval : nil
                deskHost.handle(
                    query, grant: grant, display: display, healthApproval: healthApproval,
                    allowed: { [weak self] in
                        self?.deskGrant == grant
                    },
                    reply: { [weak self] result in
                        guard let self else { return }
                        self.io.async {
                            self.processingDesk = false
                            guard self.deskGrant == grant, result.valid else { return }
                            var page = result
                            if query == .apps && result.result == .ready && self.powerKey(grant: grant) != nil {
                                let ticket = PowerTicket(grant: grant)
                                page.powerNonce = ticket.nonce
                                if page.valid { self.powerTicket = ticket } else { page.powerNonce = nil }
                            }
                            self.write(.deskReply(grant, id, page))
                        }
                    }
                )
        #endif
        case .workspace(let grant, let action) where host:
            guard inDisplayMode, !windowOnly, showingDisplay, grants.workspace == true,
                grant == grants.control
            else { return }
            pendingWorkspaceAction.withLock { $0 = (grant, action) }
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
    #if os(macOS)
        public func finishMonitorPairing() async throws {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                io.async { [self] in
                    do {
                        guard host, offeredMonitor, canPair, canEnroll, pairing == .saved,
                            !inDisplayMode, !windowOnly, !monitorPairComplete, let publicKey = enrollmentKey,
                            let (_, pair) = try PairSecret.restore(host: true, peer: pin),
                            pairedWith(pair), pair.settings(for: identity.fingerprint).monitorOnly
                        else { throw Failure.invalid("Pair both devices on the same Wi-Fi.") }
                        _ = try RemoteStandby.saveMonitor(
                            pair: pair, owner: identity.fingerprint, peer: pin, key: publicKey)
                        monitorPaired.withLock { $0 = true }
                        write(.pairing(.monitorReady))
                        continuation.resume()
                    } catch { continuation.resume(throwing: error) }
                }
            }
        }
    #endif

    public func offerPairing(
        _ preferences: ViewerSettings, rememberDisplay: Bool = false, source: PairSource? = nil
    ) {
        io.async { [self] in
            guard host, canPair, pairing == .idle, preferences.fastConnect else { return }
            let fresh = PairSecret()
            let summary =
                source?.preview(
                    rememberDisplay: rememberDisplay, control: preferences.control,
                    audio: preferences.sound, remote: preferences.remote)
                ?? PairingPreview(
                    display: rememberDisplay, control: preferences.control, audio: preferences.sound,
                    remote: preferences.remote)
            offeredMonitor = source == .monitor
            if offeredMonitor && (!canEnroll || !preferences.remote) {
                pairStatus.withLock { $0 = .failed }
                return
            }
            var grants = offeredMonitor ? ViewerSettings.monitorSettings : preferences.normalized()
            grants.control = summary.control
            grants.sound = summary.audio
            if let source {
                grants.display = nil  // Only save the exact selection after capture starts.
                if source != .display { grants.voice = false }
            }
            pairingDraft = (fresh, grants)
            // The encrypted control stream is ordered. Advertise the Mac only
            // after approval, before the phone renders the invitation.
            sendStatus(name: deviceName)
            pairStatus.withLock { $0 = .waiting }
            write(.pairing(.offer(fresh.phrase, preferences.remote, summary)))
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
                sendStatus(name: deviceName)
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
            let record = try? PairSecret.restore(host: host, peer: pin), record.0 == pin, record.1.key == fresh.key
        else { return }
        if let replacingMac {
            try? replacingMac.undoViewerReplacement(peer: pin, pending: fresh)
        } else {
            try? PairSecret.discard(host: host, peer: pin)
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
        case (false, .idle, .offer(let phrase, let remote, let summary)):
            if let summary, summary.source == .monitor,
                !remote || summary.control || summary.audio || summary.display
            {
                throw Failure.invalid("Invalid Monitor offer.")
            }
            guard summary == nil || summary?.remote == remote else {
                throw Failure.invalid("Pairing choices changed.")
            }
            preview.withLock { $0 = summary }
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
        case (false, .saved, .monitorReady) where proposedAccess?.source == .monitor && !monitorPairComplete:
            monitorPaired.withLock { $0 = true }
        case (_, .waiting, .abort):
            discardPendingPair()
            pairStatus.withLock { $0 = .failed }
        default: throw Failure.invalid("Unexpected pairing step.")
        }
    }
    private func activate() {
        guard !statusOnly, !checkingStandby, unlockSalt == nil, standby?.available != false else {
            finish("Device approval expired.")
            return
        }
        prompt.withLock { $0 = 0 }
        alternate?.cancel()
        observeMobilePath()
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
            if host && !testing && HostConsole.access != .desktop {
                endForConsoleChange()
                return
            }
            if host && inDisplayMode && controlEnabled && !desktopInput.available {
                desktopInput.release()
                var value = permissions.withLock { $0 }
                value.control = nil
                setGrants(value)
            }
        #endif
        if let grant = deskGrant, transfer.state.occupied {
            let response = transfer.expire(now: .now)
            updateTransfer(response, grant: grant)
        }
        if holding {
            // Continue enforcing local access, console and transfer deadlines.
            // Only peer traffic and media deadlines are paused.
            io.asyncAfter(deadline: .now() + 1) { [weak self] in self?.heartbeat() }
            return
        }
        // The system display picker can stay open without transmitting frames.
        // Control heartbeats still enforce liveness while the user decides.
        let choosing = !synthetic && frames == 0 && !showingDisplay
        guard ms(lastActivity) < 3500, ms(lastFrame) < (choosing ? 120_000 : 4000) else {
            lost("Peer timed out.")
            return
        }
        if let stream {
            let stamp = now()
            if let report {
                let duration = Double(stamp - windowStart) / 1e9
                let rate = Double(bytesInWindow) * 8 / max(0.001, duration) / 1e6
                let delay = host && frameCount > 0 ? frameTotal / Double(frameCount) : nil
                let path = stream.currentPath
                let interface =
                    bridge != nil
                    ? "Encrypted fallback"
                    : direct != nil
                        ? "QUIC"
                        : routedChannel
                            ? "Private network"
                            : nearbyEnabled && path?.usesInterfaceType(.wifi) == true
                                && path.map({ path in
                                    if case .hostPort(.ipv6(let peer), _) = path.remoteEndpoint {
                                        return peer.isLinkLocal
                                    }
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
                    $0.localVideo = localVideoPath
                    $0.megabits = rate
                    $0.frameDelay = delay
                    $0.sample = stamp
                    $0.fps = Double(frameCount) / max(0.001, duration)
                    if startedWindowWithVideo { $0.trend.record(frames: frameCount, seconds: duration) }
                }
                report.collect(queue: io) { [weak self] value in
                    let rtt = value.aggregatePathReport.transportSmoothedRTT * 1000
                    self?.metrics.withLock { $0.rtt = rtt.isFinite && rtt > 0 ? rtt : nil }
                }
            }
            startedWindowWithVideo = showingDisplay || synthetic
            report = stream.startDataTransferReport()
            windowStart = stamp
            bytesInWindow = 0
            frameCount = 0
            frameTotal = 0
        }
        // A saved peer may finish bringing up its media channel slightly later.
        let announce = secret.isStored && nameAnnouncements < 2
        if announce { nameAnnouncements += 1 }
        sendStatus(name: announce ? deviceName : nil)
        io.asyncAfter(deadline: .now() + 1) { [weak self] in self?.heartbeat() }
    }

    private func sendStatus(name: String?) {
        var status: VideoStatus
        if host {
            status = VideoStatus(
                native: false, budget: statistics.targetMbps,
                fps: bridge == nil ? tuning.withLock { $0.fps } : FallbackUsage.fps)
        } else {
            status = VideoStatus(
                native: true, needsKey: liveVideo?.needsRefresh == true,
                enrollmentKey: canEnroll ? enrollmentKey : nil,
                acceptsText: deviceType == "iPhone" || deviceType == "iPad", portrait: true,
                files: deviceType == "iPhone" || deviceType == "iPad", workspacePreset: viewerPreset,
                compactDesktop: synthetic ? nil : true)
        }
        status.deviceName = name
        if host { status.canPause = true }
        write(.heartbeat(device: deviceType, video: status))
    }

    // A single serial encoder and a single ordered ACK reader. On fast local
    // links we may encode the next frame while the previous one is displayed.
    // At most two codec submissions AND at most three total frames including
    // network delivery. Metered and routed links keep a single frame.
    private var videoOutput = VideoOutput()
    private var encoding: Int { videoOutput.encoding }
    private var refreshRequested = false
    private var lastRefresh: UInt64 = 0
    private var frameScheduled = false
    private var pendingFrames: [UInt64] = []
    private func scheduleFrame() {
        guard !stopped, !holding, !frameScheduled, phase == .active else { return }
        let options = tuning.withLock { $0 }
        let local = localVideoPath
        let slots = StreamPolicy.frameWindow(
            localMax: options.maximum && local, smoothLocal: options.smooth && local,
            oldestAge: pendingFrames.first.map { ms($0) })
        if slots == 1 && encoding == 1 && pendingFrames.isEmpty {
            // A transition out of Max may leave one frame in VideoToolbox.
            // No further submission will release it in single-frame mode.
            media.async { [weak self] in
                guard let self, self.encoder?.canPipeline == true else { return }
                do { try self.encoder?.drain() } catch { self.io.async { self.finish("Video encoder failed.") } }
            }
        }
        guard encoding < 2, pendingFrames.count + encoding < slots else { return }
        frameScheduled = true
        io.asyncAfter(deadline: DispatchTime(uptimeNanoseconds: nextFrame)) { [weak self] in
            self?.produce()
        }
    }

    private func readAcknowledgment(_ connection: NWConnection) {
        read(connection, 1) { session, ack in
            guard ack.first == 1, !session.pendingFrames.isEmpty else { throw Failure.invalid("ACK") }
            session.frameTotal += ms(session.pendingFrames.removeFirst())
            session.frameCount += 1
            session.lastFrame = now()
            session.counts.withLock { $0.0 += 1 }
            if !session.pendingFrames.isEmpty { session.readAcknowledgment(connection) }
            session.scheduleFrame()
        }
    }

    private func produce() {
        guard !stopped, phase == .active else { return }
        guard !holding else {
            frameScheduled = false
            return
        }
        // Take the frame and reserve its ticket on the same queue. A capture
        // interruption must not turn an already-reserved ticket into a fatal error.
        let selected = display.withLock { $0 }
        if !synthetic && selected == nil {
            io.asyncAfter(deadline: .now() + 0.025) { [weak self] in self?.produce() }
            return
        }
        var settings = tuning.withLock { $0 }
        let fallbackKilobits =
            bridge == nil ? nil : fallbackUsage?.videoKilobits(sound: soundEnabled, compactDesktop: compactDesktop)
        if bridge != nil { settings.fps = FallbackUsage.fps }
        let options = settings
        let local = localVideoPath
        let maxLocal = options.maximum && local
        if pendingFrames.count + encoding
            >= StreamPolicy.frameWindow(
                localMax: maxLocal, smoothLocal: options.smooth && local,
                oldestAge: pendingFrames.first.map { ms($0) })
        {
            frameScheduled = false
            scheduleFrame()
            return
        }
        // Keep the optional metered route usable on cellular. A zero
        // target would select the encoder’s full default rate.
        let budget =
            bridge != nil
            ? min(options.cap > 0 ? options.cap : 5, 5) : min(options.cap, maxLocal ? StreamPolicy.localLimit : 40)
        let ticket = videoOutput.reserve(cap: budget)
        let id = ticket.id
        let tick = now()
        let interval = 1_000_000_000 / UInt64(options.fps)
        // Anchor the next tick to the previous deadline. A delayed dispatch
        // should not permanently reduce cadence or cause a catch-up burst.
        nextFrame = StreamPolicy.nextDeadline(previous: nextFrame, now: tick, interval: interval)
        let refresh = refreshRequested && tick - lastRefresh >= 900_000_000
        if refresh {
            refreshRequested = false
            lastRefresh = tick
        }
        frameScheduled = false
        media.async { [weak self] in
            guard let self, self.phase == .active else { return }
            do {
                try autoreleasepool {
                    if self.synthetic && self.scene == nil { self.scene = try Scene(quality: self.quality) }
                    let stamp = now()
                    let frame: Frame
                    if let selected {
                        frame = selected
                    } else if self.synthetic, let scene = self.scene {
                        frame = try scene.draw(
                            id: id, stamp: stamp, speed: 2, pointer: self.demoPointer.withLock { $0 })
                    } else {
                        throw Failure.invalid("Choose a display before streaming.")
                    }
                    let desktop = selected != nil
                    let audio = selected == nil ? Tone.samples(id) : Packet.silence
                    guard
                        let frameQuality = StreamQuality.format(
                            width: CVPixelBufferGetWidth(frame.buffer),
                            height: CVPixelBufferGetHeight(frame.buffer))
                    else { throw Failure.invalid("Unexpected frame dimensions") }
                    let changed =
                        ticket.restart || self.encoder?.quality != frameQuality
                        || self.encoder?.lowLatency != maxLocal || self.encoder?.framesPerSecond != options.fps
                    if changed {
                        try self.encoder?.drain()
                        self.encoder = try Encoder(
                            quality: frameQuality, lowLatency: maxLocal, framesPerSecond: options.fps)
                    }
                    guard let encoder = self.encoder else { throw Failure.invalid("Missing encoder") }
                    encoder.setTarget(ticket.cap, fallbackKilobits: fallbackKilobits)
                    let target = max(
                        1, (encoder.lastTarget > 0 ? encoder.lastTarget : frameQuality.bitrate) / 1_000_000)
                    self.metrics.withLock {
                        $0.targetMbps = target
                        $0.targetFPS = options.fps
                        $0.videoSize = frameQuality
                    }
                    let finish: @Sendable (Result<Packet, Error>) -> Void = { [weak self] result in
                        guard let self, self.phase == .active else { return }
                        let marked = result.map { value in
                            var packet = value
                            packet.display = desktop
                            return packet
                        }
                        self.io.async { self.deliver(marked, id: id) }
                    }
                    let key = id == 1 || changed || refresh
                    if encoder.canPipeline {
                        try encoder.submit(
                            frame.buffer, id: id, stamp: stamp, force: key, audio: audio, completion: finish)
                    } else {
                        finish(
                            Result {
                                try encoder.compress(frame.buffer, id: id, stamp: stamp, force: key, audio: audio)
                            })
                    }
                }
            } catch { self.io.async { self.finish("Video encoder failed.") } }
        }
        scheduleFrame()
    }

    // Completion order must not affect the media sequence or AEAD context.
    private func deliver(_ result: Result<Packet, Error>, id: UInt64) {
        guard !stopped, phase == .active, let stream else { return }
        #if os(macOS)
            if workspacePaused { videoOutput.interruptCapture() }
        #endif
        let ready: [Packet]
        do {
            ready = try videoOutput.finish(result, id: id)
        } catch {
            finish("Video encoder failed.")
            return
        }
        for packet in ready {
            do {
                let frame = try packet.framed(compactDesktop: compactDesktop)
                guard let ciphertext = try sender?.seal(frame) else { throw Failure.invalid("Missing sender") }
                var record = Data()
                record.put(UInt32(ciphertext.count))
                record.append(ciphertext)
                bytesInWindow += record.count
                send(stream, record)
            } catch {
                finish("Media protection failed.")
                return
            }
            if packet.display { live.withLock { $0 = true } }
            pendingFrames.append(now())
            if pendingFrames.count == 1 { readAcknowledgment(stream) }
        }
        scheduleFrame()
    }

    private func receiveFrame() {
        guard !stopped, let c = stream else { return }
        read(c, 4) { session, header in
            let length = Int(try header.read(0) as UInt32)
            try Packet.validate(length - 20, compactDesktop: !session.synthetic)
            session.read(c, length) { viewer, data in
                guard let plaintext = try viewer.recipient?.open(data),
                    Int(try plaintext.read(0) as UInt32) == plaintext.count - 4
                else { throw Failure.invalid("Invalid record") }
                let packet = try Packet.parse(plaintext.dropFirst(4), compactDesktop: !viewer.synthetic)
                guard viewer.synthetic || packet.display else {
                    throw Failure.invalid("Expected a shared display.")
                }
                guard packet.id == viewer.sequence + 1 else { throw Failure.invalid("Sequence") }
                if packet.key {
                    viewer.metrics.withLock {
                        $0.videoSize = packet.quality
                        $0.resolution = packet.quality.rawValue
                    }
                }
                viewer.bytesInWindow += length + 4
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
                frameCount += 1
                #if os(iOS)
                    if packet.display, !synthetic, frameCount == 1 {
                        let route = awayRoute(connection)
                        mobileVideo.withLock { $0 = route.map { .init(at: .now, route: $0) } }
                    }
                #endif
                live.withLock { $0 = packet.display }
                let rms = Tone.rms(packet.audio)
                counts.withLock { $0 = ($0.0 + 1, rms) }
            }
            send(connection, Data([1]))
            receiveFrame()
        }
    }
}
