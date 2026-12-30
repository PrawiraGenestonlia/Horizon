import Foundation
import Network
import Testing

@testable import HorizonKit

@Test func trustedDiscoveryHosts() {
    for name in ["horizon.x-dream.tech", "test.example." + "workers.dev"] {
        #expect(InternetDiscovery.serviceURL(for: name)?.absoluteString == "https://\(name)/v1")
    }
    let rejected: [String?] = [
        nil, "", "horizon.x-dream.tech:443", "https://horizon.x-dream.tech", "x-dream.tech",
        "other.x-dream.tech", "horizon.x-dream.tech/", "horizon.x-dream.tech.invalid",
        "admin@horizon.x-dream.tech", "horizon.x-dream.tech?foo", "bad..workers.dev",
        "-bad.example." + "workers.dev", String(repeating: "a", count: 64) + ".example." + "workers.dev",
    ]
    for name in rejected {
        #expect(InternetDiscovery.serviceURL(for: name) == nil)
    }
}

// Only runs when explicitly supplied with the configured setup hostname.
// Never access a saved key, advertise a real device or open a peer session.
@Test(.enabled(if: ProcessInfo.processInfo.environment["HORIZON_TRIAL_HOST"] != nil))
func publicSetupTrial() async throws {
    let host = try #require(ProcessInfo.processInfo.environment["HORIZON_TRIAL_HOST"])
    let url = try #require(InternetDiscovery.serviceURL(for: host))
    // During a hostname transition an older Mac and a new phone must still
    // exchange the same short-lived offer without a redirect or re-pairing.
    let peerHost = ProcessInfo.processInfo.environment["HORIZON_TRIAL_PEER_HOST"] ?? host
    let peerURL = try #require(InternetDiscovery.serviceURL(for: peerHost))
    let now = UInt64(Date().timeIntervalSince1970)
    let room = MeetingKey(pair: PairSecret(), time: now)
    let viewer = room.offer(DirectAddress(ip: 0x0808_0808, port: 41743), at: now)
    let answer = room.offer(DirectAddress(ip: 0x0101_0101, port: 41423), at: now, answering: Data(viewer[14..<30]))
    let first = try await InternetDiscovery.send(room, role: 1, record: viewer, service: url)
    try #require(first == nil)
    let request = try await InternetDiscovery.send(room, role: 0, service: peerURL)
    try #require(request == viewer)
    _ = try await InternetDiscovery.send(room, role: 2, record: answer, service: peerURL)
    let response = try await InternetDiscovery.send(room, role: 1, record: viewer, service: url)
    try #require(response == answer)
    print("Setup exchange succeeded")
    let probe = try DirectProbe()
    let reflected = try await probe.reflected()
    #expect(reflected.isPublic)
    let alternate = try DirectProbe(alternate: true)
    if case .hostPort(_, let service) = alternate.server {
        #expect(service.rawValue == 443)
    } else {
        Issue.record("Unexpected alternate discovery endpoint")
    }
    let other = try await alternate.reflected()
    #expect(other.isPublic)
}

// Run separately from ordinary health checks. Synthetic offers only.
// The phone makes exactly one request. The host replies after seeing it.
@Test(.enabled(if: ProcessInfo.processInfo.environment["HORIZON_TRIAL_HOST"] != nil))
func publicSingleRequestTrial() async throws {
    let host = try #require(ProcessInfo.processInfo.environment["HORIZON_TRIAL_HOST"])
    let url = try #require(InternetDiscovery.serviceURL(for: host))
    let now = UInt64(Date().timeIntervalSince1970)
    let room = MeetingKey(pair: PairSecret(), time: now)
    let viewer = room.offer(DirectAddress(ip: 0x0808_0808, port: 41743), at: now)
    let answer = room.offer(DirectAddress(ip: 0x0101_0101, port: 41423), at: now, answering: Data(viewer[14..<30]))
    async let response = InternetDiscovery.send(room, role: 1, record: viewer, service: url)
    try await Task.sleep(for: .milliseconds(400))
    let seen = try await InternetDiscovery.send(room, role: 0, service: url)
    try #require(seen == viewer)
    _ = try await InternetDiscovery.send(room, role: 2, record: answer, service: url)
    let firstReply = try await response
    #expect(firstReply == answer)
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["HORIZON_TRIAL_HOST"] != nil))
func publicDualStackTrial() async throws {
    let host = try #require(ProcessInfo.processInfo.environment["HORIZON_TRIAL_HOST"])
    let url = try #require(InternetDiscovery.serviceURL(for: host))
    let now = UInt64(Date().timeIntervalSince1970)
    let v4 = DirectAddress(ip: 0x0101_0101, port: 54004)
    let v6 = NativeAddress(ip: try #require(IPv6Address("2606:4700:4700::1111")), port: 54006)
    for selected in [Candidates(v4: v4), Candidates(v6: v6)] {
        let room = MeetingKey(pair: PairSecret(), time: now)
        let viewer = room.offer(Candidates(v4: v4, v6: v6), at: now, checkOnly: true)
        let first = try await InternetDiscovery.send(room, role: 1, record: viewer, service: url)
        try #require(first == nil)
        let request = try await InternetDiscovery.send(room, role: 3, service: url)
        let record = try #require(request)
        let verified = try room.verifyCandidates(record, now: now, checkOnly: true)
        #expect(verified == Candidates(v4: v4, v6: v6))
        let nonce = Data(viewer[14..<30])
        let answer = room.offer(selected, at: now, answering: nonce)
        _ = try await InternetDiscovery.send(room, role: 2, record: answer, service: url)
        let reply = try await InternetDiscovery.send(room, role: 1, record: viewer, service: url)
        let response = try #require(reply)
        #expect(try room.verifyCandidates(response, now: now, answering: nonce) == selected)
        let pending = try await InternetDiscovery.send(room, role: 3, service: url)
        #expect(pending == nil)
    }
}
