#if os(macOS)
    import SwiftUI
    #if SWIFT_PACKAGE
        import HorizonKit
    #endif

    struct RememberViewer: View {
        @Environment(\.dismiss) private var dismiss
        let device, fingerprint: String
        let saved: Bool
        let display: UUID?
        let canControl: Bool
        private let consent: ControlConsent?
        private var applying: Bool { consent != nil && draft.fastConnect && draft.control }
        private var saveTitle: String {
            if consent == nil { return "Save for Next Time" }
            if applying && consent?.wasActive == false { return "Save & Enable Control" }
            if !applying && consent?.wasActive == true && consent?.wasSaved == true {
                return "Save & Revoke Control"
            }
            return "Save Changes"
        }
        let save: (ViewerSettings) -> Bool
        let remove: () -> Void
        @State private var draft: ViewerSettings
        private let remoteAvailable: Bool
        init(
            device: String, fingerprint: String, saved: Bool, display: UUID?, canControl: Bool,
            consent: ControlConsent? = nil,
            save: @escaping (ViewerSettings) -> Bool, remove: @escaping () -> Void, draft: ViewerSettings
        ) {
            self.device = device
            self.fingerprint = fingerprint
            self.saved = saved
            self.display = display
            self.canControl = canControl
            self.consent = consent
            self.save = save
            self.remove = remove
            self.remoteAvailable = draft.remote
            _draft = State(initialValue: draft)
        }
        @State private var confirmForget = false
        @State private var capture = CGPreflightScreenCaptureAccess()
        var body: some View {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 12) {
                    HorizonSymbol(symbol: "person.crop.circle.badge.checkmark", size: 40)
                    Text("Viewer settings").font(.title.bold())
                }
                Text(
                    consent == nil
                        ? "These settings apply the next time this device connects."
                        : "Input is paused while you review access. Keyboard and mouse changes apply now. Other preferences apply next time."
                )
                .foregroundStyle(.secondary)
                ScrollView {
                    VStack(alignment: .leading, spacing: 13) {
                        TextField("Device name", text: $draft.name, prompt: Text(device)).textFieldStyle(
                            .roundedBorder
                        ).controlSize(.large)
                        DisclosureGroup("Device fingerprint") {
                            Text(fingerprint).font(.caption.monospaced()).textSelection(.enabled)
                        }.foregroundStyle(.secondary)
                        Divider()
                        Toggle("Skip code comparison for this viewer", isOn: $draft.fastConnect).font(.headline)
                        Text("Horizon checks both device identities every time.")
                            .foregroundStyle(.secondary)
                        if draft.fastConnect {
                            Toggle(
                                "Share this whole screen by default",
                                isOn: Binding(
                                    get: { draft.display != nil }, set: { draft.display = $0 ? display : nil })
                            )
                            .disabled(display == nil && draft.display == nil)
                            if display == nil {
                                Text("Share a display first to save it.").foregroundStyle(.secondary)
                            }
                            if draft.display != nil && !capture {
                                HStack {
                                    Text(
                                        "macOS needs screen recording access to reopen a display without the picker."
                                    )
                                    .foregroundStyle(.secondary)
                                    Button("Request Access…") { capture = CGRequestScreenCaptureAccess() }
                                }
                            }
                            Toggle(
                                consent == nil
                                    ? "Allow keyboard and mouse on future connections"
                                    : "Allow keyboard and mouse now and on future connections",
                                isOn: $draft.control
                            )
                            .disabled(!canControl && !draft.control)
                            if !canControl {
                                Label(
                                    "Control needs Accessibility permission and an active display.",
                                    systemImage: "exclamationmark.triangle"
                                ).foregroundStyle(.orange).font(.callout)
                            } else if applying && consent?.wasActive == false {
                                Text("Saving will let this viewer click and type on this Mac immediately.").font(
                                    .callout
                                )
                                .foregroundStyle(.secondary)
                            }
                            if remoteAvailable {
                                Toggle("Allow remote access on other networks", isOn: $draft.remote)
                            } else {
                                Text("To add remote access, pair again on the same network.").font(.callout)
                                    .foregroundStyle(.secondary)
                            }
                            Toggle("Share Mac audio", isOn: $draft.sound)
                            Toggle("Allow push-to-talk through Horizon Microphone", isOn: $draft.voice)
                            Text(
                                "Control allows typing, shortcuts and file changes. Other apps can use Horizon Microphone. The viewer always starts muted."
                            ).font(.callout).foregroundStyle(.secondary)
                        }
                    }.padding(3).frame(maxWidth: .infinity, alignment: .leading)
                }.scrollBounceBehavior(.basedOnSize)
                Divider()
                HStack {
                    if saved {
                        Button("Forget Viewer…", role: .destructive) { confirmForget = true }
                            .confirmationDialog(
                                "Forget this viewer and end any connection?", isPresented: $confirmForget,
                                titleVisibility: .visible
                            ) {
                                Button("Forget Viewer", role: .destructive) {
                                    remove()
                                    dismiss()
                                }
                            }
                    }
                    Spacer()
                    Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                    Button(saveTitle) { if save(draft.normalized()) { dismiss() } }.buttonStyle(
                        .borderedProminent)
                }
            }.padding(22).frame(width: 500, height: 580)
                .background(HorizonBackdrop().opacity(0.62))
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) {
                    _ in capture = CGPreflightScreenCaptureAccess()
                }
        }
    }
#endif
