/// Presentation only. A saved preference alone never implies a live listener.
/// Exclude Macs that this computer connects to before building the summary.
public enum ServerReadiness: Equatable, Sendable {
    case unpaired, paused, finishLocally, review, monitor, desktop

    public struct Viewer: Sendable {
        public let state: ServerReadiness
        public init(enrolled: Bool, enabled: Bool, healthOnly: Bool, desktop: Bool, monitor: Bool) {
            if !enrolled {
                state = desktop && !healthOnly ? .finishLocally : .review
            } else if !enabled {
                state = .paused
            } else if desktop && !healthOnly {
                state = .desktop
            } else {
                state = monitor ? .monitor : .review
            }
        }
    }

    public static func summary(_ viewers: [Viewer]) -> Self {
        guard !viewers.isEmpty else { return .unpaired }
        for state in [Self.desktop, .monitor, .finishLocally, .review] {
            if viewers.contains(where: { $0.state == state }) { return state }
        }
        return .paused
    }
}
