import CryptoKit
import Foundation

// Test credentials only. This does not issue, import or modify Horizon pairings.
struct Fixture {
    let role: UInt8
    let setup: UInt16
    let directory: URL
    let secret: SymmetricKey
    let fault: String

    init(directory: URL, role: UInt8, setup: UInt16, fault: String) throws {
        self.directory = directory
        self.role = role
        self.setup = setup
        self.fault = fault
        let path = directory.appendingPathComponent("fixture")
        let bytes = try Data(contentsOf: path)
        try FileManager.default.removeItem(at: path)
        guard role < 2, bytes.count == 32 else { throw LabError.badFixture }
        secret = SymmetricKey(data: bytes)
    }

    func ticket(context: Data) -> Data {
        let lookup = HKDF<SHA256>.deriveKey(
            inputKeyMaterial: secret, salt: context,
            info: Data("DirectLab/v1/lookup".utf8), outputByteCount: 32)
        return lookup.withUnsafeBytes { Data($0) }
    }

    func mark(_ name: String, _ value: String = "") throws {
        try Data(value.utf8).write(to: directory.appendingPathComponent(name), options: .atomic)
    }

    func waitForShutdown() throws {
        try mark("joined")
        let signal = directory.appendingPathComponent("offline").path
        let until = ContinuousClock.now.advanced(by: .seconds(5))
        while !FileManager.default.fileExists(atPath: signal) {
            guard ContinuousClock.now < until else { throw LabError.setupTimeout }
            Thread.sleep(forTimeInterval: 0.01)
        }
    }
}

// Direction and purpose are separate. Both peers must echo a fresh challenge
// under the test credential before the synthetic stream can start.
private struct Channel {
    let socket: TrialSocket
    let outbound, inbound: SymmetricKey

    init(_ socket: TrialSocket, _ fixture: Fixture, purpose: String, context: Data) {
        self.socket = socket
        // Test the case where the device has only a matching ticket.
        let credential = fixture.fault == "ticket-only" ? SymmetricKey(size: .bits256) : fixture.secret
        func derive(_ role: UInt8) -> SymmetricKey {
            HKDF<SHA256>.deriveKey(
                inputKeyMaterial: credential, salt: context,
                info: Data("DirectLab/v1/\(purpose)/\(role)".utf8), outputByteCount: 32)
        }
        outbound = derive(fixture.role)
        inbound = derive(1 - fixture.role)
    }

    func send(_ bytes: Data) throws {
        guard let packet = try AES.GCM.seal(bytes, using: outbound).combined else { throw LabError.unavailable }
        try socket.write(packet)
    }

    func receive() throws -> Data? {
        guard let bytes = try socket.read(wait: 30), let box = try? AES.GCM.SealedBox(combined: bytes) else {
            return nil
        }
        return try? AES.GCM.open(box, using: inbound)
    }

    static func establish(_ socket: TrialSocket, _ fixture: Fixture, ticket: Data) throws -> Channel {
        let proof = Channel(socket, fixture, purpose: "proof", context: ticket)
        let mine = randomBytes(16)
        let deadline = ContinuousClock.now.advanced(by: .seconds(2))
        var echo = Data()
        while ContinuousClock.now < deadline {
            if fixture.fault == "silent" {
                Thread.sleep(forTimeInterval: 0.03)
                continue
            }
            try proof.send(mine + echo)
            guard let message = try proof.receive(), message.count == 16 || message.count == 32 else { continue }
            echo = message.prefix(16)
            if message.count == 32, message.suffix(16) == mine {
                try proof.send(mine + echo)
                let ordered = fixture.role == 0 ? mine + echo : echo + mine
                return Channel(socket, fixture, purpose: "media", context: ticket + ordered)
            }
        }
        throw LabError.noProof
    }
}

struct DirectTrial {
    static let frames: UInt64 = 12
    private static let chunk = 1100
    let fixture: Fixture

    func run() throws -> Frame? {
        let socket = try TrialSocket()
        let ticket = try socket.discover(setup: fixture.setup, role: fixture.role, deriveTicket: fixture.ticket)
        // The runner waits for the setup process to exit before releasing either peer.
        try fixture.waitForShutdown()
        let stream = try Channel.establish(socket, fixture, ticket: ticket)
        try fixture.mark("verified")
        if fixture.role == 0 {
            try host(stream)
            return nil
        }
        return try viewer(stream)
    }

    // Synthetic return traffic only. There is no OS input or audio playback.
    private func feedback(_ id: UInt64) -> Data {
        var ack = Data([0x41])
        ack.put(id)
        ack.put(UInt16(10 * id))
        ack.put(UInt16(5 * id))
        return ack
    }

    private func host(_ stream: Channel) throws {
        let source = try Scene(quality: .hd)
        let encoder = try Encoder(quality: .hd)
        for id in 1...Self.frames {
            let stamp = DispatchTime.now().uptimeNanoseconds
            let frame = try source.draw(id: id, stamp: stamp, speed: 1)
            let bytes = try encoder.compress(
                frame.buffer, id: id, stamp: stamp,
                force: id == 1, audio: Tone.samples(id)
            ).framed()
            for offset in stride(from: 0, to: bytes.count, by: Self.chunk) {
                var piece = Data()
                piece.put(id)
                piece.put(UInt32(offset))
                piece.put(UInt32(bytes.count))
                piece.append(bytes[offset..<min(offset + Self.chunk, bytes.count)])
                try stream.send(piece)
                usleep(300)
            }
            let deadline = ContinuousClock.now.advanced(by: .seconds(3))
            while true {
                guard ContinuousClock.now < deadline else { throw LabError.interrupted }
                if try stream.receive() == feedback(id) { break }
            }
            try fixture.mark("count", String(id))
            Thread.sleep(forTimeInterval: 0.04)
        }
    }

    private func viewer(_ stream: Channel) throws -> Frame? {
        let decoder = Decoder()
        var last: Frame?
        for id in 1...Self.frames {
            var bytes = Data()
            var total: Int?
            let deadline = ContinuousClock.now.advanced(by: .seconds(4))
            repeat {
                guard ContinuousClock.now < deadline else { throw LabError.interrupted }
                guard let part = try stream.receive(), part.count > 16, try part.read(0) == id else { continue }
                let offset = Int(try part.read(8) as UInt32)
                let length = Int(try part.read(12) as UInt32)
                guard (5...Packet.maximum + 4).contains(length), total == nil || total == length,
                    offset == bytes.count, part.count - 16 == min(Self.chunk, length - offset)
                else { throw LabError.badMedia }
                total = length
                bytes.append(part.dropFirst(16))
            } while total != bytes.count
            guard try bytes.read(0) == UInt32(bytes.count - 4) else { throw LabError.badMedia }
            let packet = try Packet.parse(Data(bytes.dropFirst(4)))
            guard packet.id == id, !packet.display, packet.quality == .hd,
                packet.audio == Tone.samples(id), let frame = try decoder.decode(packet)
            else { throw LabError.badMedia }
            last = frame
            try stream.send(feedback(id))
            try fixture.mark("count", String(id))
            if id == 1 && fixture.fault == "drop" { throw LabError.interrupted }
        }
        return last
    }
}
