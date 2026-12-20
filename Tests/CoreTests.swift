import AVFoundation
import CryptoKit
import Foundation
import Network
import Testing
import os

@testable import HorizonKit

@Test func framing() throws {
    let p = Packet(
        id: 42, stamp: 123, key: true, sps: Data([1]), pps: Data([2]), video: Data(repeating: 3, count: 9),
        audio: Tone.samples(42))
    let data = try p.framed()
    #expect(Int(try data.read(0) as UInt32) == data.count - 4)
    let q = try Packet.parse(data.dropFirst(4))
    #expect(q.id == p.id && q.stamp == p.stamp && q.key)
    #expect(q.sps == p.sps && q.pps == p.pps && q.video == p.video && q.audio == p.audio)
    #expect(Tone.rms(q.audio) > 0)
    for index in [4, 6, 7, 24, 26, 28, 30, 32] {
        var broken = data
        broken[index] = 255
        #expect(throws: Failure.self) { try Packet.parse(broken.dropFirst(4)) }
    }
    #expect(throws: Failure.self) { try Packet.parse(data.dropFirst(5)) }
    #expect(throws: Failure.self) { try Packet.validate(4_194_305) }
    #expect(throws: Failure.self) { try Packet.validate(-1) }
}

@Test(arguments: [
    CGSize(width: 390, height: 700), CGSize(width: 700, height: 390),
    CGSize(width: 1024, height: 768), CGSize(width: 390, height: 288),
])
func coordinates(size: CGSize) throws {
    let center = CGPoint(x: size.width / 2, y: size.height / 2)
    let v = Viewport(size: size)
    let middle = try #require(v.pixel(center))
    #expect(abs(middle.x - 960) < 0.01 && abs(middle.y - 540) < 0.01)
    #expect(v.pixel(.zero) == nil)
    let z = Viewport(size: size, zoom: 3, pan: CGSize(width: -60, height: 24))
    let pixel = try #require(z.pixel(center))
    #expect(pixel.x > 960)
    let end = try #require(z.pixel(CGPoint(x: -3000, y: 5000), dragging: true))
    #expect(end == CGPoint(x: 0, y: 1079))
    #expect(z.pixel(CGPoint(x: -1, y: 30)) == nil)
}

@Test func addressLimits() throws {
    for ip in ["0.0.0.0", "8.8.8.8", "169.254.0.2", "example.org", "172.32.0.1", "::1"] {
        #expect(throws: Failure.self) { try privateIP(ip) }
    }
    for ip in ["10.0.0.2", "192.168.1.2", "172.31.0.1", "100.64.1.7", "127.0.0.1"] { _ = try privateIP(ip) }
}

private func waitFor(_ predicate: () -> Bool) async throws {
    for _ in 0..<100 {
        if predicate() { return }
        try await Task.sleep(for: .milliseconds(50))
    }
}

@Test func mutualTLS() async throws {
    let a = try DeviceIdentity.temporary()
    let b = try DeviceIdentity.temporary()
    let stranger = try DeviceIdentity.temporary()
    #expect(a.fingerprint != b.fingerprint)
    for attempt in 0...9 {
        let reverse = attempt >= 5
        let scenario = attempt % 5
        let phrase = PairSecret()
        let port = UInt16.random(in: 50000...61000)
        func start(_ host: Bool) throws -> PrivateSession {
            try PrivateSession(
                identity: host ? a : (scenario == 1 ? stranger : b),
                peer: host ? b.fingerprint : (scenario == 2 ? stranger.fingerprint : a.fingerprint),
                address: "127.0.0.1", host: host, secret: !host && scenario == 4 ? PairSecret() : phrase,
                port: port, macInitiates: reverse, deviceType: "iPhone")
        }
        let first = try start(!reverse)
        defer { first.stop() }
        try await Task.sleep(for: .milliseconds(250))
        let second = try start(reverse)
        defer { second.stop() }
        let host = reverse ? second : first
        let client = reverse ? first : second
        try await waitFor { host.phase == .approval || host.phase.ended || client.phase.ended }
        #expect(host.frames == 0 && client.frames == 0)
        if scenario == 1 || scenario == 2 || scenario == 4 {
            #expect(host.phase != .approval && (client.phase.ended || host.phase.ended))
            continue
        }
        try #require(host.phase == .approval, "host \(host.phase) client \(client.phase)")
        #expect(!host.canChooseDisplay)
        #expect(host.confirmationCode?.count == 6)
        #expect(host.confirmationCode == client.confirmationCode)
        host.approve()
        try await waitFor { client.frames >= 12 || client.phase.ended || host.phase.ended }
        try #require(client.frames >= 12 && client.level > 0, "host \(host.phase) client \(client.phase)")
        #expect(!host.canChooseDisplay && !client.canChooseDisplay && !client.showingDisplay)
        #expect(throws: Failure.self) {
            try PrivateSession(
                identity: a, peer: stranger.fingerprint, address: "127.0.0.1", host: true, secret: phrase,
                port: port - 1)
        }
        host.allowControl(true, forDisplay: true)
        client.input(.pointer(.down, 14, 20))
        try await Task.sleep(for: .milliseconds(60))
        #expect(!host.controlEnabled)
        #expect(host.inputCount == 0)
        host.allowControl(true)
        try await waitFor { client.controlEnabled }
        try #require(client.controlEnabled)
        let sample: [RemoteInput] = [
            .pointer(.move, 28, 16), .pointer(.down, 28, 16), .pointer(.up, 28, 16), .key(0, true, 1),
            .key(0, false, 0), .text("测试"), .release,
        ]
        for action in sample { client.input(action) }
        try await waitFor { host.inputCount == sample.count }
        #expect(host.inputCount == sample.count)
        host.allowControl(false)
        try await waitFor { !client.controlEnabled }
        client.input(.key(4, true, 0))
        let audio = OSAllocatedUnfairLock(initialState: [Data?]())
        host.receiveVoice { block in audio.withLock { $0.append(block) } }
        try await waitFor { client.voiceEnabled }
        client.sendVoice(Tone.samples(10))
        client.sendVoice(nil)
        try await waitFor { audio.withLock { $0.count == 2 } }
        #expect(audio.withLock { $0 } == [Tone.samples(10), nil])
        host.receiveVoice(nil)
        try await waitFor { !client.voiceEnabled }
        client.sendVoice(Tone.samples(11))
        try await Task.sleep(for: .milliseconds(80))
        #expect(audio.withLock { $0.count } == 3)
        #expect(host.inputCount == sample.count)
        if scenario == 0 {
            try await waitFor { host.statistics.megabits != nil }
            let report = host.statistics
            #expect(report.device == "iPhone")
            #expect((report.megabits ?? 0) > 0 && (report.frameDelay ?? 0) > 0)
            #expect(!host.returning.fastConnect)
            #expect(throws: Failure.self) { try host.saveViewer(ViewerSettings(), updating: false) }
        }
        if scenario == 3 {
            // Exercise revocation without touching a real Keychain record.
            NotificationCenter.default.post(name: PairSecret.revocation(host: true), object: nil)
        } else if scenario == 1 {
            client.stop()
            client.detach()
            try await waitFor { host.phase.ended }
            #expect(!host.interrupted)
        } else {
            host.detach()
        }
        try await waitFor { client.phase.ended }
        #expect(client.phase.ended)
        let delivered = client.frames
        try await Task.sleep(for: .milliseconds(100))
        #expect(client.frames == delivered)
    }
    // Exercise the complete standby challenge on loopback, including
    // the two-channel handoff after the correct passphrase.
    do {
        let secret = PairSecret()
        let simulated = try PairSecret.decode(secret.data(peer: b.fingerprint, record: nil), host: true).1
        let phrase = UUID().uuidString
        let standby = try RemoteStandby(
            passphrase: phrase, peer: b.fingerprint, pairing: simulated,
            display: UUID(), hours: nil, automatic: true)
        #expect(standby.whileOpen)
        let port = UInt16.random(in: 51000...60999)
        let viewer = try PrivateSession(
            identity: b, peer: a.fingerprint, address: "127.0.0.1", host: false,
            secret: secret, port: port, macInitiates: true)
        defer { viewer.stop() }
        try await Task.sleep(for: .milliseconds(250))
        let host = try PrivateSession(
            identity: a, peer: b.fingerprint, address: "127.0.0.1", host: true,
            secret: secret, port: port, macInitiates: true, standby: standby)
        defer { host.stop() }
        try await waitFor { host.phase == .approval || host.phase.ended }
        try #require(host.phase == .approval)
        host.approve()
        try await waitFor { viewer.passphraseAttempts == 3 || viewer.phase.ended }
        try #require(viewer.passphraseAttempts == 3, "host \(host.phase) viewer \(viewer.phase)")
        host.allowControl(true)
        viewer.submitPassphrase("wrong passphrase")
        try await waitFor { viewer.passphraseAttempts == 2 || viewer.phase.ended }
        try #require(viewer.passphraseAttempts == 2)
        #expect(!host.controlEnabled && !viewer.controlEnabled && !viewer.soundEnabled && !viewer.voiceEnabled)
        #expect(host.frames == 0 && viewer.frames == 0 && host.phase == .requesting)
        viewer.submitPassphrase(phrase)
        try await waitFor { viewer.frames >= 8 || viewer.phase.ended }
        #expect(viewer.frames >= 8 && host.phase == .active && viewer.passphraseAttempts == 0)
        let originalExpiry = standby.expires
        #expect(!viewer.autoStandbyReported)
        host.reportAutoStandby(true)
        try await waitFor { viewer.autoStandbyReported }
        #expect(!viewer.controlEnabled && !viewer.voiceEnabled)
        host.reportAutoStandby(false)
        try await waitFor { !viewer.autoStandbyReported }
        viewer.detach()
        viewer.detach()
        try await waitFor { viewer.phase.ended && host.phase.ended }
        #expect(host.interrupted && standby.available && standby.remaining == 2)
        let dayLater = ContinuousClock.now.advanced(by: .seconds(25 * 3600))
        let originalSearch = RecoveryPlan.deadline(remote: true)
        try #require(standby.canDiscover(until: originalSearch, now: dayLater))
        #expect(standby.connectionDeadline(until: originalSearch, now: dayLater) > dayLater)
        // Fresh transports must wait for a new proof even after successful access.
        enum Interruption { case promptCleanup, promptTimeout, leaveInStandby, cancel }
        for action in [Interruption.promptCleanup, .promptTimeout, .leaveInStandby, .cancel] {
            let nextPort = UInt16.random(in: 51000...60999)
            let nextViewer = try PrivateSession(
                identity: b, peer: a.fingerprint, address: "127.0.0.1", host: false,
                secret: secret, port: nextPort, macInitiates: true)
            defer { nextViewer.stop() }
            try await Task.sleep(for: .milliseconds(250))
            let nextHost = try PrivateSession(
                identity: a, peer: b.fingerprint, address: "127.0.0.1", host: true,
                secret: secret, port: nextPort, macInitiates: true, standby: standby)
            defer { nextHost.stop() }
            try await waitFor { nextHost.phase == .approval || nextHost.phase.ended }
            try #require(nextHost.phase == .approval)
            nextHost.approve()
            try await waitFor { nextViewer.passphraseAttempts == 2 || nextViewer.phase.ended }
            try #require(nextViewer.passphraseAttempts == 2)
            #expect(nextViewer.frames == 0 && !nextViewer.controlEnabled && !nextViewer.soundEnabled)
            #expect(standby.expires == originalExpiry)
            switch action {
            case .promptCleanup:
                nextViewer.detach()
                try await waitFor { nextHost.phase.ended }
                #expect(nextHost.interrupted && standby.remaining == 2)
            case .promptTimeout:
                nextHost.expireSetup()
                try await waitFor { nextHost.phase.ended && nextViewer.phase.ended }
                #expect(nextHost.interrupted && standby.remaining == 2)
                #expect(nextViewer.frames == 0 && nextHost.frames == 0)
            case .cancel:
                nextViewer.stop()
                nextViewer.detach()
                try await waitFor { nextHost.phase.ended }
                #expect(!nextHost.interrupted)
            case .leaveInStandby:
                nextViewer.submitPassphrase(phrase)
                try await waitFor { nextViewer.frames >= 3 || nextViewer.phase.ended }
                try #require(nextViewer.frames >= 3)
                nextViewer.suspendViewer()
                nextViewer.detach()
                try await waitFor { nextHost.phase.ended && nextViewer.phase.ended }
                #expect(nextHost.interrupted && standby.remaining == 2)
            }
        }
        standby.cancel()
        #expect(!standby.available)
    }
    // Real sessions keep exchanging encrypted heartbeats without generating
    // demo video or admitting input while the system display picker is open.
    for accept in [false, true] {
        let port = UInt16.random(in: 51000...60999)
        let pair = PairSecret()
        let viewer = try PrivateSession(
            identity: b, peer: a.fingerprint, address: "127.0.0.1", host: false, secret: pair, port: port,
            macInitiates: true, simulateDisplay: false)
        defer { viewer.stop() }
        try await Task.sleep(for: .milliseconds(250))
        let host = try PrivateSession(
            identity: a, peer: b.fingerprint, address: "127.0.0.1", host: true, secret: pair, port: port,
            macInitiates: true, simulateDisplay: false)
        defer { host.stop() }
        try await waitFor { host.phase == .approval }
        try #require(host.phase == .approval)
        host.approve()
        try await waitFor { host.phase == .active && viewer.phase == .active }
        host.allowControl(true)
        try await Task.sleep(for: .milliseconds(5200))
        #expect(host.phase == .active && viewer.phase == .active)
        #expect(host.frames == 0 && viewer.frames == 0 && !host.showingDisplay)
        #expect(!host.controlEnabled && !viewer.controlEnabled)
        #expect(!host.soundEnabled && !host.voiceEnabled)
        var settings = ViewerSettings()
        settings.fastConnect = true
        settings.remote = true
        settings.control = true
        host.offerPairing(settings)
        try await waitFor { viewer.pairing == .offer(true) }
        try #require(viewer.pairing == .offer(true) && host.pairing == .waiting)
        #expect(!viewer.controlEnabled && host.frames == 0)
        viewer.respondToPairing(accept: accept)
        if !accept {
            try await waitFor { host.pairing == .once }
            #expect(viewer.pairing == .once && host.pairing == .once)
            #expect(host.pairedKey == pair.key && viewer.pairedKey == pair.key)
            viewer.suspendViewer()
            try await waitFor { viewer.phase.ended && host.phase.ended }
            #expect(viewer.interrupted && host.interrupted)
            #expect(!host.controlEnabled && !host.voiceEnabled && !viewer.soundEnabled)
            // Exercise a fresh connection on a different port after both
            // original channels close. Only the disposable test identities
            // and test secret persist. There are no device Keychain writes.
            let otherPort = port + 1
            let player = await LiveVideo()
            let resumedViewer = try PrivateSession(
                identity: b, peer: a.fingerprint, address: "127.0.0.1", host: false, secret: pair,
                port: otherPort, macInitiates: true, liveVideo: player)
            defer { resumedViewer.stop() }
            try await Task.sleep(for: .milliseconds(250))
            let resumedHost = try PrivateSession(
                identity: a, peer: b.fingerprint, address: "127.0.0.1", host: true, secret: pair,
                port: otherPort, macInitiates: true)
            defer { resumedHost.stop() }
            try await waitFor { resumedHost.phase == .approval || resumedHost.phase.ended }
            try #require(resumedHost.phase == .approval && resumedViewer.frames == 0)
            resumedHost.approve()
            try await waitFor { resumedViewer.frames >= 8 || resumedViewer.phase.ended }
            #expect(resumedViewer.frames >= 8 && resumedHost.phase == .active)
            #expect(!resumedViewer.controlEnabled && !resumedViewer.voiceEnabled)
            // Simulate a render pause longer than the heartbeat limit. The
            // authenticated stream must survive and resume from a key frame.
            player.paused = true
            let beforePause = resumedHost.frames
            try await Task.sleep(for: .milliseconds(4500))
            #expect(resumedHost.frames > beforePause + 15)
            #expect(resumedViewer.phase == .active && resumedHost.phase == .active)
            let frozen = resumedViewer.frames
            player.paused = false
            try await waitFor { resumedViewer.frames > frozen + 8 }
            #expect(resumedViewer.frames > frozen + 8)
            await player.clear()
            resumedHost.stop()
            try await waitFor { resumedViewer.phase.ended }
            #expect(resumedViewer.phase.ended && !resumedViewer.interrupted)
            continue
        }
        try await waitFor { host.pairing == .saved && viewer.pairing == .saved }
        #expect(viewer.pairing == .saved && host.pairing == .saved)
        #expect(host.pairedKey == viewer.pairedKey && host.pairedKey != pair.key)
        #expect(!host.controlEnabled && host.frames == 0)
        host.stop()
        try await waitFor { viewer.phase.ended }
        #expect(viewer.phase.ended && !viewer.interrupted)
    }

}
extension PrivateSession.Phase {
    var ended: Bool {
        if case .ended = self { return true }
        return false
    }
}

@Test func secretRoundTrip() throws {
    let generated = PairSecret()
    let entered = try PairSecret(phrase: generated.phrase)
    #expect(entered.phrase == generated.phrase && !entered.isStored)
    #expect(throws: Failure.self) { try PairSecret(phrase: "123456") }
    #expect(throws: Failure.self) { try PairSecret(phrase: String(generated.phrase.dropLast())) }
    let device = try DeviceIdentity.temporary()
    let other = try DeviceIdentity.temporary()
    #expect(throws: Failure.self) {
        try PrivateSession(
            identity: device, peer: other.fingerprint, address: "100.127.255.254", host: true, secret: entered)
    }
}

@Test func protectedMedia() throws {
    let key = try XWingMLKEM768X25519.PrivateKey.generate()
    let info = Data("Horizon fixture".utf8)
    var sender = try HPKE.Sender(recipientKey: key.publicKey, ciphersuite: MediaProtection.suite, info: info)
    let record = try sender.seal(Tone.samples(1))
    func receiver() throws -> HPKE.Recipient {
        try HPKE.Recipient(
            privateKey: key, ciphersuite: MediaProtection.suite, info: info,
            encapsulatedKey: sender.encapsulatedKey)
    }
    var channel = try receiver()
    let clear = try channel.open(record)
    #expect(clear == Tone.samples(1))
    #expect(throws: (any Error).self) { try channel.open(record) }
    var changed = record
    changed[changed.startIndex] ^= 1
    var fresh = try receiver()
    #expect(throws: (any Error).self) { try fresh.open(changed) }
}

@Test func inputLimitsAndGeometry() {
    let map = DisplayMap(bounds: CGRect(x: -1440, y: 100, width: 1440, height: 900))
    #expect(map.point(x: 0, y: 50, dragging: false) == nil)
    #expect(map.point(x: 0, y: 540, dragging: true) == CGPoint(x: -1440, y: 550))
    #expect(map.point(x: 960, y: 540, dragging: false) == CGPoint(x: -720, y: 550))
    #expect(!RemoteInput.pointer(.down, 1920, 300).valid)
    #expect(!RemoteInput.scroll(Int.min, 0).valid)
    #expect(!RemoteInput.key(666, true, 0).valid)
    #expect(!RemoteInput.text(String(repeating: "x", count: 257)).valid)
}

@Test func controlRecords() throws {
    let forward = SymmetricKey(size: .bits256)
    let back = SymmetricKey(size: .bits256)
    func channel(_ host: Bool) throws -> ControlChannel {
        try ControlChannel(host: host) { data, _ in
            String(decoding: data, as: UTF8.self).hasSuffix("host") ? forward : back
        }
    }
    var a = try channel(true)
    var b = try channel(false)
    let record = try a.seal(.heartbeat()).dropFirst(2)
    guard case .heartbeat = try b.open(record) else {
        Issue.record("Unexpected record")
        return
    }
    #expect(throws: (any Error).self) { try b.open(record) }
    #expect(throws: (any Error).self) { try a.open(record) }
    #expect(throws: (any Error).self) { try a.open(Data(count: 8193)) }
}

@Test func pcmConversion() throws {
    let format = try #require(AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 2))
    let pcm = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 960))
    pcm.frameLength = 960
    for channel in 0...1 {
        for i in 0..<960 { pcm.floatChannelData![channel][i] = 0.25 }
    }
    var blocks: [Data] = []
    PCMEncoder().encode(pcm) { blocks.append($0) }
    #expect(blocks.map(\.count) == [960, 960])
    #expect(blocks.allSatisfy { Tone.rms($0) > 0.1 })
}

@Test func invitationChecks() throws {
    let pin = String(repeating: "F", count: 64)
    let secret = PairSecret()
    let initiated = Invitation.payload(pin: pin, phrase: secret.phrase, macInitiates: true)
    let answer = Invitation.payload(pin: pin, address: "192.168.0.12", macInitiates: true)
    let first = try Invitation(scanned: initiated, expectMac: true)
    let second = try Invitation(scanned: answer, expectMac: false)
    #expect(first.macInitiates && first.phrase == secret.phrase && first.address == nil)
    #expect(second.macInitiates && second.phrase == nil && second.address == "192.168.0.12")
    #expect(throws: Failure.self) { try Invitation(scanned: answer, expectMac: true) }
    #expect(throws: Failure.self) { try Invitation(scanned: initiated, expectMac: false) }
    #expect(throws: Failure.self) { try Invitation(scanned: "HZ4|viewer|\(pin)|8.8.8.8", expectMac: false) }
    let viewer = Invitation.payload(pin: pin)
    let mac = Invitation.payload(pin: pin, address: "192.168.0.3", phrase: secret.phrase)
    #expect(try Invitation(scanned: viewer, expectMac: false).phrase == nil)
    #expect(try Invitation(scanned: mac, expectMac: true).phrase == secret.phrase)
    for record in [
        viewer, mac + "|extra", mac.replacingOccurrences(of: "192.168.0.3", with: "127.0.0.1"),
        mac.replacingOccurrences(of: "192.168.0.3", with: "8.8.8.8"), "https://example.org",
    ] {
        #expect(throws: Failure.self) { try Invitation(scanned: record, expectMac: true) }
    }
}

@Test func encryptedDiscovery() throws {
    let secret = PairSecret()
    let mac = String(repeating: "A", count: 64)
    let pin = String(repeating: "B", count: 64)
    let address = "192.168.1.23"
    let record = try ViewerReply.seal(pin: pin, address: address, secret: secret, mac: mac)
    #expect(!record.contains(pin) && !record.contains(address) && record.count <= 240)
    let decoded = try ViewerReply.open(record, secret: secret, mac: mac)
    #expect(decoded.pin == pin && decoded.address == address)
    #expect(throws: (any Error).self) { try ViewerReply.open(record, secret: PairSecret(), mac: mac) }
    #expect(throws: (any Error).self) { try ViewerReply.open(record, secret: secret, mac: pin) }
    #expect(throws: (any Error).self) {
        try ViewerReply.open(record, secret: secret, mac: mac, now: Date().addingTimeInterval(180))
    }
    #expect(throws: (any Error).self) { try ViewerReply.open(String(record.dropLast()), secret: secret, mac: mac) }
}

#if os(macOS)
    @Test func inputPermissionStates() {
        #expect(MacControlAccess(trusted: false, canPost: false) == .accessibility)
        #expect(MacControlAccess(trusted: false, canPost: true) == .accessibility)
        #expect(MacControlAccess(trusted: true, canPost: false) == .events)
        #expect(MacControlAccess(trusted: true, canPost: true) == .ready)
    }
#endif

@Test(arguments: [
    CGSize(width: 440, height: 956), CGSize(width: 956, height: 440),
    CGSize(width: 375, height: 812), CGSize(width: 812, height: 158),
    CGSize(width: 1024, height: 768),
])
func fullScreenFraming(size: CGSize) throws {
    var framing = DesktopFraming(.fill)
    let frame = framing.viewport(in: size).frame
    #expect(frame.width + 0.01 >= size.width && frame.height + 0.01 >= size.height)
    #expect(abs(frame.width / frame.height - 16 / 9) < 0.0001)
    for target in [CGPoint(x: 0, y: 0), CGPoint(x: 1919, y: 1079), CGPoint(x: 710, y: 720)] {
        framing.follow(target, in: size)
        let view = framing.viewport(in: size)
        let tap = CGPoint(
            x: view.frame.minX + target.x * view.frame.width / 1920,
            y: view.frame.minY + target.y * view.frame.height / 1080)
        let result = try #require(view.pixel(tap))
        #expect(abs(result.x - target.x) < 0.01 && abs(result.y - target.y) < 0.01)
    }
    framing.shift(CGSize(width: 9999, height: -9999), in: size)
    let edge = framing.viewport(in: size).frame
    #expect(abs(edge.minX) < 0.01 && abs(edge.maxY - size.height) < 0.01)
    framing = DesktopFraming(.fit)
    let fit = framing.viewport(in: size).frame
    #expect(fit.width <= size.width + 0.01 && fit.height <= size.height + 0.01)
    let anchor = CGPoint(x: fit.midX + fit.width * 0.12, y: fit.midY)
    let before = try #require(framing.viewport(in: size).pixel(anchor))
    framing.magnify(6, from: anchor, to: anchor, in: size)
    let after = try #require(framing.viewport(in: size).pixel(anchor))
    #expect(abs(before.x - after.x) < 0.01 && abs(before.y - after.y) < 0.01)
    framing.magnify(0.1, from: anchor, to: anchor, in: size)
    #expect(framing == DesktopFraming(.fit))
}

@Test func rememberedViewerSettings() throws {
    let pin = String(repeating: "A", count: 64)
    let mac = String(repeating: "B", count: 64)
    let secret = PairSecret()
    let legacy = try secret.data(peer: pin, record: nil)
    #expect(try PairSecret.decode(legacy, host: true).1.settings(for: mac) == ViewerSettings())
    var prefs = ViewerSettings()
    prefs.name = "My phone"
    prefs.control = true
    prefs.sound = true
    prefs.voice = true
    prefs.display = UUID()
    #expect(
        !prefs.normalized().control && !prefs.normalized().sound && !prefs.normalized().voice
            && prefs.normalized().display == nil)
    prefs.fastConnect = true
    let bytes = try secret.data(peer: pin, record: HostRecord(owner: mac, settings: prefs))
    let (peer, restored) = try PairSecret.decode(bytes, host: true)
    #expect(restored.isStored && peer == pin && restored.phrase == secret.phrase)
    #expect(restored.settings(for: mac) == prefs)
    #expect(restored.settings(for: pin) == ViewerSettings())
    #expect(throws: (any Error).self) { try PairSecret.decode(bytes, host: false) }
    #expect(throws: (any Error).self) { try PairSecret.decode(bytes.dropLast(), host: true) }
}

@Test func viewerNameCompatibility() throws {
    enum Previous: Codable { case heartbeat }
    guard
        case .heartbeat(nil) = try JSONDecoder().decode(
            Command.self, from: JSONEncoder().encode(Previous.heartbeat))
    else {
        Issue.record("Missing old heartbeat")
        return
    }
    let data = try JSONEncoder().encode(Command.heartbeat(device: "iPhone"))
    _ = try JSONDecoder().decode(Previous.self, from: data)
    #expect(try JSONDecoder().decode(Command.self, from: data) == .heartbeat(device: "iPhone"))
}

@Test func movingCode() throws {
    let first = OpticalCode()
    let second = OpticalCode()
    let pin = String(repeating: "A", count: 64)
    let a = first.frame(pin: pin, second: false)
    let b = first.frame(pin: pin, second: true)
    let now = ContinuousClock.now
    var reader = OpticalReader()
    #expect(reader.read(a, now: now) == nil)
    #expect(reader.read(a, now: now) == nil)
    #expect(reader.read(second.frame(pin: pin, second: true), now: now) == nil)
    #expect(reader.read(a, now: now) == nil)
    #expect(reader.read(b, now: now.advanced(by: .seconds(5))) == nil)
    let read = reader.read(a, now: now.advanced(by: .seconds(6)))
    let joined = try #require(read)
    let parsed = try Invitation(scanned: joined, expectMac: true)
    #expect(parsed.pin == pin && parsed.phrase == first.secret.phrase)
    #expect(!a.contains(first.secret.phrase) && !b.contains(first.secret.phrase))
    #expect(reader.read(joined) == nil)
}

@Test func privateRouteRequiresMutualOptIn() throws {
    let key = PairSecret()
    let pin = String(repeating: "A", count: 64)
    let raw = try key.data(peer: pin, record: nil)
    #expect(try !PairSecret.decode(raw, host: false).1.acceptsRemote)
    #expect(try PairSecret.decode(raw + Data([1]), host: false).1.acceptsRemote)
    #expect(throws: Failure.self) { try PairSecret.decode(raw + Data([2]), host: false) }
    var prefs = ViewerSettings()
    prefs.remote = true
    #expect(!prefs.normalized().remote)
    let identity = try DeviceIdentity.temporary()
    #expect(throws: Failure.self) {
        try PrivateSession(
            identity: identity, peer: pin, address: "127.0.0.1", host: false, secret: key, macInitiates: true,
            routed: true)
    }
}

@Test func ultraHD() throws {
    var buffer: CVPixelBuffer?
    let result = CVPixelBufferCreate(
        nil, 3840, 2160, kCVPixelFormatType_32BGRA,
        [kCVPixelBufferIOSurfacePropertiesKey: [:] as [String: Any]] as CFDictionary, &buffer)
    try #require(result == 0)
    let image = try #require(buffer)
    CVPixelBufferLockBaseAddress(image, [])
    let base = CVPixelBufferGetBaseAddress(image)!
    let row = CVPixelBufferGetBytesPerRow(image)
    for y in 0..<2160 { memset(base.advanced(by: y * row), Int32(y % 256), row) }
    CVPixelBufferUnlockBaseAddress(image, [])
    let encoder = try Encoder(quality: .uhd)
    let packet = try encoder.compress(image, id: 1, stamp: 0, force: true, audio: Tone.samples(1))
    let data = try packet.framed()
    var parsed = try Packet.parse(data.dropFirst(4))
    #expect(parsed.quality == .uhd)
    let decoder = Decoder()
    let decoded = try #require(try decoder.decode(parsed))
    #expect(CVPixelBufferGetWidth(decoded.buffer) == 3840 && CVPixelBufferGetHeight(decoded.buffer) == 2160)
    parsed.quality = .hd
    #expect(throws: Failure.self) { try decoder.decode(parsed) }
    var altered = data
    altered[26] = 4
    #expect(throws: Failure.self) { try Packet.parse(altered.dropFirst(4)) }
}

@Test func routeRecoveryPolicy() throws {
    let route = "100.72.1.4"
    func plan(_ allowed: Bool, _ left: Int, _ networks: [String], routed: Bool = false) -> String? {
        RecoveryPlan.route(
            host: false, allowed: allowed, saved: route, available: networks, secondsLeft: left, wasRouted: routed)
    }
    #expect(plan(false, 25, [route]) == nil)
    #expect(plan(true, 44, [route]) == nil)
    #expect(plan(true, 44, [route], routed: true) == route)
    #expect(plan(true, 29, ["192.168.0.5"]) == nil)
    #expect(plan(true, 26, [route]) == route)
    #expect(plan(true, 0, [route]) == nil)
    let raw = try PairSecret().data(peer: String(repeating: "A", count: 64), record: nil)
    let restored = try PairSecret.decode(raw + Data([1, 100, 72, 1, 4]), host: false)
    #expect(restored.1.acceptsRemote && restored.1.lastRoute == route)
    #expect(throws: Failure.self) { try PairSecret.decode(raw + Data([1, 127, 0, 0, 1]), host: false) }
}

@Test func controlConsentSynchronization() {
    let id = UUID()
    let paused = ControlConsent(display: id, active: false, saved: true)
    #expect(!paused.shouldResume(display: id, authorized: true, applied: nil))
    #expect(paused.shouldResume(display: id, authorized: true, applied: true))
    #expect(!paused.shouldResume(display: UUID(), authorized: true, applied: true))
    #expect(!paused.shouldResume(display: id, authorized: false, applied: true))
    let active = ControlConsent(display: id, active: true, saved: true)
    #expect(active.shouldResume(display: id, authorized: true, applied: nil))
    #expect(!active.shouldResume(display: id, authorized: true, applied: false))
    let once = ControlConsent(display: id, active: true, saved: false)
    #expect(once.shouldResume(display: id, authorized: true, applied: false))
    #expect(!once.shouldResume(display: nil, authorized: true, applied: true))
    let first = ControlConsent(display: id, active: false, saved: false)
    #expect(first.shouldResume(display: id, authorized: true, applied: true))
    #expect(!first.shouldResume(display: id, authorized: true, applied: false))
}

@Test func privateAddressDiscovery() throws {
    let seed = PairSecret()
    let mac = String(repeating: "A", count: 64)
    let pin = String(repeating: "B", count: 64)
    let viewerBytes = try seed.data(peer: mac, record: nil)
    let viewer = try PairSecret.decode(viewerBytes + Data([1]), host: false).1
    let disabled = try PairSecret.decode(viewerBytes, host: false).1
    var preferences = ViewerSettings()
    preferences.fastConnect = true
    preferences.remote = true
    let bytes = try seed.data(peer: pin, record: HostRecord(owner: mac, settings: preferences))
    let host = try PairSecret.decode(bytes, host: true).1
    let localOnly = try PairSecret.decode(seed.data(peer: pin, record: nil), host: true).1
    #expect(seed.privateAddress == nil)
    let address = try #require(host.privateAddress)
    #expect(address == viewer.privateAddress)
    let name = "Horizon 0123456789ABCDEF"
    let endpoint = NWEndpoint.service(name: name, type: Nearby.service, domain: "local.", interface: nil)
    let record = try NearbyService.seal(name: name, pin: pin, port: 54680, secret: viewer, mac: mac)
    #expect(record.utf8.count <= 240 && !record.contains(address) && !record.contains(pin))
    let reply = try NearbyService.open(record, endpoint: endpoint, secret: host, mac: mac)
    #expect(reply.pin == pin && reply.address == address && reply.nearby?.endpoint == endpoint)
    #expect(throws: Failure.self) {
        try NearbyService.seal(name: name, pin: pin, port: 54680, secret: disabled, mac: mac)
    }
    #expect(throws: Failure.self) {
        try NearbyService.open(record, endpoint: endpoint, secret: localOnly, mac: mac)
    }
    #expect(throws: Failure.self) {
        try NearbyService.open(
            record, endpoint: endpoint, secret: host, mac: mac, now: Date().addingTimeInterval(150))
    }
    let changed = NWEndpoint.service(
        name: "Horizon Another", type: Nearby.service, domain: "local.", interface: nil)
    #expect(throws: Failure.self) { try NearbyService.open(record, endpoint: changed, secret: host, mac: mac) }
    let other = try PairSecret.decode(
        PairSecret().data(peer: pin, record: HostRecord(owner: mac, settings: preferences)), host: true
    ).1
    #expect(other.privateAddress != address)
    #expect(throws: (any Error).self) {
        try NearbyService.open(record, endpoint: endpoint, secret: other, mac: mac)
    }
}

@Test func nearbyScope() throws {
    let own = try #require(IPv6Address("fe80::1"))
    let peer = try #require(IPv6Address("fe80::2"))
    let outside = try #require(IPv6Address("2001:db8::1"))
    #expect(LANInterface.linked(own, peer))
    #expect(!LANInterface.linked(own, own))
    #expect(!LANInterface.linked(own, outside))
    #expect(!LANInterface.accepts(.hostPort(host: .ipv6(peer), port: 49830), nearby: false))
    #expect(LANInterface.accepts(.hostPort(host: .ipv6(peer), port: 49830), nearby: true))
    #expect(!LANInterface.accepts(.hostPort(host: .ipv6(outside), port: 49830), nearby: true))
}

@Test func connectionHandoff() {
    struct Attempt: Identifiable {
        let id = UUID()
    }
    let active = Attempt()
    let retry = Attempt()
    let replacement = Attempt()
    var flow = ConnectionFlow.session(active)
    #expect(active.id != retry.id)
    let unrelated = flow.interrupt(from: retry, retry: retry)
    #expect(!unrelated)
    let interrupted = flow.interrupt(from: active, retry: retry)
    #expect(interrupted)
    #expect(flow.current == nil && flow.recovery?.id == retry.id)
    let obsoleteFinish = flow.finish(from: active)
    let obsoleteRetry = flow.resume(from: active, next: replacement)
    #expect(!obsoleteFinish && !obsoleteRetry)
    let resumed = flow.resume(from: retry, next: replacement)
    #expect(resumed)
    #expect(flow.recovery == nil && flow.current?.id == replacement.id)
    let stale = flow.interrupt(from: active, retry: retry)
    let lateFinish = flow.finish(from: active)
    #expect(!stale && !lateFinish)
    let retrySame = flow.interrupt(from: replacement, retry: replacement)
    let cancelled = flow.resume(from: replacement, next: nil)
    let afterCancel = flow.resume(from: replacement, next: active)
    #expect(retrySame && cancelled && !afterCancel)
    #expect(flow.current == nil && flow.recovery == nil)
    flow = .session(active)
    let stopped = flow.finish(from: active)
    let afterStop = flow.interrupt(from: active, retry: retry)
    #expect(stopped && !afterStop)
}

@Test func standbyScopeAndExpiry() throws {
    let pin = String(repeating: "A", count: 64)
    let owner = String(repeating: "B", count: 64)
    var settings = ViewerSettings()
    settings.fastConnect = true
    settings.remote = true
    let screen = UUID()
    settings.display = screen
    let record = HostRecord(owner: owner, settings: settings)
    let secret = try PairSecret.decode(PairSecret().data(peer: pin, record: record), host: true).1
    let phrase = UUID().uuidString
    let gate = try RemoteStandby(passphrase: phrase, peer: pin, pairing: secret, display: screen, hours: 1)
    #expect(gate.allows(secret, peer: pin, settings: settings))
    #expect(!gate.allows(secret, peer: owner, settings: settings))
    #expect(!gate.allows(PairSecret(), peer: pin, settings: settings))
    #expect(!gate.useSavedRoute)
    #expect(!RemoteStandby.acceptable("short"))
    #expect(!RemoteStandby.acceptable(String(repeating: "1", count: 20)))
    settings.remote = false
    #expect(!gate.allows(secret, peer: pin, settings: settings))
    settings.remote = true
    settings.display = UUID()
    #expect(!gate.allows(secret, peer: pin, settings: settings))
    let ticket = Data(repeating: 7, count: 32)
    let proof = try RemoteStandby.proof(phrase, salt: gate.salt, ticket: ticket)
    #expect(gate.verify(proof, ticket: ticket))
    for _ in 0..<3 {
        #expect(!gate.verify(proof, ticket: Data(repeating: 8, count: 32)))
    }
    #expect(!gate.available && !gate.verify(proof, ticket: ticket))
    #expect(throws: Failure.self) {
        try RemoteStandby(passphrase: phrase, peer: pin, pairing: secret, display: screen, hours: 0)
    }
}

@Test func savedSearchBudget() {
    let now = ContinuousClock.now
    #expect(RecoveryPlan.searchDeadline(routed: false, now: now) - now == .seconds(20))
    #expect(RecoveryPlan.searchDeadline(routed: true, now: now) - now == .seconds(35))
}

@Test func changingNetwork() {
    let time = ContinuousClock.now
    #expect(RecoveryPlan.deadline(remote: true, now: time) - time == .seconds(120))
    #expect(RecoveryPlan.deadline(remote: false, now: time) - time == .seconds(45))
    #expect(!RecoveryPlan.refreshViewer(advertised: "10.0.0.4", current: ["10.0.0.4"], age: .seconds(10)))
    #expect(RecoveryPlan.refreshViewer(advertised: "10.0.0.4", current: [], age: .seconds(4)))
    #expect(RecoveryPlan.refreshViewer(advertised: "hz-test", current: ["10.0.0.4"], age: .seconds(4)))
    #expect(!RecoveryPlan.refreshViewer(advertised: "hz-test", current: [], age: .seconds(4)))
    #expect(RecoveryPlan.refreshViewer(advertised: "hz-test", current: [], age: .seconds(55)))
}

@Test func standbyForm() throws {
    #expect(RemoteStandby.validation("", confirmation: "") == .empty)
    let short = "abcXYZ789"
    #expect(RemoteStandby.validation(short, confirmation: short) == .tooShort(6))
    let phrase = "unique test key"
    #expect(RemoteStandby.validation(phrase, confirmation: "") == .confirm)
    #expect(RemoteStandby.validation(phrase, confirmation: short) == .mismatch)
    #expect(RemoteStandby.validation(phrase, confirmation: phrase) == .ready)
    #expect(RemoteStandby.validation(String(repeating: "0", count: 20), confirmation: "") == .tooSimilar)
    #expect(RemoteStandby.validation(String(repeating: "a", count: 257), confirmation: "") == .tooLong)
    let pin = String(repeating: "C", count: 64)
    let secret = try PairSecret.decode(PairSecret().data(peer: pin, record: nil), host: true).1
    #expect(RemoteStandby.durations == [1, 4, 8, 24, 72, 168])
    for hours in RemoteStandby.durations {
        let before = ContinuousClock.now
        let gate = try RemoteStandby(passphrase: phrase, peer: pin, pairing: secret, display: UUID(), hours: hours)
        let expiry = try #require(gate.expires)
        #expect(expiry >= before.advanced(by: .seconds(hours * 3600)))
        #expect(expiry <= ContinuousClock.now.advanced(by: .seconds(hours * 3600)))
        gate.cancel()
        #expect(!gate.available)
    }
    #expect(throws: Failure.self) {
        try RemoteStandby(passphrase: phrase, peer: pin, pairing: secret, display: UUID(), hours: 169)
    }
}

@Test func autoStandbyRequiresSameScopeAndOriginalDeadline() throws {
    let peer = String(repeating: "1", count: 64)
    let owner = String(repeating: "2", count: 64)
    let display = UUID()
    var prefs = ViewerSettings()
    prefs.fastConnect = true
    prefs.remote = true
    prefs.display = display
    let key = PairSecret()
    func mock(_ route: String) throws -> PairSecret {
        let record = HostRecord(owner: owner, settings: prefs, route: route)
        return try PairSecret.decode(key.data(peer: peer, record: record), host: true).1
    }
    let saved = try mock("10.0.1.5")
    let armed = try RemoteStandby(
        passphrase: UUID().uuidString, peer: peer, pairing: saved, display: display,
        hours: 168, useSavedRoute: true, automatic: true)
    let single = try RemoteStandby(
        passphrase: UUID().uuidString, peer: peer, pairing: saved, display: display, hours: 1)
    let now = ContinuousClock.now
    func retry(
        _ gate: RemoteStandby, interrupted: Bool = true, secret: PairSecret? = nil,
        selected: UUID? = nil, time: ContinuousClock.Instant? = nil
    ) -> ContinuousClock.Instant? {
        gate.retryDeadline(
            afterInterruption: interrupted, secret: secret ?? saved, peer: peer,
            settings: prefs, selectedDisplay: selected ?? display, now: time ?? now)
    }
    #expect(retry(single) == now.advanced(by: .seconds(120)))
    #expect(retry(armed) == armed.expires)
    let expiry = try #require(armed.expires)
    #expect(retry(armed, time: expiry.advanced(by: .seconds(-1))) == expiry)
    #expect(retry(armed, time: armed.expires) == nil)
    #expect(retry(armed, interrupted: false) == nil)
    #expect(retry(armed, selected: UUID()) == nil)
    #expect(retry(armed, secret: PairSecret()) == nil)
    let changed = try mock("10.0.1.6")
    #expect(retry(armed, secret: changed) == nil)
    prefs.remote = false
    #expect(retry(armed) == nil)
    prefs.remote = true
    armed.cancel()
    #expect(retry(armed) == nil)
}

@Test func rescanSameMac() throws {
    let pin = String(repeating: "A", count: 64)
    let other = String(repeating: "B", count: 64)
    let raw = try PairSecret().data(peer: pin, record: nil) + Data([1, 10, 0, 0, 8])
    let original = try PairSecret.decode(raw, host: false).1
    let new = PairSecret()
    #expect(original.canRescan(peer: pin) && !original.canRescan(peer: other))
    #expect(try original.viewerBytes(peer: pin) == raw)
    for remote in [false, true] {
        let next = try original.replacementBytes(peer: pin, current: original, fresh: new, remote: remote)
        let updated = try PairSecret.decode(next, host: false).1
        #expect(updated.acceptsRemote == remote && updated.lastRoute == nil)
        #expect(updated.key == new.key && !original.matches(updated))
        #expect(throws: Failure.self) {
            try original.replacementBytes(peer: pin, current: updated, fresh: PairSecret(), remote: remote)
        }
    }
    #expect(throws: Failure.self) {
        try original.replacementBytes(peer: other, current: original, fresh: new, remote: true)
    }
    let device = try DeviceIdentity.temporary()
    #expect(throws: Failure.self) {
        try PrivateSession(
            identity: device, peer: pin, address: "127.0.0.1", host: false, secret: new,
            macInitiates: true, routed: true, replacingMac: original)
    }
}

@Test func freshScanIgnoresStaleViewerKey() throws {
    let pin = String(repeating: "C", count: 64)
    let viewer = String(repeating: "D", count: 64)
    let old = PairSecret()
    let optical = OpticalCode()
    var reader = OpticalReader()
    #expect(reader.read(optical.frame(pin: pin, second: false)) == nil)
    let both = reader.read(optical.frame(pin: pin, second: true))
    let code = try #require(both)
    let invitation = try Invitation(scanned: code, expectMac: true)
    let scanned = try PairSecret(phrase: #require(invitation.phrase))
    let reply = try ViewerReply.seal(pin: viewer, address: "192.168.1.50", secret: scanned, mac: invitation.pin)
    #expect(try ViewerReply.open(reply, secret: optical.secret, mac: pin).pin == viewer)
    #expect(throws: (any Error).self) { try ViewerReply.open(reply, secret: old, mac: pin) }
}

@Test @MainActor func onlyOneViewerPerRequest() {
    struct Attempt {
        let presentation = ViewerPresentation()
    }
    let request = Attempt()
    let snapshot = request
    #expect(!snapshot.presentation.begin(foreground: false))
    #expect(request.presentation.begin(foreground: true))
    #expect(!snapshot.presentation.begin(foreground: false))
    #expect(!snapshot.presentation.begin(foreground: true))
    #expect(!request.presentation.begin(foreground: true))
    let retry = Attempt()
    #expect(retry.presentation.begin(foreground: true))
}

@Test func floatingViewerContinuity() {
    func decision(
        _ seconds: Int, background: Bool = true, live: Bool = true, automatic: Bool = true,
        presenting: Bool = false, active: Bool = false, unlocked: Bool = true
    ) -> ViewerContinuity {
        ViewerContinuity.state(
            background: background, live: live, canPresent: automatic, presenting: presenting,
            active: active, elapsed: .seconds(seconds), protectedDataAvailable: unlocked)
    }
    #expect(decision(0, background: false) == .inline)
    #expect(decision(0, live: false) == .suspend)
    #expect(decision(0, automatic: false) == .suspend)
    #expect(decision(1) == .transitioning)
    #expect(decision(2) == .suspend)
    #expect(decision(3, automatic: false, presenting: true) == .transitioning)
    #expect(decision(4, presenting: true) == .suspend)
    #expect(decision(600, active: true) == .floating)
    #expect(decision(600, automatic: false, active: true) == .floating)
    #expect(decision(600, active: true, unlocked: false) == .suspend)
    #expect(decision(600, active: false) == .suspend)
    #expect(decision(600, background: false, active: true) == .inline)
}

@Test(arguments: [true, false])
func pairedStandbyAfterIdle(localOnly: Bool) throws {
    let peer = String(repeating: "A", count: 64)
    let owner = String(repeating: "B", count: 64)
    let screen = UUID()
    var settings = ViewerSettings()
    settings.display = screen
    settings.fastConnect = true
    settings.remote = !localOnly
    let record = HostRecord(owner: owner, settings: settings)
    let bytes = try PairSecret().data(peer: peer, record: record)
    let prior = try PairSecret.decode(bytes, host: true).1
    let phrase = UUID().uuidString
    let gate = try RemoteStandby(
        passphrase: phrase, peer: peer, pairing: prior, display: screen,
        hours: nil, automatic: true, localOnly: localOnly)
    let clock = ContinuousClock.now
    let original = RecoveryPlan.deadline(remote: settings.remote, now: clock)
    let fresh = try PairSecret.decode(bytes, host: true).1
    let untilTomorrow = try RemoteStandby(
        passphrase: phrase, peer: peer, pairing: prior, display: screen,
        hours: 24, automatic: true, localOnly: localOnly)
    let fixedExpiry = try #require(untilTomorrow.expires)
    #expect(!untilTomorrow.canDiscover(until: fixedExpiry, now: fixedExpiry))
    #expect(gate.expires == nil && gate.automatic)
    #expect(gate.allows(fresh, peer: peer, settings: fresh.settings(for: owner)))
    #expect(!gate.allows(fresh, peer: owner, settings: settings))
    #expect(!gate.allows(fresh, peer: peer, settings: fresh.settings(for: peer)))
    #expect(!gate.allows(PairSecret(), peer: peer, settings: settings))
    for hours in [1, 24, 25, 169, 720] {
        let later = clock.advanced(by: .seconds(hours * 3600))
        #expect(original < later)
        #expect(gate.canDiscover(until: original, now: later))
        #expect(gate.connectionDeadline(until: original, now: later) - later == .seconds(120))
        #expect(
            gate.retryDeadline(
                afterInterruption: true, secret: fresh, peer: peer,
                settings: settings, selectedDisplay: screen, now: later) != nil)
    }
    var changed = settings
    changed.remote.toggle()
    #expect(!gate.allows(fresh, peer: peer, settings: changed))
    changed = settings
    changed.display = UUID()
    #expect(!gate.allows(fresh, peer: peer, settings: changed))
    #expect(
        gate.retryDeadline(
            afterInterruption: false, secret: fresh, peer: peer,
            settings: settings, selectedDisplay: screen) == nil)
    let ticket = Data(repeating: 5, count: 32)
    let answer = try RemoteStandby.proof(phrase, salt: gate.salt, ticket: ticket)
    #expect(gate.verify(answer, ticket: ticket))
    for count in [2, 1, 0] {
        #expect(!gate.verify(Data(), ticket: ticket))
        #expect(gate.remaining == count)
    }
    #expect(!gate.canDiscover(until: original, now: fixedExpiry))
    #expect(!gate.verify(answer, ticket: ticket))
    #expect(throws: Failure.self) {
        try RemoteStandby(passphrase: phrase, peer: peer, pairing: prior, display: screen, hours: nil)
    }
    #expect(throws: Failure.self) {
        try RemoteStandby(
            passphrase: phrase, peer: peer, pairing: prior, display: screen,
            hours: nil, useSavedRoute: true, automatic: true, localOnly: true)
    }
}

@Test func standbyNeedsAwakeUnlockedMac() {
    var suspension = StandbySuspension()
    #expect(!suspension.paused)
    suspension.pause(.displayAsleep)
    suspension.pause(.locked)
    suspension.pause(.sleeping)
    suspension.resume(.sleeping)
    suspension.resume(.displayAsleep)
    #expect(suspension.paused)
    suspension.pause(.inactiveUser)
    suspension.resume(.locked)
    #expect(suspension.paused)
    suspension.pause(.unavailable)
    suspension.resume(.inactiveUser)
    #expect(suspension.paused)
    suspension.resume(.unavailable)
    #expect(!suspension.paused)
}

@Test func staleSessionCannotEndStandbyAfterSleep() throws {
    struct Attempt: Identifiable {
        let id = UUID()
        let gate: RemoteStandby
    }
    let peer = String(repeating: "A", count: 64)
    let key = try PairSecret.decode(PairSecret().data(peer: peer, record: nil), host: true).1
    let gate = try RemoteStandby(
        passphrase: UUID().uuidString, peer: peer, pairing: key,
        display: UUID(), hours: nil, automatic: true)
    let original = Attempt(gate: gate)
    let next = Attempt(gate: gate)
    var flow: ConnectionFlow<Attempt> = .session(original)
    let interrupted = flow.interrupt(from: original, retry: next)
    try #require(interrupted)
    if flow.finish(from: original) { original.gate.cancel() }
    #expect(flow.recovery?.gate.available == true)
    let resumed = Attempt(gate: gate)
    let matched = flow.resume(from: next, next: resumed)
    try #require(matched)
    if flow.finish(from: original) { original.gate.cancel() }
    #expect(flow.current?.gate.available == true)
    if flow.finish(from: resumed) { resumed.gate.cancel() }
    #expect(!gate.available)
}
