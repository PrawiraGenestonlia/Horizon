import CoreGraphics
import CryptoKit
import Foundation

public enum PointerAction: String, Codable, Sendable {
    case move, down, up, rightDown, rightUp
}

public enum RemoteInput: Codable, Sendable, Equatable {
    case pointer(PointerAction, Int, Int)
    case scroll(Int, Int)
    case key(UInt16, Bool, UInt8)
    case text(String)
    case release

    var valid: Bool {
        switch self {
        case .pointer(_, let x, let y): (0..<1920).contains(x) && (0..<1080).contains(y)
        case .scroll(let x, let y): (-4096...4096).contains(x) && (-4096...4096).contains(y)
        case .key(let code, _, let flags): code < 127 && flags < 16
        case .text(let value): !value.isEmpty && value.utf16.count <= 256
        case .release: true
        }
    }
}

struct Permissions: Codable, Sendable, Equatable {
    var control: UUID?
    var voice: UUID?
    var sound = false
    // Optional for older peers. This is a host status, never an access grant.
    var autoStandby: Bool?
    var workspace: Bool?
    var tools: Bool?
    // Capability only. The host checks the current control grant and sharing preference on every read.
    var healthQuery: Bool?
    // Older hosts implement menu and window actions as part of tools.
    var windowActions: Bool?

    var supportsHealthQuery: Bool { tools == true && control != nil && healthQuery == true }
    var supportsWindowActions: Bool { tools == true && control != nil && windowActions != false }
}

// Optional keyed heartbeat fields are ignored by older builds. This hint
// never changes authorization, network policy, or the chosen display.
struct VideoStatus: Codable, Sendable, Equatable {
    var native: Bool
    var budget: Int?
    var fps: Int?
    var needsKey: Bool?
    var enrollmentKey: Data?
    var acceptsText: Bool?
    var portrait: Bool?
    var files: Bool?
    var workspacePreset: Int?
    var deviceName: String?
    // Receivers advertise this in the existing authenticated heartbeat.
    // No change in access. Older peers ignore the extra optional key.
    var compactDesktop: Bool?
    var canPause: Bool?
}

public enum WorkspaceAction: String, Codable, Sendable {
    case moveFrontWindow, dim, reveal
}

enum Command: Codable, Sendable, Equatable {
    case heartbeat(device: String? = nil, video: VideoStatus? = nil)
    case disconnect
    case monitorAvailable
    case firstBinding(Data)
    case bindingResponse(Data, Data)
    case standbyChallenge(Data, Int)
    case standbyProof(Data)
    case statusSnapshot(ServerVitals?, live: Bool? = nil, macUnlock: Bool? = nil, canPause: Bool? = nil, alert: TaskAlertOffer? = nil)
    case alertOnce(UUID, Data?, production: Bool? = nil)
    case viewerPause(UUID)
    case viewerReturn(UUID)
    case prepareMacUnlock(UUID)
    case confirmMacUnlock(UUID, Data, Data)
    case macUnlockResponse(
        UUID, MacUnlockReply, canCancel: Bool? = nil, action: MacSignInAction? = nil,
        notice: MacSignInNotice? = nil)
    case cancelMacUnlock(UUID)
    case monitorNext
    case standbyDenied
    case pairing(PairMessage)
    case permissions(Permissions)
    case input(UUID, RemoteInput)
    case sharedText(UUID, String)
    case workspace(UUID, WorkspaceAction)
    case file(UUID, FileEvent)
    case desk(UUID, UUID, DeskQuery)
    case deskReply(UUID, UUID, DeskPage)
    case sound(Data)
    case voice(UUID, Data)
    case mute(UUID)
}

// The HPKE exporter supplies distinct keys for the two control directions.
// CryptoKit generates each AES-GCM nonce. Ordered delivery is required.
struct ControlChannel {
    private let transmit, receive: SymmetricKey
    private var sent: UInt64 = 0, received: UInt64 = 0
    static let maximum = 8192
    init(host: Bool, export: (Data, Int) throws -> SymmetricKey) throws {
        let forward = try export(Data("Horizon/v3/host".utf8), 32)
        let back = try export(Data("Horizon/v3/viewer".utf8), 32)
        transmit = host ? forward : back
        receive = host ? back : forward
    }
    mutating func seal(_ value: Command) throws -> Data {
        var aad = Data()
        aad.put(sent)
        // Binary data full of 0xff encodes as slashes. Escaping each one
        // would overflow even a small, otherwise valid control record.
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.withoutEscapingSlashes]
        let plain = try encoder.encode(value)
        guard let sealed = try AES.GCM.seal(plain, using: transmit, authenticating: aad).combined,
            sealed.count <= Self.maximum
        else { throw Failure.invalid("Control limit") }
        sent += 1
        var record = Data()
        record.put(UInt16(sealed.count))
        record.append(sealed)
        return record
    }
    mutating func open(_ record: Data) throws -> Command {
        guard (29...Self.maximum).contains(record.count) else { throw Failure.invalid("Control size") }
        var aad = Data()
        aad.put(received)
        let clear = try AES.GCM.open(AES.GCM.SealedBox(combined: record), using: receive, authenticating: aad)
        let command = try JSONDecoder().decode(Command.self, from: clear)
        received += 1
        return command
    }
}

// The host and viewer map the selected display into the same input coordinates.
// Only the mapped display can receive pointer events, including during a drag.
struct DisplayMap: Sendable {
    let bounds: CGRect
    func point(x: Int, y: Int, dragging: Bool) -> CGPoint? {
        guard bounds.width > 0, bounds.height > 0 else { return nil }
        let input = DesktopCoordinates.content(width: bounds.width, height: bounds.height)
        let location = CGPoint(x: x, y: y)
        guard dragging || input.contains(location) else { return nil }
        let px = (location.x - input.minX) / input.width * bounds.width
        let py = (location.y - input.minY) / input.height * bounds.height
        return CGPoint(
            x: bounds.minX + min(bounds.width - 1, max(0, px)), y: bounds.minY + min(bounds.height - 1, max(0, py))
        )
    }
}

#if os(macOS)
    import ApplicationServices

    public enum MacControlAccess: Equatable, Sendable {
        case accessibility, events, ready

        // HorizonKit is shared by both executables. Read the signed host
        // bundle, never a user preference or a flag supplied by the viewer.
        public static let storeHost = Bundle.main.object(forInfoDictionaryKey: "HorizonStoreHost") as? Bool == true

        init(trusted: Bool, canPost: Bool, storeHost: Bool = false) {
            if !storeHost && !trusted { self = .accessibility }
            else { self = canPost ? .ready : .events }
        }

        public static var current: Self {
            let trusted = !storeHost && AXIsProcessTrusted()
            return Self(trusted: trusted, canPost: (storeHost || trusted) && CGPreflightPostEventAccess(),
                        storeHost: storeHost)
        }

        /// Rechecking the Mac can invalidate an unsaved choice, but can never
        /// turn it on or silently clear a previously saved device permission.
        public func reviewedControl(requested: Bool, saved: Bool, desktop: Bool) -> Bool {
            requested && (saved || (desktop && self == .ready))
        }

        /// System Settings moved desktop control twice. The pane is guidance
        /// only. It cannot confer permission, even when a user returns from it.
        public enum SettingsPane: String, Sendable {
            case accessibility = "Accessibility"
            case deviceControl = "Device Control & Data Access"
            case protection = "System & App Protection Override"

            public static var current: Self {
                let version = ProcessInfo.processInfo.operatingSystemVersion
                return pane(major: version.majorVersion, minor: version.minorVersion)
            }

            static func pane(major: Int, minor: Int) -> Self {
                if major > 27 || (major == 27 && minor >= 3) { return .protection }
                return major == 27 ? .deviceControl : .accessibility
            }
        }

        /// The system can approve one app without allowing clicks on a
        /// desktop. Only use this distinction to explain a failed preflight.
        /// It must never replace the event permission checked for every input.
        public enum DesktopPermission: Equatable, Sendable {
            case permitted, requestEvents, limited, noDesktopAccess, eventsUnavailable

            init(access: MacControlAccess, requested: Bool, allApps: Bool?, anyApp: Bool) {
                if access == .ready { self = .permitted }
                else if !requested || allApps == nil { self = .requestEvents }
                else if allApps == true { self = .eventsUnavailable }
                else { self = anyApp ? .limited : .noDesktopAccess }
            }

            public var canReviewDesktop: Bool { self == .limited || self == .noDesktopAccess }

            /// On 27.3 the user selects the app in Settings. Asking for an
            /// all-apps prompt may silently do nothing. Don't retry the prompt
            /// or send the user back through a grant they already made.
            public func setupAction(in pane: SettingsPane) -> SetupAction {
                switch self {
                case .permitted: .none
                case .eventsUnavailable: .locateForRelaunch
                case .requestEvents, .limited, .noDesktopAccess:
                    pane == .protection ? .openSettings : .requestAccess
                }
            }

            public enum SetupAction: Equatable, Sendable {
                case none, openSettings, requestAccess, locateForRelaunch
            }
        }

        @MainActor public func desktopPermission(afterRequest: Bool) -> DesktopPermission {
            guard self != .ready else { return .permitted }
            guard afterRequest else { return .requestEvents }
            #if compiler(>=6.4)
            if #available(macOS 27.3, *) {
                let options = [kAXTrustedCheckOptionTargetBundleIdentifier as String:
                               kAXTrustedCheckTargetAllApplications as String]
                return .init(access: self, requested: true,
                             allApps: AXIsProcessTrustedWithOptions(options as CFDictionary),
                             anyApp: AXIsProcessTrusted())
            }
            #endif
            return .requestEvents
        }
    }

    // Accessed only on PrivateSession.io. No event tap or global keyboard listener.
    final class DesktopInput {
        var display: CGDirectDisplayID?
        private var held: Set<UInt16> = []
        private var button: CGMouseButton?
        private var last = CGPoint.zero
        private var lastDown: UInt64 = 0
        private var clickCount: Int64 = 1
        private let source = CGEventSource(stateID: .privateState)
        let delivery = ControlDelivery()

        private func markDiagnostic(_ event: CGEvent?) {
            guard let marker = delivery.marker() else { return }
            event?.setIntegerValueField(.eventSourceUserData, value: marker)
        }

        var available: Bool {
            guard let display, !HostConsole.desktopPaused, CGDisplayIsActive(display) != 0,
                CGDisplayIsAsleep(display) == 0,
                MacControlAccess.current == .ready
            else { return false }
            return true
        }

        func release() {
            for key in held {
                let e = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: false)
                e?.flags = []
                e?.post(tap: .cghidEventTap)
            }
            held.removeAll()
            if let button {
                mouse(button == .left ? .leftMouseUp : .rightMouseUp, button, last)
                self.button = nil
            }
        }
        private func mouse(_ type: CGEventType, _ button: CGMouseButton, _ point: CGPoint) {
            let e = CGEvent(
                mouseEventSource: source, mouseType: type, mouseCursorPosition: point, mouseButton: button)
            e?.setIntegerValueField(.mouseEventClickState, value: clickCount)
            if type == .leftMouseDown { markDiagnostic(e) }
            e?.post(tap: .cghidEventTap)
            last = point
        }

        func handle(_ action: RemoteInput) {
            guard let display, available, action.valid else {
                release()
                return
            }
            switch action {
            case .release: release()
            case .pointer(let kind, let x, let y):
                guard
                    let position = DisplayMap(bounds: CGDisplayBounds(display)).point(
                        x: x, y: y, dragging: button != nil)
                else { return }
                switch kind {
                case .move:
                    mouse(
                        button == .left ? .leftMouseDragged : button == .right ? .rightMouseDragged : .mouseMoved,
                        button ?? .left, position)
                case .down, .rightDown:
                    guard button == nil else { return }
                    let left = kind == .down
                    let current = now()
                    clickCount =
                        left && current - lastDown < 450_000_000
                            && hypot(last.x - position.x, last.y - position.y) < 4 ? min(3, clickCount + 1) : 1
                    lastDown = current
                    button = left ? .left : .right
                    mouse(left ? .leftMouseDown : .rightMouseDown, button!, position)
                case .up, .rightUp:
                    guard let button else { return }
                    mouse(button == .left ? .leftMouseUp : .rightMouseUp, button, position)
                    self.button = nil
                }
            case .scroll(let x, let y):
                let e = CGEvent(
                    scrollWheelEvent2Source: source, units: .pixel, wheelCount: 2, wheel1: Int32(y),
                    wheel2: Int32(x), wheel3: 0)
                e?.location = last
                e?.post(tap: .cghidEventTap)
            case .key(let code, let down, let flags):
                let e = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: down)
                var mask: CGEventFlags = []
                if flags & 1 != 0 { mask.insert(.maskCommand) }
                if flags & 2 != 0 { mask.insert(.maskAlternate) }
                if flags & 4 != 0 { mask.insert(.maskControl) }
                if flags & 8 != 0 { mask.insert(.maskShift) }
                e?.flags = mask
                if down {
                    markDiagnostic(e)
                    if !held.insert(code).inserted { e?.setIntegerValueField(.keyboardEventAutorepeat, value: 1) }
                } else if held.remove(code) == nil {
                    return
                }
                e?.post(tap: .cghidEventTap)
            case .text(let text):
                let characters = Array(text.utf16)
                for down in [true, false] {
                    let e = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: down)
                    e?.flags = []
                    e?.keyboardSetUnicodeString(stringLength: characters.count, unicodeString: characters)
                    if down { markDiagnostic(e) }
                    e?.post(tap: .cghidEventTap)
                }
            }
        }
    }
#endif
