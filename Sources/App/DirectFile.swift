import SwiftUI
import UniformTypeIdentifiers

#if SWIFT_PACKAGE
    import HorizonKit
#endif
#if os(iOS)
    import PhotosUI
#endif

private struct SharedDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.data] }
    var bytes: Data
    init(_ data: Data) { bytes = data }
    init(configuration: ReadConfiguration) throws {
        guard let value = configuration.file.regularFileContents, value.count <= SharedFile.limit
        else { throw CocoaError(.fileReadCorruptFile) }
        bytes = value
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: bytes)
    }
}

private struct PickedFile: Sendable {
    var name: String
    var bytes: Data
    static func read(_ url: URL) throws -> Self {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        let properties = try url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey, .isSymbolicLinkKey])
        guard properties.isRegularFile == true, properties.isSymbolicLink != true,
            let size = properties.fileSize, SharedFile.permits(name: url.lastPathComponent, count: size)
        else { throw CocoaError(.fileReadUnsupportedScheme) }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        guard let data = try handle.read(upToCount: SharedFile.limit + 1), data.count == size else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return Self(name: url.lastPathComponent, bytes: data)
    }
}

#if os(iOS)
    extension PickedFile: Transferable {
        static var transferRepresentation: some TransferRepresentation {
            FileRepresentation(importedContentType: .image) { try Self.read($0.file) }
            FileRepresentation(importedContentType: .movie) { try Self.read($0.file) }
        }
    }

    private struct PhotoCapture: UIViewControllerRepresentable {
        let finish: (Data?) -> Void
        func makeCoordinator() -> Delegate { Delegate(finish) }
        func makeUIViewController(context: Context) -> UIImagePickerController {
            let view = UIImagePickerController()
            view.sourceType = .camera
            view.cameraCaptureMode = .photo
            view.delegate = context.coordinator
            return view
        }
        func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}
        final class Delegate: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
            let finish: (Data?) -> Void
            init(_ finish: @escaping (Data?) -> Void) { self.finish = finish }
            func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { finish(nil) }
            func imagePickerController(
                _ picker: UIImagePickerController,
                didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
            ) {
                finish((info[.originalImage] as? UIImage)?.jpegData(compressionQuality: 0.92))
            }
        }
    }
#endif

struct DirectFileButton: View {
    let session: PrivateSession
    @State private var open = false
    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.6)) { _ in
            if session.canShareFiles {
                let state = session.fileStatus
                Button(
                    state.stage == .offered ? "Review Incoming File…" : "Transfer File…",
                    systemImage: state.stage == .offered ? "tray.and.arrow.down.fill" : "arrow.up.arrow.down"
                ) {
                    open = true
                }.buttonStyle(.bordered)
            }
        }.sheet(isPresented: $open) { DirectFilePanel(session: session) }
    }
}

struct DirectFilePanel: View {
    let session: PrivateSession
    @Environment(\.dismiss) private var dismiss
    @State private var state = SharedFile()
    @State private var pick = false
    @State private var exporting = false
    @State private var draft: PickedFile?
    @State private var document: SharedDocument?
    @State private var issue: String?
    @State private var loading = false
    #if os(iOS)
        @State private var media: PhotosPickerItem?
        @State private var camera = false
    #endif
    private let invalid = "Choose a photo, video, PDF, text or Office document up to 32 MB."
    private var supported: [UTType] { SharedFile.types.compactMap { UTType(filenameExtension: $0) } }

    private var panel: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Label("Transfer a File", systemImage: "arrow.up.arrow.down").font(.title2.bold())
                Spacer()
                Button("Done") { dismiss() }
            }
            Divider()
            if state.occupied {
                file(state.name, state.count)
                transfer
            } else if let draft {
                file(draft.name, draft.bytes.count)
                Text(
                    "Files can include location and other metadata. Only send files you want the other device to keep."
                )
                .foregroundStyle(.secondary)
                HStack {
                    Button("Choose Another") { self.draft = nil }
                    Button("Send File") {
                        loading = true
                        Task {
                            defer { loading = false }
                            if await session.offerFile(draft.name, bytes: draft.bytes) {
                                state = session.fileStatus
                                self.draft = nil
                            } else {
                                issue = "The session changed. Try again with control enabled."
                            }
                        }
                    }.horizonProminent()
                }
            } else {
                if state.stage == .delivered {
                    Label("Received on the other device", systemImage: "checkmark.circle.fill").foregroundStyle(
                        HorizonStyle.success)
                }
                if state.stage == .cancelled {
                    Text("Transfer declined, cancelled or expired.").foregroundStyle(.secondary)
                }
                Button("Choose File…", systemImage: "folder") {
                    issue = nil
                    pick = true
                }
                #if os(iOS)
                    PhotosPicker(
                        selection: $media, matching: .any(of: [.images, .videos]), preferredItemEncoding: .current
                    ) {
                        Label("Choose Photo or Video", systemImage: "photo.on.rectangle")
                    }
                    if UIImagePickerController.isSourceTypeAvailable(.camera) {
                        Button("Take Photo", systemImage: "camera") {
                            issue = nil
                            camera = true
                        }
                    }
                #endif
                Text(invalid + " The other device reviews the name and size before accepting.").font(.callout)
                    .foregroundStyle(.secondary)
            }
            if loading { ProgressView() }
            if let issue { Text(issue).font(.callout).foregroundStyle(HorizonStyle.warning) }
            Divider()
            Label("End-to-end encrypted", systemImage: "lock.shield").font(.footnote)
                .foregroundStyle(.secondary)
        }.buttonStyle(.bordered).controlSize(.large).disabled(loading)
            .fixedSize(horizontal: false, vertical: true).padding(22).privacySensitive()
    }

    var body: some View {
        Group {
            #if os(macOS)
                panel.frame(width: 450)
            #else
                ScrollView { panel }
                    .scrollBounceBehavior(.basedOnSize)
            #endif
        }
        #if os(iOS)
            .presentationDetents([.medium, .large])
            .fullScreenCover(isPresented: $camera) {
                PhotoCapture { bytes in
                    camera = false
                    if let bytes {
                        if bytes.count <= SharedFile.limit {
                            draft = PickedFile(name: "Photo.jpg", bytes: bytes)
                        } else {
                            issue = invalid
                        }
                    }
                }.ignoresSafeArea()
            }
            .task(id: media) {
                guard let item = media else { return }
                issue = nil
                loading = true
                defer {
                    loading = false
                    media = nil
                }
                do {
                    guard let file = try await item.loadTransferable(type: PickedFile.self) else {
                        issue = invalid
                        return
                    }
                    draft = file
                } catch { issue = invalid }
            }
        #endif
        .fileImporter(isPresented: $pick, allowedContentTypes: supported) { result in
            guard case .success(let url) = result else { return }
            loading = true
            Task {
                defer { loading = false }
                do {
                    draft = try await Task.detached(priority: .userInitiated) { try PickedFile.read(url) }
                        .value
                } catch { issue = invalid }
            }
        }
        .fileExporter(
            isPresented: $exporting, document: document,
            contentType: UTType(filenameExtension: (state.name as NSString).pathExtension) ?? .data,
            defaultFilename: state.name
        ) { result in
            document = nil
            if case .success = result {
                session.answerFile(state.id, accept: false)
                dismiss()
            } else {
                issue = "Couldn’t save the file. Try another location."
            }
        }
        .task {
            while !Task.isCancelled {
                guard session.canShareFiles else {
                    document = nil
                    draft = nil
                    dismiss()
                    return
                }
                let next = session.fileStatus
                if state != next {
                    if state.id != next.id {
                        draft = nil
                        document = nil
                        issue = nil
                    }
                    state = next
                }
                try? await Task.sleep(for: .milliseconds(200))
            }
        }
    }

    private func file(_ name: String, _ count: Int) -> some View {
        HStack {
            Image(systemName: "doc.fill").font(.title).foregroundStyle(.tint)
            VStack(alignment: .leading) {
                Text(name).font(.headline).lineLimit(2).truncationMode(.middle)
                Text(ByteCountFormatter.string(fromByteCount: Int64(count), countStyle: .file)).foregroundStyle(
                    .secondary)
            }
        }
    }
    @ViewBuilder private var transfer: some View {
        switch state.stage {
        case .offered:
            Text("Accept this file from the connected device? You choose where to save it.")
            HStack {
                Button("Decline", role: .destructive) { session.answerFile(state.id, accept: false) }
                Button("Accept") { session.answerFile(state.id, accept: true) }.horizonProminent()
            }
        case .received:
            Text("Received. Save within ten minutes, before disconnecting or ending control.")
            HStack {
                Button("Discard", role: .destructive) { session.answerFile(state.id, accept: false) }
                Button("Save As…") {
                    let id = state.id
                    Task {
                        guard let data = await session.receivedFile(id), id == state.id else { return }
                        document = SharedDocument(data)
                        exporting = true
                    }
                }.horizonProminent()
            }
        default:
            if state.stage == .pending {
                Text("Waiting for the other device to accept…")
            } else {
                ProgressView(value: Double(state.progress), total: Double(max(1, state.count))) {
                    Text(state.stage == .sending ? "Sending…" : "Receiving…")
                }
            }
            Button("Cancel Transfer", role: .destructive) { session.answerFile(state.id, accept: false) }
        }
    }
}
