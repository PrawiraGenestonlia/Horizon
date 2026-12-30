#if os(macOS)
    import Darwin
    import Foundation

    /// Only the numeric battery summary is copied into the health stream.
    /// Never retain the system profile, which can contain hardware identifiers.
    struct PowerReport: Sendable {
        var health, cycles: Int?
        var mode: ServerVitals.EnergyMode?

        static func parse(_ data: Data, onPower: Bool) -> Self? {
            guard data.count <= 1_048_576,
                let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                let sections = json["SPPowerDataType"] as? [[String: Any]]
            else { return nil }
            var report = Self()
            for row in sections {
                if let info = row["sppower_battery_health_info"] as? [String: Any] {
                    // Raw pack capacity differs from the maximum capacity in Battery Health.
                    if let field = info["sppower_battery_health_maximum_capacity"],
                        let value = Int(
                            String(describing: field).trimmingCharacters(
                                in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "%％")))),
                        (1...100).contains(value)
                    {
                        report.health = value
                    }
                    if let field = info["sppower_battery_cycle_count"],
                        let value = Int(String(describing: field)), (0...100_000).contains(value)
                    {
                        report.cycles = value
                    }
                }
                if let power = row[onPower ? "AC Power" : "Battery Power"] as? [String: Any] {
                    report.mode = energyMode(power)
                }
            }
            return report
        }

        private static func energyMode(_ values: [String: Any]) -> ServerVitals.EnergyMode? {
            func flag(_ key: String) -> Bool? {
                guard let field = values[key] else { return nil }
                switch String(describing: field).lowercased() {
                case "1", "yes", "true": return true
                case "0", "no", "false": return false
                default: return nil
                }
            }
            if let field = values["PowerMode"] ?? values["EnergyMode"] {
                switch String(describing: field).lowercased() {
                case "0", "automatic": return .automatic
                case "1", "low power": return .low
                case "2", "high power": return .high
                default: return nil
                }
            }
            if flag("HighPowerMode") == true { return .high }
            if let low = flag("LowPowerMode") { return low ? .low : .automatic }
            return nil
        }

        static func read(onPower: Bool) -> Self? {
            let task = Process()
            task.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
            task.arguments = ["SPPowerDataType", "-json", "-timeout", "5"]
            task.environment = ["LC_ALL": "C", "PATH": "/usr/bin:/usr/sbin:/bin:/sbin"]
            task.standardInput = FileHandle.nullDevice
            task.standardError = FileHandle.nullDevice
            let pipe = Pipe()
            task.standardOutput = pipe
            do { try task.run() } catch { return nil }
            defer { try? pipe.fileHandleForReading.close() }
            let bytes = pipe.fileHandleForReading.readDataToEndOfFile()
            task.waitUntilExit()
            guard task.terminationStatus == 0 else { return nil }
            return parse(bytes, onPower: onPower)
        }
    }

    /// One level per minute. A missing minute stays empty after sleep or restart.
    public struct ChargeHistory: Sendable {
        private var last: Int?
        public private(set) var levels = [Int?](repeating: nil, count: 60)
        public init() {}

        public mutating func record(_ level: Int?, at date: Date) {
            let minute = Int(date.timeIntervalSinceReferenceDate / 60)
            if let last {
                let gap = minute - last
                if gap < 0 || gap >= levels.count {
                    levels = Array(repeating: nil, count: 60)
                } else if gap > 0 {
                    levels.removeFirst(gap)
                    levels.append(contentsOf: repeatElement(nil, count: gap))
                }
            }
            last = minute
            if let level, (0...100).contains(level) { levels[levels.count - 1] = level }
        }
    }

    /// Per-process counters are cumulative. Do not compare different processes
    /// when a PID is reused, or bridge a period when sampling was suspended.
    public struct AppEnergy: Sendable {
        public struct Reading: Sendable {
            let start, nanojoules: UInt64
            public let owner: Int32

            public static func sample(pid: Int32, owner: Int32) -> Self? {
                guard pid > 0, owner > 0 else { return nil }
                var info = rusage_info_v6()
                let result = withUnsafeMutablePointer(to: &info) {
                    $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                        proc_pid_rusage(pid, RUSAGE_INFO_V6, $0)
                    }
                }
                guard result == 0 else { return nil }
                return Self(start: info.ri_proc_start_abstime, nanojoules: info.ri_energy_nj, owner: owner)
            }
        }

        public struct Rank: Sendable, Identifiable {
            public let id: Int32
            public let fraction: Double
        }

        private var previous = [Int32: Reading]()
        private var intervals = [(seconds: Double, usage: [Int32: Double])]()
        public init() {}
        public mutating func update(_ sample: [Int32: Reading], seconds: Double) -> [Rank]? {
            defer { previous = sample }
            guard (0.5...10).contains(seconds), !previous.isEmpty, !sample.isEmpty else {
                intervals.removeAll()
                return nil
            }
            var usage = [Int32: Double]()
            for (pid, reading) in sample {
                guard let old = previous[pid], reading.start == old.start, reading.owner == old.owner,
                    reading.nanojoules >= old.nanojoules, let owner = sample[reading.owner],
                    owner.start == previous[reading.owner]?.start
                else { continue }
                usage[reading.owner, default: 0] += Double(reading.nanojoules - old.nanojoules)
            }
            for index in intervals.indices {
                intervals[index].usage = intervals[index].usage.filter { usage[$0.key] != nil }
            }
            intervals.append((seconds, usage))
            while intervals.count > 10 { intervals.removeFirst() }
            var totals = [Int32: Double]()
            var duration = 0.0
            for interval in intervals {
                duration += interval.seconds
                for (id, value) in interval.usage { totals[id, default: 0] += value }
            }
            guard let peak = totals.values.max(), peak > 0 else { return [] }
            // Filter negligible usage. Relative bars avoid implying wall power.
            return totals.filter { $0.value / duration >= 10_000_000 }
                .sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }
                .prefix(3).map { Rank(id: $0.key, fraction: $0.value / peak) }
        }
    }
#endif
