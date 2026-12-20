import SwiftUI

#if SWIFT_PACKAGE
    import HorizonKit
#endif

struct VerifyConnection: View {
    let host, saved: Bool
    let digits, mac, viewer: String
    @Binding var remember: Bool
    @Binding var wholeScreen: Bool
    @Binding var sound: Bool
    @Binding var input: Bool
    @Binding var remote: Bool
    let approve: () -> Void
    @State private var details = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    #if os(macOS)
        @State private var setup = false
        @State private var ready = MacControlAccess.current == .ready
    #endif

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                Label("Compare the codes", systemImage: "lock.shield.fill")
                    .font(.title.bold()).accessibilityAddTraits(.isHeader)
                HStack(spacing: 12) {
                    codeGroup(String(digits.prefix(3)))
                    codeGroup(String(digits.suffix(3)))
                }.accessibilityElement(children: .ignore)
                    .accessibilityLabel(digits.map(String.init).joined(separator: " ")).privacySensitive()
                Text(
                    host
                        ? "Check these digits on the viewer. Cancel if they differ."
                        : "If both codes match, continue on the Mac. Cancel if they differ."
                )
                .multilineTextAlignment(.center).foregroundStyle(.secondary)
                #if os(macOS)
                    if host {
                        HorizonPanel {
                            VStack(spacing: 9) {
                                setting(
                                    saved ? "Skip code comparison next time" : "Remember both devices",
                                    isOn: $remember
                                ).font(.headline)
                                if remember {
                                    Text(
                                        saved
                                            ? "Skip code comparison next time."
                                            : "The viewer will confirm once. Future connections skip this check."
                                    )
                                    .font(.callout).foregroundStyle(.secondary).frame(
                                        maxWidth: .infinity, alignment: .leading)
                                    setting("Share the chosen display by default", isOn: $wholeScreen)
                                    if !saved {
                                        setting("Allow remote access on other networks", isOn: $remote)
                                        if remote {
                                            Text(
                                                "Use nearby Wi-Fi or a reachable private IP. No Horizon relay."
                                            )
                                            .font(.callout).foregroundStyle(.secondary).frame(
                                                maxWidth: .infinity, alignment: .leading)
                                        }
                                    }
                                }
                                Divider()
                                if ready {
                                    setting("Keyboard and mouse", isOn: $input)
                                    if input {
                                        Text(
                                            remember
                                                ? "The viewer can type, click and change files now and on future connections."
                                                : "The viewer can type, click and change files this session."
                                        )
                                        .foregroundStyle(.secondary).font(.callout).frame(
                                            maxWidth: .infinity, alignment: .leading)
                                    }
                                } else {
                                    HStack {
                                        Text("Keyboard and mouse")
                                        Spacer()
                                        Button("Review Access…", systemImage: "exclamationmark.triangle.fill") {
                                            setup = true
                                        }.foregroundStyle(.orange)
                                    }
                                }
                                setting("Share Mac audio", isOn: $sound)
                            }.toggleStyle(.switch).padding(.vertical, 12)
                                .animation(reduceMotion ? nil : .smooth(duration: 0.22), value: remember)
                                .animation(reduceMotion ? nil : .smooth(duration: 0.22), value: remote)
                        }
                        Button(action: approve) {
                            Label(
                                remember && !saved
                                    ? "Codes Match · Request Pairing" : "Codes Match · Choose Display…",
                                systemImage: remember && !saved ? "link" : "display"
                            )
                            .frame(maxWidth: .infinity, minHeight: 26)
                        }.buttonStyle(HorizonAction())
                            .sheet(isPresented: $setup, onDismiss: { ready = MacControlAccess.current == .ready })
                        { ControlSetup() }
                    } else {
                        waiting
                    }
                #else
                    waiting
                #endif
                DisclosureGroup("Device fingerprints", isExpanded: $details) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Mac").bold()
                        Text(mac)
                        Text("Viewer").bold()
                        Text(viewer)
                    }.font(.caption.monospaced()).textSelection(.enabled).padding(.vertical, 6)
                }.foregroundStyle(.secondary)
            }.frame(maxWidth: 474).padding(20).frame(maxWidth: .infinity)
        }.defaultScrollAnchor(.center, for: .alignment).scrollBounceBehavior(.basedOnSize)
    }
    private func codeGroup(_ digits: String) -> some View {
        Text(digits).font(.system(size: 40, weight: .semibold, design: .rounded))
            .monospacedDigit().tracking(3).lineLimit(1).minimumScaleFactor(0.65)
            .padding(.horizontal, 16).padding(.vertical, 6)
            .background(.regularMaterial, in: .rect(cornerRadius: 14))
            .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(.primary.opacity(0.1)) }
    }
    private func setting(_ title: String, isOn: Binding<Bool>) -> some View {
        HStack(spacing: 16) {
            Text(title)
            Spacer(minLength: 0)
            Toggle(title, isOn: isOn).labelsHidden()
        }
    }
    private var waiting: some View {
        HStack {
            ProgressView().controlSize(.small)
            Text("Waiting for your Mac…").foregroundStyle(.secondary)
        }
    }
}
