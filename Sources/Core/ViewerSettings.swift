import Foundation

/// Stored in the same local Keychain item as the peer fingerprint and secret.
/// Never infer a persistent permission from a currently active grant.
public struct ViewerSettings: Codable, Equatable, Sendable {
    public var name = ""
    public var fastConnect = false
    public var display: UUID?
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

    public func normalized() -> Self {
        var value = self
        value.name = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(40))
        if !value.fastConnect {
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
}

public struct LinkMetrics: Equatable, Sendable {
    public internal(set) var interface = "Direct"
    public internal(set) var megabits: Double?
    public internal(set) var rtt: Double?
    public internal(set) var frameDelay: Double?
    public internal(set) var device = "Viewer"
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
