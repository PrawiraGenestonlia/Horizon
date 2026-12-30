import CryptoKit
import Foundation
import Network
import Synchronization
import Testing

@testable import HorizonKit

@Test func standbyBacksOffOnlyWhileDiscoveryIsDown() {
    var retry = InternetDiscovery.StandbyRetry()
    let offline = URLError(.notConnectedToInternet)
    var elapsed: Duration = .zero
    var attempts = 0
    while elapsed < .seconds(86_400) {
        elapsed += retry.wait(after: offline, jitter: 0)
        attempts += 1
    }
    #expect(attempts < 300)
    #expect(retry.wait(after: DirectError.blocked) == .milliseconds(400))
    #expect(retry.wait(after: DirectError.capacity, jitter: 0) == .seconds(60))
    #expect(retry.wait(after: DirectError.capacity, jitter: 0) == .seconds(120))
    retry.answered()
    #expect(retry.wait(after: DirectError.unavailable, jitter: 0) == .seconds(6))
    #expect(retry.wait(after: DirectError.oneWay) == .milliseconds(400))
    #expect(retry.wait(after: offline, jitter: 12) == .seconds(7))
}

func directTransport() async throws {
    let a = try DeviceIdentity.temporary()
    let b = try DeviceIdentity.temporary()
    let secret = PairSecret()
    let paired = try PairSecret.decode(secret.data(peer: b.fingerprint, record: nil), host: true).1
    let phrase = UUID().uuidString
    let gate = try RemoteStandby(
        publicKey: TestSigner.publicKey(phrase), peer: b.fingerprint, pairing: paired,
        display: UUID(), hours: nil, automatic: true)
    let (listen, connect) = try await verifiedPorts(secret: secret)
    guard case .hostPort(_, let boundPort) = listen.local else { throw DirectError.invalid }
    let port = boundPort.rawValue
    let phone = try PrivateSession(
        identity: b, peer: a.fingerprint, address: "127.0.0.1", host: false,
        secret: secret, macInitiates: true, directPath: listen)
    defer { phone.stop() }
    for _ in 0..<100 where phone.waitingPort == nil { try await Task.sleep(for: .milliseconds(20)) }
    try #require(phone.waitingPort == port)
    let mac = try PrivateSession(
        identity: a, peer: b.fingerprint, address: "127.0.0.1", host: true,
        secret: secret, macInitiates: true, standby: gate, directPath: connect)
    defer { mac.stop() }
    for _ in 0..<200 {
        if mac.phase == .approval || mac.phase.ended || phone.phase.ended { break }
        try await Task.sleep(for: .milliseconds(30))
    }
    try #require(mac.phase == .approval, "Mac \(mac.phase), phone \(phone.phase)")
    #expect(mac.confirmationCode == phone.confirmationCode)
    mac.approve()
    for _ in 0..<150 where phone.unlockAttempts == 0 { try await Task.sleep(for: .milliseconds(25)) }
    try #require(
        phone.unlockAttempts == 3,
        "Mac \(mac.phase) phone \(phone.phase), host prompts \(mac.unlockAttempts)")
    #expect(phone.frames == 0 && !phone.controlEnabled)
    try phone.answerFixture(phrase)
    for _ in 0..<200 {
        if phone.frames >= 6 || mac.phase.ended || phone.phase.ended { break }
        try await Task.sleep(for: .milliseconds(30))
    }
    #expect(mac.internetConnected && phone.internetConnected)
    #expect(phone.frames >= 6 && phone.level > 0, "Mac \(mac.phase), phone \(phone.phase)")
    #expect(!phone.controlEnabled)
}

@Test func discoveryScope() throws {
    let pair = PairSecret()
    let key = MeetingKey(pair: pair, time: 1000)
    let stranger = MeetingKey(pair: PairSecret(), time: 1000)
    #expect(key.room != stranger.room)
    #expect(key.room != MeetingKey(pair: pair, time: 1300).room)
    let ip = DirectAddress(ip: 0x0808_0808, port: 40000)
    let viewer = key.offer(ip, at: 1000)
    #expect(viewer.count == 78)
    #expect(try key.verify(viewer, now: 1001) == ip)
    #expect(throws: DirectError.self) { try stranger.verify(viewer, now: 1001) }
    #expect(throws: DirectError.self) { try key.verify(viewer, now: 1021) }
    var edited = viewer
    edited[9] ^= 1
    #expect(throws: DirectError.self) { try key.verify(edited, now: 1001) }
    let challenge = Data(viewer[14..<30])
    let host = key.offer(ip, at: 1001, answering: challenge)
    #expect(try key.verify(host, now: 1002, answering: challenge) == ip)
    #expect(throws: DirectError.self) { try key.verify(host, now: 1002) }
    #expect(throws: DirectError.self) { try key.verify(host, now: 1002, answering: Data(count: 16)) }
    for value: UInt32 in [0, 0x7f00_0001, 0x0a00_0001, 0xc0a8_0101, 0xa9fe_0101, 0x6440_0001, 0xe000_0001] {
        let record = key.offer(DirectAddress(ip: value, port: 40000), at: 1000)
        #expect(throws: DirectError.self) { try key.verify(record, now: 1001) }
    }
}

@Test func bindingResponse() throws {
    let id = Data(repeating: 17, count: 12)
    var message = Data([1, 1, 0, 12, 0x21, 0x12, 0xa4, 0x42]) + id + Data([0, 32, 0, 8, 0, 1])
    message.put(UInt16(51000) ^ 0x2112)
    message.put(UInt32(0x0808_0808) ^ 0x2112_a442)
    #expect(try DirectProbe.mapping(message, transaction: id) == DirectAddress(ip: 0x0808_0808, port: 51000))
    #expect(throws: DirectError.self) { try DirectProbe.mapping(message, transaction: Data(count: 12)) }
    #expect(throws: DirectError.self) { try DirectProbe.mapping(message.dropLast(), transaction: id) }
}

/// Both probes release their real ephemeral sockets before the QUIC listener
/// and client reuse those exact addresses. Never contacts a public candidate.
private func verifiedPorts(secret: PairSecret) async throws -> (DirectPath, DirectPath) {
    let phone = try DirectProbe(loopback: ())
    let mac = try DirectProbe(loopback: ())
    let viewer = phone.local
    let host = mac.local
    let key = MeetingKey(pair: secret, time: 1000)
    let offer = key.offer(DirectAddress(ip: 0x0101_0101, port: 40102), at: 1000)
    let reply = key.offer(DirectAddress(ip: 0x0808_0808, port: 40104), at: 1000, answering: Data(offer[14..<30]))
    let first = ProbeCredentials(key: key, host: false, viewer: offer, answer: reply)
    let second = ProbeCredentials(key: key, host: true, viewer: offer, answer: reply)
    async let foundMac = phone.checkLoopback(host, credentials: first)
    async let foundPhone = mac.checkLoopback(viewer, credentials: second)
    let (macPeer, phonePeer) = try await (foundMac, foundPhone)
    try #require(DirectPath.same(macPeer, host))
    try #require(DirectPath.same(phonePeer, viewer))
    return (
        DirectPath(local: viewer, remote: macPeer, credential: secret.key, host: false, fixture: true),
        DirectPath(local: host, remote: phonePeer, credential: secret.key, host: true, fixture: true)
    )
}

@Test func discoveryRotationOverlap() {
    let pair = PairSecret()
    for now: UInt64 in [1199, 1200, 1201, 1219] {
        let candidates = InternetDiscovery.rooms(at: now).map { MeetingKey(pair: pair, time: $0).room }
        #expect(candidates.contains(MeetingKey(pair: pair, time: 1199).room))
        #expect(candidates.contains(MeetingKey(pair: pair, time: 1200).room))
    }
    #expect(InternetDiscovery.rooms(at: 1220) == [1220])
    #expect(InternetDiscovery.rooms(at: 0) == [0])
}

@Test func dualStackAndCheckOnlyPurpose() throws {
    let key = MeetingKey(pair: PairSecret(), time: 1300)
    let v4 = DirectAddress(ip: 0x0808_0808, port: 51234)
    let v6 = NativeAddress(ip: try #require(IPv6Address("2606:4700:4700::1111")), port: 51000)
    let both = Candidates(v4: v4, v6: v6)
    let offer = key.offer(both, at: 1300)
    #expect(offer.count == 96)
    #expect(try key.verifyCandidates(offer, now: 1302) == both)
    #expect(try both.selection(for: both) == .v6(v6))
    #expect(try both.selection(for: Candidates(v4: v4)) == .v4(v4))
    #expect(throws: DirectError.self) { try Candidates(v4: v4).selection(for: Candidates(v6: v6)) }
    let challenge = Data(offer[14..<30])
    let reply = key.offer(Candidates(v6: v6), at: 1301, answering: challenge)
    #expect(try key.verifyCandidates(reply, now: 1302, answering: challenge) == Candidates(v6: v6))
    let ambiguous = key.offer(both, at: 1301, answering: challenge)
    #expect(throws: DirectError.self) { try key.verifyCandidates(ambiguous, now: 1302, answering: challenge) }
    let diagnostic = key.offer(both, at: 1300, checkOnly: true)
    #expect(try key.verifyCandidates(diagnostic, now: 1302, checkOnly: true) == both)
    #expect(throws: DirectError.self) { try key.verifyCandidates(diagnostic, now: 1302) }
    #expect(throws: DirectError.self) { try key.verifyCandidates(offer, now: 1302, checkOnly: true) }
}

@Test func nativeBindingAndScope() throws {
    let id = Data(repeating: 85, count: 12)
    let ip = try #require(IPv6Address("2606:4700:4700::1111"))
    var bytes = Data([1, 1, 0, 24, 0x21, 0x12, 0xa4, 0x42]) + id + Data([0, 32, 0, 20, 0, 2])
    bytes.put(UInt16(50234) ^ UInt16(0x2112))
    let mask = bytes[4..<20]
    bytes.append(contentsOf: zip(ip.rawValue, mask).map { $0 ^ $1 })
    #expect(try DirectProbe.decodeMapping(bytes, transaction: id) == .v6(NativeAddress(ip: ip, port: 50234)))
    #expect(throws: DirectError.self) { try DirectProbe.mapping(bytes, transaction: id) }
    for text in [
        "::1", "::", "::ffff:10.0.0.1", "fe80::1", "fc00::1", "ff02::1", "2001:db8::1", "2002::1", "3fff::1",
    ] {
        let address = try #require(IPv6Address(text))
        #expect(!NativeAddress(ip: address, port: 50000).isPublic)
    }
}

@Test func errorsAndProgressAreDistinct() {
    #expect(!DiscoveryStep.waiting.foundMac)
    #expect(DiscoveryStep.replied.foundMac)
    #expect(DiscoveryStep.opening.foundMac)
    #expect(DiscoveryStep.waiting.failure == nil)
    #expect(DiscoveryStep.retry("retry").failure == nil)
    #expect(DiscoveryStep.failed("blocked").failure == "blocked")
}

@Test func recoveryPreservesFailureStageAndRespectsCapacity() {
    #expect(DiscoveryStep.waiting.timeoutMessage == DirectError.timeout.message)
    #expect(DiscoveryStep.replied.timeoutMessage.contains("Mac answered"))
    #expect(DiscoveryStep.replied.timeoutMessage != DirectError.blocked.message)
    #expect(DiscoveryStep.checking.timeoutMessage == DirectError.mappingUnavailable.message)
    #expect(DiscoveryStep.failed("reason").timeoutMessage == "reason")
    #expect(InternetDiscovery.retryInterval(for: DirectError.capacity) == .seconds(60))
    #expect(InternetDiscovery.retryInterval(for: DirectError.network) == .seconds(6))
}

@Test func shortLivedCheckCannotBecomeASessionOrCrossAnIdentity() throws {
    let key = MeetingKey(pair: PairSecret(), time: 1500)
    let viewer = Candidates(v4: DirectAddress(ip: 0x0808_0808, port: 50000))
    let check = key.offer(viewer, at: 1500, checkOnly: true)
    #expect(try key.verifyCandidates(check, now: 1519, checkOnly: true) == viewer)
    #expect(throws: DirectError.self) { try key.verifyCandidates(check, now: 1501) }
    #expect(throws: DirectError.self) { try key.verifyCandidates(check, now: 1521, checkOnly: true) }
    let other = MeetingKey(pair: PairSecret(), time: 1500)
    #expect(throws: DirectError.self) { try other.verifyCandidates(check, now: 1500, checkOnly: true) }
}

@Test func setupServicePortIsNeverEligibleAsPeer() throws {
    let server = DirectAddress(ip: 0x0808_0808, port: 443)
    #expect(server.isPublicIP && !server.isPublic)
    let ipv6 = NativeAddress(ip: try #require(IPv6Address("2606:4700:4700::1111")), port: 443)
    #expect(ipv6.isPublicIP && !ipv6.isPublic)
    #expect(!DirectAddress(ip: 0x7f00_0001, port: 443).isPublicIP)
}

@Test func directRetryAfterPeerReply() async throws {
    let progress = Mutex<[DiscoveryStep]>([])
    let result = try await InternetDiscovery.tryRoutes(
        progress: { step in progress.withLock { $0.append(step) } },
        pause: { delay in #expect(delay > .zero && delay <= .seconds(16)) },
        resolve: { attempt, report -> Int in
            report(.checking)
            report(.waiting)
            if attempt == .initial {
                report(.replied)
                throw DirectError.blocked
            }
            #expect(attempt == .preferIPv4)
            #expect(attempt.nativeRoutes(hasIPv4: true).isEmpty)
            #expect(!attempt.nativeRoutes(hasIPv4: false).isEmpty)
            report(.replied)
            return 42
        })
    #expect(result == 42)
    let steps = progress.withLock { $0 }
    #expect(steps == [.checking, .waiting, .replied, .retryingLink, .retryingLink, .retryingLink, .replied])
}

@Test func directRetryUsesBothFamiliesWhenTheMacHasNotAnswered() async throws {
    let attempts = Mutex<[DirectAttempt]>([])
    let result = try await InternetDiscovery.tryRoutes(
        progress: { _ in }, pause: { _ in },
        resolve: { attempt, _ -> Int in
            attempts.withLock { $0.append(attempt) }
            if attempt == .initial { throw DirectError.timeout }
            #expect(attempt.ipv4Routes.first?.alternate == true)
            #expect(attempt.nativeRoutes(hasIPv4: true) == [true, false])
            return 7
        })
    #expect(result == 7)
    let used = attempts.withLock { $0 }
    #expect(used == [.initial, .alternate])
    #expect(DirectAttempt.initial.nativeRoutes(hasIPv4: false) == [false, true])
}

@Test func directRetryKeepsTheMostSpecificResult() async throws {
    let last = Mutex<DiscoveryStep?>(nil)
    do {
        let _: Int = try await InternetDiscovery.tryRoutes(
            progress: { step in last.withLock { $0 = step } }, pause: { _ in },
            resolve: { attempt, _ in
                if attempt == .initial { throw DirectError.oneWay }
                throw URLError(.timedOut)
            })
        Issue.record("An unconfirmed link must fail")
    } catch let problem as DirectError {
        #expect(problem == .oneWay)
    }
    let step = last.withLock { $0 }
    #expect(step == .linkFailed(DirectError.oneWay.message))
}

@Test func directRetryHonorsCancellationAndNonretryableErrors() async throws {
    for problem in [DirectError.invalid, .capacity, .busy] {
        do {
            let _: Int = try await InternetDiscovery.tryRoutes(
                progress: { _ in }, pause: { _ in Issue.record("Should not schedule a retry") },
                resolve: { attempt, _ in
                    #expect(attempt == .initial)
                    throw problem
                })
            Issue.record("Expected an error")
        } catch let issue as DirectError {
            #expect(issue == problem)
        }
    }
    let worker = Task {
        try await InternetDiscovery.tryRoutes(
            progress: { _ in }, pause: { _ in withUnsafeCurrentTask { $0?.cancel() } },
            resolve: { attempt, _ -> Int in
                #expect(attempt == .initial)
                throw DirectError.network
            })
    }
    do {
        _ = try await worker.value
        Issue.record("Expected cancellation")
    } catch is CancellationError {}
}

@Test func discoveryDeadlineOnlyStopsNewRequests() async throws {
    let ended = ContinuousClock.now
    let reply = try await InternetDiscovery.waitForReply(first: Data([4]), until: ended) {
        Issue.record("Unexpected poll")
        return nil
    }
    #expect(reply == Data([4]))
    do {
        _ = try await InternetDiscovery.waitForReply(first: nil, until: ended) {
            Issue.record("Unexpected poll")
            return nil
        }
        Issue.record("Missing reply should time out")
    } catch let issue as DirectError {
        #expect(issue == .timeout)
    }
}

@Test func fallbackOfferHasSeparatePurposeAndExpires() throws {
    let peer = MeetingKey(pair: PairSecret(), time: 300)
    let other = MeetingKey(pair: PairSecret(), time: 300)
    let ticket = peer.fallbackRequest(at: 300)
    try peer.verifyFallback(ticket, now: 310)
    #expect(throws: DirectError.invalid) { try other.verifyFallback(ticket, now: 310) }
    #expect(throws: DirectError.invalid) { try peer.verifyFallback(ticket, now: 326) }
    #expect(throws: DirectError.invalid) { try peer.verifyFallback(Data(ticket.dropLast()), now: 300) }
    #expect(throws: DirectError.invalid) { try peer.verifyCandidates(ticket, now: 300) }
    var changed = ticket
    changed[9] ^= 1
    #expect(throws: DirectError.invalid) { try peer.verifyFallback(changed, now: 300) }
}

#if os(macOS)
    @Test func waitingTransportsBackOffIndependently() {
        var routes = InternetDiscovery.WaitingRoutes()
        let tick = ContinuousClock.now
        #expect(routes.next(at: tick) == .socket)
        routes.failed(.socket, listening: .zero, at: tick)
        #expect(routes.next(at: tick + .seconds(1)) == .stream)
        routes.failed(.stream, listening: .zero, at: tick + .seconds(1))
        #expect(routes.next(at: tick + .seconds(2)) == .held)
        routes.failed(.held, listening: .zero, at: tick + .seconds(2))
        #expect(routes.next(at: tick + .seconds(3)) == .poll)
        #expect(routes.next(at: tick + .seconds(10)) == .socket)
        routes.failed(.socket, listening: .zero, at: tick + .seconds(10))
        #expect(routes.next(at: tick + .seconds(11)) == .stream)
        #expect(routes.next(at: tick + .seconds(30)) == .socket)
    }

    @Test func bufferedWaitDistinguishesWakeFromTimeoutAndPartialDelivery() throws {
        let tick = ContinuousClock.now
        var routes = InternetDiscovery.WaitingRoutes()
        routes.failed(.socket, listening: .zero, at: tick)
        routes.failed(.stream, listening: .seconds(11), at: tick + .seconds(11))
        #expect(routes.next(at: tick + .seconds(12)) == .buffered)
        var older = routes
        older.failed(.buffered, listening: .milliseconds(100), at: tick + .seconds(12))
        #expect(older.next(at: tick + .seconds(13)) == .held)
        older.failed(.held, listening: .milliseconds(100), at: tick + .seconds(13))
        #expect(older.next(at: tick + .seconds(14)) == .socket)
        routes.failed(.buffered, listening: .seconds(30), at: tick + .seconds(42))
        #expect(routes.next(at: tick + .seconds(43)) == .short)
        #expect(try InternetDiscovery.bufferedHint([1,2], elapsed: .zero))
        #expect(try InternetDiscovery.bufferedHint([1,0,0,2], elapsed: .seconds(12)))
        #expect(try !InternetDiscovery.bufferedHint([1,0,0,3], elapsed: .seconds(55)))
        for bytes: [UInt8] in [[], [1], [2], [1,0], [1,1,2], [1,2,2], [1,0,3,2], [1]+Array(repeating:0,count:12)+[2]] {
            #expect(throws: DirectError.invalid) {
                try InternetDiscovery.bufferedHint(bytes, elapsed: .seconds(55))
            }
        }
        #expect(throws: DirectError.invalid) { try InternetDiscovery.bufferedHint([1,3], elapsed: .seconds(10)) }
    }

    @Test func proxyTimeoutTriesOneShortHoldWithoutSlowingOlderHosts() throws {
        let tick = ContinuousClock.now
        var routes = InternetDiscovery.WaitingRoutes()
        routes.failed(.held, listening: .seconds(30), at: tick)
        #expect(routes.next(at: tick) == .short)
        routes.failed(.short, listening: .seconds(1), at: tick)
        #expect(routes.next(at: tick) == .socket)
        routes.failed(.held, listening: .seconds(1), at: tick + .seconds(30))
        #expect(routes.next(at: tick + .seconds(30)) != .short)
        #expect(try InternetDiscovery.completedHint(2, elapsed: .zero, mode: .short))
        #expect(try !InternetDiscovery.completedHint(3, elapsed: .seconds(25), mode: .short))
        #expect(throws: DirectError.invalid) {
            try InternetDiscovery.completedHint(3, elapsed: .seconds(21), mode: .short)
        }
        #expect(throws: DirectError.invalid) {
            try InternetDiscovery.completedHint(3, elapsed: .seconds(25), mode: .held)
        }
    }

    @Test func completedHTTPResponseRejectsPrematureIdleAndUnknownValues() throws {
        #expect(try InternetDiscovery.completedHint(2, elapsed: .zero))
        #expect(try !InternetDiscovery.completedHint(3, elapsed: .seconds(55)))
        #expect(throws: DirectError.invalid) { try InternetDiscovery.completedHint(3, elapsed: .seconds(49)) }
        for invalid: UInt8? in [nil,0,1,4,255] {
            #expect(throws: DirectError.invalid) {
                try InternetDiscovery.completedHint(invalid, elapsed: .seconds(55))
            }
        }
    }

    @Test func waitingResponseOnlyAcceptsOneHintAfterReadiness() throws {
        func parse(_ values: [UInt8]) throws -> Int {
            var reader = InternetDiscovery.HintReader()
            return try values.filter { try reader.read($0) }.count
        }
        #expect(try parse([1,2]) == 1)
        #expect(try parse([1,0,0,0,2]) == 1)
        #expect(try parse([1,0,0]) == 0)
        for invalid: [UInt8] in [[0],[2],[1,1],[1,3],[1,2,2],[1]+Array(repeating:0,count:72)] {
            #expect(throws: DirectError.invalid) { try parse(invalid) }
        }
    }

    @Test func idleDiscoveryKeepsEachRoomAcrossBothOverlaps() throws {
        var t: UInt64 = 600
        var schedule = InternetDiscovery.WaitSchedule()
        var started = Set<UInt64>()
        let finish = t + 86400
        while t < finish {
            let length = min(10, InternetDiscovery.waitSeconds(at: t))
            let first = InternetDiscovery.rooms(at: t).map { $0 / 300 }
            let last = InternetDiscovery.rooms(at: t + UInt64(length) - 1).map { $0 / 300 }
            #expect(first == last)
            for slot in try schedule.advance(to: t) {
                #expect(started.insert(slot).inserted)
            }
            #expect(schedule.open == Set(first))
            t += UInt64(length)
        }
        #expect(t == finish)
        // Includes the two partially observed rooms at the edges of the day.
        #expect(started.count == 290)
    }

    @Test func aDayOfShortWaitsCanRecoverWithoutDroppingTheCurrentListener() throws {
        let start = ContinuousClock.now
        var schedule = InternetDiscovery.WaitSchedule()
        var upgrade = InternetDiscovery.WaitUpgrade(at: start)
        var attempts = 0
        var accepted = 0
        for elapsed in stride(from: 0, through: 90_000, by: 10) {
            let now = UInt64(600 + elapsed)
            let tick = start.advanced(by: .seconds(elapsed))
            for slot in try schedule.advance(to: now) {
                guard upgrade.shouldTry(slot: slot, time: now, at: tick) else { continue }
                #expect(schedule.open.contains(now / 300))
                #expect(slot == now / 300 + 1)
                #expect(now % 300 == 280)
                let retryInSameSlot = upgrade.shouldTry(slot: slot, time: now, at: tick)
                #expect(!retryInSameSlot)
                attempts += 1
                if attempts < 24 {
                    upgrade.failed(at: tick)
                } else {
                    upgrade.accepted()
                    accepted += 1
                }
            }
        }
        #expect(attempts == 35)
        #expect(accepted == 12)
    }

    @Test func waitRefreshesAfterClockChange() throws {
        var schedule = InternetDiscovery.WaitSchedule()
        #expect(try schedule.advance(to: 880) == [2,3])
        #expect(try schedule.advance(to: 890).isEmpty)
        #expect(try schedule.advance(to: 900).isEmpty)
        #expect(throws: DirectError.unavailable) { try schedule.advance(to: 880) }
        #expect(throws: DirectError.unavailable) { try schedule.advance(to: 934) }
    }

    @Test func waitingHintCancelsAdjacentListener() async throws {
        let active = Mutex<Set<UInt64>>([])
        try await InternetDiscovery.waitAcrossRooms(clock: { 880 }, keepWaiting: { true }) { slot in
            active.withLock { _ = $0.insert(slot) }
            defer { active.withLock { _ = $0.remove(slot) } }
            if slot == 2 { try await Task.sleep(for: .seconds(3)) }
            else {
                for _ in 0..<100 where active.withLock({ $0.count }) != 2 {
                    try await Task.sleep(for: .milliseconds(5))
                }
                #expect(active.withLock { $0 } == [2,3])
            }
        }
        #expect(active.withLock { $0.isEmpty })
    }

    @Test func waitEndsOnLossOfGrant() async throws {
        let called = Mutex(false)
        try await InternetDiscovery.waitAcrossRooms(keepWaiting: { false }) { _ in called.withLock { $0 = true } }
        #expect(!called.withLock { $0 })
    }

    @Test func retiringRoomDisconnectDoesNotDropItsSuccessor() async throws {
        // Room 2 retires at 920. Delay both timers so the disconnect wins
        // the race, then confirm the already parked successor can wake us.
        let clock = Mutex<UInt64>(919)
        let visits = Mutex<[UInt64]>([])
        try await InternetDiscovery.waitAcrossRooms(clock: { clock.withLock { $0 } },
            sleep: { _ in try await Task.sleep(for: .seconds(3)) }, keepWaiting: { true }) { slot in
            visits.withLock { $0.append(slot) }
            if slot == 2 {
                clock.withLock { $0 = 920 }
                throw URLError(.networkConnectionLost)
            }
            for _ in 0..<100 where clock.withLock({ $0 }) < 920 {
                try await Task.sleep(for: .milliseconds(3))
            }
            try await Task.sleep(for: .milliseconds(35))
            try Task.checkCancellation()
        }
        #expect(visits.withLock { $0.sorted() } == [2, 3])
    }

    @Test func currentRoomFailureAndCapacityStillTriggerRecovery() async throws {
        for busy in [true, false] {
            let clock = Mutex<UInt64>(919)
            do {
                try await InternetDiscovery.waitAcrossRooms(clock: { clock.withLock { $0 } },
                    sleep: { _ in try await Task.sleep(for: .seconds(3)) }, keepWaiting: { true }) { slot in
                    if slot == 2 {
                        if busy { clock.withLock { $0 = 920 } }
                        throw busy ? DirectError.capacity : DirectError.unavailable
                    }
                    try await Task.sleep(for: .seconds(1))
                }
                Issue.record("Listener failure was mistaken for a wake signal")
            } catch let error as DirectError {
                #expect(error == (busy ? .capacity : .unavailable))
            }
        }
    }
#endif

extension SessionTransports {
    @Test func syntheticEncryptedFallback() async throws {
        guard let gatePath = ProcessInfo.processInfo.environment["HORIZON_BRIDGE_TEST"] else { return }
        let entry = try String(contentsOfFile: gatePath, encoding: .utf8)
        let prefix = "BRIDGE_SIGNING_KEY="
        // A failed assertion must never interpolate registration material.
        guard entry.hasPrefix(prefix),
            let bytes = Data(base64Encoded: String(entry.dropFirst(prefix.count))), bytes.count == 32
        else { throw DirectError.invalid }
        let signer = try P256.Signing.PrivateKey(rawRepresentation: bytes)
        let remote = ProcessInfo.processInfo.environment["HORIZON_TRIAL_HOST"]
        let service: URL
        if let remote {
            service = try #require(InternetDiscovery.serviceURL(for: remote))
        } else {
            service = try #require(URL(string: "http://127.0.0.1:8847/v1"))
        }
        let endpoint = try #require(
            URL(string: remote.map { "wss://" + $0 + "/bridge" } ?? "ws://127.0.0.1:8847/bridge"))
        let a = try DeviceIdentity.temporary()
        let b = try DeviceIdentity.temporary()
        // Exercise the same pair and rotating room, as happens when a desktop
        // request meets a locked Mac, then Monitor, then a fresh desktop request.
        // Only the host's monitor-only admission is simulated. No real login.
        let secret = PairSecret()
        let fixture = try PairSecret.decode(secret.data(peer: b.fingerprint, record: nil), host: true).1
        let phrase = UUID().uuidString
        let display = UUID()
        #if os(macOS)
            if remote == nil {
                // Keep an idle listener through an entire ping cycle, then leave
                // while no viewer is connecting. A dead socket must fail the test.
                let waitURL = endpoint.deletingLastPathComponent().appendingPathComponent("wait")
                let room = MeetingKey(pair: secret, time: UInt64(Date().timeIntervalSince1970)).room
                let parked = Task {
                    do { try await InternetDiscovery.listen(room: room, service: waitURL, signer: signer) } catch {
                        return Task.isCancelled
                    }
                    return false
                }
                // The HTTP response must stay live through two quiet beats,
                // then release the request on cancellation without a viewer.
                let idleStream = Task {
                    do {
                        try await InternetDiscovery.streamHints(
                            room: Data(repeating: 0x42, count: 32), service: waitURL, signer: signer)
                    } catch { return Task.isCancelled }
                    return false
                }
                let idleHold = Task {
                    do {
                        try await InternetDiscovery.streamHints(
                            room: Data(repeating: 0x43, count: 32), service: waitURL, signer: signer, mode: .held)
                    } catch { return Task.isCancelled }
                    return false
                }
                let short = Task {
                    do {
                        try await InternetDiscovery.streamHints(
                            room: Data(repeating: 0x44, count: 32), service: waitURL, signer: signer, mode: .short)
                    } catch { return Task.isCancelled }
                    return false
                }
                defer { parked.cancel(); idleStream.cancel(); idleHold.cancel(); short.cancel() }
                try await Task.sleep(for: .seconds(11))
                let started = ContinuousClock.now
                parked.cancel()
                idleStream.cancel()
                idleHold.cancel()
                short.cancel()
                let cancelled = await parked.value
                let streamCancelled = await idleStream.value
                let holdCancelled = await idleHold.value
                let shortCancelled = await short.value
                try #require(cancelled && streamCancelled && holdCancelled && shortCancelled)
                #expect(started.duration(to: .now) < .seconds(3))
            }
        #endif
        if remote != nil {
            // Let a real offer expire before the host starts listening. Only a
            // clean, unanswered invitation can be renewed. The following loop
            // uses the same pair and a new offer to open each connection.
            let start = UInt64(Date().timeIntervalSince1970)
            let key = MeetingKey(pair: secret, time: start)
            let missed = FallbackOffer(
                room: key.room, offer: key.fallbackRequest(at: start), service: endpoint, host: false,
                credential: secret.key, fixture: true, signingKey: nil)
            let observed = Mutex<FallbackBridge.End?>(nil)
            let first = try FallbackBridge(
                usage: .init(initialState: nil), offer: missed, identity: b, peer: a.fingerprint,
                queue: DispatchQueue(label: "Horizon.test.absent"),
                opened: { _ in Issue.record("Unexpected host") },
                accept: { connection, _ in connection.cancel(); Issue.record("Unexpected transport") },
                failure: { end in observed.withLock { $0 = end } })
            first.start()
            // A second viewer cannot displace the first. Exercise a real
            // pre-join rejection while the original invitation is pending.
            var offered: Data?
            for _ in 0..<10 {
                try await Task.sleep(for: .milliseconds(350))
                offered = try await InternetDiscovery.send(key, role: 6, service: service)
                if offered != nil { break }
            }
            try #require(offered == missed.offer)
            let conflict = Mutex<FallbackBridge.End?>(nil)
            let second = try FallbackBridge(
                usage: .init(initialState: nil), offer: missed, identity: b, peer: a.fingerprint,
                queue: DispatchQueue(label: "Horizon.test.occupied"),
                opened: { _ in Issue.record("Unexpected host") },
                accept: { connection, _ in connection.cancel(); Issue.record("Unexpected transport") },
                failure: { end in conflict.withLock { $0 = end } })
            second.start()
            for _ in 0..<80 where conflict.withLock({ $0 == nil }) {
                try await Task.sleep(for: .milliseconds(100))
            }
            withExtendedLifetime(second) {}
            let refusal = try #require(conflict.withLock { $0 })
            #expect(refusal == .occupied)
            #expect(observed.withLock { $0 } == nil)
            for _ in 0..<280 where observed.withLock({ $0 == nil }) {
                try await Task.sleep(for: .milliseconds(100))
            }
            withExtendedLifetime(first) {}
            let end = try #require(observed.withLock { $0 })
            try #require(end == .unanswered)
        }
        var sessions = [(false, true), (true, true), (false, false)]
        // Older servers support only the socket. Opt in when validating a
        // new deployment with all four HTTP modes. These offers are random
        // even on a real host, unlike the local idle-cancellation fixtures.
        let checkHTTP = remote == nil || ProcessInfo.processInfo.environment["HORIZON_TRIAL_WAITS"] == "1"
        if checkHTTP { sessions.append(contentsOf: [(true, true), (true, true)]) }
        for (index, (status, restricted)) in sessions.enumerated() {
            let time = UInt64(Date().timeIntervalSince1970)
            let key = MeetingKey(pair: secret, time: time)
            let record = key.fallbackRequest(at: time)
            func ticket(_ host: Bool) -> FallbackOffer {
                FallbackOffer(
                    room: key.room, offer: record, service: endpoint, host: host, credential: secret.key,
                    fixture: true, signingKey: host ? signer : nil)
            }
            let standby = try RemoteStandby(
                publicKey: TestSigner.publicKey(phrase), peer: b.fingerprint, pairing: fixture, display: display,
                hours: nil, automatic: true)
            #if os(macOS)
                let waitURL = endpoint.deletingLastPathComponent().appendingPathComponent("wait")
                let hint = Task {
                    if checkHTTP && (status || !restricted) {
                        return try await InternetDiscovery.streamHints(
                            room: key.room, service: waitURL, signer: signer,
                            mode: index == 4 ? .buffered : index == 3 ? .short : restricted ? .stream : .held)
                    }
                    try await InternetDiscovery.listen(room: key.room, service: waitURL, signer: signer)
                }
                defer { hint.cancel() }
                try await Task.sleep(for: .milliseconds(200))
            #endif
            let viewer = try PrivateSession(
                identity: b, peer: a.fingerprint, address: "127.0.0.1", host: false, secret: secret,
                macInitiates: true, fallback: ticket(false), statusOnly: status)
            defer { viewer.stop() }
            var pending: Data?
            for _ in 0..<12 {
                try await Task.sleep(for: .milliseconds(240))
                pending = try await InternetDiscovery.send(key, role: 6, service: service)
                if pending != nil || viewer.phase.ended { break }
            }
            try #require(pending == record, "Viewer \(viewer.phase)")
            #if os(macOS)
                try await hint.value
            #endif
            try key.verifyFallback(record, now: UInt64(Date().timeIntervalSince1970))
            let host = try PrivateSession(
                identity: a, peer: b.fingerprint, address: "127.0.0.1", host: true, secret: secret,
                macInitiates: true, standby: standby, fallback: ticket(true), monitorOnlyHost: restricted)
            defer { host.stop() }
            for _ in 0..<180 where host.phase != .approval && !host.phase.ended && !viewer.phase.ended {
                try await Task.sleep(for: .milliseconds(50))
            }
            try #require(host.phase == .approval, "Host \(host.phase) viewer \(viewer.phase)")
            host.approve()
            if restricted && !status {
                for _ in 0..<160 where !viewer.phase.ended { try await Task.sleep(for: .milliseconds(50)) }
                try #require(viewer.canSwitchToMonitor && viewer.phase.ended)
                #expect(viewer.frames == 0 && !viewer.controlEnabled && viewer.snapshot == nil)
                #expect(viewer.unlockAttempts == 0 && !viewer.interrupted)
                // The new viewer normally spends at least two seconds on
                // local discovery before an encrypted fallback is opened.
                try await Task.sleep(for: .seconds(2))
                continue
            }
            for _ in 0..<160 where viewer.unlockAttempts == 0 && !viewer.phase.ended {
                try await Task.sleep(for: .milliseconds(50))
            }
            try #require(viewer.unlockAttempts == 3 && viewer.frames == 0 && !viewer.controlEnabled)
            #expect(host.usingFallback && viewer.usingFallback)
            #expect(host.fallbackUsage?.packets ?? 0 > 0)
            #expect(viewer.fallbackUsage?.transferred ?? 0 > 0)
            var summary = ServerVitals()
            summary.cpu = 43
            HealthSharing.publish(summary)
            HealthSharing.allowMonitoring(standby.id, enabled: true)
            defer {
                HealthSharing.allow(standby.id, enabled: false)
                HealthSharing.publish(nil)
            }
            try viewer.answerFixture(phrase)
            if status {
                for _ in 0..<160 where viewer.reading?.live != true && !viewer.phase.ended {
                    try await Task.sleep(for: .milliseconds(50))
                }
                #expect(viewer.reading?.live == true && viewer.snapshot == summary)
                #expect(viewer.frames == 0 && !viewer.controlEnabled && host.checkingStatus)
            } else {
                for _ in 0..<200 where viewer.frames < 6 && !viewer.phase.ended {
                    try await Task.sleep(for: .milliseconds(50))
                }
                #expect(viewer.frames >= 6, "Host \(host.phase) viewer \(viewer.phase)")
                #expect(host.statistics.targetFPS == FallbackUsage.fps)
                #expect((host.statistics.targetMbps ?? 0) > 0 && (host.statistics.targetMbps ?? 0) <= 5)
            }
            viewer.stop()
            for _ in 0..<80 where !host.phase.ended { try await Task.sleep(for: .milliseconds(50)) }
            #expect(host.phase.ended)
            #expect(!host.interrupted, "A deliberate stop over the fallback must not trigger reconnect.")
            if status { try await Task.sleep(for: .seconds(2)) }
        }
    }
}

@Test func fallbackChunkFitsWithLaneByte() {
    #expect(FallbackBridge.payloadLimit > 0)
    #expect(FallbackBridge.payloadLimit + MemoryLayout<UInt8>.size < 1 << 16)
}

@Test func powerConfirmationIsBoundToOneRequest() throws {
    let grant = UUID()
    let key = P256.Signing.PrivateKey()
    let publicKey = key.publicKey.x963Representation
    let ticket = PowerTicket(grant: grant)
    let proof = try key.signature(for: PowerAction.lock.challenge(ticket.nonce)).rawRepresentation
    let other = P256.Signing.PrivateKey().publicKey.x963Representation
    var pending: PowerTicket? = ticket
    #expect(PowerTicket.consume(&pending, grant: grant, action: .lock, proof: proof, publicKey: publicKey))
    #expect(!PowerTicket.consume(&pending, grant: grant, action: .lock, proof: proof, publicKey: publicKey))
    for (action, id, signer, when) in [
        (PowerAction.restart, grant, publicKey, ContinuousClock.now),
        (.sleep, grant, publicKey, .now), (.lock, UUID(), publicKey, .now),
        (.lock, grant, other, .now), (.lock, grant, publicKey, ticket.expires),
    ] {
        pending = ticket
        #expect(
            !PowerTicket.consume(&pending, grant: id, action: action, proof: proof, publicKey: signer, now: when))
        #expect(pending == nil)
    }
    #expect(!DeskPage(powerNonce: Data([1])).valid)
}

@Test func pendingDirectStreamsCannotClaimControlAfterHandoff() {
    var pending = PendingDirectStreams()
    let streams = (0..<4).map { _ in NWConnection(host: "127.0.0.1", port: 10001, using: .tcp) }
    for stream in streams.prefix(3) {
        let inserted = pending.insert(stream)
        #expect(inserted)
    }
    let overflow = pending.insert(streams[3])
    let first = pending.take(streams[0])
    let duplicate = pending.take(streams[0])
    let next = pending.insert(streams[3])
    #expect(!overflow && first && !duplicate && next)
    pending.discard()
    pending.discard()
    for stream in streams {
        #expect(!pending.contains(stream))
        let lateMarker = pending.take(stream)
        #expect(!lateMarker)
    }
}

@Test func earlierRoutingFailureCannotMaskARejectedSecondOffer() async {
    for refusal in [DirectError.invalid, .unverified, .capacity, .busy, .unavailable] {
        for first in [DirectError.oneWay, .blocked] {
            do {
                let _: Int = try await InternetDiscovery.tryRoutes(
                    progress: { _ in }, pause: { _ in },
                    resolve: { attempt, _ in
                        if attempt == .initial { throw first }
                        throw refusal
                    })
                Issue.record("A refused route must not succeed")
            } catch let issue as DirectError {
                #expect(issue == refusal)
                #expect(!issue.permitsFallback)
                #expect(DiscoveryStep.failure(issue, previous: first) == .linkFailed(refusal.message))
            } catch { Issue.record("Unexpected failure") }
        }
    }
}

@Test func onlyRoutingFailuresOfferEncryptedFallback() {
    for error in [DirectError.invalid, .unverified, .capacity, .busy, .unavailable] {
        #expect(!error.permitsFallback)
    }
    for error in [DirectError.blocked, .oneWay, .mappingUnavailable, .incompatible, .timeout, .network] {
        #expect(error.permitsFallback)
    }
}
