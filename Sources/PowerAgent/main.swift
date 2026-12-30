#if os(macOS)
    import Darwin
    import Foundation
    import PowerSupport
    import SystemConfiguration

    private struct SystemSleep: SleepSystem {
        let path: String
        var disabled: Bool? { HostPower.sleepDisabled }
        var journal: Bool {
            var info = stat()
            return lstat(path, &info) == 0 && info.st_uid == 0 && info.st_mode & S_IFMT == S_IFREG
        }
        func claim() -> Bool {
            let fd = open(path, O_CREAT | O_WRONLY | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
            guard fd >= 0 else { return false }
            close(fd)
            return true
        }
        func clear() -> Bool { unlink(path) == 0 || errno == ENOENT }

        func setDisabled(_ value: Bool) -> Bool {
            let tool = Process()
            tool.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
            tool.arguments = ["disablesleep", value ? "1" : "0"]
            tool.environment = ["PATH": "/usr/bin:/bin:/usr/sbin:/sbin"]
            tool.standardInput = FileHandle.nullDevice
            tool.standardOutput = FileHandle.nullDevice
            tool.standardError = FileHandle.nullDevice
            do { try tool.run() } catch { return false }
            let end = ContinuousClock.now.advanced(by: .seconds(2))
            while tool.isRunning && ContinuousClock.now < end { usleep(20_000) }
            if tool.isRunning {
                tool.terminate()
                return false
            }
            guard tool.terminationStatus == 0 else { return false }
            // powerd can acknowledge the preference before the registry reflects it.
            for _ in 0..<25 {
                if disabled == value { return true }
                usleep(20_000)
            }
            return false
        }
    }

    private func consoleUID() -> uid_t? {
        var uid: uid_t = 0
        guard SCDynamicStoreCopyConsoleUser(nil, &uid, nil) != nil, uid > 0 else { return nil }
        return uid
    }

    // All mutations, including teardown and timer callbacks, are serialized on main.
    private final class Watchdog: @unchecked Sendable {
        private let system: SystemSleep
        private var lease: LidLease
        private var owner: UUID?
        private var user: uid_t?
        private var lastRequest = ContinuousClock.now
        private var stopping = false

        init(_ identity: PowerIdentity) {
            let system = SystemSleep(path: "/private/var/db/\(identity.label).active")
            self.system = system
            lease = LidLease(system: system)
        }
        func heartbeat(_ id: UUID, user uid: uid_t) -> LidStatus {
            dispatchPrecondition(condition: .onQueue(.main))
            guard !stopping, consoleUID() == uid else { return .inactiveUser }
            lastRequest = .now
            user = uid
            owner = id
            return check(renew: true)
        }
        func lost(_ id: UUID) {
            guard id == owner else { return }
            owner = nil
            _ = check()
        }
        func tick(shutdown: Bool = false) {
            dispatchPrecondition(condition: .onQueue(.main))
            if shutdown {
                stopping = true
                owner = nil
            }
            let result = check()
            if result == .restoring { return }  // Retry every second until normal sleep is restored.
            if stopping || ContinuousClock.now - lastRequest > .seconds(40) { exit(EXIT_SUCCESS) }
        }
        private func check(renew: Bool = false) -> LidStatus {
            let live = owner != nil
            return lease.reconcile(
                system, now: .now, renew: renew, connected: live, consoleUser: live && consoleUID() == user,
                onAC: live && HostPower.source == .mains, cool: live && HostPower.safeTemperature,
                hasLid: live && HostPower.hasLid)
        }
    }

    private final class Client: NSObject, PowerLease, @unchecked Sendable {
        let id = UUID()
        let watchdog: Watchdog
        let uid: uid_t
        init(_ service: Watchdog, uid: uid_t) {
            watchdog = service
            self.uid = uid
        }
        func renew(withReply reply: @escaping @Sendable (Int) -> Void) {
            DispatchQueue.main.async { reply(self.watchdog.heartbeat(self.id, user: self.uid).rawValue) }
        }
        func ended() {
            DispatchQueue.main.async { self.watchdog.lost(self.id) }
        }
    }

    private final class Listener: NSObject, NSXPCListenerDelegate {
        let watchdog: Watchdog
        init(_ watchdog: Watchdog) { self.watchdog = watchdog }
        func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
            let uid = connection.effectiveUserIdentifier
            guard uid == consoleUID() else { return false }
            let client = Client(watchdog, uid: uid)
            connection.exportedInterface = NSXPCInterface(with: PowerLease.self)
            connection.exportedObject = client
            connection.invalidationHandler = { client.ended() }
            connection.interruptionHandler = { client.ended() }
            connection.resume()
            return true
        }
    }

    private func serve() -> Never {
        guard getuid() == 0, geteuid() == 0, CommandLine.arguments.count == 1,
            let identity = PowerIdentity.current(helper: true)
        else { exit(EX_NOPERM) }
        let watchdog = Watchdog(identity)
        let delegate = Listener(watchdog)
        let listener = NSXPCListener(machServiceName: identity.label)
        listener.setConnectionCodeSigningRequirement(identity.requirement(forHelper: false))
        listener.delegate = delegate
        signal(SIGTERM, SIG_IGN)
        let stop = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        stop.setEventHandler { watchdog.tick(shutdown: true) }
        stop.resume()
        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(deadline: .now(), repeating: 1, leeway: .milliseconds(100))
        timer.setEventHandler { watchdog.tick() }
        timer.resume()
        listener.resume()
        withExtendedLifetime((listener, delegate, timer, stop)) { dispatchMain() }
    }

    serve()
#endif
