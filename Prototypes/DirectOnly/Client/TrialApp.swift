import Foundation

struct TrialResult: Sendable {
    let status: String
    let frame: Frame?

    static func run(directory: URL, role: UInt8, port: UInt16, fault: String) -> TrialResult {
        let result: TrialResult
        do {
            let fixture = try Fixture(directory: directory, role: role, setup: port, fault: fault)
            let last = try DirectTrial(fixture: fixture).run()
            result = TrialResult(status: "ok", frame: last)
        } catch let failure as LabError {
            result = TrialResult(status: failure.rawValue, frame: nil)
        } catch {
            result = TrialResult(status: "localFailure", frame: nil)
        }
        try? Data(result.status.utf8).write(to: directory.appendingPathComponent("result"), options: .atomic)
        return result
    }
}

#if os(macOS)
    @main
    struct TrialCommand {
        static func main() {
            let args = CommandLine.arguments
            guard args.count == 5, let role = UInt8(args[2]), let port = UInt16(args[3]) else { exit(2) }
            let result = TrialResult.run(directory: URL(filePath: args[1]), role: role, port: port, fault: args[4])
            if result.status != "ok" { exit(1) }
        }
    }
#elseif targetEnvironment(simulator)
    import CoreImage
    import SwiftUI

    @main
    struct TrialApp: App {
        var body: some SwiftUI.Scene {
            WindowGroup { TrialView() }
        }
    }

    private struct TrialView: View {
        @State private var preview: CGImage?
        @State private var outcome: String?

        var body: some View {
            NavigationStack {
                List {
                    Section {
                        if let preview {
                            Image(decorative: preview, scale: 1)
                                .resizable().aspectRatio(contentMode: .fit)
                                .accessibilityLabel("Last decoded test frame")
                                .listRowInsets(EdgeInsets())
                        } else if let outcome {
                            Label(outcome, systemImage: "exclamationmark.triangle")
                        } else {
                            HStack {
                                ProgressView()
                                Text("Checking the direct path…")
                            }
                        }
                    } header: {
                        Text("Mac to iPhone Simulator")
                    }
                    if outcome == "ok" {
                        Section {
                            Label("Direct transfer complete", systemImage: "checkmark.circle.fill")
                                .foregroundStyle(.green)
                            LabeledContent("Setup service", value: "Offline during transfer")
                            LabeledContent("Connection", value: "Local UDP")
                            LabeledContent("Video", value: "1080p · H.264")
                        }
                        Section {
                            LabeledContent("Frames decoded", value: "\(DirectTrial.frames)")
                            LabeledContent("Audio blocks verified", value: "\(DirectTrial.frames)")
                            LabeledContent("Input replies sent", value: "\(DirectTrial.frames)")
                        } footer: {
                            Text("Synthetic screen, sound and pointer data. This test runs on one Mac.")
                        }
                    }
                }
                .navigationTitle("Direct link test")
                .navigationBarTitleDisplayMode(.inline)
            }
            .task {
                let args = CommandLine.arguments
                guard let index = args.firstIndex(of: "--lab"), index + 2 < args.count,
                    let port = UInt16(args[index + 1]), let id = UUID(uuidString: args[index + 2])
                else {
                    outcome = "Launch from the test runner."
                    return
                }
                let directory = FileManager.default.temporaryDirectory.appendingPathComponent(id.uuidString)
                let result = await Task.detached {
                    TrialResult.run(directory: directory, role: 1, port: port, fault: "none")
                }.value
                if let frame = result.frame {
                    let image = CIImage(cvPixelBuffer: frame.buffer)
                    preview = CIContext().createCGImage(image, from: image.extent)
                }
                outcome = result.status
            }
        }
    }
#endif
