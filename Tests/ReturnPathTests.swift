import Foundation
import Network
import Testing

@testable import HorizonKit

/// Pure packet delivery simulation. Addresses are never contacted.
private struct ProbePair {
    let host: ProbeCredentials
    let phone: ProbeCredentials
    let macAddress = NWEndpoint.hostPort(host: "8.8.4.4", port: 40968)
    let listedPhone = NWEndpoint.hostPort(host: "1.1.1.1", port: 45500)
    let observedPhone = NWEndpoint.hostPort(host: "1.0.0.1", port: 45003)
    let server = NWEndpoint.hostPort(host: "8.8.8.8", port: 3478)
    let local = NWEndpoint.hostPort(host: "10.0.0.10", port: 40968)

    init() {
        let key = MeetingKey(pair: PairSecret(), time: 1000)
        let viewer = key.offer(DirectAddress(ip: 0x0101_0101, port: 45500), at: 1000)
        let answer = key.offer(
            DirectAddress(ip: 0x0808_0404, port: 40968), at: 1000, answering: Data(viewer[14..<30]))
        host = ProbeCredentials(key: key, host: true, viewer: viewer, answer: answer)
        phone = ProbeCredentials(key: key, host: false, viewer: viewer, answer: answer)
    }

    func waiting() -> ReturnPathCheck {
        ReturnPathCheck(offered: listedPhone, local: local, server: server, credentials: host)
    }
    func connecting() -> ReturnPathCheck {
        ReturnPathCheck(offered: macAddress, local: local, server: server, credentials: phone)
    }
}

@Test func returnPathRequiresFreshEchoAfterCarrierRemap() throws {
    let fixture = ProbePair()
    var mac = fixture.waiting()
    var phone = fixture.connecting()
    #expect(mac.failure == .blocked)
    let advertised = mac.nextTransmission()
    #expect(phone.receive(advertised.data, from: fixture.macAddress) == nil)
    let first = phone.nextTransmission().data
    // Even a valid echo of the challenge sent to the original IP cannot
    // open a session on a new candidate.
    #expect(mac.receive(first, from: fixture.observedPhone) == nil)
    #expect(mac.failure == .oneWay)
    let dropped = mac.nextTransmission()
    #expect(DirectPath.same(dropped.endpoint, fixture.observedPhone))
    #expect(dropped.data.count == first.count)
    #expect(dropped.data.prefix(16) != advertised.data.prefix(16))
    #expect(DirectPath.same(mac.nextTransmission().endpoint, fixture.listedPhone))
    #expect(mac.receive(first, from: fixture.observedPhone) == nil)
    let retry = mac.nextTransmission()
    #expect(DirectPath.same(retry.endpoint, fixture.observedPhone))
    let received = phone.receive(retry.data, from: fixture.macAddress)
    let reply = try #require(received)
    #expect(mac.receive(reply, from: fixture.listedPhone) == nil)
    #expect(mac.receive(reply, from: fixture.observedPhone) != nil)
    #expect(DirectPath.same(mac.destination, fixture.observedPhone))
}

@Test func returnPathRejectsUnverifiedAndNonPublicAddresses() {
    let fixture = ProbePair()
    var mac = fixture.waiting()
    let packet = fixture.connecting().outbound
    var edited = packet
    edited[0] ^= 1
    for bytes in [
        edited, Data(), Data(packet.prefix(63)), packet + Data([0]), mac.outbound,
        ProbePair().connecting().outbound,
    ] {
        #expect(mac.receive(bytes, from: fixture.observedPhone) == nil)
        #expect(mac.failure == .blocked)
    }
    for source: NWEndpoint in [
        fixture.server, fixture.local, .hostPort(host: "192.168.1.4", port: 45100),
        .hostPort(host: "1.0.0.1", port: 443), .hostPort(host: "127.0.0.1", port: 49000),
        .hostPort(host: "100.64.0.3", port: 44000), .hostPort(host: "169.254.2.1", port: 43000),
        .hostPort(host: "2606:4700:4700::1111", port: 50235),
    ] {
        #expect(mac.receive(packet, from: source) == nil)
        #expect(mac.failure == .blocked)
        #expect(DirectPath.same(mac.destination, fixture.listedPhone))
    }
}

@Test func returnPathLegacyAndMixedVersionsKeepOriginalScope() {
    let fixture = ProbePair()
    var mac = fixture.waiting()
    #expect(mac.receive(fixture.phone.legacySend, from: fixture.observedPhone) == nil)
    #expect(mac.receive(fixture.phone.legacySend, from: fixture.listedPhone) == fixture.host.legacySend)
    #expect(mac.receive(fixture.connecting().outbound, from: fixture.listedPhone) == nil)
    #expect(mac.receive(fixture.phone.legacySend, from: fixture.listedPhone) == nil)
    #expect(DiscoveryStep.retryingLink.foundMac)
    #expect(DiscoveryStep.retryingLink.timeoutMessage == DiscoveryStep.replied.timeoutMessage)
    #expect(DirectError.oneWay.message != DirectError.blocked.message)
    #expect(
        InternetDiscovery.hostExplanation(DirectError.blocked)
            != InternetDiscovery.hostExplanation(DirectError.oneWay))
}

@Test func returnPathReusesExactPortEvenAfterRemapping() async throws {
    let fixture = ProbePair()
    let mac = try DirectProbe(loopback: ())
    let phone = try DirectProbe(loopback: ())
    let oldPhone = try DirectProbe(loopback: ())
    let local = mac.local
    let previous = oldPhone.local
    let actual = phone.local
    async let onMac = mac.checkLoopback(previous, credentials: fixture.host)
    try await Task.sleep(for: .milliseconds(400))
    let onPhone = try await phone.checkLoopback(local, credentials: fixture.phone)
    let confirmed = try await onMac
    #expect(DirectPath.same(onPhone, local))
    #expect(DirectPath.same(confirmed, actual))
    #expect(!DirectPath.same(confirmed, previous))
}

@Test func rejectedRepliesAreDistinctFromSilenceAndReturnFailure() throws {
    let fixture = ProbePair()
    var mac = fixture.waiting()
    var invalid = fixture.connecting().outbound
    invalid[20] ^= 1
    for origin in [fixture.server, fixture.observedPhone] {
        #expect(mac.receive(invalid, from: origin) == nil)
        #expect(mac.failure == .blocked)
    }
    #expect(mac.receive(Data([0]), from: fixture.listedPhone) == nil)
    #expect(mac.failure == .blocked)
    #expect(mac.receive(invalid, from: fixture.listedPhone) == nil)
    #expect(mac.failure == .unverified)
    #expect(DirectPath.same(mac.destination, fixture.listedPhone))
    var phone = fixture.connecting()
    #expect(mac.receive(phone.outbound, from: fixture.listedPhone) == nil)
    #expect(mac.receive(invalid, from: fixture.listedPhone) == nil)
    #expect(mac.failure == .oneWay)
    let result = phone.receive(mac.nextTransmission().data, from: fixture.macAddress)
    let reply = try #require(result)
    #expect(mac.receive(reply, from: fixture.listedPhone) != nil)
}

@Test func discoveryRemembersAMatchedMacAfterFailedRetries() {
    let issues: [DirectError] = [.blocked, .unverified, .oneWay]
    #expect(Set(issues.map(\.message)).count == issues.count)
    #expect(Set(issues.map { InternetDiscovery.hostExplanation($0) }).count == issues.count)
    for first in issues {
        for last: Error in [
            DirectError.timeout, DirectError.network, DirectError.mappingUnavailable,
            URLError(.timedOut),
        ] as [Error] {
            let progress = DiscoveryStep.failure(last, previous: first)
            #expect(progress.foundMac)
            #expect(progress.failure == first.message)
            #expect(progress.timeoutMessage == first.message)
        }
        #expect(DiscoveryStep.failure(first, previous: nil).foundMac)
    }
    #expect(DirectError.blocked.afterRetry(previous: .oneWay) == .oneWay)
    #expect(DirectError.unverified.afterRetry(previous: .blocked) == .unverified)
    #expect(DirectError.invalid.afterRetry(previous: .blocked) == .invalid)
    #expect(DirectError.capacity.afterRetry(previous: .blocked) == .capacity)
    #expect(DiscoveryStep.failure(DirectError.capacity, previous: .blocked).foundMac)
    #expect(!DiscoveryStep.failure(DirectError.timeout, previous: nil).foundMac)
}

@Test func discoveryRefreshesWhenAUsableRouteChanges() {
    let wifi = DiscoveryNetwork(interfaces: [2], ipv4: true, ipv6: true)
    let cell = DiscoveryNetwork(interfaces: [7], ipv4: true, ipv6: true)
    let v6 = DiscoveryNetwork(interfaces: [7], ipv4: false, ipv6: true)
    var watch = DiscoveryNetwork.Watch()
    let inputs: [DiscoveryNetwork?] = [wifi, wifi, cell, cell, v6, nil, nil, v6, wifi]
    let changes = inputs.map { watch.changed(to: $0) }
    #expect(changes == [false, false, true, false, true, false, false, true, true])
    var offline = DiscoveryNetwork.Watch()
    let restored = [nil, cell].map { offline.changed(to: $0) }
    #expect(restored == [false, true])
}
