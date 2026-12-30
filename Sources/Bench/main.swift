import Foundation
import HorizonKit
import os

func require(_ ok: Bool, _ message: String) {
    if !ok {
        print("FAIL", message)
        exit(1)
    }
}

if CommandLine.arguments.count == 3 && CommandLine.arguments[1] == "--lan-check" {
    let device = try DeviceIdentity.temporary()
    let phrase = PairSecret()
    let discover = ViewerBrowser(secret: phrase, mac: device.fingerprint)
    let url = URL(filePath: CommandLine.arguments[2])
    let value = Invitation.payload(pin: device.fingerprint, phrase: phrase.phrase, macInitiates: true)
    try value.write(to: url, atomically: true, encoding: .utf8)
    for _ in 0..<900 {
        if discover.match != nil { break }
        Thread.sleep(forTimeInterval: 0.1)
    }
    guard let viewer = discover.match else {
        print(discover.error ?? "No authenticated discovery reply")
        exit(2)
    }
    discover.stop()
    print("Matched encrypted viewer reply")
    let host = try PrivateSession(
        identity: device, peer: viewer.pin, address: viewer.address,
        host: true, secret: phrase, port: viewer.port, macInitiates: true)
    var approved = false
    var lastHint: String?
    for _ in 0..<650 {
        if let hint = host.connectionHint, hint != lastHint {
            print(hint)
            lastHint = hint
        }
        Thread.sleep(forTimeInterval: 0.1)
        if host.phase == .approval && !approved {
            print("Verified viewer, checking idle connection")
            approved = true
            host.approve()
        }
        if case .ended(let error) = host.phase {
            print(error)
            break
        }
        if host.phase == .active && host.statistics.megabits != nil { break }
    }
    require(host.phase == .active && host.frames == 0 && !host.controlEnabled, "idle session privacy")
    host.stop()
    print("Waiting for display, zero frames sent")
    exit(0)
}

if CommandLine.arguments.count == 3 && ["--tls-probe", "--mac-initiates"].contains(CommandLine.arguments[1]) {
    let dir = URL(filePath: CommandLine.arguments[2])
    let peer = try String(contentsOf: dir.appending(path: "client.pin"), encoding: .utf8)
    let device = try DeviceIdentity.temporary()
    let phrase = try PairSecret(phrase: String(contentsOf: dir.appending(path: "test.phrase"), encoding: .utf8))
    try FileManager.default.removeItem(at: dir.appending(path: "test.phrase"))
    let reverse = CommandLine.arguments[1] == "--mac-initiates"
    func exchange() throws {
        try device.fingerprint.write(to: dir.appending(path: "host.pin"), atomically: true, encoding: .utf8)
    }
    if reverse {
        try exchange()
        // The simulator may be cold, so wait for the specific listener rather
        // than racing its launch. A previous marker cannot satisfy this run.
        let marker = dir.appending(path: "listener-ready")
        var ready = false
        for _ in 0..<150 {
            if (try? String(contentsOf: marker, encoding: .utf8)) == peer {
                ready = true
                break
            }
            Thread.sleep(forTimeInterval: 0.1)
        }
        require(ready, "simulator listener did not become ready")
    }
    let maximum = ProcessInfo.processInfo.environment["HORIZON_TEST_MAX"] == "1"
    let native = ProcessInfo.processInfo.environment["HORIZON_TEST_NATIVE"] == "1"
    let size =
        native
        ? StreamQuality.bestLocal(width: 3024, height: 1964, logical: CGSize(width: 1512, height: 982)) : .uhd
    let host = try PrivateSession(
        identity: device, peer: peer, address: "127.0.0.1", host: true, secret: phrase, macInitiates: reverse,
        quality: maximum ? size : .hd)
    if maximum { host.tuneVideo(cap: StreamPolicy.localLimit, fps: 60, maximum: true) }
    if !reverse {
        Thread.sleep(forTimeInterval: 0.3)
        try exchange()
    }
    let voice = OSAllocatedUnfairLock(initialState: 0)
    var granted = false
    let backgroundSeconds = min(
        290, max(0, Int(ProcessInfo.processInfo.environment["HORIZON_TEST_BACKGROUND"] ?? "") ?? 0))
    let switched = backgroundSeconds > 0
    var returnedFrames: Int?
    var pausedFrames: Int?
    var pausedTicks = 0
    for _ in 0..<(switched ? 240 + 10 * backgroundSeconds : 120) {
        if switched {
            if host.viewerPaused {
                pausedTicks += 1
                if pausedTicks == 15 { pausedFrames = host.frames }
                if let pausedFrames { require(host.frames == pausedFrames, "media stopped while parked") }
            }
            if let returnedFrames, host.frames > returnedFrames + 10 { break }
            if returnedFrames == nil,
                (try? String(contentsOf: dir.appending(path: "viewer-returned"), encoding: .utf8)) == peer
            {
                returnedFrames = host.frames
            }
        }
        Thread.sleep(forTimeInterval: 0.1)
        if host.phase == .approval {
            if ProcessInfo.processInfo.environment["HORIZON_TEST_COMPARE"] == "1" {
                // Keep the synthetic code visible for two simulator snapshots.
                Thread.sleep(forTimeInterval: 4.5)
                require(host.frames == 0 && !host.controlEnabled, "screen stayed private during comparison")
            }
            host.approve()
        }
        if host.frames > 5 && !granted {
            granted = true
            host.allowControl(true)
            host.receiveVoice { data in
                if let data, data == Data(repeating: 0x02, count: 960) { voice.withLock { $0 += 1 } }
            }
        }
        if case .ended(let reason) = host.phase {
            print(reason)
            break
        }
    }
    if maximum {
        let metrics = host.statistics
        require(metrics.targetMbps == StreamPolicy.localLimit && metrics.localVideo, "local Max target")
        if native { require(metrics.nativeAllowed && metrics.videoSize == size, "viewer negotiated native video") }
        print(
            "Max test ·", size.dimensions, "· encoder target", metrics.targetMbps ?? 0, "Mbps · last window",
            Int(metrics.fps.rounded()), "fps")
    }
    print("Acknowledged", host.frames)
    print("Synthetic input events", host.inputCount, "voice blocks", voice.withLock { $0 })
    if switched {
        // Resigning active may add key releases. It must not create another
        // viewer, send a second voice block or explicitly disconnect.
        require(
            pausedTicks >= (backgroundSeconds - 4) * 9 && !host.viewerPaused,
            "session held across the normal media timeout")
        require(host.phase == .active && !host.interrupted, "same live session after app switch")
        require(returnedFrames.map { host.frames > $0 + 10 } == true, "new frames after return")
        require(host.inputCount >= 6 && voice.withLock { $0 } == 1, "input and microphone lifecycle")
        print(
            "Viewer returned to the original stream after \(backgroundSeconds) seconds and acknowledged new video."
        )
    } else {
        require(host.inputCount == 6 && voice.withLock { $0 } == 1, "return path")
    }
    host.stop()
    require(host.frames > 30, "simulator TLS path")
    exit(0)
}

// Exercise real local connections, not just the state machine. This fixture
// never chooses a display or enables actual input and uses only loopback.
if CommandLine.arguments.count == 3, CommandLine.arguments[1] == "--cycles" {
    guard let count = Int(CommandLine.arguments[2]), (1...1000).contains(count) else { exit(2) }
    let a = try DeviceIdentity.temporary()
    let b = try DeviceIdentity.temporary()
    let secret = PairSecret()
    func until(_ condition: () -> Bool) -> Bool {
        let end = ContinuousClock.now.advanced(by: .seconds(8))
        while ContinuousClock.now < end {
            if condition() { return true }
            Thread.sleep(forTimeInterval: 0.015)
        }
        return false
    }
    func cycle(_ n: Int) throws {
        let port = UInt16(53000 + n)
        let maxVideo = n.isMultiple(of: 10)
        let viewer = try PrivateSession(
            identity: b, peer: a.fingerprint, address: "127.0.0.1", host: false,
            secret: secret, port: port, macInitiates: true)
        defer { viewer.stop() }
        require(until { viewer.waitingPort == port }, "viewer readiness")
        let host = try PrivateSession(
            identity: a, peer: b.fingerprint, address: "127.0.0.1", host: true,
            secret: secret, port: port, macInitiates: true, quality: maxVideo ? .uhd : .hd)
        if maxVideo { host.tuneVideo(cap: 120, fps: 60, maximum: true) }
        defer { host.stop() }
        require(until { host.phase == .approval && viewer.confirmationCode != nil }, "verification")
        require(
            viewer.confirmationCode == host.confirmationCode && viewer.frames == 0 && !host.controlEnabled,
            "privacy before approval")
        host.approve()
        require(until { viewer.frames >= 3 && host.frames >= 2 }, "live playback")
        if maxVideo {
            require(host.statistics.targetMbps == 120 && viewer.statistics.resolution == "4K", "Max video")
            let start = host.frames
            host.tuneVideo(cap: 40, fps: 30)
            require(
                until { host.frames >= start + 4 && host.statistics.targetMbps == 40 }, "drain and change preset")
            host.tuneVideo(cap: 120, fps: 60, maximum: true)
            require(until { host.frames >= start + 9 && host.statistics.targetMbps == 120 }, "resume Max")
        }
        require(!viewer.controlEnabled && !host.controlEnabled, "no control carried over")
        if n.isMultiple(of: 2) { viewer.detach() } else { host.detach() }
        require(
            until {
                if case .ended = host.phase, case .ended = viewer.phase { return true }
                return false
            }, "teardown")
    }
    for n in 1...count {
        try autoreleasepool { try cycle(n) }
        if n.isMultiple(of: 10) { print("Completed", n, "loopback connections") }
    }
    print("PASS", count, "fresh loopback sessions")
    exit(0)
}

// One continuous synthetic display. Printing progress alone is not enough:
// a frozen pipeline must fail even if it decoded frames before stalling.
let smoke = CommandLine.arguments.contains("--smoke")
let seconds = smoke ? 3 : Int(CommandLine.arguments.last ?? "") ?? 60
let engine = try Pipeline(mode: smoke ? .faultTest : .normal, verify: true)
var decoded = 0
var stalled = 0
for i in 1...max(1, seconds) {
    Thread.sleep(forTimeInterval: 1)
    let s = engine.stats
    print("second \(i) decoded \(s.decoded) level \(s.level)")
    stalled = s.decoded == decoded ? stalled + 1 : 0
    decoded = s.decoded
    if !smoke { require(stalled < 5, "no decoded frames for five samples") }
    if s.failure != nil { break }
}
let s = engine.stats
print(s.summary)
require(s.failure == nil && s.decoded >= 10 && s.checksumChanges > 5 && s.highWater <= 2, "video")
require(s.tones >= s.decoded && s.level > 0.01, "audio")
if smoke {
    require(s.highWater == 2 && s.stale > 0 && s.lost > 1 && s.resyncs >= 2 && s.decoded > 30, "recovery")
    engine.interrupt()
    Thread.sleep(forTimeInterval: 0.2)
    require(engine.stats.failure != nil, "disconnect")
    let next = try Pipeline(verify: true)
    Thread.sleep(forTimeInterval: 1)
    require(next.stats.decoded > 5 && next.stats.tones > 5, "restart")
    next.stop()
    print("PASS stall, loss, disconnect and fresh session")
}
engine.stop()
