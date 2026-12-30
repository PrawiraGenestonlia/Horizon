#if os(macOS)
    import AppKit
    import Security
    import HorizonKit

    /// Only the local Docker Desktop socket and fixed CLI verbs. Never use a
    /// configured remote Docker context, a shell, a user command, logs or inspect.
    enum LocalContainers {
        static let binary = URL(fileURLWithPath: "/Applications/Docker.app/Contents/Resources/bin/docker")
        static var installed: Bool { FileManager.default.isExecutableFile(atPath: binary.path) }
        struct Instance: Identifiable, Sendable {
            let id, name: String
            let running: Bool
        }
        @concurrent static func list() async -> [Instance]? {
            guard
                let output = run(
                    ["container", "ls", "--all", "--no-trunc", "--format", "{{.ID}}\t{{.Names}}\t{{.State}}"],
                    seconds: 4)
            else { return nil }
            return output.split(separator: "\n").compactMap {
                let fields = $0.split(separator: "\t").map(String.init)
                guard fields.count == 3, CheckTarget.validContainer(fields[0]) else { return nil }
                return Instance(id: fields[0], name: String(fields[1].prefix(80)), running: fields[2] == "running")
            }
        }

        @concurrent static func restart(id: String) async -> Bool {
            guard CheckTarget.validContainer(id), let items = await list(), items.contains(where: { $0.id == id })
            else { return false }
            return run(["container", "restart", id], seconds: 30) != nil
        }

        private static func run(_ arguments: [String], seconds: TimeInterval) -> String? {
            let socket = URL.homeDirectory.appending(path: ".docker/run/docker.sock")
            guard installed, FileManager.default.fileExists(atPath: socket.path),
                binary.resolvingSymlinksInPath().standardizedFileURL == binary
            else { return nil }
            var code: SecStaticCode?
            var requirement: SecRequirement?
            guard SecStaticCodeCreateWithPath(binary as CFURL, [], &code) == errSecSuccess, let code,
                SecRequirementCreateWithString(
                    "anchor apple generic and certificate leaf[subject.OU] = \"9BNSXJN65R\"" as CFString, [],
                    &requirement) == errSecSuccess,
                let requirement, SecStaticCodeCheckValidity(code, [], requirement) == errSecSuccess
            else { return nil }
            let process = Process()
            process.executableURL = binary
            process.arguments = ["--host", "unix://" + socket.path] + arguments
            process.environment = ["HOME": URL.homeDirectory.path, "PATH": "/usr/bin:/bin"]
            process.standardInput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            let pipe = Pipe()
            process.standardOutput = pipe
            do { try process.run() } catch { return nil }
            let timer = DispatchWorkItem { if process.isRunning { process.terminate() } }
            DispatchQueue.global().asyncAfter(deadline: .now() + seconds, execute: timer)
            defer { timer.cancel() }
            var data = Data()
            while let part = try? pipe.fileHandleForReading.read(upToCount: 8192), !part.isEmpty {
                guard data.count + part.count <= 512 * 1024 else {
                    process.terminate()
                    return nil
                }
                data.append(part)
            }
            process.waitUntilExit()
            guard process.terminationStatus == 0 else { return nil }
            return String(data: data, encoding: .utf8)
        }
    }
#endif
