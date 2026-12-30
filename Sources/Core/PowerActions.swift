import CryptoKit
import Foundation

public enum PowerAction: String, Codable, Sendable, CaseIterable, Identifiable {
    case lock, sleep, restart
    public var id: String { rawValue }
    public var label: String {
        switch self {
        case .lock: "Lock Mac"
        case .sleep: "Sleep Mac"
        case .restart: "Restart Mac"
        }
    }
    public var symbol: String {
        switch self {
        case .lock: "lock"
        case .sleep: "moon"
        case .restart: "arrow.clockwise"
        }
    }
    public var warning: String {
        switch self {
        case .lock: "This ends sharing. You may need to unlock this Mac in person to reconnect."
        case .sleep: "This can interrupt jobs. You may need someone at home to wake your Mac."
        case .restart:
            "Running jobs may stop. Save your work first. Someone will need to sign in on the Mac after restart."
        }
    }
    public func challenge(_ nonce: Data) -> Data {
        Data(("Horizon/host-power/1/" + rawValue + "/").utf8) + nonce
    }
    public static func preference(_ approval: UUID) -> String { "allowPower." + approval.uuidString }
}

/// One challenge per approved session, bound to the current control grant.
/// A failed attempt burns the challenge. Never reuse a connection proof.
struct PowerTicket: Sendable {
    let nonce: Data
    let grant: UUID
    let expires: ContinuousClock.Instant
    init(grant: UUID, now: ContinuousClock.Instant = .now) {
        self.grant = grant
        nonce = SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }
        expires = now.advanced(by: .seconds(60))
    }
    static func consume(
        _ pending: inout Self?, grant: UUID, action: PowerAction, proof: Data,
        publicKey: Data?, now: ContinuousClock.Instant = .now
    ) -> Bool {
        defer { pending = nil }
        guard let ticket = pending, ticket.grant == grant, now < ticket.expires,
            proof.count == 64, let publicKey,
            let key = try? P256.Signing.PublicKey(x963Representation: publicKey),
            let signature = try? P256.Signing.ECDSASignature(rawRepresentation: proof)
        else { return false }
        return key.isValidSignature(signature, for: action.challenge(ticket.nonce))
    }
}

#if os(macOS)
    import AppKit
    import ApplicationServices
    enum HostPower {
        // Only system-defined requests. Never force termination or bypass
        // macOS prompts, another login session, or a protection against sleep.
        @MainActor static func request(_ action: PowerAction) -> Bool {
            guard let state = CGSessionCopyCurrentDictionary() as? [String: Any],
                state[kCGSessionOnConsoleKey as String] as? Bool == true,
                state[kCGSessionLoginDoneKey as String] as? Bool == true,
                state["CGSSessionScreenIsLocked"] as? Bool != true,
                let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier,
                !["com.apple.loginwindow", "com.apple.ScreenSaver.Engine", "com.apple.SecurityAgent"].contains(
                    front)
            else { return false }
            if action == .lock {
                guard MacControlAccess.current == .ready,
                    let down = CGEvent(keyboardEventSource: nil, virtualKey: 12, keyDown: true),
                    let up = CGEvent(keyboardEventSource: nil, virtualKey: 12, keyDown: false)
                else { return false }
                down.flags = [.maskCommand, .maskControl]
                up.flags = down.flags
                down.post(tap: .cghidEventTap)
                up.post(tap: .cghidEventTap)
                return true
            }
            guard
                let login = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.loginwindow")
                    .first(where: { $0.processIdentifier > 0 })
            else { return false }
            let event = NSAppleEventDescriptor(
                eventClass: AEEventClass(kCoreEventClass),
                eventID: AEEventID(action == .sleep ? kAESleep : kAERestart),
                targetDescriptor: NSAppleEventDescriptor(processIdentifier: login.processIdentifier),
                returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
            do {
                _ = try event.sendEvent(options: [.noReply], timeout: 2)
                return true
            } catch { return false }
        }
    }
#endif
