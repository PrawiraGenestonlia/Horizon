import Foundation

public enum WatchedState: String, Codable, Sendable, Equatable {
    case running, waiting, finished, failed, unknown, appOpen, appClosed
    public var needsReview: Bool { self == .waiting || self == .failed || self == .unknown }
    public var label: String {
        switch self {
        case .running: "Task running"
        case .waiting: "Task needs input"
        case .finished: "Task finished"
        case .failed: "Task failed"
        case .unknown: "No recent update"
        case .appOpen: "Watched app open"
        case .appClosed: "Watched app closed"
        }
    }
}

/// On-device state transitions only. No commands, output, names or stable peer IDs.
public struct TaskJournal: Sendable, Codable {
    public struct Entry: Codable, Identifiable, Sendable {
        public let id: UUID
        public let date: Date
        public let state: WatchedState?
        public var text: String { state?.label ?? "Watching stopped · Outcome unknown" }
    }
    public private(set) var entries: [Entry] = []
    public init() {}
    public mutating func record(_ state: WatchedState?, at date: Date = .now) {
        if state == nil {
            guard let last = entries.first?.state, ![.finished, .failed, .appClosed].contains(last) else { return }
        }
        entries.insert(Entry(id: UUID(), date: date, state: state), at: 0)
        entries = Array(entries.prefix(30))
    }
    public static func restore(_ data: Data?, at date: Date = .now) -> Self {
        guard let data, data.count < 16384, var journal = try? JSONDecoder().decode(Self.self, from: data),
            journal.entries.count <= 30
        else { return Self() }
        journal.record(nil, at: date)
        return journal
    }
}

public struct MonitorAlerts: Sendable {
    private var active = Set<String>()
    public init() {}
    public mutating func update(_ sample: ServerVitals) -> [String] {
        let current = sample.attention
        defer { active = Set(current) }
        return current.filter { !active.contains($0) }
    }
}

/// Only bounded, user-approved values may leave the Mac.
/// Disk sizes, addresses, app names, and samples from earlier sessions stay local.
public struct ServerVitals: Codable, Sendable, Equatable {
    public var cpu, gpu, memory, battery: Int?
    public var plugged: Bool?
    public enum EnergyMode: String, Codable, Sendable {
        case automatic = "Automatic"
        case low = "Low Power"
        case high = "High Power"
    }
    public var energyMode: EnergyMode?
    public var batteryHealth: Int?
    public var charging: Bool?
    public var powerSourceLabel: String {
        if charging == true { return "Charging" }
        if plugged == true { return battery == 100 ? "Fully charged" : "Plugged in" }
        return plugged == false ? "On battery" : "Battery"
    }
    public var heat = 0
    public var pressure: Int?
    public var cpuC, gpuC, batteryC, ssdC, palmC, wifiC: Int?
    public var fan1, fan2, fanPercent: Int?
    public var watts, adapterWatts, volts: Double?
    /// Adapter capability is distinct from instantaneous input power.
    public var adapterRatingWatts, batteryMilliamps: Int?
    public var upload, download: Int?
    public var networkAvailable: Bool?
    public var keepAwake: Bool?
    public var lowStorage: Bool?
    /// Present only in authenticated Monitor responses. Absence means unknown.
    public var desktopLocked: Bool?
    /// Only a reason to withhold an action. Its absence is never a grant.
    /// No display names, identifiers, screen count or process names cross the link.
    public enum DesktopHold: String, Codable, Sendable {
        case busy, display, workspace, mirror, recording

        public var title: String {
            switch self {
            case .busy: "Desktop in use"
            case .display: "Saved display unavailable"
            case .workspace: "Phone Workspace unavailable"
            case .mirror: "Saved display is mirrored"
            case .recording: "Screen Recording required"
            }
        }
        public var action: String {
            switch self {
            case .busy: "Keep Monitor open. Desktop returns when the other session ends."
            case .display: "Monitor checks again automatically. If the screen is disconnected, reconnect it or choose a display in Devices on the Mac."
            case .workspace: "Choose a display in Devices on the Mac. This edition can’t create a virtual display."
            case .mirror: "Turn off mirroring in Displays on the Mac. Only the saved display can be shared."
            case .recording: "On the Mac, open Diagnostics and allow Screen Recording."
            }
        }
    }
    public var desktopHold: DesktopHold?
    /// Compatibility hint only. Older viewers keep showing the display hold.
    /// Starting Desktop always needs a separate authenticated request.
    public var mayTryDisplayWake: Bool?
    public var offersDisplayRetry: Bool {
        mayTryDisplayWake == true && desktopLocked == false && desktopHold == .display && desktopBackup == nil
    }
    /// The kind of approved backup currently ready for a live desktop.
    /// No display identity travels with a reading.
    public enum DesktopBackup: String, Codable, Sendable { case builtIn, workspace }
    public var desktopBackup: DesktopBackup?
    /// Coarse evidence for a fresh overnight check. No boot time or login history.
    public var observedForDay: Bool?

    public var attention: [String] {
        let health = warningKinds
        var reasons = health.filter(\.urgent).map(\.message)
        if task == .waiting { reasons.append("A task needs input. Open the original app to continue.") }
        if task == .failed { reasons.append("A task failed. Review the job on your Mac.") }
        let missing = (details ?? []).filter { $0.state == .missing }
        for item in missing { reasons.append(item.label + " · " + item.condition) }
        if (checks?.failed ?? 0) > missing.filter({ [.service, .app, .model].contains($0.kind) }).count {
            reasons.append("Another check needs attention. Review Checks under Health on your Mac.")
        }
        reasons += health.filter { !$0.urgent }.map(\.message)
        return reasons
    }
    public var task: WatchedState?
    public var checks: CheckCounts?
    public var details: [SharedCheck]?

    /// Presentation only. These are derived from values already shared with the reader.
    public enum Warning: Hashable, Sendable {
        case criticalHeat, heat, lowBattery, memory, storage, network, onBattery
        public var urgent: Bool { self == .criticalHeat || self == .heat || self == .lowBattery }
        public var title: String {
            switch self {
            case .criticalHeat: "Your Mac is critically hot"
            case .heat: "Your Mac is running hot"
            case .lowBattery: "Your Mac’s battery is low"
            case .memory: "Memory pressure is high"
            case .storage: "Your Mac is low on storage"
            case .network: "Your Mac has no active network"
            case .onBattery: "Your Mac is on battery"
            }
        }
        public var shortLabel: String {
            switch self {
            case .criticalHeat: "Critical heat"
            case .heat: "Running hot"
            case .lowBattery: "Low battery"
            case .memory: "High memory pressure"
            case .storage: "Low storage"
            case .network: "Offline"
            case .onBattery: "On battery"
            }
        }
        public var guidance: String {
            switch self {
            case .criticalHeat, .heat: "Check ventilation and pause demanding work."
            case .lowBattery: "Connect power soon."
            case .memory: "Review apps in Activity Monitor."
            case .storage: "Review Storage in System Settings."
            case .network: "Check Wi-Fi or Ethernet."
            case .onBattery: "Your Mac may sleep."
            }
        }
        public var message: String { title + ". " + guidance }
    }

    public var warningKinds: [Warning] {
        var alerts = [Warning]()
        if heat >= 2 { alerts.append(heat == 3 ? .criticalHeat : .heat) }
        if plugged == false && (battery ?? 100) <= 15 { alerts.append(.lowBattery) }
        if (pressure ?? 0) >= 2 { alerts.append(.memory) }
        if lowStorage == true { alerts.append(.storage) }
        if networkAvailable == false { alerts.append(.network) }
        if plugged == false && (battery ?? 100) > 15 { alerts.append(.onBattery) }
        return alerts
    }
    public var warnings: [String] { warningKinds.map(\.message) }
    public init() {}

    var valid: Bool {
        (details.map {
            (1...12).contains($0.count) && $0.allSatisfy(\.valid) && Set($0.map(\.id)).count == $0.count
        } ?? true)
            && checks?.valid != false
            && (mayTryDisplayWake != true || offersDisplayRetry)
            && (batteryHealth == nil || (battery != nil && (1...100).contains(batteryHealth ?? 0)))
            && (charging == nil || battery != nil && (charging == false || plugged == true))
            && [cpu, gpu, memory, battery, fanPercent].compactMap { $0 }.allSatisfy { (0...100).contains($0) }
            && (0...3).contains(heat) && [nil, 1, 2, 4].contains(pressure)
            && [cpuC, gpuC, batteryC, ssdC, palmC, wifiC].compactMap { $0 }.allSatisfy { (1...125).contains($0) }
            && [fan1, fan2].compactMap { $0 }.allSatisfy { (0...16000).contains($0) }
            && [watts, adapterWatts, volts].compactMap { $0 }.allSatisfy { (0...1500).contains($0) }
            && (adapterRatingWatts.map { plugged == true && (1...1500).contains($0) } ?? true)
            && (batteryMilliamps.map { battery != nil && (-50_000...50_000).contains($0) } ?? true)
            && [upload, download].compactMap { $0 }.allSatisfy { (0...100_000_000_000).contains($0) }
    }
    /// The compact menu bar title omits unsupported sensors and never
    /// represents an initial, unavailable counter as zero.
    public var menuSummary: String {
        let values = [("CPU", cpu), ("GPU", gpu), ("MEM", memory)].compactMap { label, value in
            value.map { "\(label) \($0)%" }
        }
        return values.isEmpty ? "Measuring…" : values.joined(separator: "  ")
    }

    public var heatLabel: String {
        switch heat {
        case 0: "Normal"
        case 1: "Warm"
        case 2: "High"
        case 3: "Critical"
        default: "Unavailable"
        }
    }
}

#if os(macOS)
    import os

    public enum HealthIssue: String, CaseIterable, Sendable, Identifiable, Codable {
        case criticalHeat, highHeat, battery, power, memory, disk, network, cpu, traffic
        public var id: String { rawValue }
        public var label: String {
            switch self {
            case .criticalHeat: "Critical thermal pressure"
            case .highHeat: "Mac running hot"
            case .battery: "Low battery"
            case .power: "External power lost"
            case .memory: "High memory pressure"
            case .disk: "Startup disk nearly full"
            case .network: "Network unavailable"
            case .cpu: "Sustained CPU load"
            case .traffic: "High network traffic"
            }
        }
        public var advice: String {
            switch self {
            case .criticalHeat, .highHeat: "Check ventilation and pause demanding tasks."
            case .battery, .power: "Check the charger. Hosting may stop on battery."
            case .memory: "Review memory use in Activity Monitor."
            case .disk: "Less than 5 GB free. Review Storage in System Settings."
            case .network: "Check Wi-Fi or Ethernet on the Mac."
            case .cpu: "CPU was at least 95% for two minutes. Review running apps."
            case .traffic: "Network activity stayed above your limit for a minute."
            }
        }
        var delay: TimeInterval {
            switch self {
            case .criticalHeat: 0
            case .power, .battery: 10
            case .highHeat, .memory, .disk: 30
            case .network, .traffic: 60
            case .cpu: 120
            }
        }
    }

    public struct HealthAlerts: Sendable {
        private var first = [HealthIssue: TimeInterval]()
        private var last = [HealthIssue: TimeInterval]()
        private var lastSample: TimeInterval?
        private var wasOnPower = false
        public private(set) var active: [HealthIssue] = []
        public init() {}

        public mutating func update(
            _ data: ServerVitals, free: Int64?, trafficLimitMB: Int,
            requiresPower: Bool, now: TimeInterval
        ) -> [HealthIssue] {
            if let lastSample, now - lastSample > 15 || now < lastSample {
                first.removeAll()
                active.removeAll()
            }
            lastSample = now
            if data.plugged == true { wasOnPower = true }
            var conditions = Set<HealthIssue>()
            if data.heat == 3 { conditions.insert(.criticalHeat) }
            if data.heat == 2 { conditions.insert(.highHeat) }
            if data.plugged == false {
                if let level = data.battery, level <= 15 {
                    conditions.insert(.battery)
                } else if wasOnPower || requiresPower {
                    conditions.insert(.power)
                }
            }
            if let level = data.pressure, level >= 2 { conditions.insert(.memory) }
            if let free, free >= 0 && free < 5_000_000_000 { conditions.insert(.disk) }
            if data.networkAvailable == false { conditions.insert(.network) }
            if let cpu = data.cpu, cpu >= 95 { conditions.insert(.cpu) }
            if trafficLimitMB > 0,
                Double(max(data.upload ?? 0, data.download ?? 0)) >= Double(trafficLimitMB) * 1_000_000
            {
                conditions.insert(.traffic)
            }
            let previous = active
            active.removeAll()
            var notify = [HealthIssue]()
            for issue in HealthIssue.allCases {
                guard conditions.contains(issue) else {
                    first[issue] = nil
                    continue
                }
                if first[issue] == nil { first[issue] = now }
                guard now - (first[issue] ?? now) >= issue.delay else { continue }
                active.append(issue)
                guard !previous.contains(issue), now - (last[issue] ?? -.infinity) >= 1800 else { continue }
                last[issue] = now
                notify.append(issue)
            }
            return notify
        }
    }

    /// A local edit is staged until the existing viewer is saved. This value never
    /// travels over the network and cannot apply to a new approval.
    public struct DevicePermissions: Equatable, Sendable {
        public enum Health: Sendable { case off, snapshot, live }
        public let grant: UUID
        public var health: Health
        public var whileLocked: Bool
        public var syncApps: Bool
        private let initialHealth: Health
        private let initialLock: Bool
        private let initialSync: Bool
        public var power: Bool

        public static func == (lhs: Self, rhs: Self) -> Bool {
            lhs.grant == rhs.grant && lhs.health == rhs.health && lhs.whileLocked == rhs.whileLocked
                && lhs.syncApps == rhs.syncApps && lhs.power == rhs.power
        }

        public init(_ grant: UUID) {
            self.grant = grant
            health = HealthSharing.monitoring(grant) ? .live : HealthSharing.allowed(grant) ? .snapshot : .off
            whileLocked = HealthSharing.whileLocked(grant)
            syncApps = HealthSharing.syncsApps(grant)
            initialHealth = health
            initialLock = whileLocked
            initialSync = syncApps
            power = UserDefaults.standard.bool(forKey: PowerAction.preference(grant))
        }
        /// This single choice is staged. Cancel and edits to a different
        /// device never change the active approval.
        public mutating func setMonitoring(_ enabled: Bool) {
            health = enabled ? .live : .off
            whileLocked = enabled
        }

        public func apply(to current: UUID?, enabled: Bool, control: Bool, access: StandbySuspension.Admission) {
            guard access == .desktop, current == grant else { return }
            let saved = Self(grant)
            // A desktop edit must not rewrite a newer Monitor decision, erase a
            // paused device’s choices or silently re-enable a revoked permission.
            if health == .off && saved.health != .off {
                HealthSharing.allow(grant, enabled: false)
            } else if health == .live && saved.health == initialHealth {
                if initialHealth != .live && enabled { HealthSharing.allowMonitoring(grant, enabled: true) }
                if initialLock != whileLocked && (!whileLocked || enabled) {
                    HealthSharing.allowWhileLocked(grant, enabled: whileLocked)
                }
                if initialSync != syncApps && (!syncApps || enabled) {
                    HealthSharing.setAppSync(syncApps, grant: grant)
                }
            }
            let allowPower = control && power && (enabled || saved.power)
            UserDefaults.standard.set(allowPower, forKey: PowerAction.preference(grant))
        }
    }

    public enum HealthSharing {
        // Keep the previous single-reading consent separate. Upgrading the app cannot
        // turn an old grant into ongoing access. Both permissions follow the saved grant.
        private static func liveKey(_ grant: UUID) -> String { "monitorUpdates." + grant.uuidString }
        public static func monitoring(_ grant: UUID) -> Bool {
            allowed(grant) && UserDefaults.standard.bool(forKey: liveKey(grant))
        }
        public static func allowMonitoring(_ grant: UUID, enabled: Bool) {
            if enabled && monitoring(grant) { return }
            allow(grant, enabled: enabled)
            if enabled { UserDefaults.standard.set(true, forKey: liveKey(grant)) }
        }

        static func approveMonitor(_ grant: UUID) {
            allowMonitoring(grant, enabled: true)
            allowWhileLocked(grant, enabled: true)
        }

        private static func lockKey(_ grant: UUID) -> String { "monitorWhileLocked." + grant.uuidString }
        public static func whileLocked(_ grant: UUID) -> Bool {
            monitoring(grant) && UserDefaults.standard.bool(forKey: lockKey(grant))
        }
        static func allowWhileLocked(_ grant: UUID, enabled: Bool) {
            UserDefaults.standard.set(enabled && monitoring(grant), forKey: lockKey(grant))
        }
        public static func permitted(_ grant: UUID, access: StandbySuspension.Admission) -> Bool {
            switch access {
            case .blocked: false
            case .locked: whileLocked(grant)
            case .desktop: allowed(grant)
            }
        }
        private static func storageKey(_ grant: UUID) -> String { "monitorStorage." + grant.uuidString }
        private static func labelKey(_ grant: UUID) -> String { "monitorLabels." + grant.uuidString }
        private static func appKey(_ grant: UUID) -> String { "monitorAppSync." + grant.uuidString }
        private static func pausedKey(_ grant: UUID) -> String { "pausedMonitorApps." + grant.uuidString }

        public static func syncsApps(_ grant: UUID) -> Bool {
            monitoring(grant) && UserDefaults.standard.bool(forKey: appKey(grant))
        }
        static func setAppSync(_ on: Bool, grant: UUID) {
            guard monitoring(grant) else { return }
            UserDefaults.standard.set(on, forKey: appKey(grant))
        }

        // One defaults value keeps the private choice atomic across Monitor reads.
        // Absent uses the app-sync policy. An empty alias means explicitly hidden.
        private static func overrides(_ grant: UUID) -> [String: String] {
            guard monitoring(grant) else { return [:] }
            return UserDefaults.standard.dictionary(forKey: labelKey(grant)) as? [String: String] ?? [:]
        }

        /// Resolve the watchlist for this reader on every reading. A new app
        /// joins automatically, whereas a removed check never lives in a cache.
        public static func sharedLabels(for grant: UUID, entries: [HomeCheck]) -> [String: String] {
            guard monitoring(grant) else { return [:] }
            let saved = overrides(grant)
            let entries = entries.prefix(HomeCheck.limit)
            var result = [String: String]()
            for item in entries {
                if let alias = saved[item.id.uuidString], SharedCheck.accepts(alias) {
                    result[item.id.uuidString] = alias
                }
            }
            guard syncsApps(grant) else { return result }
            for item in entries where item.isApp {
                let id = item.id.uuidString
                guard saved[id] == nil else { continue }
                result[id] = item.appLabel(reserving: Array(result.values))
            }
            return result
        }

        public static func labels(for grant: UUID) -> [String: String] {
            overrides(grant).filter { SharedCheck.accepts($0.value) }
        }
        public static func setLabel(_ label: String?, check: UUID, grant: UUID, excludeFromSync: Bool = false)
            -> Bool
        {
            guard monitoring(grant) else { return false }
            var current = overrides(grant)
            current.removeValue(forKey: check.uuidString)
            if let label {
                guard SharedCheck.accepts(label), current.count < HomeCheck.limit,
                    !current.values.contains(where: { $0.localizedCaseInsensitiveCompare(label) == .orderedSame })
                else { return false }
                current[check.uuidString] = label
            } else if excludeFromSync {
                current[check.uuidString] = ""
            }
            UserDefaults.standard.set(current, forKey: labelKey(grant))
            return true
        }

        public static func forgetCheck(_ check: UUID, grant: UUID) {
            let defaults = UserDefaults.standard
            for key in [labelKey(grant), pausedKey(grant)] {
                guard var current = defaults.dictionary(forKey: key) as? [String: String],
                    current.removeValue(forKey: check.uuidString) != nil
                else { continue }
                defaults.set(current, forKey: key)
            }
        }

        /// Called only after committing a host-side Keychain change under hostWrites.
        /// Pause is reversible for the same verified device. It is never a way
        /// to give an unrelated viewer (or a new pairing) access to checks.
        static func didSaveAccess(from previous: SavedAccess, to next: SavedAccess?) {
            let id = previous.id
            guard let next else {
                revoke(id)
                return
            }
            let defaults = UserDefaults.standard
            if previous.enabled && !next.enabled && id == next.id {
                // Dormant overrides have no authority. An empty dictionary records
                // opt-in without copying any app names. Empty values mean hidden.
                var paused: [String: String]?
                if syncsApps(id), next.resumeMonitor != .off {
                    let checks = HomeCheck.restore(defaults.data(forKey: HomeCheck.storageKey))
                    let apps = Set(checks.filter(\.isApp).map { $0.id.uuidString })
                    paused = overrides(id).filter { apps.contains($0.key) }
                }
                revoke(id)
                if let paused { defaults.set(paused, forKey: pausedKey(id)) }
            } else if !previous.enabled && next.enabled && id != next.id {
                defer { revoke(id) }
                guard previous.owner == next.owner, previous.peer == next.peer,
                    previous.binding == next.binding, previous.publicKey == next.publicKey,
                    previous.display == next.display
                else { return }
                // Older paused Monitor-only approvals had no recorded scope.
                let scope = previous.resumeMonitor ?? (previous.display == nil ? .unlocked : .off)
                guard scope != .off else { return }
                allowMonitoring(next.id, enabled: true)
                allowWhileLocked(next.id, enabled: scope == .awake)
                guard let paused = defaults.dictionary(forKey: pausedKey(id)) as? [String: String] else { return }
                let checks = HomeCheck.restore(defaults.data(forKey: HomeCheck.storageKey))
                for item in checks where item.isApp {
                    guard let value = paused[item.id.uuidString] else { continue }
                    guard
                        setLabel(
                            value.isEmpty ? nil : value, check: item.id, grant: next.id,
                            excludeFromSync: value.isEmpty)
                    else { return }
                }
                setAppSync(true, grant: next.id)
            }
        }

        static func revoke(_ id: UUID) {
            allow(id, enabled: false)
            UserDefaults.standard.removeObject(forKey: PowerAction.preference(id))
        }

        static func filtered(_ sample: ServerVitals) -> ServerVitals {
            var value = sample
            value.details = nil
            value.desktopHold = nil
            value.mayTryDisplayWake = nil
            value.desktopBackup = nil
            // A live route can change after this frame has been queued. Keep
            // disk-derived alerts local even for peers with an old preference.
            value.lowStorage = nil
            return value
        }
        private static let checkCache = OSAllocatedUnfairLock<
            (ContinuousClock.Instant, ServerVitals, [HomeCheck])?
        >(
            initialState: nil)
        public static func publish(
            _ summary: ServerVitals?, entries: [HomeCheck] = [], now: ContinuousClock.Instant = .now
        ) {
            checkCache.withLock { cache in
                // A slower sensor batch must not replace a newer reading
                // or bring back an earlier set of checks. Clear always wins.
                guard let summary else { cache = nil; return }
                if let previous = cache, previous.0 > now { return }
                cache = (now, summary, entries)
            }
        }
        private static func key(_ grant: UUID) -> String { "statusCheck." + grant.uuidString }
        public static func allowed(_ grant: UUID) -> Bool { UserDefaults.standard.bool(forKey: key(grant)) }
        public static func allow(_ grant: UUID, enabled: Bool) {
            TaskAlerts.remove(grant)
            UserDefaults.standard.removeObject(forKey: appKey(grant))
            UserDefaults.standard.removeObject(forKey: pausedKey(grant))
            UserDefaults.standard.removeObject(forKey: labelKey(grant))
            UserDefaults.standard.removeObject(forKey: storageKey(grant))
            UserDefaults.standard.removeObject(forKey: liveKey(grant))
            UserDefaults.standard.removeObject(forKey: lockKey(grant))
            if enabled {
                UserDefaults.standard.set(true, forKey: key(grant))
            } else {
                UserDefaults.standard.removeObject(forKey: key(grant))
            }
        }
        static func snapshot(
            for grant: UUID?, now: ContinuousClock.Instant = .now, access: StandbySuspension.Admission? = nil
        ) -> ServerVitals? {
            guard let grant, permitted(grant, access: access ?? .desktop) else { return nil }
            return checkCache.withLock { value in
                guard let (time, summary, entries) = value, time <= now, time.duration(to: now) <= .seconds(12),
                    summary.valid
                else { return nil }
                var result = filtered(summary)
                result.desktopLocked = access.map { $0 == .locked }
                let approved = sharedLabels(for: grant, entries: entries)
                let date = Date()
                let details = entries.prefix(HomeCheck.limit).compactMap { entry in
                    approved[entry.id.uuidString].flatMap { entry.summary(label: $0, at: date) }
                }
                if !details.isEmpty { result.details = details }
                return result.valid ? result : nil
            }
        }

        /// A control session uses the same current device approval and sample
        /// age limit as Monitor. Only hardware and traffic belong in Mac Actions.
        static func controllerSummary(for approval: UUID?, now: ContinuousClock.Instant = .now) -> ServerVitals? {
            guard let approval, monitoring(approval) else { return nil }
            return checkCache.withLock { value in
                guard let (time, sample, _) = value, time <= now, time.duration(to: now) <= .seconds(12),
                    sample.valid
                else { return nil }
                var result = sample
                result.details = nil
                result.task = nil
                result.checks = nil
                result.desktopLocked = nil
                result.desktopHold = nil
                result.mayTryDisplayWake = nil
                result.desktopBackup = nil
                result.keepAwake = nil
                result.lowStorage = nil
                return result
            }
        }
    }
#endif
