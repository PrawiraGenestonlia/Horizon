import Foundation
import Testing

@testable import HorizonKit

@Test func fallbackBudgetCountsEitherLaneAndExpiry() {
    var use = FallbackUsage()
    #expect(use.remainingMiB == 512)
    #expect(!use.nearLimit(at: use.began))
    use.record(200 * 1024 * 1024)
    use.record(212 * 1024 * 1024)
    #expect(use.remainingMiB == 100)
    #expect(use.nearLimit(at: use.began))
    #expect(!use.likelyExhausted)
    use.record(100 * 1024 * 1024)
    #expect(use.likelyExhausted)
    use = FallbackUsage()
    #expect(use.nearLimit(at: use.began.advanced(by: .seconds(1620))))
    #expect(use.remainingSeconds(at: use.began.advanced(by: .seconds(1900))) == 0)
    use.packets = FallbackUsage.messages
    #expect(use.messagePercent == 0)
    #expect(use.likelyExhausted)
}

@Test func fallbackPacesBothMediaAndEstimatesTheEarliestLimit() {
    var usage = FallbackUsage()
    let start = usage.began
    let initial = usage.videoKilobits(sound: false, at: start)
    let sound = usage.videoKilobits(sound: true, at: start)
    #expect((1...5000).contains(initial) && sound < initial)
    // Include the fixed field, base64 sound, and a control/transport margin.
    let overhead = Packet.audioBytes * FallbackUsage.fps * 8 / 1000 + 180
    for rate in [initial + overhead, sound + 1080 + overhead] {
        #expect(rate * 1000 / 8 * FallbackUsage.seconds <= FallbackUsage.bytes)
    }
    #expect(usage.videoKilobits(sound: false, at: start + .seconds(1500)) == 5000)
    usage.record(FallbackUsage.bytes / 2)
    #expect(usage.videoKilobits(sound: false, at: start + .seconds(100)) < initial)
    #expect(usage.estimatedSeconds(at: start + .seconds(100)) == 100)
    #expect(usage.nearLimit(at: start + .seconds(100)))
    usage.packets = FallbackUsage.messages * 3 / 4
    #expect(usage.estimatedSeconds(at: start + .seconds(120)) == 40)
    #expect(usage.estimatedSeconds(at: start + .seconds(1799)) == 1)
    usage.packets = FallbackUsage.messages
    #expect(usage.estimatedSeconds(at: start) == 0)
}

@Test func fallbackAudioPreservesOrderAndDropsStaleFlushes() {
    var queue = FallbackAudio()
    let epoch = queue.generation
    let samples = Data(repeating: 6, count: 960)
    for _ in 0..<3 { #expect(queue.append(samples) == nil) }
    #expect(queue.append(samples) == Data(repeating: 6, count: 3840))
    #expect(queue.empty && epoch != queue.generation)
    let next = queue.generation
    #expect(queue.append(samples) == nil)
    let result = queue.append(Data(repeating: 9, count: 3600))
    #expect(result == samples + Data(repeating: 9, count: 2880))
    #expect(queue.take() == Data(repeating: 9, count: 720))
    #expect(queue.empty && next != queue.generation)
    #expect(queue.take().isEmpty)
}

@Test func historyExcludesSleepAndMissingSensors() throws {
    var h = HealthHistory()
    var sample = ServerVitals()
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    sample.cpu = 20
    sample.watts = 100
    sample.cpuC = 49
    h.record(sample, at: now, gap: 4)
    sample.cpu = 40
    sample.cpuC = 55
    h.record(sample, at: now + 4, gap: 4)
    h.record(sample, at: now + 3600, gap: 3596)
    sample.watts = nil
    h.record(sample, at: now + 3604, gap: 4)
    let roundtrip = try JSONDecoder().decode(HealthHistory.self, from: JSONEncoder().encode(h))
    let reading = try #require(roundtrip.values.first)
    #expect(reading.cpu == 30)
    #expect(reading.peakC == 55)
    #expect(reading.memory == nil)
    let energy = HealthHistory.Estimate(roundtrip.values)
    #expect(energy.seconds == 8)
    #expect(energy.monthlyKWh == nil)
    #expect(abs(energy.kwh - 800.0 / 3_600_000) < 1e-10)
}

@Test func thirtyDayWindowAndEnergy() throws {
    var log = HealthHistory()
    let today = Date(timeIntervalSince1970: 1_800_000_000)
    var sample = ServerVitals()
    sample.watts = 50
    for n in 0..<31 {
        for i in 1...100 { log.record(sample, at: today + Double(n * 86400 + i * 10), gap: 10) }
    }
    let now = today + 30 * 86400 + 1001
    #expect(log.values.count == 60)
    #expect(log.recent(days: 7, now: now).count == 14)
    #expect(log.recent(days: 1, now: now).count == 2)
    let energy = HealthHistory.Estimate(log.values)
    let forecast = try #require(energy.monthlyKWh)
    #expect(abs(forecast - 36) < 0.0001)
}

#if os(macOS)
    @Test func workloadTargetsAreLocalAndBounded() throws {
        let fullID = String(repeating: "f", count: 64)
        #expect(CheckTarget.validContainer(fullID))
        #expect(!CheckTarget.validContainer("--help"))
        #expect(!CheckTarget.validContainer("docker-name"))
        #expect(!CheckTarget.validContainer(String(repeating: "z", count: 64)))
        #expect(HomeCheck(name: "Bad", target: .completionFile("relative", 24)) == nil)
        #expect(HomeCheck(name: "Bad", target: .completionFile("/tmp/test", 0)) == nil)
        let docker = try #require(HomeCheck(name: "Container", target: .container(fullID)))
        let file = try #require(HomeCheck(name: "Backup", target: .completionFile("/tmp/test", 24)))
        let list = HomeCheck.restore(try HomeCheck.archive([docker, file]))
        #expect(list.count == 2)
        #expect(HomeCheck.counts(list, share: true, now: .now) == nil)
    }

    @Test func backupCheckRequiresRecentCompletion() {
        let t = Date()
        #expect(CheckTarget.recentCompletion(t - 3600, hours: 24, now: t))
        #expect(!CheckTarget.recentCompletion(t - 90000, hours: 24, now: t))
        #expect(!CheckTarget.recentCompletion(t + 1, hours: 24, now: t))
    }
#endif

#if os(macOS)
    @Test func localAPIRequiresAValidBoundedReply() async {
        func check(_ body: String, status: String = "200 OK", headers: String = "") -> Bool {
            let response =
                "HTTP/1.1 \(status)\r\nContent-Type: application/json; charset=utf-8\r\n\(headers)Content-Length: \(body.utf8.count)\r\n\r\n\(body)"
            return LocalServiceCheck.modelResponse(Data(response.utf8))
        }
        let empty = #"{"data":[]}"#
        #expect(check(empty))
        #expect(check(#"{"data":[{"id":"local"}]}"#))
        #expect(!check(empty, status: "302 Found"))
        #expect(!check(empty, status: "401 Unauthorized"))
        #expect(!check(empty, headers: "Location: /other\r\n"))
        #expect(!check("{}"))
        #expect(!check(#"{"data":[{}]}"#))
        #expect(!check(empty + String(repeating: " ", count: 65536)))
        #expect(await LocalServiceCheck.modelServer(port: 1) == nil)
    }
#endif

#if os(macOS)
    @Test func stagedPermissionsRespectCancelPauseAndRePairing() {
        let id = UUID()
        let other = UUID()
        defer {
            for key in [id, other] {
                HealthSharing.allow(key, enabled: false)
                UserDefaults.standard.removeObject(forKey: PowerAction.preference(key))
            }
        }
        HealthSharing.allow(id, enabled: true)
        var draft = DevicePermissions(id)
        #expect(draft.health == .snapshot)
        draft.health = .live
        draft.power = true
        #expect(!HealthSharing.monitoring(id))
        draft.apply(to: other, enabled: true, control: true, access: .desktop)
        #expect(DevicePermissions(other).health == .off)
        #expect(!DevicePermissions(other).power)
        draft.apply(to: id, enabled: false, control: true, access: .desktop)
        #expect(DevicePermissions(id).health == .snapshot)
        #expect(!DevicePermissions(id).power)
        draft.apply(to: id, enabled: true, control: true, access: .desktop)
        #expect(draft == DevicePermissions(id))
        draft.apply(to: id, enabled: true, control: false, access: .desktop)
        #expect(!DevicePermissions(id).power)
        draft.health = .off
        draft.power = false
        draft.apply(to: id, enabled: false, control: false, access: .desktop)
        #expect(!HealthSharing.allowed(id))
        #expect(!HealthSharing.monitoring(id))
    }
#endif
