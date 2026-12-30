import Foundation
import CryptoKit
import Synchronization
import Testing

@testable import HorizonKit

@Test func notificationOfferRequiresFreshMatchingPushEnvironment() throws {
    let id = UUID()
    for production in [true, false] {
        let original = TaskAlertOffer(id: id, following: false, production: production)
        let decoded = try JSONDecoder().decode(TaskAlertOffer.self, from: JSONEncoder().encode(original))
        #expect(decoded.isCurrent(for: production, age: .seconds(9)))
        #expect(!decoded.isCurrent(for: production, age: .seconds(10)))
        #expect(!decoded.isCurrent(for: !production, age: .zero))
        #expect(!decoded.isCurrent(for: nil, age: .zero))
    }
    let old = try JSONSerialization.data(withJSONObject: ["id": id.uuidString, "following": false])
    let decoded = try JSONDecoder().decode(TaskAlertOffer.self, from: old)
    #expect(!decoded.isCurrent(for: nil, age: .zero))
    #expect(!decoded.isCurrent(for: true, age: .zero))
    #expect(!decoded.isCurrent(for: false, age: .zero))
}

#if os(macOS)
    @Test func followLimitCannotDisplaceAnExistingPhoneAndExpiresWithoutAnotherRead() throws {
        var list = TaskAlerts.Audience()
        list.start()
        let task = try #require(list.task)
        let now = ContinuousClock.now
        let phones = (0..<5).map { _ in UUID() }
        func follow(_ n: Int, at tick: ContinuousClock.Instant) {
            list.change(task: task, grant: phones[n], peer: "phone",
                        token: Data(repeating: UInt8(n), count: 32), now: tick)
        }
        for i in 0..<5 { follow(i, at: now) }
        #expect(list.subscribers.count == 4)
        let offered = list.offer(phones[4], now: now)
        let full = try #require(offered)
        #expect(!full.following && full.atCapacity == true)
        #expect(try JSONDecoder().decode(TaskAlertOffer.self, from: JSONEncoder().encode(full)).atCapacity == true)
        #expect(list.offer(phones[0], now: now)?.atCapacity == nil)
        list.change(task: task, grant: phones[0], peer: "phone", token: nil, now: now)
        #expect(list.offer(phones[4], now: now)?.atCapacity == nil)
        follow(4, at: now)
        #expect(list.offer(phones[4], now: now)?.following == true)
        follow(0, at: now + .seconds(86400))
        #expect(list.subscribers.count == 1 && list.subscribers[phones[0]] != nil)
    }

    @Test func taskDeliveryIsIndependentDeduplicatedAndHonorsWithdrawal() async {
        let revoked = UUID()
        let now = ContinuousClock.now
        let items: [TaskAlerts.Subscription] = [1, 1, 2, 3].map { id in
            .init(peer: "phone", grant: id == 3 ? revoked : UUID(),
                  token: Data(repeating: UInt8(id), count: 32), deadline: now + .seconds(8))
        }
        let attempts = Mutex([UInt8]())
        let sent = await TaskAlerts.dispatch(items, allowed: { $0 != revoked }) { item in
            attempts.withLock { $0.append(item.token[0]) }
            for _ in 0..<100 where attempts.withLock({ $0.count }) < 2 {
                try? await Task.sleep(for: .milliseconds(5))
            }
            #expect(attempts.withLock { $0.count } == 2)
            return item.token[0] == 2
        }
        #expect(!sent)
        #expect(attempts.withLock { $0.sorted() } == [1,2])
    }

    @Test func expiredRecipientsNeverReportSuccess() async {
        let batch = TaskAlerts.Pending(recipients: [
            .init(peer: "test", grant: UUID(), token: Data(repeating: 1, count: 32), deadline: .now)
        ])
        let sent = await batch.deliver()
        #expect(!sent)
        #expect(batch.claim().isEmpty)
    }

    @Test func taskAlertsNeedASeparateUnexpiredEnrollment() throws {
        for flag in [true, false] {
            let marker = try JSONSerialization.data(withJSONObject: [
                "fingerprint": Data(repeating: 8, count: 32).base64EncodedString(), "until": 900, "alert": flag,
            ])
            let record = try JSONDecoder().decode(FallbackOffer.Registration.self, from: marker)
            #expect(record.allowsAlerts(at: Date(timeIntervalSince1970: 899)) == flag)
            #expect(!record.allowsAlerts(at: Date(timeIntervalSince1970: 900)))
        }
    }

    @Test func taskAlertOnlyFollowsOneJobForOneDay() throws {
        var list = TaskAlerts.Audience()
        let grant = UUID()
        let other = UUID()
        let now = ContinuousClock.now
        let token = Data(repeating: 7, count: 32)
        #expect(list.offer(grant) == nil)
        list.start()
        let id = try #require(list.task)
        list.change(task: UUID(), grant: grant, peer: "first", token: token, now: now)
        #expect(list.offer(grant)?.following == false)
        list.change(task: id, grant: grant, peer: "first", token: Data(), now: now)
        #expect(list.subscribers.isEmpty)
        list.change(task: id, grant: grant, peer: "first", token: token, now: now)
        list.change(task: id, grant: grant, peer: "first", token: token, now: now)
        #expect(list.offer(grant)?.following == true)
        #expect(list.offer(other)?.following == false)
        #expect(list.consume(.running).isEmpty)
        #expect(list.consume(.waiting).map(\.grant) == [grant])
        #expect(list.task != id)
        list.change(task: id, grant: grant, peer: "late", token: token)
        #expect(list.offer(grant)?.following == false)
        #expect(list.consume(.waiting).isEmpty)
        #expect(list.consume(.finished).isEmpty)
        #expect(list.task == nil)
        list.start()
        let latest = try #require(list.task)
        list.change(task: id, grant: grant, peer: "first", token: token)
        #expect(list.subscribers.isEmpty)
        list.change(task: latest, grant: grant, peer: "first", token: token, now: now)
        list.change(task: latest, grant: other, peer: "second", token: token, now: now)
        list.change(task: latest, grant: other, peer: "second", token: nil)
        #expect(list.offer(other)?.following == false)
        #expect(list.consume(.failed, now: now.advanced(by: .seconds(86400))).isEmpty)
    }

    @Test func alertBatchHasOneConsumerEvenWhenCallbacksRace() async {
        let batch = TaskAlerts.Pending(recipients: [
            .init(peer: "example", grant: UUID(), token: Data(repeating: 3, count: 32),
                  deadline: .now.advanced(by: .seconds(30)))
        ])
        let count = await withTaskGroup(of: Int.self) { group in
            for _ in 0..<32 { group.addTask { batch.claim().count } }
            var total = 0
            for await result in group { total += result }
            return total
        }
        #expect(count == 1)
        #expect(batch.claim().isEmpty)
        let duplicate = await batch.deliver()
        #expect(!duplicate)
    }

    @Test func jobAlertSuppressesUnknownAndCancelledStates() throws {
        for state in [WatchedState.failed, .finished, .unknown, .appClosed] {
            var list = TaskAlerts.Audience()
            list.start()
            let task = try #require(list.task)
            let first = UUID()
            let second = UUID()
            for grant in [first, second] {
                list.change(task: task, grant: grant, peer: "mac", token: Data(repeating: 3, count: 32))
            }
            list.change(task: task, grant: second, peer: "mac", token: nil)
            #expect(list.consume(state).map(\.grant) == (state == .unknown ? [] : [first]))
            #expect(list.consume(.finished).isEmpty)
            #expect(list.task == nil)
        }
    }
#endif

#if os(macOS)
    @Test func invalidHostRegistrationCannotUseLegacyFallback() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }
        let key = P256.Signing.PrivateKey()
        let credential = root.appending(path: ".env")
        let marker = root.appending(path: "registration")
        func load(_ t: Double = 100) -> FallbackOffer.HostCredential {
            FallbackOffer.HostCredential.load(root, now: Date(timeIntervalSince1970: t))
        }
        #expect(load().state == .none)
        let data = Data(("BRIDGE_SIGNING_KEY=" + key.rawRepresentation.base64EncodedString()).utf8)
        try data.write(to: credential)
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: credential.path)
        #expect(load().state == .invalid)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: credential.path)
        #expect(load().state == .legacy)
        try Data().write(to: marker)
        #expect(load().state == .invalid)
        func write(_ sign: P256.Signing.PrivateKey) throws {
            let hash = Data(SHA256.hash(data: sign.publicKey.x963Representation))
            try JSONSerialization.data(withJSONObject: [
                "fingerprint":hash.base64EncodedString(), "until":200, "alert":true,
            ]).write(to: marker)
        }
        try write(P256.Signing.PrivateKey())
        #expect(load().signer == nil)
        try write(key)
        #expect(load().state == .active && load().alerts)
        #expect(load(200).state == .expired)
        #expect(load(200).signer == nil && !load(200).alerts)
        try FileManager.default.removeItem(at: marker)
        try FileManager.default.createSymbolicLink(at: marker, withDestinationURL: credential)
        #expect(load().state == .invalid)
    }

    @Test func stableListenerLossDoesNotSpendFiveMinutesPolling() {
        var retry = InternetDiscovery.ListenerRetry()
        let now = ContinuousClock.now
        #expect(retry.ready(at: now))
        for delay in [10,20,40,80,160,300,300] {
            retry.failed(at: now, listening: .seconds(1))
            #expect(!retry.ready(at: now.advanced(by: .seconds(delay-1))))
            #expect(retry.ready(at: now.advanced(by: .seconds(delay))))
        }
        retry.failed(at: now, listening: .seconds(200))
        #expect(retry.ready(at: now.advanced(by: .seconds(10))))
    }
#endif
