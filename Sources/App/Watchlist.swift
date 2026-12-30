#if os(macOS)
    import SwiftUI
    import AppKit
    import HorizonKit

    struct LocalDrive: Identifiable, Sendable {
        let id: UUID
        let name: String
        let free: Int?

        // Only used when choosing a drive or monitoring a drive the user added.
        @concurrent static func mounted(measure: Set<UUID> = []) async -> [Self]? {
            guard
                let volumes = FileManager.default.mountedVolumeURLs(
                    includingResourceValuesForKeys: [.volumeIsLocalKey], options: [.skipHiddenVolumes]
                )
            else { return nil }
            var drives = [Self]()
            for url in volumes where url.path != "/" {
                guard (try? url.resourceValues(forKeys: [.volumeIsLocalKey]))?.volumeIsLocal == true,
                    let info = try? url.resourceValues(forKeys: [.volumeUUIDStringKey, .volumeLocalizedNameKey]),
                    let token = info.volumeUUIDString, let id = UUID(uuidString: token),
                    !drives.contains(where: { $0.id == id })
                else { continue }
                let free =
                    measure.contains(id)
                    ? (try? url.resourceValues(forKeys: [.volumeAvailableCapacityKey]))?.volumeAvailableCapacity
                    : nil
                drives.append(Self(id: id, name: info.volumeLocalizedName ?? url.lastPathComponent, free: free))
            }
            return drives.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        }
    }

    @MainActor @Observable final class Watchlist {
        static let shared = Watchlist(defaults: .standard)
        private static let key = HomeCheck.storageKey
        private let defaults: UserDefaults
        private(set) var items: [HomeCheck]
        private(set) var events = [Change]()
        private(set) var checking = false
        private(set) var lastCheck: Date?
        private(set) var driveFree = [UUID: Int]()
        private var nextCheck = ContinuousClock.now
        private var revision = UUID()
        var openChecks = false

        init(defaults: UserDefaults) {
            self.defaults = defaults
            items = HomeCheck.restore(defaults.data(forKey: Self.key))
            share = defaults.bool(forKey: "includeAvailability")
            notify = defaults.bool(forKey: "alertAvailability")
        }

        var share: Bool {
            didSet {
                defaults.set(share, forKey: "includeAvailability")
                ServerWatch.shared.publishSnapshot()
            }
        }
        var notify: Bool {
            didSet { defaults.set(notify, forKey: "alertAvailability") }
        }

        struct Change: Identifiable {
            let id = UUID()
            let check: UUID
            let time: Date
            let event: HomeCheck.Event
        }

        var approvedCounts: CheckCounts? { HomeCheck.counts(items, share: share, now: .now) }
        var now: Date { max(ServerWatch.shared.latest?.measured ?? .distantPast, lastCheck ?? .distantPast) }
        var missing: [HomeCheck] { items.filter { $0.current(at: now) == .missing } }
        var passing: Int { items.filter { $0.current(at: now) == .available }.count }
        var headline: String {
            if items.isEmpty { return "Watch an app, service or drive" }
            if !missing.isEmpty {
                return missing.count == 1 ? "1 check needs attention" : "\(missing.count) checks need attention"
            }
            if passing != items.count { return "Checking availability…" }
            return items.count == 1 ? "1 check passed" : "All \(passing) checks passed"
        }
        func clearEvents() { events.removeAll() }
        func add(name: String, target: CheckTarget) -> Bool {
            guard items.count < HomeCheck.limit, !items.contains(where: { $0.target == target }),
                let entry = HomeCheck(name: name, target: target),
                let archive = try? HomeCheck.archive(items + [entry]),
                HomeCheck.restore(archive).map(\.id) == items.map(\.id) + [entry.id]
            else { return false }
            items.append(entry)
            save(archive: archive)
            return true
        }
        func remove(_ id: UUID) {
            // Retire the old snapshot before removing an alias or an exclusion.
            // A concurrent Monitor request must never see the underlying name.
            items.removeAll { $0.id == id }
            events.removeAll { $0.check == id }
            driveFree[id] = nil
            save()
            if let saved = try? PairSecret.devices(host: true) {
                for (_, secret) in saved {
                    if let grant = secret.statusApproval {
                        HealthSharing.forgetCheck(id, grant: grant)
                    }
                }
            }
        }
        private func save(archive: Data? = nil) {
            if items.isEmpty {
                defaults.removeObject(forKey: Self.key)
                lastCheck = nil
                share = false
                notify = false
            } else {
                defaults.set(archive ?? (try? HomeCheck.archive(items)), forKey: Self.key)
            }
            revision = UUID()
            ServerWatch.shared.publishSnapshot()
            refresh()
        }

        func poll() {
            guard !items.isEmpty, !checking, ContinuousClock.now >= nextCheck else { return }
            refresh()
        }

        func refresh() {
            guard !checking, !items.isEmpty else { return }
            checking = true
            let generation = revision
            let batch = items
            let began = Date()
            let apps = Set(
                NSWorkspace.shared.runningApplications.filter { !$0.isTerminated }.compactMap(\.bundleIdentifier))
            Task {
                defer {
                    checking = false
                    if revision != generation { refresh() }
                }
                let (observations, capacity) = await Self.sample(batch, apps: apps)
                guard revision == generation else { return }
                let date = Date()
                guard (0...10).contains(date.timeIntervalSince(began)) else {
                    nextCheck = .now
                    return
                }
                driveFree = capacity
                var batch = batch
                var changes = [Change]()
                for index in batch.indices {
                    if let event = batch[index].record(available: observations[batch[index].id], at: date) {
                        changes.append(Change(check: batch[index].id, time: date, event: event))
                    }
                }
                items = batch
                lastCheck = date
                nextCheck = .now.advanced(by: .seconds(14))
                ServerWatch.shared.publishSnapshot()
                guard !changes.isEmpty else { return }
                events = Array((changes + events).prefix(30))
                if notify && ServerWatch.shared.notifications {
                    await ServerWatch.shared.sendCheckUpdate(
                        recovered: !batch.contains { $0.current(at: date) == .missing })
                }
            }
        }

        private static func sample(_ batch: [HomeCheck], apps: Set<String>) async -> ([UUID: Bool], [UUID: Int]) {
            await withTaskGroup(of: (UUID, Bool?).self) { group in
                var values = [UUID: Bool]()
                var drives = [UUID: UUID]()
                var capacity = [UUID: Int]()
                var containers = [UUID: String]()
                for item in batch {
                    switch item.target {
                    case .app(let id): values[item.id] = apps.contains(id)
                    case .modelServer(let port):
                        group.addTask { (item.id, await LocalServiceCheck.modelServer(port: port)) }
                    case .service(let port):
                        group.addTask { (item.id, await LocalServiceCheck.acceptsConnection(port: port)) }
                    case .drive(let id): drives[item.id] = id
                    case .container(let id): containers[item.id] = id
                    case .completionFile(let path, let hours):
                        group.addTask { (item.id, await CheckTarget.checkCompletion(path, hours: hours)) }
                    }
                }
                if !containers.isEmpty {
                    let running = await LocalContainers.list()
                    for (key, id) in containers {
                        values[key] = running?.contains { $0.id == id && $0.running } ?? false
                    }
                }
                if !drives.isEmpty, let mounted = await LocalDrive.mounted(measure: Set(drives.values)) {
                    for (key, id) in drives {
                        let volume = mounted.first { $0.id == id }
                        values[key] = volume != nil
                        capacity[key] = volume?.free
                    }
                }
                for await (id, value) in group { values[id] = value }
                return (values, capacity)
            }
        }
    }

    extension HomeCheck {
        var symbol: String {
            switch target {
            case .app: "macwindow"
            case .modelServer: "cpu"
            case .service: "server.rack"
            case .drive: "externaldrive.fill"
            case .container: "shippingbox.fill"
            case .completionFile: "clock.arrow.circlepath"
            }
        }
        var kind: String {
            switch target {
            case .app: "App"
            case .modelServer: "Model catalog"
            case .service(let port): "Local port \(String(port))"
            case .drive: "Drive"
            case .container: "Docker"
            case .completionFile(_, let hours): "Completion file · \(hours) hours"
            }
        }
        func status(at now: Date) -> String {
            let state = current(at: now)
            guard state != .checking else { return "Checking…" }
            let up = state == .available
            switch target {
            case .app: return up ? "Open" : "Closed"
            case .modelServer: return up ? "API ready" : "Check API"
            case .service: return up ? "Port open" : "No reply"
            case .drive: return up ? "Mounted" : "Not mounted"
            case .container: return up ? "Running" : "Unavailable"
            case .completionFile: return up ? "Recent" : "Check backup"
            }
        }
        var guidance: String {
            switch target {
            case .app: "Reopen the app on your Mac."
            case .modelServer: "Check the local server. If it requires a key, use a port check instead."
            case .service: "Start the service or check its port."
            case .drive: "Check the cable and mount the drive in Finder."
            case .container: "Check Docker Desktop. If you recreated this container, add it again."
            case .completionFile: "The file is missing, unreadable or older than expected."
            }
        }
    }
#endif
