import Foundation

// The phone can request a list or use one short-lived opaque selection.
// The wire format has no fields for paths, executable names, URLs or scripts.
public enum DeskQuery: Codable, Sendable, Equatable {
    case apps, menu, windows, focus, health
    case use(UUID)
    case more(UUID)
    case power(PowerAction, Data)
}

public struct DeskRow: Codable, Sendable, Identifiable, Equatable {
    public let id: UUID
    public let title: String
    public let detail: String
    public let keys: String
    init(_ title: String, _ detail: String, _ keys: String = "") {
        id = UUID()
        self.title = Self.clean(title, 72)
        self.detail = Self.clean(detail, 48)
        self.keys = Self.clean(keys, 24)
    }
    static func clean(_ value: String, _ limit: Int) -> String {
        var result = ""
        for character in value.unicodeScalars {
            let v = character.value
            if v < 32 || (127...159).contains(v) || (0x2028...0x202E).contains(v) || (0x2066...0x2069).contains(v)
            {
                continue
            }
            if result.utf8.count + character.utf8.count > limit { break }
            result.unicodeScalars.append(character)
        }
        return result.trimmingCharacters(in: .whitespaces)
    }
}

public struct DeskPage: Codable, Sendable, Equatable {
    public enum Result: String, Codable, Sendable { case ready, done, changed, denied, failed }
    public var result: Result = .ready
    public var name: String = ""
    public var rows: [DeskRow] = []
    public var battery: Int?
    public var plugged: Bool?
    public var health: ServerVitals?
    public var editable: Bool?
    /// Optional, clipped to the display being controlled. Older hosts omit it.
    public var focusedWindow: CGRect?
    public var powerNonce: Data?
    var next: UUID?

    static func healthOnly(_ sample: ServerVitals?) -> Self {
        guard let sample, sample.valid else { return .init(result: .denied) }
        return .init(health: sample)
    }
    var valid: Bool {
        guard focusedWindow.map(DesktopCoordinates.validWindow) ?? true,
            powerNonce.map({ $0.count == 32 }) ?? true, health?.valid != false, rows.count <= 40,
            Set(rows.map(\.id)).count == rows.count,
            name == DeskRow.clean(name, 72), battery.map({ (0...100).contains($0) }) ?? true,
            rows.allSatisfy({
                !$0.title.isEmpty && $0.title == DeskRow.clean($0.title, 72)
                    && $0.detail == DeskRow.clean($0.detail, 48) && $0.keys == DeskRow.clean($0.keys, 24)
            })
        else { return false }
        return ((try? JSONEncoder().encode(self).count) ?? Int.max) <= 7200
    }
    @discardableResult mutating func append(_ row: DeskRow) -> Bool {
        guard !row.title.isEmpty else { return false }
        rows.append(row)
        if !valid {
            rows.removeLast()
            return false
        }
        return true
    }
}

// Capabilities are usable once, for one display-control grant and one list.
// Never retain accessibility objects in user defaults or across a reconnect.
struct DeskSelections<T> {
    private var records: [UUID: T] = [:]
    private var owner: UUID?
    private var expiry = ContinuousClock.now
    mutating func begin(_ grant: UUID, now: ContinuousClock.Instant = .now) {
        records.removeAll()
        owner = grant
        expiry = now.advanced(by: .seconds(60))
    }
    mutating func add(_ row: DeskRow, _ value: T) {
        if records.count < 200 { records[row.id] = value }
    }
    mutating func take(_ id: UUID, grant: UUID, now: ContinuousClock.Instant = .now) -> T? {
        guard grant == owner, now < expiry, let value = records[id] else { return nil }
        records.removeAll()
        return value
    }
}

struct DeskExchange {
    private var waiting: (grant: UUID, id: UUID)?
    private var reply: DeskPage?
    mutating func start(_ grant: UUID, id: UUID) {
        waiting = (grant, id)
        reply = nil
    }
    mutating func accept(_ page: DeskPage, grant: UUID, id: UUID) {
        guard waiting?.grant == grant, waiting?.id == id, reply == nil, page.valid else { return }
        reply = page
    }
    mutating func take(_ id: UUID) -> DeskPage? {
        guard waiting?.id == id, let reply else { return nil }
        self = Self()
        return reply
    }
    mutating func cancel(_ id: UUID) { if waiting?.id == id { self = Self() } }
}
