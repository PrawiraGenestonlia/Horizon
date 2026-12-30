import CryptoKit
import Foundation
import Network

/// Single-use candidate, scoped to one stored pair. Only discovery constructs
/// internet candidates. No text field or incoming invitation can supply one.
public struct DirectPath: Sendable {
    let local, remote: NWEndpoint
    let credential: SymmetricKey
    let created = ContinuousClock.now
    let host: Bool
    let fixture: Bool

    static func same(_ first: NWEndpoint?, _ second: NWEndpoint) -> Bool {
        guard case .hostPort(let lhs, let a) = first, case .hostPort(let rhs, let b) = second, a == b else {
            return false
        }
        switch (lhs, rhs) {
        case (.ipv4(let l), .ipv4(let r)): return l.rawValue == r.rawValue
        case (.ipv6(let l), .ipv6(let r)): return l.rawValue == r.rawValue
        default: return false
        }
    }

    func matches(_ connection: NWConnection) -> Bool {
        guard let path = connection.currentPath, path.status == .satisfied else { return false }
        return Self.same(path.remoteEndpoint, remote) && Self.same(path.localEndpoint, local)
    }
}
