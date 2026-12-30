#if os(macOS)
    import Foundation
    import IOKit.ps
    import Security
    import ServiceManagement

    /// On a clean install a daemon without a background-item record can report
    /// .notFound. Only an explicit setup action may register it, never launch.
    public enum PowerRegistration {
        public static func prepare(
            status: () -> SMAppService.Status, register: () throws -> Void
        ) throws -> SMAppService.Status {
            let initial = status()
            if initial == .enabled || initial == .requiresApproval { return initial }
            do { try register() } catch {
                let updated = status()
                if updated == .requiresApproval || updated == .enabled { return updated }
                throw error
            }
            return status()
        }
    }

    /// Keep the saved choice separate from the current power source and window state.
    /// A disabled master switch must never silently re-arm closed-lid hosting.
    public enum WakePreference: Sendable {
        case off, onPower, includingLid

        public init(defaults: UserDefaults) {
            if !defaults.bool(forKey: "keepAwakeOnPower") {
                self = .off
            } else {
                self = defaults.bool(forKey: "keepAwakeClosedLid") ? .includingLid : .onPower
            }
        }

        public func save(to defaults: UserDefaults) {
            defaults.set(self == .includingLid, forKey: "keepAwakeClosedLid")
            defaults.set(self != .off, forKey: "keepAwakeOnPower")
        }

        public func effective(dashboardOpen: Bool) -> Self {
            dashboardOpen ? self : .off
        }

        public func supported(helperAvailable: Bool) -> Self {
            self == .includingLid && !helperAvailable ? .onPower : self
        }
    }

    public enum HostPower {
        public enum Source { case mains, battery, unknown }
        public static var source: Source {
            guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
                let value = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue()
            else { return .unknown }
            switch value as String {
            case kIOPSACPowerValue: return .mains
            case kIOPSBatteryPowerValue: return .battery
            default: return .unknown
            }
        }

        public static var hasLid: Bool { read("AppleClamshellState") != nil }
        public static var sleepDisabled: Bool? { read("SleepDisabled") }
        public static var safeTemperature: Bool {
            switch ProcessInfo.processInfo.thermalState {
            case .nominal, .fair: true
            default: false
            }
        }
        private static func read(_ key: String) -> Bool? {
            let domain = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
            guard domain != IO_OBJECT_NULL else { return nil }
            defer { IOObjectRelease(domain) }
            return IORegistryEntryCreateCFProperty(domain, key as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? Bool
        }
    }

    // Both processes derive requirements from their own signature. No caller-supplied
    // identifiers, paths, commands or configuration ever cross the privileged boundary.
    public struct PowerIdentity: Sendable {
        public static let suffix = ".lid-power"
        public let app: String
        public var label: String { app + Self.suffix }
        private let team: String

        public static func current(helper: Bool) -> Self? {
            var code: SecCode?
            var signedCode: SecStaticCode?
            var info: CFDictionary?
            guard SecCodeCopySelf([], &code) == errSecSuccess, let code,
                SecCodeCopyStaticCode(code, [], &signedCode) == errSecSuccess, let signedCode,
                SecCodeCopySigningInformation(signedCode, SecCSFlags(rawValue: kSecCSSigningInformation), &info)
                    == errSecSuccess,
                let fields = info as? [String: Any],
                let id = fields[kSecCodeInfoIdentifier as String] as? String,
                let team = fields[kSecCodeInfoTeamIdentifier as String] as? String
            else { return nil }
            return Self(id: id, team: team, helper: helper)
        }

        init?(id: String, team: String, helper: Bool) {
            guard !team.isEmpty, team.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }),
                id.hasSuffix(Self.suffix) == helper, id.contains("."),
                id.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "." || $0 == "-") })
            else { return nil }
            app = helper ? String(id.dropLast(Self.suffix.count)) : id
            guard !app.isEmpty else { return nil }
            self.team = team
        }

        public func requirement(forHelper: Bool) -> String {
            let peer = forHelper ? label : app
            return "anchor apple generic and identifier \"\(peer)\" and certificate leaf[subject.OU] = \"\(team)\""
        }
    }

    @objc(HorizonPowerLease) public protocol PowerLease {
        func renew(withReply reply: @escaping @Sendable (Int) -> Void)
    }

    // Foundation calls the proxy error handler on its own queue. Build it
    // outside the UI actor even when the client creates its connection there.
    public enum PowerChannel {
        public nonisolated static func proxy(
            _ connection: NSXPCConnection, failed: @escaping @Sendable () -> Void
        ) -> (any PowerLease)? {
            let onError: @Sendable (any Error) -> Void = { _ in failed() }
            return connection.remoteObjectProxyWithErrorHandler(onError) as? PowerLease
        }
    }

    public enum LidStatus: Int, Sendable {
        case waiting, active, unavailable, otherOwner, restoring, battery, thermal, inactiveUser
    }

    // Only the helper can change the machine-wide switch. This state machine also runs
    // with a simulated system in tests. The journal outlives a crash or sudden reboot.
    public protocol SleepSystem {
        var disabled: Bool? { get }
        var journal: Bool { get }
        func claim() -> Bool
        func clear() -> Bool
        func setDisabled(_ value: Bool) -> Bool
    }

    public struct LidLease {
        private var owns = false
        private var deadline: ContinuousClock.Instant?
        public private(set) var recovering: Bool
        public init(system: any SleepSystem) { recovering = system.journal }

        public mutating func reconcile(
            _ system: any SleepSystem, now: ContinuousClock.Instant,
            renew: Bool, connected: Bool, consoleUser: Bool, onAC: Bool, cool: Bool, hasLid: Bool
        ) -> LidStatus {
            if recovering { return restore(system, then: .waiting) }
            let pause: LidStatus?
            if !connected {
                pause = .waiting
            } else if !consoleUser {
                pause = .inactiveUser
            } else if !hasLid {
                pause = .unavailable
            } else if !onAC {
                pause = .battery
            } else if !cool {
                pause = .thermal
            } else if !renew && (deadline == nil || now >= (deadline ?? now)) {
                pause = .waiting
            } else {
                pause = nil
            }
            if let pause {
                deadline = nil
                return restore(system, then: pause)
            }
            if renew { deadline = now.advanced(by: .seconds(15)) }
            guard let disabled = system.disabled else { return restore(system, then: .unavailable) }
            if owns {
                if disabled { return .active }
                return restore(system, then: .unavailable)
            }
            guard !disabled else { return .otherOwner }
            guard renew, system.claim() else { return .unavailable }
            owns = true
            guard system.setDisabled(true), system.disabled == true else {
                return restore(system, then: .unavailable)
            }
            return .active
        }

        private mutating func restore(_ system: any SleepSystem, then status: LidStatus) -> LidStatus {
            guard owns || recovering else { return status }
            recovering = true
            deadline = nil
            // Always undo our own request, even if verification failed after the write.
            guard system.setDisabled(false), system.disabled == false, system.clear() else { return .restoring }
            owns = false
            recovering = false
            return status
        }
    }
#endif
