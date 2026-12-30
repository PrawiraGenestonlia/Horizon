import SwiftUI

#if SWIFT_PACKAGE
    import HorizonKit
#endif

struct ConnectionHelp: View {
    let paired: Bool
    let state: SupportSummary.State
    @State private var presented = false
    var body: some View {
        Button("Connection Help", systemImage: "questionmark.circle") { presented = true }
            .buttonStyle(.borderless)
            .sheet(isPresented: $presented) { RouteGuide(paired: paired, state: state) }
    }
}

struct RouteGuide: View {
    let paired: Bool
    let state: SupportSummary.State
    var deadline: ContinuousClock.Instant?
    var monitor = false
    var milestone: SupportSummary.Milestone?
    @Environment(\.dismiss) private var dismiss
    @State private var preview = ""
    @State private var local = !Nearby.pairingAddresses.isEmpty
    @State private var tunnel = !Nearby.tunnelAddresses.isEmpty
    private func refresh() {
        local = !Nearby.pairingAddresses.isEmpty
        tunnel = !Nearby.tunnelAddresses.isEmpty
        preview = ""
    }
    var body: some View {
        NavigationStack {
            Form {
                if let deadline {
                    Section("Current search") {
                        if let milestone {
                            Label(milestone.rawValue, systemImage: milestone.hasReply ? "macbook" : "antenna.radiowaves.left.and.right")
                                .font(.headline).fixedSize(horizontal: false, vertical: true)
                        }
                        TimelineView(.periodic(from: .now, by: 1)) { _ in
                            let left = ContinuousClock.now.duration(to: deadline)
                            let seconds = max(
                                0, left.components.seconds + (left.components.attoseconds > 0 ? 1 : 0))
                            LabeledContent("Time remaining") {
                                Text(Duration.seconds(seconds).formatted(.time(pattern: .minuteSecond)))
                                    .monospacedDigit()
                            }
                        }
                    }
                }
                if paired && milestone?.hasReply == true {
                    Section("Keep your pairing") {
                        Label(
                            "Your Mac answered. If the connection doesn’t open, try a different network and reconnect.",
                            systemImage: "network")
                        Text(
                            FallbackOffer.enabled
                                ? "Encrypted Fallback is on here. Check that the Mac also allows it in Advanced and can reach the service."
                                : "Encrypted Fallback is off here. You can turn it on in Advanced on both devices.")
                    }
                } else if paired {
                    Section("Find your Mac") {
                        Label("Keep Horizon open on an awake Mac with a user signed in.", systemImage: "macbook")
                        Text(monitor
                            ? "Check Monitor permission for this device on the Mac."
                            : "Try Monitor first. A new reading confirms that the Mac is reachable even if its desktop is unavailable.")
                        Text("If you’re nearby, keep Wi-Fi on and allow Local Network access on both devices.")
                    }
                } else {
                    Section("Pair nearby") {
                        Label("Join the same Wi-Fi on both devices. Guest networks may keep devices apart.", systemImage: "wifi")
                        Text("Allow Local Network access on both devices. Choose Show Code on the Mac, then Scan Mac Code on this device.")
                        LabeledContent("Local connection", value: local ? "Detected" : "Check Wi-Fi")
                        Button("Check again", systemImage: "arrow.clockwise", action: refresh)
                    }
                }
                Section {
                    DisclosureGroup("Advanced") {
                        if preview.isEmpty {
                            Button("Preview diagnostic report") {
                                #if os(macOS)
                                    let platform = SupportSummary.Platform.macOS
                                #else
                                    let platform = SupportSummary.Platform.iOS
                                #endif
                                preview = SupportSummary.report(
                                    platform, state: state, local: local, tunnel: tunnel, paired: paired,
                                    discovery: InternetDiscovery.configured, fallback: FallbackOffer.enabled,
                                    milestone: milestone)
                            }
                        } else {
                            Text(preview).font(.callout.monospaced()).textSelection(.enabled)
                            ShareLink(item: preview) {
                                Label("Share this text…", systemImage: "square.and.arrow.up")
                            }
                        }
                        Text(
                            "The report contains only app version, platform and connection settings and status. You choose whether to share it."
                        ).font(.callout).foregroundStyle(.secondary)
                    }
                }
            }.formStyle(.grouped).horizonForm().navigationTitle("Connection Help")
                .onChange(of: milestone) { refresh() }
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        #if os(macOS)
            .frame(width: 490, height: 570)
        #endif
    }
}

#if os(macOS)
    import AppKit
    @MainActor func displayName(_ uuid: UUID?) -> String? {
        guard let uuid else { return nil }
        if uuid == ViewerSettings.phoneWorkspace {
            return DisplayPicker.supportsWorkspace ? "Phone workspace" : nil
        }
        for screen in NSScreen.screens {
            guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
                let value = CGDisplayCreateUUIDFromDisplayID(number.uint32Value)?.takeRetainedValue(),
                CFUUIDCreateString(nil, value) as String == uuid.uuidString
            else { continue }
            return screen.localizedName
        }
        // Sleeping displays can leave NSScreen while still online in Core Graphics.
        // This query never wakes the Mac and never falls back to its main screen.
        return DisplayPicker.savedDisplayLabel(uuid)
    }
#endif

struct VideoHistory: View {
    let trend: VideoTrend
    var body: some View {
        let rates = trend.rates
        if let mean = trend.average, let low = rates.min(), rates.count >= 2 {
            let summary = String(format: "%.0f fps average · %.0f lowest", mean, low)
            VStack(alignment: .leading, spacing: 5) {
                Text("Last \(Int(trend.duration.rounded())) seconds").font(.caption).foregroundStyle(.secondary)
                Canvas { context, size in
                    let dx = size.width / CGFloat(max(12, rates.count))
                    let start = size.width - CGFloat(rates.count) * dx
                    for (i, rate) in rates.enumerated() {
                        let height = max(2, size.height * CGFloat(min(60, rate) / 60))
                        let rect = CGRect(
                            x: start + CGFloat(i) * dx, y: size.height - height,
                            width: max(1, dx - 1.5), height: height)
                        context.fill(
                            Path(roundedRect: rect, cornerRadius: min(2, dx / 3)),
                            with: .linearGradient(
                                Gradient(colors: [HorizonStyle.success, HorizonStyle.action]),
                                startPoint: CGPoint(x: 0, y: 0), endPoint: CGPoint(x: 0, y: size.height)))
                    }
                }.frame(height: 44).background(.quaternary.opacity(0.45), in: .rect(cornerRadius: 5))
                Text(summary).font(.callout.monospacedDigit()).fixedSize(horizontal: false, vertical: true)
            }.accessibilityElement(children: .ignore)
                .accessibilityLabel("Frame rate over the last \(Int(trend.duration.rounded())) seconds")
                .accessibilityValue(summary)
        }
    }
}
