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
}

enum Command: Codable, Sendable, Equatable {
    case heartbeat(device: String? = nil)
    case disconnect
    case standbyChallenge(Data, Int)
    case standbyProof(Data)
    case standbyDenied
    case pairing(PairMessage)
    case permissions(Permissions)
    case input(UUID, RemoteInput)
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
        let plain = try JSONEncoder().encode(value)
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

// ScreenCaptureKit centers the selected display in the 1920x1080 video frame.
// Only the mapped display can receive pointer events, including during a drag.
struct DisplayMap: Sendable {
    let bounds: CGRect
    func point(x: Int, y: Int, dragging: Bool) -> CGPoint? {
        guard bounds.width > 0, bounds.height > 0 else { return nil }
        let scale = min(1920 / bounds.width, 1080 / bounds.height)
        let px = (CGFloat(x) - 960) / scale + bounds.width / 2
        let py = (CGFloat(y) - 540) / scale + bounds.height / 2
        guard dragging || (px >= 0 && py >= 0 && px < bounds.width && py < bounds.height) else { return nil }
        return CGPoint(
            x: bounds.minX + min(bounds.width - 1, max(0, px)), y: bounds.minY + min(bounds.height - 1, max(0, py))
        )
    }
}

#if os(macOS)
    import ApplicationServices

    public enum MacControlAccess: Equatable, Sendable {
        case accessibility, events, ready

        init(trusted: Bool, canPost: Bool) {
            self = !trusted ? .accessibility : (canPost ? .ready : .events)
        }

        public static var current: Self {
            let trusted = AXIsProcessTrusted()
            return Self(trusted: trusted, canPost: trusted && CGPreflightPostEventAccess())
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

        var available: Bool {
            guard let display, CGDisplayIsActive(display) != 0, CGDisplayIsAsleep(display) == 0,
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
                    e?.post(tap: .cghidEventTap)
                }
            }
        }
    }
#endif
