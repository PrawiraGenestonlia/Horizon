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
        Thread.sleep(forTimeInterval: 0.8)
    }
    let host = try PrivateSession(
        identity: device, peer: peer, address: "127.0.0.1", host: true, secret: phrase, macInitiates: reverse)
    if !reverse {
        Thread.sleep(forTimeInterval: 0.3)
        try exchange()
    }
    let voice = OSAllocatedUnfairLock(initialState: 0)
    var granted = false
    for _ in 0..<120 {
        Thread.sleep(forTimeInterval: 0.1)
        if host.phase == .approval { host.approve() }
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
    print("Acknowledged", host.frames)
    print("Synthetic input events", host.inputCount, "voice blocks", voice.withLock { $0 })
    host.stop()
    if ProcessInfo.processInfo.environment["HORIZON_TEST_BACKGROUND"] == "1" {
        // Resigning active may add a key release to the six test messages.
        require(host.interrupted, "backgrounding the viewer must not send Disconnect")
        require(host.inputCount >= 6 && voice.withLock { $0 } == 1, "return path before suspension")
        print("Viewer backgrounded. Host observed transport loss without Disconnect.")
    } else {
        require(host.inputCount == 6 && voice.withLock { $0 } == 1, "return path")
    }
    require(host.frames > 30, "simulator TLS path")
    exit(0)
}

let smoke = CommandLine.arguments.contains("--smoke")
let seconds = smoke ? 3 : Int(CommandLine.arguments.last ?? "") ?? 60
let engine = try Pipeline(mode: smoke ? .faultTest : .normal, verify: true)
for i in 1...max(1, seconds) {
    Thread.sleep(forTimeInterval: 1)
    let s = engine.stats
    print("second \(i) decoded \(s.decoded) level \(s.level)")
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
