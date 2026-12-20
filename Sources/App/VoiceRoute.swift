#if os(macOS)
    import Foundation
    import os

    /// A bounded, one-way audio path to a short-lived helper inside this bundle.
    /// Closing our pipe also shuts down its virtual input if the host app exits.
    final class VoiceRoute: @unchecked Sendable {
        private let child = Process()
        private let pipe = Pipe()
        private let ready = Pipe()
        private let writer = OSAllocatedUnfairLock<FileHandle?>(initialState: nil)
        private struct Unavailable: LocalizedError {
            var errorDescription: String? {
                "Horizon Microphone couldn’t start. Check audio capture access for Horizon and try again."
            }
        }
        func start() throws {
            let url = Bundle.main.bundleURL.appending(path: "Contents/Helpers/HorizonMicrophone")
            child.executableURL = url
            child.arguments = ["--voice"]
            child.standardInput = pipe
            child.standardOutput = ready
            let output = pipe.fileHandleForWriting
            let fd = output.fileDescriptor
            guard fcntl(fd, F_SETNOSIGPIPE, 1) == 0, fcntl(fd, F_SETFL, O_NONBLOCK) == 0 else {
                throw Unavailable()
            }
            try child.run()
            var descriptor = pollfd(
                fd: ready.fileHandleForReading.fileDescriptor, events: Int16(POLLIN), revents: 0)
            guard poll(&descriptor, 1, 6000) > 0, descriptor.revents & Int16(POLLIN) != 0,
                ready.fileHandleForReading.availableData.starts(with: Data("READY ".utf8)), child.isRunning
            else {
                try? output.close()
                throw Unavailable()
            }
            writer.withLock { $0 = output }
        }
        var running: Bool { child.isRunning && writer.withLock { $0 != nil } }
        func play(_ data: Data?) {
            let length = data?.count ?? 0
            guard length <= 3840, length.isMultiple(of: 2) else { return }
            let header = Data([UInt8(length >> 8), UInt8(length & 255)])
            let record = header + (data ?? Data())
            writer.withLock { handle in
                guard let sink = handle else { return }
                let n = record.withUnsafeBytes { Darwin.write(sink.fileDescriptor, $0.baseAddress, $0.count) }
                if n != record.count {
                    try? sink.close()
                    handle = nil
                }
            }
        }
        func stop() {
            writer.withLock { handle in
                try? handle?.close()
                handle = nil
            }
        }
        deinit { stop() }
    }
#endif
