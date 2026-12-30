import Foundation

/// Stored in the same local Keychain item as the peer fingerprint and secret.
/// Never infer a persistent permission from a currently active grant.
public struct ViewerSettings: Codable, Equatable, Sendable {
    public var name = ""
    public var fastConnect = false
    // A logical source, never an OS display ID. Resolve only through the
    // local virtual display bridge, never to an attached physical monitor.
    public static let phoneWorkspace = UUID(uuidString: "9CCF5996-CB87-4461-A5FD-1136410050C9")!
    public var display: UUID?
    // A missing display alone never authorizes Monitor. Only a new, mutually
    // confirmed local pairing may create this scope.
    var readOnlyHealth: Bool?
    // Only the host's attended pairing flow sets this local intent. Legacy
    // records, one-time shares and display changes do not imply consent.
    private(set) var monitorOnEnrollment: Bool?
    public var monitorOnly: Bool { readOnlyHealth == true }
    static var monitorSettings: Self {
        var value = Self().remembering(isNewPair: true)
        value.readOnlyHealth = true
        return value
    }
    public var usesWorkspace: Bool { display == Self.phoneWorkspace }
    public func canRememberConnection(selected: UUID?, localApproval: Bool, alreadyBound: Bool) -> Bool {
        localApproval && fastConnect && display != nil && display == selected && !alreadyBound
    }
    // Optional for backwards-compatible, local-only migration.
    private var remoteAccess: Bool?
    public var remote: Bool {
        get { remoteAccess == true }
        set { remoteAccess = newValue ? true : nil }
    }
    public var control = false
    public var sound = false
    public var voice = false
    public init() {}

    /// A new offer still needs the viewer’s confirmation. Editing a saved
    /// pairing must never expand a grant made by an earlier version.
    public func remembering(isNewPair: Bool, reuseDisplay: Bool = false) -> Self {
        var value = self
        value.fastConnect = true
        if isNewPair {
            value.remote = true
            value.monitorOnEnrollment = reuseDisplay ? true : nil
        }
        return value
    }

    public func normalized() -> Self {
        var value = self
        value.name = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(40))
        if value.monitorOnly {
            value.display = nil
            value.control = false
            value.voice = false
            value.sound = false
        }
        if !value.fastConnect {
            value.monitorOnEnrollment = nil
            value.remote = false
            value.control = false
            value.display = nil
            value.voice = false
            value.sound = false
        }
        return value
    }
}

struct HostRecord: Codable, Equatable, Sendable {
    let owner: String
    let settings: ViewerSettings
    var route: String? = nil
    var access: SavedAccess? = nil
    // Never treat a removed, expired or invalidated key as an older pair
    // that has not enrolled yet. A new attended approval is required.
    var requiresOwner: Bool? = nil
}

/// Bounded to the current connection. Keep only delivery counts and elapsed
/// time. An idle display picker must never appear as a video stall.
public struct VideoTrend: Equatable, Sendable {
    private struct Window: Equatable, Sendable {
        let frames: Int
        let seconds: Double
    }
    private var samples: [Window] = []
    public init() {}
    public var duration: Double { samples.reduce(0) { $0 + $1.seconds } }
    public var rates: [Double] { samples.map { Double($0.frames) / $0.seconds } }
    public var average: Double? {
        guard !samples.isEmpty else { return nil }
        return samples.reduce(0.0) { $0 + Double($1.frames) } / duration
    }
    mutating func record(frames: Int, seconds: Double) {
        guard frames >= 0, seconds.isFinite, seconds > 0, seconds <= 60 else { return }
        samples.append(Window(frames: frames, seconds: seconds))
        while samples.count > 60 || duration > 60.5 { samples.removeFirst() }
    }
}

public struct LinkMetrics: Equatable, Sendable {
    public internal(set) var resolution: String?
    public internal(set) var videoSize: StreamQuality?
    public internal(set) var nativeAllowed = false
    public internal(set) var targetFPS: Int?
    public internal(set) var fps = 0.0
    public internal(set) var trend = VideoTrend()
    public internal(set) var localVideo = false
    public internal(set) var targetMbps: Int?
    public internal(set) var sample: UInt64 = 0
    public internal(set) var interface = "Direct"
    public internal(set) var megabits: Double?
    public internal(set) var rtt: Double?
    public internal(set) var frameDelay: Double?
    public internal(set) var device = "Viewer"
    public internal(set) var deviceName: String?
    public init() {}
}

/// Consent dialogs suspend live input. Resume only on the display the user
/// was looking at, with the same OS permission, after the dialog closes.
public struct ControlConsent: Sendable, Equatable {
    public let display: UUID?
    public let wasActive: Bool
    public let wasSaved: Bool
    public init(display: UUID?, active: Bool, saved: Bool) {
        self.display = display
        wasActive = active
        wasSaved = saved
    }

    public func shouldResume(display current: UUID?, authorized: Bool, applied: Bool?) -> Bool {
        guard authorized, let display, display == current else { return false }
        guard let applied else { return wasActive }
        if applied { return true }
        // Saving an unrelated setting leaves a session-only grant alone.
        return wasActive && !wasSaved
    }
}
