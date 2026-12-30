import Foundation

public enum QuickChord: String, Codable, CaseIterable, Sendable {
    case newWindow = "New window"
    case newTab = "New tab"
    case address = "Address bar"
    case find = "Find"
    case selectAll = "Select all"
    case copy = "Copy"
    case paste = "Paste"
    case undo = "Undo"
    case redo = "Redo"
    case save = "Save"
    case reload = "Reload"
    case switchApp = "Switch app"
    case spotlight = "Spotlight"
    case minimize = "Minimize"
    case hide = "Hide app"
    case escape = "Escape"
    case tab = "Tab"
    case previousTab = "Previous tab"
    case nextTab = "Next tab"
    case zoomIn = "Zoom in"
    case zoomOut = "Zoom out"
    case home = "Start of line"
    case end = "End of line"
    case top = "Top of page"
    case bottom = "End of page"
    var chord: (UInt16, UInt8) {
        switch self {
        case .newWindow: (45, 1)
        case .newTab: (17, 1)
        case .address: (37, 1)
        case .find: (3, 1)
        case .selectAll: (0, 1)
        case .copy: (8, 1)
        case .paste: (9, 1)
        case .undo: (6, 1)
        case .redo: (6, 9)
        case .save: (1, 1)
        case .reload: (15, 1)
        case .switchApp: (48, 1)
        case .spotlight: (49, 1)
        case .minimize: (46, 1)
        case .hide: (4, 1)
        case .escape: (53, 0)
        case .tab: (48, 0)
        case .previousTab: (48, 12)
        case .nextTab: (48, 4)
        case .zoomIn: (24, 1)
        case .zoomOut: (27, 1)
        case .home: (123, 1)
        case .end: (124, 1)
        case .top: (126, 1)
        case .bottom: (125, 1)
        }
    }
}

public struct KeySequence: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public var name: String
    public var steps: [QuickChord]
    public init(name: String = "", steps: [QuickChord] = []) {
        id = UUID()
        self.name = name
        self.steps = steps
    }
    public var valid: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && name.count <= 36
            && (1...6).contains(steps.count)
    }
    public var summary: String { steps.map(\.rawValue).joined(separator: " → ") }
    public static func load(_ data: Data) -> [Self] {
        guard data.count <= 32768, let value = try? JSONDecoder().decode([Self].self, from: data),
            value.count <= 12, Set(value.map(\.id)).count == value.count, value.allSatisfy(\.valid)
        else { return [] }
        return value
    }
}
