#if os(macOS)
    import Foundation
    import Darwin

    /// A single local observation. Only the Mac owner creates the directory.
    /// There is no channel to run a command or send its arguments to another device.
    public struct TaskSignal: Sendable {
        let root: URL
        public init() throws {
            root = FileManager.default.temporaryDirectory.appendingPathComponent(
                "horizon-task-" + UUID().uuidString, isDirectory: true)
            guard mkdir(root.path, 0o700) == 0 else { throw CocoaError(.fileWriteUnknown) }
        }
        public func prefix(for script: URL) -> String {
            func quote(_ path: String) -> String {
                "'" + path.replacingOccurrences(of: "'", with: "'\\''") + "'"
            }
            return "/bin/bash " + quote(script.path) + " " + quote(root.path) + " "
        }
        /// Merge into a trusted project's agent configuration. These commands
        /// observe events only in a watched process and return no hook decision.
        public static func agentHooks(script: URL) throws -> String {
            let shellPath = "'" + script.path.replacingOccurrences(of: "'", with: "'\\''") + "'"
            let events = ["PermissionRequest", "PostToolUse", "UserPromptSubmit", "Stop"]
            let hooks = Dictionary(
                uniqueKeysWithValues: events.map { event in
                    let state = event == "PermissionRequest" ? "waiting" : "running"
                    let hook = ["type": "command", "command": "/bin/bash " + shellPath + " --event " + state]
                    return (event, [["hooks": [hook]]])
                })
            return String(
                decoding: try JSONSerialization.data(
                    withJSONObject: ["hooks": hooks],
                    options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]), as: UTF8.self)
        }

        private var run: URL { root.appendingPathComponent("run") }
        private func valid(_ path: URL, directory: Bool) -> stat? {
            var info = stat()
            guard lstat(path.path, &info) == 0, info.st_uid == geteuid(),
                (info.st_mode & 0o170000) == (directory ? 0o040000 : 0o100000),
                info.st_mode & 0o077 == 0
            else { return nil }
            return info
        }
        public func read(now: Date = Date()) -> WatchedState? {
            guard valid(root, directory: true) != nil else { return .unknown }
            guard valid(run, directory: true) != nil else { return nil }
            if valid(run.appendingPathComponent("finished"), directory: false) != nil { return .finished }
            if valid(run.appendingPathComponent("failed"), directory: false) != nil { return .failed }
            guard let stamp = valid(run.appendingPathComponent("live"), directory: false) else { return .unknown }
            let age = now.timeIntervalSince1970 - Double(stamp.st_mtimespec.tv_sec)
            guard (0...20).contains(age) else { return .unknown }
            if let marker = valid(run.appendingPathComponent("waiting"), directory: false), marker.st_size == 0 {
                return .waiting
            }
            return .running
        }
        public func clear() {
            guard valid(root, directory: true) != nil else { return }
            if valid(run, directory: true) != nil {
                for marker in ["live", "failed", "finished", "waiting"] {
                    _ = unlink(run.appendingPathComponent(marker).path)
                }
                _ = rmdir(run.path)
            }
            _ = rmdir(root.path)
        }
    }

    public struct AlertTransition: Sendable, Equatable {
        public let issue: HealthIssue
        public let resolved: Bool
        public static func events(before: [HealthIssue], after: [HealthIssue], continuous: Bool) -> [Self] {
            let ending =
                continuous ? before.filter { !after.contains($0) }.map { Self(issue: $0, resolved: true) } : []
            return ending
                + after.filter { !before.contains($0) || !continuous }.map { Self(issue: $0, resolved: false) }
        }
    }
#endif
