import Foundation

/// Routes only requests scheduled by this app. These tags identify local
/// cards, never network endpoints, credentials or permission to connect.
public enum MonitorReminder: Sendable, Equatable {
    case checkIn
    case work(String)
    case overnight(String)
    case stale(String)

    public static let stalePrefix = "Horizon.StaleReading."
    private static let workPrefix = "Horizon.ReviewWork."
    private static let overnightPrefix = "Horizon.Overnight."
    public var identifier: String {
        switch self {
        case .checkIn: "Horizon.LocalCheckIn"
        case .work(let id): Self.workPrefix + id
        case .overnight(let id): Self.overnightPrefix + id
        case .stale(let id): Self.stalePrefix + id
        }
    }

    public init?(identifier: String) {
        if identifier == Self.checkIn.identifier {
            self = .checkIn
            return
        }
        for prefix in [Self.workPrefix, Self.overnightPrefix, Self.stalePrefix] where identifier.hasPrefix(prefix)
        {
            let target = identifier.dropFirst(prefix.count)
            guard target.utf8.count == 36, target.hasPrefix("mac."),
                target.dropFirst(4).allSatisfy({ $0.isASCII && $0.isHexDigit && !$0.isUppercase })
            else { return nil }
            if prefix == Self.workPrefix {
                self = .work(String(target))
            } else if prefix == Self.overnightPrefix {
                self = .overnight(String(target))
            } else {
                self = .stale(String(target))
            }
            return
        }
        return nil
    }

    public func includes(_ id: String) -> Bool {
        switch self {
        case .checkIn: id.hasPrefix("mac.")
        case .work(let key), .stale(let key), .overnight(let key): id == key
        }
    }
}
