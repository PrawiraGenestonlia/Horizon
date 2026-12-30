import Foundation
import Vision

// A running process and a toolbar are both possible even when SwiftUI
// has laid out an empty Home view. Check what the simulator rendered.
guard CommandLine.arguments.count > 1 else { exit(2) }
for path in CommandLine.arguments.dropFirst() {
    let text = VNRecognizeTextRequest()
    text.recognitionLevel = .accurate
    text.recognitionLanguages = ["en-US"]
    // Keep UI smoke checks runnable on hosts without an active display.
    if #available(macOS 14, *) {
        for (stage, devices) in try text.supportedComputeStageDevices {
            for case let .cpu(cpu) in devices { text.setComputeDevice(.cpu(cpu), for: stage) }
        }
    }
    let image = VNImageRequestHandler(url: URL(fileURLWithPath: path))
    try image.perform([text])
    let words = (text.results ?? []).compactMap { $0.topCandidates(1).first?.string }
        .joined(separator: " ").lowercased()
    guard words.contains("pair your mac"), words.contains("scan mac code") else {
        print("First launch failed. Inspect \(path) for the pairing heading and primary action.")
        exit(1)
    }
    // Unsigned builds can render the normal first-run actions while failing
    // to read trusted devices. A visible action alone is insufficient.
    guard !words.contains("keychain"), !words.contains("open trusted devices") else {
        print("First launch failed. Check Keychain access and rebuild with Tools/ios.sh.")
        exit(1)
    }
    print("First launch passed for \(URL(fileURLWithPath: path).lastPathComponent).")
}
