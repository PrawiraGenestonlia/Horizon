import Foundation

/// A Monitor reading is expected every three seconds. UI and storage must
/// not treat the previous reading as live while a stalled link times out.
public enum MonitorEvidence {
    public static func isLive(age: Duration) -> Bool {
        age >= .zero && age < .seconds(10)
    }

    /// Compare copies of the same reading, never device names or pairing IDs.
    /// Keep the conservative cleanup behavior for old records without a tag.
    public static func clearWidget(scoped: UUID?, latest: UUID?) -> Bool {
        guard let scoped, let latest else { return true }
        return scoped == latest
    }

    public static func shouldWrite(
        measured: Date, previous: Date?, first: Bool, detailsChanged: Bool,
        scoped: UUID?, latest: UUID?
    ) -> Bool {
        guard let previous else { return true }
        let elapsed = measured.timeIntervalSince(previous)
        guard elapsed >= 0 else { return false }
        return first || detailsChanged || elapsed >= 60 || scoped == nil || scoped != latest
    }
}
