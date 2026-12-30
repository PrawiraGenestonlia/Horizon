import CryptoKit
import Foundation

/// Pins only rank fresh commands. A stored value cannot select or run a command.
public enum DesktopShortcuts {
    public static func pin(tag: String, section: String, app: String, row: DeskRow) -> String {
        let parts = [tag, section, app, row.title, section == "Apps" ? "Open app" : row.detail, row.keys]
        return Data(SHA256.hash(data: Data(parts.joined(separator: "\u{0}").utf8))).base64EncodedString()
    }

    /// Use the Mac's actual localised, enabled menu items. Prefer the person's
    /// pins, then a short list of navigation and reading shortcuts. Never infer
    /// a key event from text. The Mac resolves its single-use selection token.
    public static func suggestions(for page: DeskPage, tag: String?, pins: [String]) -> [DeskRow] {
        guard page.result == .ready, !page.name.isEmpty else { return [] }
        let useful = ["⌘F", "⌘L", "⌘+", "⌘=", "⌘-", "⌘T", "⌘G", "⌘0"]
        var chosen = [DeskRow]()
        if let tag {
            let ranked = page.rows.compactMap { row -> (Int, DeskRow)? in
                guard let index = pins.firstIndex(of: pin(tag: tag, section: "Menu", app: page.name, row: row))
                else { return nil }
                return (index, row)
            }
            chosen = ranked.sorted { $0.0 < $1.0 }.map(\.1)
        }
        for key in useful {
            let matches = page.rows.filter { $0.keys == key }
            guard matches.count == 1, let row = matches.first,
                !chosen.contains(where: { $0.id == row.id })
            else { continue }
            chosen.append(row)
        }
        return Array(chosen.prefix(10))
    }
}

/// UIKit produces fractional points and the existing input channel takes whole
/// pixels. Carry the remainder through one gesture so slow scrolling still moves.
public struct ScrollPixels {
    private var x = 0.0
    private var y = 0.0
    public init() {}
    public mutating func take(dx: Double, dy: Double) -> RemoteInput? {
        guard dx.isFinite, dy.isFinite else { return nil }
        x = min(4096, max(-4096, x + dx * 2))
        y = min(4096, max(-4096, y + dy * 2))
        let whole = (Int(x), Int(y))
        x -= Double(whole.0)
        y -= Double(whole.1)
        guard whole != (0, 0) else { return nil }
        return .scroll(whole.0, whole.1)
    }
}
