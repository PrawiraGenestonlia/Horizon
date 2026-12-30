#if os(macOS)
    import Darwin
    import Foundation
    import IOKit.ps
    import Network
    import os
    #if HORIZON_LOCAL_SENSORS
        import LocalSensors
    #endif

    public struct ServerReading: Sendable {
        public var vitals = ServerVitals()
        public var freeDisk, totalDisk: Int64?
        public var cycles: Int?
        public var minutesRemaining: Int?
        public var memoryUsed, totalMemory: Int64?
        public var path: String?
        public var measured = Date()
        public init() {}
    }

    private struct CPULoad {
        var user, system, nice, idle: UInt32
        static func read() -> Self? {
            let host = mach_host_self()
            defer { mach_port_deallocate(mach_task_self_, host) }
            var info = host_cpu_load_info()
            var count = mach_msg_type_number_t(MemoryLayout.size(ofValue: info) / MemoryLayout<integer_t>.size)
            let status = withUnsafeMutablePointer(to: &info) {
                $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                    host_statistics(host, HOST_CPU_LOAD_INFO, $0, &count)
                }
            }
            guard status == KERN_SUCCESS else { return nil }
            let ticks = info.cpu_ticks
            return Self(user: ticks.0, system: ticks.1, nice: ticks.3, idle: ticks.2)
        }
        func percent(_ before: Self) -> Int? {
            let busy = UInt64(user &- before.user) + UInt64(system &- before.system) + UInt64(nice &- before.nice)
            let total = busy + UInt64(idle &- before.idle)
            return total > 0 ? Int((Double(busy) * 100 / Double(total)).rounded()) : nil
        }
    }

    public actor ServerProbe {
        private var ticks: CPULoad?
        private var report: PowerReport?
        private var lastSource: Bool?
        private var lastLowPower: Bool?
        private var nextReport = ContinuousClock.now
        private var refreshingPower = false
        private var interfaces = [UInt16: ByteCounters]()
        private var previous: ContinuousClock.Instant?
        private let pathMonitor = NWPathMonitor()
        private let path = OSAllocatedUnfairLock<(String, Bool)?>(initialState: nil)

        public init() {
            pathMonitor.pathUpdateHandler = { [path] current in
                let kind =
                    current.status != .satisfied
                    ? "No route"
                    : current.usesInterfaceType(.wiredEthernet)
                        ? "Ethernet" : current.usesInterfaceType(.wifi) ? "Wi-Fi" : "Other"
                path.withLock { $0 = (kind, current.status == .satisfied) }
            }
            pathMonitor.start(queue: DispatchQueue(label: "Horizon.server.path", qos: .utility))
        }
        deinit { pathMonitor.cancel() }

        public func read() -> ServerReading {
            var data = ServerReading()
            let now = ContinuousClock.now
            let cpu = CPULoad.read()
            let networks = ServerNetwork.counters()
            if let previous {
                let elapsed = previous.duration(to: now).secondsValue
                if elapsed <= 15, let ticks { data.vitals.cpu = cpu?.percent(ticks) }
                var up = 0
                var down = 0
                var observed = false
                for (id, value) in networks {
                    if let earlier = interfaces[id], let rates = value.rates(since: earlier, seconds: elapsed) {
                        up += rates.up
                        down += rates.down
                        observed = true
                    }
                }
                if observed {
                    data.vitals.upload = up
                    data.vitals.download = down
                }
            }
            previous = now
            interfaces = networks
            ticks = cpu
            if let (kind, active) = path.withLock({ $0 }) {
                data.path = kind
                data.vitals.networkAvailable = active
            }
            data.vitals.heat = ProcessInfo.processInfo.thermalState.rawValue
            Self.memory(&data)
            if let info = try? URL(fileURLWithPath: NSHomeDirectory()).resourceValues(forKeys: [
                .volumeAvailableCapacityKey, .volumeTotalCapacityKey,
            ]) {
                data.freeDisk = info.volumeAvailableCapacity.map(Int64.init)
                data.totalDisk = info.volumeTotalCapacity.map(Int64.init)
            }
            Self.power(&data.vitals, minutes: &data.minutesRemaining)
            enrichPower(&data, now: now)
            return data
        }

        /// Power profiling runs infrequently on a utility queue. A slow system
        /// service must never block CPU readings or the live Monitor heartbeat.
        private func enrichPower(_ data: inout ServerReading, now: ContinuousClock.Instant) {
            guard let plugged = data.vitals.plugged else { return }
            let low = ProcessInfo.processInfo.isLowPowerModeEnabled
            if lastSource != plugged || lastLowPower != low {
                lastSource = plugged
                lastLowPower = low
                report?.mode = nil
                nextReport = now
            }
            if data.vitals.battery != nil {
                data.cycles = report?.cycles
                data.vitals.batteryHealth = report?.health
            }
            data.vitals.energyMode = low ? .low : report?.mode
            guard !refreshingPower, now >= nextReport else { return }
            refreshingPower = true
            Task {
                let result = await withCheckedContinuation { continuation in
                    DispatchQueue.global(qos: .utility).async {
                        continuation.resume(returning: PowerReport.read(onPower: plugged))
                    }
                }
                refreshingPower = false
                guard lastSource == plugged, lastLowPower == low else { return }
                report = result
                nextReport = .now.advanced(by: .seconds(result == nil ? 60 : 900))
            }
        }

        private static func memory(_ data: inout ServerReading) {
            var level: Int32 = 0
            var length = MemoryLayout.size(ofValue: level)
            if sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &length, nil, 0) == 0,
                [1, 2, 4].contains(level)
            {
                data.vitals.pressure = Int(level)
            }
            var vm = vm_statistics64()
            var count = mach_msg_type_number_t(MemoryLayout.size(ofValue: vm) / MemoryLayout<integer_t>.size)
            let host = mach_host_self()
            defer { mach_port_deallocate(mach_task_self_, host) }
            let ok = withUnsafeMutablePointer(to: &vm) {
                $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                    host_statistics64(host, HOST_VM_INFO64, $0, &count)
                }
            }
            guard ok == KERN_SUCCESS else { return }
            let pages =
                Int64(vm.internal_page_count) - Int64(vm.purgeable_count) + Int64(vm.wire_count)
                + Int64(vm.compressor_page_count)
            let used = pages * Int64(getpagesize())
            let total = Int64(ProcessInfo.processInfo.physicalMemory)
            guard total > 0 && (0...total).contains(used) else { return }
            data.totalMemory = total
            data.memoryUsed = used
            data.vitals.memory = Int((100 * Double(used) / Double(total)).rounded())
        }

        private static func property(_ service: String, _ key: String) -> Any? {
            let entry = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching(service))
            guard entry != 0 else { return nil }
            defer { IOObjectRelease(entry) }
            return IORegistryEntryCreateCFProperty(entry, key as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue()
        }

        // Documented power source units only. A missing key is not a zero
        // reading. Do not forward the adapter dictionary or its identifiers.
        static func publicPower(
            _ v: inout ServerVitals, source: [String: Any], adapter: [String: Any]?
        ) {
            func reading(_ raw: Any?, _ range: ClosedRange<Int>) -> Int? {
                guard let number = raw as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(),
                    let value = Int(exactly: number.doubleValue), range.contains(value) else { return nil }
                return value
            }
            v.adapterRatingWatts = v.plugged == true
                ? reading(adapter?[kIOPSPowerAdapterWattsKey], 1...1500) : nil
            guard v.battery != nil else { return }
            v.batteryC = reading(source[kIOPSTemperatureKey], 1...125)
            v.batteryMilliamps = reading(source[kIOPSCurrentKey], -50_000...50_000)
            v.volts = reading(source[kIOPSVoltageKey], 1000...50_000).map { Double($0) / 1000 }
        }

        private static func power(_ v: inout ServerVitals, minutes: inout Int?) {
            if let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
                let source = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue()
            {
                v.plugged = source as String == kIOPSACPowerValue
                for item in IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] ?? [] {
                    guard
                        let value = IOPSGetPowerSourceDescription(info, item)?.takeUnretainedValue()
                            as? [String: Any],
                        value[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                        let level = value[kIOPSCurrentCapacityKey] as? Int,
                        let max = value[kIOPSMaxCapacityKey] as? Int, max > 0, (0...max).contains(level)
                    else { continue }
                    v.battery = Int((Double(level) * 100 / Double(max)).rounded())
                    v.charging = v.plugged == true ? value[kIOPSIsChargingKey] as? Bool : false
                    let adapter = v.plugged == true
                        ? IOPSCopyExternalPowerAdapterDetails()?.takeRetainedValue() as? [String: Any] : nil
                    publicPower(&v, source: value, adapter: adapter)
                    let timer = v.charging == true ? kIOPSTimeToFullChargeKey : kIOPSTimeToEmptyKey
                    if v.charging == true || v.plugged == false, let estimate = value[timer] as? Int,
                        (1...10_080).contains(estimate)
                    {
                        minutes = estimate
                    }
                    break
                }
            }
            if let stats = property("IOAccelerator", "PerformanceStatistics") as? [String: Any],
                let percent = stats["Device Utilization %"] as? Int, (0...100).contains(percent)
            {
                v.gpu = percent
            }
            if v.volts == nil, let volts = property("AppleSmartBattery", "Voltage") as? Int,
                (1000...50000).contains(volts) {
                v.volts = Double(volts) / 1000
            }
            if let telemetry = property("AppleSmartBattery", "PowerTelemetryData") as? [String: Any],
                let load = telemetry["SystemLoad"] as? Int, (100...1_000_000).contains(load)
            {
                v.watts = Double(load) / 1000
            }
            #if HORIZON_LOCAL_SENSORS
                let values = HZReadSensors()
                func number(_ value: Double) -> Int? { value.isFinite ? Int(value.rounded()) : nil }
                v.cpuC = number(values.cpu)
                v.gpuC = number(values.gpu)
                v.batteryC = number(values.battery) ?? v.batteryC
                v.ssdC = number(values.ssd)
                v.palmC = number(values.palm)
                v.wifiC = number(values.wifi)
                v.fan1 = number(values.fan1)
                v.fan2 = number(values.fan2)
                let speeds = [values.fan1 / values.max1, values.fan2 / values.max2].filter {
                    $0.isFinite && $0 >= 0 && $0 <= 1.05
                }
                if let peak = speeds.max() { v.fanPercent = min(100, Int((peak * 100).rounded())) }
                if values.total.isFinite { v.watts = values.total }
                if values.adapter.isFinite && v.plugged == true { v.adapterWatts = values.adapter }
            #endif
        }
    }
#endif
