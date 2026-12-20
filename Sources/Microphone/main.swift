// Separate audio process. Its only source is the parent app's dedicated PCM pipe.
// The process tap cannot include other Horizon windows or another app's output.
import CoreAudio
import Foundation
import HorizonKit

struct RouteError: Error {
    let step: String
    let status: OSStatus
}
func requireOK(_ result: OSStatus, _ step: String) throws {
    if result != noErr { throw RouteError(step: step, status: result) }
}

func property(
    _ selector: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal
) -> AudioObjectPropertyAddress {
    AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
}

func createTap() throws -> (AudioObjectID, AudioObjectID) {
    var pid = getpid()
    var process: AudioObjectID = 0
    var addr = property(kAudioHardwarePropertyTranslatePIDToProcessObject)
    var size = UInt32(MemoryLayout.size(ofValue: process))
    try requireOK(
        AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject), &addr, UInt32(MemoryLayout.size(ofValue: pid)), &pid, &size,
            &process), "process")
    guard process != kAudioObjectUnknown else { throw RouteError(step: "no process", status: -1) }
    let tap = CATapDescription(monoMixdownOfProcesses: [process])
    tap.name = "Horizon Voice"
    tap.isPrivate = false
    tap.isProcessRestoreEnabled = false
    tap.muteBehavior = .muted
    var tapID: AudioObjectID = 0
    try requireOK(AudioHardwareCreateProcessTap(tap, &tapID), "tap")
    return (tapID, process)
}

func publish(_ tapID: AudioObjectID) throws -> AudioObjectID {
    var addr = property(kAudioTapPropertyUID)
    var uid: CFString = "" as CFString
    var size = UInt32(MemoryLayout<CFString>.size)
    try withUnsafeMutablePointer(to: &uid) { ptr in
        try requireOK(AudioObjectGetPropertyData(tapID, &addr, 0, nil, &size, ptr), "tap UID")
    }
    guard !(uid as String).isEmpty else { throw RouteError(step: "invalid tap", status: -1) }
    let spec: [String: Any] = [
        kAudioAggregateDeviceNameKey: "Horizon Microphone",
        kAudioAggregateDeviceUIDKey: "Horizon.voice." + UUID().uuidString,
        kAudioAggregateDeviceIsPrivateKey: false,
        kAudioAggregateDeviceTapListKey: [
            [kAudioSubTapUIDKey: uid as String, kAudioSubTapDriftCompensationKey: true]
        ],
    ]
    var device: AudioObjectID = 0
    try requireOK(AudioHardwareCreateAggregateDevice(spec as CFDictionary, &device), "microphone")
    return device
}

func routed(_ tap: AudioObjectID, _ device: AudioObjectID, _ process: AudioObjectID) -> Bool {
    var desc: CATapDescription? = nil
    var addr = property(kAudioTapPropertyDescription)
    var size = UInt32(MemoryLayout.size(ofValue: desc))
    let status = withUnsafeMutablePointer(to: &desc) {
        AudioObjectGetPropertyData(tap, &addr, 0, nil, &size, $0)
    }
    guard status == noErr, let desc, desc.muteBehavior == .muted, !desc.isExclusive, desc.processes == [process]
    else { return false }
    addr = property(kAudioAggregateDevicePropertyActiveSubDeviceList)
    guard AudioObjectGetPropertyDataSize(device, &addr, 0, nil, &size) == noErr, size == 0 else { return false }
    addr = property(kAudioDevicePropertyStreams, kAudioObjectPropertyScopeInput)
    return AudioObjectGetPropertyDataSize(device, &addr, 0, nil, &size) == noErr
        && size == MemoryLayout<AudioStreamID>.size
}

func run() throws {
    guard isatty(STDIN_FILENO) == 0, CommandLine.arguments.dropFirst().first == "--voice" else { return }
    // Register an audio client before looking up its process object. No PCM is
    // accepted until the muted tap and its input-only device are both ready.
    let player = try Playback()
    let (tap, process) = try createTap()
    defer { AudioHardwareDestroyProcessTap(tap) }
    let mic = try publish(tap)
    defer { AudioHardwareDestroyAggregateDevice(mic) }
    defer { player.stop() }
    for _ in 0..<40 {
        if routed(tap, mic, process) { break }
        Thread.sleep(forTimeInterval: 0.025)
    }
    guard routed(tap, mic, process) else { throw RouteError(step: "verify", status: -1) }
    print("READY \(mic)")
    fflush(stdout)
    var pending = Data()
    let input = FileHandle.standardInput
    while let part = try input.read(upToCount: 4096), !part.isEmpty {
        pending.append(part)
        while pending.count >= 2 {
            let n = Int(pending[pending.startIndex]) * 256 + Int(pending[pending.startIndex + 1])
            guard n <= 3840, n.isMultiple(of: 2) else { return }
            guard pending.count >= n + 2 else { break }
            guard routed(tap, mic, process) else { return }
            player.play(n == 0 ? nil : Data(pending.dropFirst(2).prefix(n)))
            pending.removeFirst(n + 2)
        }
    }
}

do { try run() } catch {
    FileHandle.standardError.write(Data("Horizon microphone setup failed: \(error)\n".utf8))
    exit(1)
}
