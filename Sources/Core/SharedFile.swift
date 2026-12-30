import Foundation

public struct SharedFile: Sendable, Equatable {
    public enum Stage: Sendable { case idle, offered, pending, sending, receiving, received, delivered, cancelled }
    public static let limit = 32 * 1024 * 1024
    public static let types = [
        "jpg", "jpeg", "heic", "heif", "png", "webp", "gif", "tiff", "mp4", "mov", "m4v", "pdf", "txt", "csv",
        "md", "docx", "xlsx", "pptx",
    ]
    public internal(set) var stage: Stage = .idle
    public internal(set) var id = UUID()
    public internal(set) var name = ""
    public internal(set) var count = 0
    public internal(set) var progress = 0
    public var occupied: Bool {
        switch stage {
        case .idle, .delivered, .cancelled: false
        default: true
        }
    }
    public init() {}
    public static func permits(name: String, count: Int) -> Bool {
        guard (1...limit).contains(count), name.utf8.count <= 120, name == DeskRow.clean(name, 120),
            !name.hasPrefix("."), !name.contains(".."), !name.contains("/"), !name.contains("\\"),
            !name.contains(":"), name.unicodeScalars.allSatisfy({ $0.properties.generalCategory != .format }),
            let dot = name.lastIndex(of: ".")
        else { return false }
        return types.contains(String(name[name.index(after: dot)...]).lowercased())
    }
}

enum FileEvent: Sendable, Codable, Equatable {
    case offer(UUID, String, Int)
    case accept(UUID)
    case piece(UUID, Int, Data)
    case ack(UUID, Int)
    case cancel(UUID)
}

// Only runs on PrivateSession.io. No paths, URLs or automatic writes. The
// receiver must explicitly accept before even the first byte is retained.
struct FileExchange {
    static let piece = 4608
    static let window = 8
    private(set) var state = SharedFile()
    private var outgoing = Data()
    private var incoming = Data()
    private var cursor = 0
    private var until = ContinuousClock.now

    var received: Data? { state.stage == .received ? incoming : nil }
    mutating func offer(_ name: String, data: Data) -> FileEvent? {
        guard !state.occupied, SharedFile.permits(name: name, count: data.count) else { return nil }
        self = Self()
        outgoing = data
        state.name = name
        state.count = data.count
        state.stage = .pending
        until = .now.advanced(by: .seconds(90))
        return .offer(state.id, name, data.count)
    }
    mutating func accept(_ id: UUID) -> FileEvent? {
        guard id == state.id, state.stage == .offered else { return nil }
        state.stage = .receiving
        until = .now.advanced(by: .seconds(25))
        return .accept(id)
    }
    mutating func dismiss(_ id: UUID) -> FileEvent? {
        guard id == state.id else { return nil }
        let notify = state.occupied && state.stage != .received
        self = Self()
        return notify ? .cancel(id) : nil
    }
    mutating func expire(now: ContinuousClock.Instant) -> FileEvent? {
        guard state.occupied, now >= until else { return nil }
        let id = state.id
        let cancel = dismiss(id)
        state.stage = .cancelled
        return cancel
    }
    mutating func next() -> FileEvent? {
        guard state.stage == .sending, cursor < state.count,
            cursor - state.progress < Self.window * Self.piece
        else { return nil }
        let offset = cursor
        cursor = min(state.count, offset + Self.piece)
        let start = outgoing.startIndex
        return .piece(state.id, offset, outgoing.subdata(in: (start + offset)..<(start + cursor)))
    }
    mutating func handle(_ event: FileEvent) -> FileEvent? {
        switch event {
        case .offer(let id, let name, let count):
            guard !state.occupied, SharedFile.permits(name: name, count: count) else { return .cancel(id) }
            self = Self()
            state.id = id
            state.stage = .offered
            state.name = name
            state.count = count
            until = .now.advanced(by: .seconds(90))
        case .accept(let id):
            guard state.stage == .pending, id == state.id else { return nil }
            state.stage = .sending
            until = .now.advanced(by: .seconds(25))
        case .piece(let id, let offset, let data):
            guard state.id == id else { return nil }
            guard state.stage == .receiving, offset == incoming.count, data.count > 0,
                data.count == min(Self.piece, state.count - incoming.count)
            else {
                if state.stage == .received { return nil }
                return dismiss(id)
            }
            incoming.append(data)
            state.progress = incoming.count
            if state.progress == state.count {
                state.stage = .received
                until = .now.advanced(by: .seconds(600))
            } else {
                until = .now.advanced(by: .seconds(25))
            }
            return .ack(id, state.progress)
        case .ack(let id, let n):
            guard state.id == id, state.stage == .sending else { return nil }
            guard n == min(state.progress + Self.piece, state.count), n <= cursor else { return dismiss(id) }
            state.progress = n
            until = .now.advanced(by: .seconds(25))
            if n == state.count {
                outgoing = Data()
                state.stage = .delivered
            }
        case .cancel(let id):
            guard state.id == id, state.occupied, state.stage != .received else { return nil }
            self = Self()
            state.stage = .cancelled
        }
        return nil
    }
}
