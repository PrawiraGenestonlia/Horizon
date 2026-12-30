#if os(macOS)
    import Foundation
    import Testing
    @testable import HorizonKit

    @Test func diskPressureStaysLocalEvenWithLegacyApproval() throws {
        let grant = UUID()
        let key = "monitorStorage." + grant.uuidString
        defer { HealthSharing.allow(grant, enabled: false) }
        HealthSharing.approveMonitor(grant)
        UserDefaults.standard.set(true, forKey: key)
        for warning in [true, false] {
            var sample = ServerVitals()
            sample.lowStorage = warning
            sample.task = .failed
            let remote = HealthSharing.filtered(sample)
            #expect(remote.lowStorage == nil)
            #expect(remote.attention.count == 1)
            #expect(remote.task == .failed)
            let data = try JSONEncoder().encode(remote)
            #expect(!String(decoding: data, as: UTF8.self).contains("lowStorage"))
            #expect(sample.lowStorage == warning)
        }
        HealthSharing.allowMonitoring(grant, enabled: false)
        #expect(UserDefaults.standard.object(forKey: key) == nil)
    }

    @Test func healthCapabilityRequiresControlAndNewHost() throws {
        let old = Data(#"{"sound":false,"tools":true}"#.utf8)
        var legacy = try JSONDecoder().decode(Permissions.self, from: old)
        legacy.control = UUID()
        #expect(!legacy.supportsHealthQuery)
        legacy.healthQuery = true
        #expect(legacy.supportsHealthQuery)
        legacy.control = nil
        #expect(!legacy.supportsHealthQuery)
        legacy.control = UUID()
        legacy.tools = false
        #expect(!legacy.supportsHealthQuery)
    }

    @Test func healthOnlyPageIsBoundedAndContainsNoActions() throws {
        #expect(DeskPage.healthOnly(nil).result == .denied)
        var sample = ServerVitals()
        sample.memory = 50
        let page = DeskPage.healthOnly(sample)
        #expect(page.valid && page.result == .ready && page.health == sample)
        #expect(page.name.isEmpty && page.rows.isEmpty && page.next == nil && page.editable == nil)
        sample.cpu = 101
        #expect(DeskPage.healthOnly(sample).result == .denied)
    }

    @Test func limitsHealthDataOnWire() throws {
        var data = ServerVitals()
        data.cpu = 23
        data.upload = 275000
        data.heat = 1
        var page = DeskPage()
        page.health = data
        #expect(page.valid)
        let encoded = try JSONEncoder().encode(page)
        #expect(try JSONDecoder().decode(DeskPage.self, from: encoded).health == data)
        let wire = String(decoding: encoded, as: UTF8.self)
        #expect(!wire.contains("address") && !wire.contains("disk") && !wire.contains("process"))
        data.cpu = 101
        page.health = data
        #expect(!page.valid)
        data.cpu = 0
        data.watts = .nan
        #expect(!data.valid)
        data.watts = nil
        data.upload = Int.max
        #expect(!data.valid)
        data.upload = nil
        data.fan1 = -100
        #expect(!data.valid)
        data.fan1 = nil
        data.heat = 99
        #expect(!data.valid)
    }

    @Test func alertsFilterBurstsAndRepeatedReports() {
        var rules = HealthAlerts()
        var v = ServerVitals()
        v.plugged = true
        v.cpu = 98
        for t in stride(from: 0, through: 110, by: 5) {
            #expect(rules.update(v, free: nil, trafficLimitMB: 0, requiresPower: false, now: Double(t)).isEmpty)
        }
        v.cpu = 20
        #expect(rules.update(v, free: nil, trafficLimitMB: 0, requiresPower: false, now: 115).isEmpty)
        v.cpu = 99
        for t in stride(from: 120, through: 235, by: 5) {
            #expect(rules.update(v, free: nil, trafficLimitMB: 0, requiresPower: false, now: Double(t)).isEmpty)
        }
        #expect(rules.update(v, free: nil, trafficLimitMB: 0, requiresPower: false, now: 240) == [.cpu])
        v.heat = 3
        #expect(rules.update(v, free: nil, trafficLimitMB: 0, requiresPower: false, now: 245) == [.criticalHeat])
        v.heat = 0
        _ = rules.update(v, free: nil, trafficLimitMB: 0, requiresPower: false, now: 247)
        v.heat = 3
        #expect(rules.update(v, free: nil, trafficLimitMB: 0, requiresPower: false, now: 249).isEmpty)
        #expect(rules.active.contains(.criticalHeat))
        #expect(rules.update(v, free: nil, trafficLimitMB: 0, requiresPower: false, now: 2400) == [.criticalHeat])
        #expect(!rules.active.contains(.cpu))
    }

    @Test func healthRulesOnPowerNetworkStorageAndMemory() {
        var rules = HealthAlerts()
        var v = ServerVitals()
        v.plugged = true
        _ = rules.update(v, free: nil, trafficLimitMB: 0, requiresPower: false, now: 0)
        v.plugged = false
        v.battery = 75
        v.networkAvailable = false
        v.pressure = 2
        v.upload = 20_100_000
        var alerts = [HealthIssue]()
        for t in 1...70 {
            alerts += rules.update(
                v, free: 1_500_000_000, trafficLimitMB: 20, requiresPower: false, now: Double(t))
        }
        #expect(alerts == [.power, .memory, .disk, .network, .traffic])
        _ = rules.update(ServerVitals(), free: nil, trafficLimitMB: 0, requiresPower: false, now: 72)
        #expect(rules.active.isEmpty)
        v.battery = 5
        _ = rules.update(v, free: nil, trafficLimitMB: 0, requiresPower: false, now: 73)
        #expect(rules.update(v, free: nil, trafficLimitMB: 0, requiresPower: false, now: 83) == [.battery])
    }

    @Test func countersSkipResetsLongSleepsAndMalformedRows() throws {
        let counts = ProcessTraffic.parse(
            ",bytes_in,bytes_out,\nExample.App.42,3200,1810,\nNoPID,33,66,\nX.1,-1,0,\n")
        let data = try #require(counts["Example.App.42"])
        #expect(counts.count == 1)
        let base = ByteCounters(upload: 10, download: 200)
        #expect(data.rates(since: base, seconds: 3)?.up == 600)
        #expect(data.rates(since: base, seconds: 3)?.down == 1000)
        #expect(data.rates(since: base, seconds: 0) == nil)
        #expect(data.rates(since: base, seconds: 18) == nil)
        #expect(base.rates(since: data, seconds: 3) == nil)
    }

    @Test func realReadOnlyHealthProbe() async throws {
        guard ProcessInfo.processInfo.environment["HORIZON_TEST_HEALTH"] == "1" else { return }
        let traffic = ProcessTraffic()
        let first = await traffic.sample()
        #expect(first != nil && first?.isEmpty == true)
        let probe = ServerProbe()
        _ = await probe.read()
        try await Task.sleep(for: .seconds(1))
        let reading = await probe.read()
        let v = reading.vitals
        let second = await traffic.sample()
        #expect(second != nil)
        #expect((second?.count ?? 0) <= 8)
        #expect(v.valid)
        #expect(v.cpu != nil && v.memory != nil && reading.freeDisk != nil)
        print(
            "Health checks, GPU", v.gpu != nil, "thermal", v.cpuC != nil, "fan", v.fan1 != nil, "watts",
            v.watts != nil, "network", v.upload != nil, "pressure", v.pressure != nil, "path",
            v.networkAvailable != nil, "battery temperature", v.batteryC != nil,
            "battery current", v.batteryMilliamps != nil, "battery voltage", v.volts != nil,
            "adapter rating", v.adapterRatingWatts != nil)
    }
#endif

#if os(macOS)
    @Test func healthSignaturesArePurposeBound() throws {
        let phrase = UUID().uuidString
        let peer = String(repeating: "A", count: 64)
        let pair = try PairSecret.decode(PairSecret().data(peer: peer, record: nil), host: true).1
        let gate = try RemoteStandby(
            publicKey: TestSigner.publicKey(phrase), peer: peer,
            pairing: pair, display: UUID(), hours: 1)
        let ticket = Data(repeating: 45, count: 32)
        let status = try TestSigner.key(phrase).signature(
            for: RemoteStandby.challenge(ticket, salt: gate.salt, statusOnly: true)
        ).rawRepresentation
        #expect(!gate.verify(status, ticket: ticket))
        #expect(gate.verify(status, ticket: ticket, statusOnly: true))
        let desktop = try TestSigner.proof(phrase, salt: gate.salt, ticket: ticket)
        #expect(!gate.verify(desktop, ticket: ticket, statusOnly: true))
    }
    @Test func concurrentWarnings() {
        var summary = ServerVitals()
        summary.heat = 3
        summary.pressure = 4
        summary.plugged = false
        summary.battery = 10
        summary.networkAvailable = false
        #expect(summary.warnings.count == 4)
        #expect(summary.warnings.first?.contains("hot") == true)
    }
#endif

#if os(macOS)
    @Test func macPowerUsesReportedCapacityAndActivePowerSource() throws {
        let health: [String: Any] = [
            "sppower_battery_health_maximum_capacity": "97%",
            "sppower_battery_cycle_count": 126,
            "Serial": "excluded",
        ]
        let sample: [[String: Any]] = [
            ["sppower_battery_health_info": health],
            ["AC Power": ["LowPowerMode": "No"], "Battery Power": ["LowPowerMode": "Yes"]],
        ]
        let bytes = try JSONSerialization.data(withJSONObject: ["SPPowerDataType": sample])
        let ac = try #require(PowerReport.parse(bytes, onPower: true))
        #expect(ac.health == 97)
        #expect(ac.cycles == 126)
        #expect(ac.mode == .automatic)
        #expect(PowerReport.parse(bytes, onPower: false)?.mode == .low)
        #expect(PowerReport.parse(Data(), onPower: true) == nil)
        let malformed = try JSONSerialization.data(withJSONObject: [
            "SPPowerDataType": [
                [
                    "sppower_battery_health_info": [
                        "sppower_battery_health_maximum_capacity": "130%",
                        "sppower_battery_cycle_count": "-1",
                    ]
                ],
                ["AC Power": ["PowerMode": "2"]],
            ]
        ])
        let high = try #require(PowerReport.parse(malformed, onPower: true))
        #expect(high.mode == .high)
        #expect(high.health == nil)
        #expect(high.cycles == nil)
        #expect(PowerReport.parse(malformed, onPower: false)?.mode == nil)
    }

    @Test func powerSummaryRejectsInvalidValuesAndDecodesEarlierVersions() throws {
        var data = ServerVitals()
        data.plugged = true
        data.battery = 95
        let original = try JSONEncoder().encode(data)
        let prior = try JSONDecoder().decode(ServerVitals.self, from: original)
        #expect(prior.valid && prior.batteryHealth == nil && prior.energyMode == nil)
        data.batteryHealth = 97
        data.energyMode = .automatic
        data.charging = true
        #expect(data.valid && data.powerSourceLabel == "Charging")
        let bytes = try JSONEncoder().encode(data)
        #expect(try JSONDecoder().decode(ServerVitals.self, from: bytes) == data)
        data.plugged = false
        #expect(!data.valid)
        data.charging = false
        #expect(data.valid && data.powerSourceLabel == "On battery")
        data.batteryHealth = 101
        #expect(!data.valid)
        data.batteryHealth = 97
        data.battery = nil
        #expect(!data.valid)
        let json = try #require(JSONSerialization.jsonObject(with: bytes) as? [String: Any])
        #expect(Set(json.keys) == Set(["heat", "battery", "plugged", "batteryHealth", "energyMode", "charging"]))
    }

    @Test func menuSummaryDoesNotInventMissingReadings() {
        var sample = ServerVitals()
        #expect(sample.menuSummary == "Measuring…")
        sample.memory = 74
        #expect(sample.menuSummary == "MEM 74%")
        sample.cpu = 35
        #expect(sample.menuSummary == "CPU 35%  MEM 74%")
        sample.gpu = 0
        #expect(sample.menuSummary == "CPU 35%  GPU 0%  MEM 74%")
    }

    @Test func chargeHistoryPreservesGapsAndEvictsOldMinutes() {
        var history = ChargeHistory()
        let start = Date(timeIntervalSinceReferenceDate: 60_000)
        history.record(81, at: start)
        history.record(80, at: start.addingTimeInterval(10))
        history.record(79, at: start.addingTimeInterval(180))
        #expect(history.levels.count == 60)
        #expect(Array(history.levels.suffix(4)) == [80, nil, nil, 79])
        history.record(70, at: start.addingTimeInterval(4000))
        #expect(history.levels.compactMap { $0 } == [70])
        history.record(101, at: start)
        #expect(history.levels.compactMap { $0 }.isEmpty)
    }

    @Test func appEnergyGroupsHelpersAndDropsReusedProcesses() throws {
        var meter = AppEnergy()
        typealias Reading = AppEnergy.Reading
        let initial: [Int32: Reading] = [
            1: Reading(start: 1, nanojoules: 0, owner: 1),
            2: Reading(start: 2, nanojoules: 0, owner: 1),
            3: Reading(start: 3, nanojoules: 0, owner: 3),
        ]
        #expect(meter.update(initial, seconds: 0) == nil)
        var next = initial
        next[1] = Reading(start: 1, nanojoules: 100_000_000, owner: 1)
        next[2] = Reading(start: 2, nanojoules: 300_000_000, owner: 1)
        next[3] = Reading(start: 3, nanojoules: 200_000_000, owner: 3)
        let update = meter.update(next, seconds: 3)
        let ranks = try #require(update)
        #expect(ranks.map(\.id) == [1, 3])
        #expect(ranks.map(\.fraction) == [1, 0.5])
        next[1] = Reading(start: 500, nanojoules: .max, owner: 1)
        next[2] = nil
        next[3] = Reading(start: 3, nanojoules: 5, owner: 3)
        #expect(meter.update(next, seconds: 3)?.isEmpty == true)
        #expect(meter.update(next, seconds: 60) == nil)
        #expect(meter.update([:], seconds: 3) == nil)
    }
#endif
