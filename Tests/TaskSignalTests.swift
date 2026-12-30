#if os(macOS)
    import Foundation
    import Testing
    @testable import HorizonKit

    @Test func taskLastEventAndCleanup() throws {
        let signal = try TaskSignal()
        defer { signal.clear() }
        #expect(signal.read() == nil)
        let folder = signal.root.appendingPathComponent("run")
        try FileManager.default.createDirectory(
            at: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        let live = folder.appendingPathComponent("live")
        try Data().write(to: live)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: live.path)
        #expect(signal.read() == .running)
        let marker = folder.appendingPathComponent("waiting")
        try Data().write(to: marker)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: marker.path)
        #expect(signal.read() == .waiting)
        #expect(signal.read(now: Date().addingTimeInterval(25)) == .unknown)
        try FileManager.default.moveItem(at: live, to: folder.appendingPathComponent("finished"))
        #expect(signal.read() == .finished)
        signal.clear()
        #expect(!FileManager.default.fileExists(atPath: signal.root.path))
        #expect(signal.read() == .unknown)
    }
    @Test func taskScopesAndQuoting() throws {
        let first = try TaskSignal()
        let second = try TaskSignal()
        defer {
            first.clear()
            second.clear()
        }
        #expect(first.root != second.root)
        let prefix = first.prefix(for: URL(fileURLWithPath: "/tmp/Mac's Test/horizon-watch"))
        #expect(prefix.hasPrefix("/bin/bash '/tmp/Mac'\\''s Test/horizon-watch' "))
        #expect(prefix.hasSuffix("' "))
        let path = first.root.appendingPathComponent("run")
        try FileManager.default.createSymbolicLink(at: path, withDestinationURL: second.root)
        #expect(first.read() != .running)
        first.clear()
        #expect(FileManager.default.fileExists(atPath: second.root.path))
        try FileManager.default.removeItem(at: path)
    }
    @Test func commandReturnsOriginalStatus() throws {
        let wrapper = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Tools/horizon-watch")
        for (tool, expected, state) in [
            ("/usr/bin/true", Int32(0), WatchedState.finished), ("/usr/bin/false", 1, .failed),
        ] {
            let signal = try TaskSignal()
            defer { signal.clear() }
            func execute() throws -> Int32 {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: "/bin/bash")
                process.arguments = [wrapper.path, signal.root.path, tool, "private-test-input"]
                process.standardError = FileHandle.nullDevice
                try process.run()
                process.waitUntilExit()
                return process.terminationStatus
            }
            #expect(try execute() == expected)
            #expect(signal.read() == state)
            #expect(try execute() == 65)
            let folder = signal.root.appendingPathComponent("run")
            let names = try FileManager.default.contentsOfDirectory(atPath: folder.path)
            #expect(names == [state.rawValue])
            #expect(try Data(contentsOf: folder.appendingPathComponent(state.rawValue)).isEmpty)
        }
    }
    @Test func agentHooksSignalWithoutReadingOrAuthorizingPrompts() throws {
        let wrapper = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Tools/horizon-watch")
        let hooks = try TaskSignal.agentHooks(script: wrapper)
        let decoded = try JSONDecoder().decode(
            [String: [String: [[String: [[String: String]]]]]].self, from: Data(hooks.utf8))
        let signal = try TaskSignal()
        defer { signal.clear() }
        let run = signal.root.appendingPathComponent("run")
        try FileManager.default.createDirectory(
            at: run, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        #expect(
            FileManager.default.createFile(
                atPath: run.appendingPathComponent("live").path, contents: Data(),
                attributes: [.posixPermissions: 0o600]))
        let marker = run.appendingPathComponent("waiting")
        for (event, next) in [
            ("PermissionRequest", WatchedState.waiting), ("PermissionRequest", .waiting),
            ("PostToolUse", .running), ("PermissionRequest", .waiting), ("Stop", .running),
        ] {
            let text = try #require(decoded["hooks"]?[event]?.first?["hooks"]?.first?["command"])
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/bin/bash")
            proc.arguments = ["-c", text]
            proc.environment = ["HORIZON_NEEDS_INPUT_FILE": marker.path]
            let input = Pipe()
            let output = Pipe()
            input.fileHandleForWriting.write(Data("private prompt".utf8))
            input.fileHandleForWriting.closeFile()
            proc.standardOutput = output
            proc.standardInput = input
            try proc.run()
            proc.waitUntilExit()
            #expect(proc.terminationStatus == 0)
            #expect(output.fileHandleForReading.readDataToEndOfFile().isEmpty)
            #expect(signal.read() == next)
        }
    }

    @Test func eventRecoveryHasNoFakeClearAfterSleep() {
        #expect(AlertTransition.events(before: [.battery], after: [], continuous: false).isEmpty)
        let events = AlertTransition.events(before: [.cpu, .traffic], after: [.cpu, .disk], continuous: true)
        #expect(events.count == 2)
        #expect(events.first?.issue == .traffic && events.first?.resolved == true)
        #expect(events.last?.issue == .disk && events.last?.resolved == false)
    }
#endif
