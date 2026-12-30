import CoreGraphics
import CryptoKit
import Foundation
import Testing

@testable import HorizonKit

@Test func onlyPairedViewerRecognizesShortLivedHostHint() throws {
    let secret = PairSecret()
    let mac = String(repeating: "A", count: 64)
    let phone = String(repeating: "C", count: 64)
    let host = try PairSecret.decode(
        secret.data(peer: phone, record: HostRecord(owner: mac, settings: ViewerSettings())), host: true
    ).1
    let viewer = try PairSecret.decode(secret.data(peer: mac, record: nil), host: false).1
    let other = try PairSecret.decode(PairSecret().data(peer: mac, record: nil), host: false).1
    let start = Date(timeIntervalSince1970: 1_700_000_000)
    let label = try #require(PairPresence.label(for: host, now: start))
    #expect(label.utf8.count == 35)
    #expect(PairPresence.label(for: secret) == nil)
    #expect(PairPresence.seen([label], by: viewer, now: start))
    #expect(PairPresence.seen([label], by: viewer, now: start.addingTimeInterval(11)))
    #expect(!PairPresence.seen([label], by: other, now: start))
    #expect(!PairPresence.seen([label], by: viewer, now: start.addingTimeInterval(20)))
    #expect(!PairPresence.seen([label], by: viewer, now: start.addingTimeInterval(-20)))
    #expect(PairPresence.label(for: host, now: start.addingTimeInterval(10)) != label)
    #expect(!PairPresence.seen([], by: viewer, now: start))
}

@Test func onlyRecognizedLocalHostsReceiveDirectionalExpiringViewerReplies() throws {
    let secret = PairSecret()
    let mac = String(repeating: "A", count: 64)
    let phone = String(repeating: "C", count: 64)
    let host = try PairSecret.decode(
        secret.data(peer: phone, record: HostRecord(owner: mac, settings: ViewerSettings())), host: true).1
    let viewer = try PairSecret.decode(secret.data(peer: mac, record: nil), host: false).1
    let other = try PairSecret.decode(PairSecret().data(peer: mac, record: nil), host: false).1
    let start = Date(timeIntervalSince1970: 1_700_000_000)
    let beacon = try #require(PairPresence.label(for: host, now: start))
    let reply = try #require(PairPresence.viewerLabel(for: viewer, recognizing: [beacon], now: start))
    #expect(reply.count == 35)
    #expect(!reply.contains(mac))
    #expect(PairPresence.viewerLabel(for: viewer, recognizing: [], now: start) == nil)
    #expect(PairPresence.viewerLabel(for: other, recognizing: [beacon], now: start) == nil)
    #expect(PairPresence.viewerLabel(for: secret, recognizing: [beacon], now: start) == nil)
    #expect(!PairPresence.viewerNearby([beacon], for: host, now: start))
    #expect(!PairPresence.seen([reply], by: viewer, now: start))
    #expect(!PairPresence.viewerNearby([reply], for: secret, now: start))
    #expect(!PairPresence.viewerNearby([reply], for: other, now: start))
    #expect(PairPresence.viewerNearby([reply], for: host, now: start))
    #expect(PairPresence.viewerNearby([reply], for: host, now: start.addingTimeInterval(6)))
    #expect(!PairPresence.viewerNearby([reply], for: host, now: start.addingTimeInterval(10)))
    #expect(!PairPresence.viewerNearby([reply], for: host, now: start.addingTimeInterval(-10)))
    #expect(!PairPresence.viewerNearby([], for: host, now: start))
    #expect(PairPresence.viewerLabel(for: viewer, recognizing: [beacon], now: start.addingTimeInterval(5)) != reply)
}

@Test func biometricPathUsesCurrentGrantAndFreshProof() throws {
    let peer = String(repeating: "A", count: 64)
    let pair = try PairSecret.decode(PairSecret().data(peer: peer, record: nil), host: true).1
    let phrase = UUID().uuidString
    let display = UUID()
    let grant = try RemoteStandby(
        publicKey: TestSigner.publicKey(phrase), peer: peer, pairing: pair, display: display, hours: nil,
        automatic: true)
    let ticket = Data(repeating: 1, count: 32)
    let answer = try TestSigner.proof(phrase, salt: grant.salt, ticket: ticket)
    #expect(answer.count == 64)
    #expect(grant.verify(answer, ticket: ticket))
    let secondTicket = Data(repeating: 2, count: 32)
    #expect(!grant.verify(answer, ticket: secondTicket))
    #expect(grant.remaining == 2)
    let fresh = try TestSigner.proof(phrase, salt: grant.salt, ticket: secondTicket)
    #expect(grant.verify(fresh, ticket: secondTicket))
    let renewed = try RemoteStandby(
        publicKey: TestSigner.publicKey(phrase), peer: peer, pairing: pair, display: display, hours: nil,
        automatic: true)
    #expect(renewed.salt != grant.salt)
    #expect(!renewed.verify(fresh, ticket: secondTicket))
    grant.cancel()
    #expect(!grant.verify(fresh, ticket: secondTicket))
}

@Test func diagnosticsOnlyUseAllowlistedFields() {
    let report = SupportSummary.report(
        .iOS, state: .searching, local: false, tunnel: true, paired: true, discovery: true, fallback: false)
    #expect(
        report.split(separator: "\n").dropFirst().map(String.init) == [
            "Platform: iOS", "State: searching", "Local address detected: No",
            "Private tunnel interface: Detected", "Saved pairing: Yes", "Discovery configured: Yes",
            "Fallback preference: Off",
        ])
    #expect(!report.contains("hz-"))
    #expect(!report.contains("@"))
}

@Test func connectionHelpDistinguishesDiscoveryFromSessionFailureWithoutIncludingRawDetails() {
    let steps: [(DiscoveryStep, SupportSummary.Milestone)] = [
        (.checking, .waiting), (.waiting, .waiting), (.retry("private"), .waiting),
        (.replied, .answered), (.retryingLink, .answered), (.opening, .opening),
        (.linkFailed("private"), .noLink), (.failed("private"), .nearby),
    ]
    for (step, expected) in steps {
        let result = SupportSummary.Milestone(step)
        #expect(result == expected)
        #expect(result.hasReply == step.foundMac)
        for paired in [true, false] {
            let report = SupportSummary.report(.macOS, state: .searching, local: false, tunnel: false,
                paired: paired, discovery: true, fallback: true, milestone: result)
            #expect(report.contains("Last step: " + expected.rawValue) == paired)
            #expect(!report.contains("private"))
        }
    }
}

@Test func pointerEdgeBoundaries() {
    let size = CGSize(width: 430, height: 900)
    #expect(DesktopFraming.edgeStep(at: CGPoint(x: 42, y: 24), in: size) == .zero)
    #expect(DesktopFraming.edgeStep(at: .zero, in: size) == CGPoint(x: -12, y: -12))
    #expect(DesktopFraming.edgeStep(at: CGPoint(x: 429, y: 60), in: size) == CGPoint(x: 11.5, y: 0))
    #expect(DesktopFraming.edgeStep(at: CGPoint(x: 10, y: 20), in: .zero) == .zero)
}

@Test func savedRouteOnExplicitConnectAndRebind() {
    let prior = "10.41.0.8"
    for permitted in [false, true] {
        for searching in [false, true] {
            for recovering in [false, true] {
                for addresses in [[], [prior], ["10.41.0.9"]] {
                    let expected = permitted && (searching || recovering) && addresses.contains(prior)
                    let result = RecoveryPlan.viewerRoute(
                        saved: prior, available: addresses, permitted: permitted, searching: searching,
                        recovering: recovering)
                    #expect(result == (expected ? prior : nil))
                }
            }
        }
    }
    for address in ["127.0.0.1", "203.0.113.3", "example.invalid"] {
        #expect(
            RecoveryPlan.viewerRoute(
                saved: address, available: [address], permitted: true, searching: true, recovering: true) == nil)
    }
}

@Test func smallBrandMarksKeepTheirSilhouette() throws {
    for size in [16, 20, 32, 128] {
        for style in [Brand.Treatment.template, .ink, .paper] {
            let context = try #require(
                CGContext(
                    data: nil, width: size, height: size,
                    bitsPerComponent: 8, bytesPerRow: size * 4, space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue)
            )
            let scale = CGFloat(size) / 1024
            context.scaleBy(x: scale, y: scale)
            Brand.draw(context, treatment: style, tile: false, small: size <= 24)
            let buffer = try #require(context.data).assumingMemoryBound(to: UInt8.self)
            let center = (0..<size).map { buffer[($0 * size + size / 2) * 4 + 3] }
            #expect(center.first == 0 && center.last == 0)
            #expect(center[size / 2] > 120)
            // One centred sun meets the horizon. Both reflections stay
            // visible, separated, and progressively shorter at menu sizes.
            func width(_ row: Int) -> Int {
                (0..<size).filter { buffer[(row * size + $0) * 4 + 3] > 80 }.count
            }
            let horizon = size / 2
            let spacing = Double(size) * (size <= 24 ? 113 : 93) * 1.16 / 1024
            let upper = Int(Double(horizon) + spacing)
            let lower = Int(Double(horizon) + 2 * spacing)
            #expect(center[size / 3] > 160)
            #expect(width(size / 3) < width(horizon - 2))
            #expect(width(horizon) >= size * 3 / 4)
            #expect(width(horizon) > width(upper) && width(upper) > width(lower))
            #expect(width(lower) >= size / 5)
            #expect(center[upper] > 120 && center[lower] > 120)
            #expect(center[(horizon + 1)..<upper].contains { $0 < 160 })
            #expect(center[(upper + 1)..<lower].contains { $0 < 160 })
            #expect(buffer[3] == 0 && buffer[size * size * 4 - 1] == 0)
        }
    }
}

@Test func localMaximumKeepsResolutionAndManualLimits() {
    var policy = StreamPolicy(.maximum)
    #expect(policy.resolution == .uhd)
    #expect(policy.target(cap: 0, local: true) == 120)
    #expect(policy.target(cap: 0, local: false) == 40)
    #expect(policy.target(cap: 80, local: true) == 80)
    #expect(policy.target(cap: 12, local: false) == 12)
    #expect(StreamPolicy(.fidelity).target(cap: 120, local: true) == 40)
    for _ in 0..<12 { policy.observe(delay: 52, framesPerSecond: 16) }
    #expect(policy.resolution == .uhd && policy.targetMbps == 16)
    for _ in 0..<30 { policy.observe(delay: nil, framesPerSecond: 60) }
    #expect(policy.targetMbps == 16)
    for _ in 0..<36 { policy.observe(delay: 9, framesPerSecond: 57) }
    #expect(policy.targetMbps == 120)
    #expect(policy.target(cap: 60, local: false) == 40)
}

@Test func pixelViewIsAlignedAfterRotationAndPan() throws {
    for quality in StreamQuality.allCases {
        for scale: CGFloat in [2, 3] {
            for size in [
                CGSize(width: 430, height: 932), CGSize(width: 932, height: 430),
                CGSize(width: 1366, height: 1024),
            ] {
                var frame = DesktopFraming(.actualPixels(width: quality.width, scale: scale))
                let video = frame.viewport(in: size)
                #expect(abs(video.frame.width * scale - CGFloat(quality.width)) < 0.001)
                #expect(abs(video.frame.height * scale - CGFloat(quality.height)) < 0.001)
                let center = try #require(video.pixel(CGPoint(x: size.width / 2, y: size.height / 2)))
                #expect(abs(center.x - 960) < 1 && abs(center.y - 540) < 1)
                frame.shift(CGSize(width: 15.17, height: -23.12), in: size)
                let moved = frame.viewport(in: size)
                #expect(abs(moved.frame.minX * scale - (moved.frame.minX * scale).rounded()) < 0.001)
                #expect(abs(moved.frame.minY * scale - (moved.frame.minY * scale).rounded()) < 0.001)
            }
        }
    }
}

@Test func playbackTrendUsesElapsedTimeAndForgetsOldWindows() throws {
    var trend = VideoTrend()
    trend.record(frames: -1, seconds: 1)
    trend.record(frames: 60, seconds: .nan)
    trend.record(frames: 1, seconds: 0)
    #expect(trend.average == nil)
    trend.record(frames: 60, seconds: 1)
    trend.record(frames: 0, seconds: 2)
    #expect(trend.average == 20)
    #expect(trend.rates == [60, 0])
    for _ in 0..<120 { trend.record(frames: 48, seconds: 1) }
    #expect(trend.rates.count == 60)
    #expect(trend.duration == 60)
    #expect(trend.average == 48)
    trend.record(frames: 60, seconds: 2)
    #expect(trend.rates.count == 59)
    #expect(trend.rates.last == 30)
    #expect(LinkMetrics().trend.rates.isEmpty)
}

private func accessFixture() throws -> (String, String, ViewerSettings, PairSecret, String, RemoteStandby) {
    let peer = SHA256.hash(data: Data(UUID().uuidString.utf8)).map { String(format: "%02X", $0) }.joined()
    let owner = String(repeating: "3", count: 64)
    var settings = ViewerSettings()
    settings.fastConnect = true
    settings.display = UUID()
    let paired = try PairSecret.decode(
        PairSecret().data(
            peer: peer,
            record: HostRecord(owner: owner, settings: settings)), host: true
    ).1
    let phrase = UUID().uuidString
    return (
        peer, owner, settings, paired, phrase,
        try RemoteStandby(
            publicKey: TestSigner.publicKey(phrase),
            peer: peer, pairing: paired, display: #require(settings.display), hours: nil,
            automatic: true, localOnly: true)
    )
}

@Test func rememberedAccessRequiresSamePairPermissionsAndDisplay() throws {
    let (peer, owner, settings, paired, phrase, gate) = try accessFixture()
    #expect(!paired.hasBiometricGrant)
    #expect(RemoteStandby.restore(paired, owner: owner) == nil)
    var access = try gate.record(owner: owner)
    func snapshot(_ settings: ViewerSettings, secret: PairSecret) throws -> PairSecret {
        let data = try secret.data(
            peer: peer, record: HostRecord(owner: owner, settings: settings, access: access))
        #expect(data.range(of: Data(phrase.utf8)) == nil)
        #expect(throws: (any Error).self) { try PairSecret.decode(data, host: false) }
        return try PairSecret.decode(data, host: true).1
    }
    let latest = try snapshot(settings, secret: paired)
    let restored = try #require(RemoteStandby.restore(latest, owner: owner))
    #expect(restored.salt == gate.salt && restored.saved && restored.automatic)
    #expect(restored.allows(latest, peer: peer, settings: settings))
    #expect(!restored.allows(paired, peer: peer, settings: settings))
    #expect(RemoteStandby.restore(latest, owner: String(repeating: "1", count: 64)) == nil)
    #expect(try RemoteStandby.restore(snapshot(settings, secret: PairSecret()), owner: owner) == nil)
    var changed = settings
    changed.display = UUID()
    #expect(try RemoteStandby.restore(snapshot(changed, secret: paired), owner: owner) == nil)
    changed = settings
    changed.remote = true
    #expect(try RemoteStandby.restore(snapshot(changed, secret: paired), owner: owner) == nil)
    changed = settings
    changed.fastConnect = false
    #expect(try RemoteStandby.restore(snapshot(changed, secret: paired), owner: owner) == nil)
    access.enabled = false
    #expect(try RemoteStandby.restore(snapshot(settings, secret: paired), owner: owner) == nil)
    access.enabled = true
    access.remaining = 0
    #expect(try RemoteStandby.restore(snapshot(settings, secret: paired), owner: owner) == nil)
    access.remaining = 4
    #expect(try RemoteStandby.restore(snapshot(settings, secret: paired), owner: owner) == nil)
    let temporary = try RemoteStandby(
        publicKey: TestSigner.publicKey(phrase), peer: peer, pairing: paired, display: #require(settings.display),
        hours: 4, automatic: true, localOnly: true)
    #expect(throws: (any Error).self) { try temporary.record(owner: owner) }
}

#if os(macOS)
    @Test(.enabled(if: ProcessInfo.processInfo.environment["HORIZON_TEST_KEYCHAIN"] == "1"))
    func savedDesktopIncludesReadOnlyMonitorAndHonorsPauseAndRevocation() throws {
        let (peer, owner, _, _, phrase, _) = try accessFixture()
        var settings = ViewerSettings().remembering(isNewPair: true, reuseDisplay: true)
        settings.display = UUID()
        let fresh = PairSecret()
        try fresh.persist(peer: peer, host: true, record: HostRecord(owner: owner, settings: settings))
        var grants = [UUID]()
        defer {
            for id in grants { HealthSharing.allow(id, enabled: false) }
            try? PairSecret.discard(host: true, peer: peer)
        }
        func reload() throws -> PairSecret { try #require(PairSecret.restore(host: true, peer: peer)?.1) }
        let granted = try RemoteStandby(
            publicKey: TestSigner.publicKey(phrase), peer: peer, pairing: reload(),
            display: #require(settings.display), hours: nil, automatic: true
        ).save(owner: owner)
        let initial = try #require(reload().statusApproval)
        grants.append(initial)
        #expect(HealthSharing.permitted(initial, access: .locked))
        #expect(HealthSharing.monitoring(initial))
        #expect(!HealthSharing.permitted(initial, access: .blocked))
        #expect(!DevicePermissions(initial).power)
        let app = try #require(HomeCheck(name: "Player", target: .app("example.player")))
        let hidden = try #require(HomeCheck(name: "Hidden", target: .app("example.hidden")))
        let file = try #require(HomeCheck(name: "Private", target: .completionFile("/tmp/results", 24)))
        let items = [app, hidden, file]
        let defaults = UserDefaults.standard
        let before = defaults.data(forKey: HomeCheck.storageKey)
        defer { defaults.set(before, forKey: HomeCheck.storageKey) }
        defaults.set(try HomeCheck.archive(items), forKey: HomeCheck.storageKey)
        HealthSharing.setAppSync(true, grant: initial)
        #expect(HealthSharing.setLabel("Radio", check: app.id, grant: initial))
        #expect(HealthSharing.setLabel(nil, check: hidden.id, grant: initial, excludeFromSync: true))
        #expect(HealthSharing.setLabel("Report", check: file.id, grant: initial))
        settings.sound.toggle()
        try reload().update(peer: peer, owner: owner, settings: settings)
        #expect(try reload().statusApproval == initial)
        #expect(HealthSharing.sharedLabels(for: initial, entries: items).count == 2)
        try granted.turnOff()
        #expect(HealthSharing.sharedLabels(for: initial, entries: items).isEmpty)
        // Saving an unrelated edit while paused must keep the pending choices.
        DevicePermissions(initial).apply(to: initial, enabled: false, control: false, access: .desktop)
        #expect(!HealthSharing.allowed(initial))
        let resumed = try RemoteStandby.enable(reload(), owner: owner)
        let next = try #require(reload().statusApproval)
        grants.append(next)
        #expect(next != initial && HealthSharing.whileLocked(next))
        #expect(!HealthSharing.allowed(initial))
        #expect(HealthSharing.syncsApps(next))
        #expect(HealthSharing.sharedLabels(for: next, entries: items) == [app.id.uuidString: "Radio"])
        #expect(!HealthSharing.syncsApps(initial))
        HealthSharing.allow(next, enabled: false)
        try resumed.turnOff()
        _ = try RemoteStandby.enable(reload(), owner: owner)
        let last = try #require(reload().statusApproval)
        grants.append(last)
        #expect(!HealthSharing.allowed(last))
        #expect(!HealthSharing.syncsApps(last))
    }

    @Test func monitoringIntentRequiresNewRememberedDisplay() {
        let old = ViewerSettings()
        #expect(old.remembering(isNewPair: false, reuseDisplay: true).monitorOnEnrollment == nil)
        #expect(old.remembering(isNewPair: true).monitorOnEnrollment == nil)
        var new = old.remembering(isNewPair: true, reuseDisplay: true)
        #expect(new.monitorOnEnrollment == true)
        new.fastConnect = false
        #expect(new.normalized().monitorOnEnrollment == nil)
    }

    /// Opt-in integration test. Writes only a new random peer under the
    /// test runner's own service, then deletes that exact item.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["HORIZON_TEST_KEYCHAIN"] == "1"))
    func remoteAccessSurvivesRelaunchAndHonorsRevocation() throws {
        let (peer, owner, settings, paired, phrase, gate) = try accessFixture()
        try paired.persist(peer: peer, host: true, record: HostRecord(owner: owner, settings: settings))
        defer { try? PairSecret.discard(host: true, peer: peer) }
        func reload() throws -> PairSecret {
            try #require(PairSecret.restore(host: true, peer: peer)?.1)
        }
        let initial = try gate.save(owner: owner)
        #expect(try reload().statusApproval.map(HealthSharing.allowed) == false)
        initial.cancel()
        let restored = try #require(RemoteStandby.restore(reload(), owner: owner))
        let ticket = Data(repeating: 11, count: 32)
        let proof = try TestSigner.proof(phrase, salt: initial.salt, ticket: ticket)
        #expect(restored.verify(proof, ticket: ticket))
        #expect(!restored.verify(proof, ticket: Data(repeating: 12, count: 32)))
        var prefs = settings
        prefs.control = true
        try paired.update(peer: peer, owner: owner, settings: prefs)
        let afterRestart = try #require(RemoteStandby.restore(reload(), owner: owner))
        #expect(afterRestart.remaining == 2 && afterRestart.salt == initial.salt)
        try afterRestart.turnOff()
        let paused = try reload()
        #expect(paused.hasBiometricGrant && !paused.remoteAccessOn)
        #expect(RemoteStandby.restore(paused, owner: owner) == nil)
        let resumed = try RemoteStandby.enable(paused, owner: owner)
        #expect(resumed.salt == restored.salt && resumed.remaining == 2)
        try afterRestart.turnOff()
        #expect(try reload().remoteAccessOn)
        #expect(!restored.verify(proof, ticket: ticket))
        #expect(!resumed.verify(Data(), ticket: ticket))
        let last = try #require(RemoteStandby.restore(reload(), owner: owner))
        #expect(last.remaining == 1)
        #expect(!last.verify(Data(), ticket: ticket))
        #expect(try !reload().hasBiometricGrant)
        let another = try RemoteStandby(
            publicKey: TestSigner.publicKey(phrase), peer: peer, pairing: reload(),
            display: #require(prefs.display), hours: nil, automatic: true, localOnly: true
        ).save(owner: owner)
        #expect(another.salt != initial.salt)
        try another.turnOff()
        try reload().forgetBiometricGrant(owner: owner)
        #expect(try !reload().hasBiometricGrant)
        _ = try RemoteStandby(
            publicKey: TestSigner.publicKey(phrase), peer: peer, pairing: reload(),
            display: #require(prefs.display), hours: nil, automatic: true, localOnly: true
        ).save(owner: owner)
        prefs.display = nil
        try paired.update(peer: peer, owner: owner, settings: prefs)
        #expect(try !reload().hasBiometricGrant)
        try PairSecret.discard(host: true, peer: peer)
        #expect(try PairSecret.restore(host: true, peer: peer) == nil)
    }
#endif

@Test func legacyCredentialRetiresWithoutLosingPair() throws {
    let (peer, owner, settings, pair, _, gate) = try accessFixture()
    let access = try gate.record(owner: owner)
    let record = HostRecord(owner: owner, settings: settings, access: access)
    let bytes = try pair.data(peer: peer, record: record)
    var json = try #require(JSONSerialization.jsonObject(with: bytes.dropFirst(96)) as? [String: Any])
    var legacy = try #require(json["access"] as? [String: Any])
    legacy.removeValue(forKey: "publicKey")
    legacy["derived"] = Data(repeating: 1, count: 32).base64EncodedString()
    json["access"] = legacy
    let restored = try PairSecret.decode(
        bytes.prefix(96) + JSONSerialization.data(withJSONObject: json), host: true
    ).1
    #expect(restored.matches(pair))
    #expect(restored.settings(for: owner) == settings)
    #expect(!restored.remoteAccessOn && !restored.hasBiometricGrant)
    #expect(RemoteStandby.restore(restored, owner: owner) == nil)
}

@Test func localApprovalIsScopedToDeviceAndSource() throws {
    let (peer, owner, initial, secret, _, _) = try accessFixture()
    var settings = initial
    let selected = try #require(settings.display)
    #expect(settings.canRememberConnection(selected: selected, localApproval: true, alreadyBound: false))
    #expect(!settings.canRememberConnection(selected: UUID(), localApproval: true, alreadyBound: false))
    #expect(!settings.canRememberConnection(selected: selected, localApproval: false, alreadyBound: false))
    #expect(!settings.canRememberConnection(selected: selected, localApproval: true, alreadyBound: true))
    #expect(!secret.canEnrollLocally(owner: owner))
    func load(_ preferences: ViewerSettings, requiresOwner: Bool? = nil) throws -> PairSecret {
        let record = HostRecord(owner: owner, settings: preferences, requiresOwner: requiresOwner)
        return try PairSecret.decode(secret.data(peer: peer, record: record), host: true).1
    }
    settings.remote = true
    let eligible = try load(settings)
    #expect(eligible.canEnrollLocally(owner: owner))
    #expect(!eligible.canEnrollLocally(owner: peer))
    #expect(try !load(settings, requiresOwner: true).canEnrollLocally(owner: owner))
    settings.display = nil
    #expect(try !load(settings).canEnrollLocally(owner: owner))
    #expect(!settings.canRememberConnection(selected: nil, localApproval: true, alreadyBound: false))
    settings.display = ViewerSettings.phoneWorkspace
    #expect(try load(settings).settings(for: owner).usesWorkspace)
    #expect(try load(settings).canEnrollLocally(owner: owner))
    settings.fastConnect = false
    #expect(try !load(settings).canEnrollLocally(owner: owner))
    #expect(!settings.normalized().usesWorkspace)
}

@Test func firstBiometricApprovalUsesItsOwnChallenge() throws {
    let salt = Data(repeating: 11, count: 32)
    let ticket = Data(repeating: 23, count: 32)
    let signer = try TestSigner.key("alice")
    let key = signer.publicKey.x963Representation
    let signature = try signer.signature(
        for: RemoteStandby.enrollmentChallenge(ticket, salt: salt)
    ).rawRepresentation
    #expect(RemoteStandby.validateEnrollment(key: key, signature: signature, ticket: ticket, salt: salt))
    #expect(!RemoteStandby.validateEnrollment(key: key, signature: signature, ticket: salt, salt: salt))
    #expect(!RemoteStandby.validateEnrollment(key: key, signature: signature, ticket: ticket, salt: ticket))
    let other = try TestSigner.publicKey("bob")
    #expect(!RemoteStandby.validateEnrollment(key: other, signature: signature, ticket: ticket, salt: salt))
    let reconnect = try TestSigner.proof("alice", salt: salt, ticket: ticket)
    #expect(!RemoteStandby.validateEnrollment(key: key, signature: reconnect, ticket: ticket, salt: salt))
    for message: Command in [.firstBinding(salt), .bindingResponse(key, signature), .workspace(UUID(), .reveal)] {
        #expect(try JSONDecoder().decode(Command.self, from: JSONEncoder().encode(message)) == message)
    }
}

#if os(macOS)
    @Test(.enabled(if: ProcessInfo.processInfo.environment["HORIZON_TEST_KEYCHAIN"] == "1"))
    func savedWorkspaceBindsOnceAndPauseSurvivesRefresh() throws {
        let (peer, owner, initial, pair, phrase, _) = try accessFixture()
        var settings = initial
        settings.remote = true
        settings.sound = true
        settings.voice = true
        settings.control = true
        try pair.persist(peer: peer, host: true, record: HostRecord(owner: owner, settings: settings))
        defer { try? PairSecret.discard(host: true, peer: peer) }
        func reload() throws -> PairSecret { try #require(PairSecret.restore(host: true, peer: peer)?.1) }
        let original = try reload()
        try original.replaceWithWorkspace(owner: owner)
        #expect(throws: (any Error).self) { try original.replaceWithWorkspace(owner: owner) }
        let workspace = try reload()
        let prefs = workspace.settings(for: owner)
        #expect(prefs.control && prefs.usesWorkspace && !prefs.voice && !prefs.sound)
        let first = try RemoteStandby(
            publicKey: TestSigner.publicKey(phrase), peer: peer, pairing: workspace,
            display: ViewerSettings.phoneWorkspace, hours: nil, automatic: true)
        let saved = try first.save(owner: owner, firstBinding: true)
        #expect(try !reload().canEnrollLocally(owner: owner))
        #expect(try saved.allows(reload(), peer: peer, settings: prefs))
        #expect(!saved.allows(original, peer: peer, settings: settings))
        try saved.turnOff()
        let paused = try reload()
        #expect(!paused.canEnrollLocally(owner: owner))
        #expect(RemoteStandby.restore(paused, owner: owner) == nil)
        try paused.forgetBiometricGrant(owner: owner)
        #expect(try !reload().canEnrollLocally(owner: owner))
        #expect(throws: (any Error).self) { try first.save(owner: owner, firstBinding: true) }
    }
#endif

#if os(macOS)
    @Test(.enabled(if: ProcessInfo.processInfo.environment["HORIZON_TEST_KEYCHAIN"] == "1"))
    func freshHealthOnlyPairSurvivesRelaunchAndRejectsDesktop() throws {
        let (peer, owner, _, pair, phrase, _) = try accessFixture()
        let settings = ViewerSettings.monitorSettings
        try pair.persist(peer: peer, host: true, record: HostRecord(owner: owner, settings: settings))
        defer { try? PairSecret.discard(host: true, peer: peer) }
        func reload() throws -> PairSecret { try #require(PairSecret.restore(host: true, peer: peer)?.1) }
        let initial = try reload()
        #expect(!initial.canEnrollLocally(owner: owner))
        let id = try RemoteStandby.saveMonitor(
            pair: initial, owner: owner, peer: peer, key: TestSigner.publicKey(phrase))
        defer { HealthSharing.allow(id, enabled: false) }
        #expect(HealthSharing.whileLocked(id))
        #expect(HealthSharing.monitoring(id))
        #expect(!DevicePermissions(id).power)
        let saved = try reload()
        let gate = try #require(RemoteStandby.restore(saved, owner: owner))
        #expect(saved.statusApproval == id && gate.allows(saved, peer: peer, settings: settings))
        let ticket = Data(repeating: 7, count: 32)
        let desktop = try TestSigner.proof(phrase, salt: gate.salt, ticket: ticket)
        #expect(!gate.verify(desktop, ticket: ticket))
        #expect(gate.remaining == 3)
        let proof = try TestSigner.key(phrase).signature(
            for: RemoteStandby.challenge(ticket, salt: gate.salt, statusOnly: true)
        ).rawRepresentation
        #expect(gate.verify(proof, ticket: ticket, statusOnly: true))
        #expect(
            gate.retryDeadline(
                afterInterruption: true, secret: saved, peer: peer, settings: settings, selectedDisplay: nil)
                == nil)
        #expect(throws: (any Error).self) { try saved.replaceWithWorkspace(owner: owner) }
        try gate.turnOff()
        #expect(try !reload().remoteAccessOn)
        #expect(!gate.verify(proof, ticket: ticket, statusOnly: true))
    }
#endif
