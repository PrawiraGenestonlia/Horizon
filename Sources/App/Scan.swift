import AVFoundation
import CoreImage.CIFilterBuiltins
import SwiftUI
import Vision

#if SWIFT_PACKAGE
    import HorizonKit
#endif

struct DeviceCode: View, Equatable {
    let payload: String
    private static let context = CIContext(options: [.cacheIntermediates: false])
    private var qr: CGImage? {
        let code = CIFilter.qrCodeGenerator()
        code.message = Data(payload.utf8)
        code.correctionLevel = "M"
        guard let output = code.outputImage else { return nil }
        return Self.context.createCGImage(output, from: output.extent)
    }
    var body: some View {
        if let qr {
            Image(decorative: qr, scale: 1)
                .interpolation(.none).resizable().scaledToFit().frame(width: 238, height: 238)
                .padding(22).background(.white, in: .rect(cornerRadius: 16))
                .privacySensitive().accessibilityLabel("Horizon pairing code")
        }
    }
}

// Capture starts only inside the requested sheet. All frames stay on the
// capture queue and are discarded after local QR recognition.
private final class Reader: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    private var optical = OpticalReader()
    let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "Horizon.code-reader")
    private var completion: (@MainActor @Sendable (String?) -> Void)?
    private var progress: (@MainActor @Sendable (Bool) -> Void)?
    private var first = false
    func start(
        progress: @escaping @MainActor @Sendable (Bool) -> Void,
        _ done: @escaping @MainActor @Sendable (String?) -> Void
    ) {
        queue.async { [self] in
            #if os(iOS)
                let source = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)
            #else
                let source = AVCaptureDevice.default(for: .video)
            #endif
            guard let camera = source,
                let input = try? AVCaptureDeviceInput(device: camera),
                session.canAddInput(input)
            else {
                Task { @MainActor in done(nil) }
                return
            }
            session.addInput(input)
            let output = AVCaptureVideoDataOutput()
            guard session.canAddOutput(output) else {
                Task { @MainActor in done(nil) }
                return
            }
            output.alwaysDiscardsLateVideoFrames = true
            output.setSampleBufferDelegate(self, queue: queue)
            session.addOutput(output)
            self.progress = progress
            completion = done
            session.startRunning()
        }
    }
    func stop() {
        queue.async { [self] in
            completion = nil
            progress = nil
            session.stopRunning()
        }
    }
    func captureOutput(
        _ output: AVCaptureOutput, didOutput buffer: CMSampleBuffer, from connection: AVCaptureConnection
    ) {
        guard let done = completion, let pixels = buffer.imageBuffer else { return }
        let request = VNDetectBarcodesRequest()
        request.symbologies = [.qr]
        try? VNImageRequestHandler(cvPixelBuffer: pixels).perform([request])
        let part = request.results?.compactMap(\.payloadStringValue).first { $0.hasPrefix("HZ5|") }
        let code = part.flatMap { optical.read($0) }
        let waiting = optical.waitingForSecondPart()
        if code == nil, waiting != first, let progress {
            first = waiting
            Task { @MainActor in progress(waiting) }
        }
        guard let code else { return }
        completion = nil
        Task { @MainActor in done(code) }
    }
}

#if os(macOS)
    private struct CameraPreview: NSViewRepresentable {
        let reader: Reader
        func makeNSView(context: Context) -> NSView {
            let v = NSView()
            let layer = AVCaptureVideoPreviewLayer(session: reader.session)
            layer.videoGravity = .resizeAspectFill
            v.layer = layer
            v.wantsLayer = true
            return v
        }
        func updateNSView(_ view: NSView, context: Context) {}
    }
#else
    private final class CameraView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
    }
    private struct CameraPreview: UIViewRepresentable {
        let reader: Reader
        func makeUIView(context: Context) -> CameraView {
            let view = CameraView()
            let preview = view.layer as! AVCaptureVideoPreviewLayer
            preview.session = reader.session
            preview.videoGravity = .resizeAspectFill
            return view
        }
        func updateUIView(_ view: CameraView, context: Context) {}
    }
#endif

struct ScanSheet: View {
    let receive: (String) -> Void
    var title = "Point the camera at your Mac’s code"
    @Environment(\.scenePhase) private var phase
    @State private var reader = Reader()
    @State private var message: String?
    @State private var partial = false
    @State private var completed = false
    @State private var scanID = UUID()
    var body: some View {
        VStack(spacing: 16) {
            Text(title).font(.headline)
            Label(
                partial ? "Almost there. Hold steady…" : "Keep the code inside the frame.",
                systemImage: partial ? "checkmark.circle.fill" : "viewfinder"
            )
            .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
            if let message {
                Text(message).multilineTextAlignment(.center)
            } else {
                CameraPreview(reader: reader).id(scanID).aspectRatio(1, contentMode: .fit).clipShape(
                    .rect(cornerRadius: 22)
                )
                .overlay { ScanGuide(partial: partial) }
            }

        }.padding()
            #if os(macOS)
                .frame(width: 370, height: 402)
            #endif
            .task(id: scanID) {
                let token = scanID
                guard !completed, phase != .background else { return }
                let allowed = await AVCaptureDevice.requestAccess(for: .video)
                guard !Task.isCancelled else { return }
                guard allowed else {
                    message = "Camera access is off. Choose Advanced to pair manually."
                    return
                }
                guard scanID == token else { return }
                reader.start(progress: { value in
                    guard token == scanID, !completed else { return }
                    partial = value
                }) { code in
                    guard token == scanID, !completed else { return }
                    if let code {
                        completed = true
                        reader.stop()
                        #if os(iOS)
                            UINotificationFeedbackGenerator().notificationOccurred(.success)
                        #endif
                        receive(code)
                    } else {
                        message = "Camera unavailable. Use manual pairing."
                    }
                }
            }
            .onChange(of: phase) { old, new in
                guard !completed else { return }
                if new == .background {
                    reader.stop()
                    partial = false
                    scanID = UUID()
                } else if old == .background {
                    reader = Reader()
                    message = nil
                    scanID = UUID()
                }
            }
            .onDisappear {
                reader.stop()
                scanID = UUID()
            }
    }
}
