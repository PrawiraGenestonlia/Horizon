#if os(iOS)
    import SwiftUI

    /// Starting a test follows the normal saved-device journey, including its
    /// biometric check. It never connects as a side effect of opening this view.
    struct AwayChecklist: View {
        let device: TrustedDevice
        let usingCell: Bool
        let monitor, desktop: () -> Void

        var body: some View {
            TimelineView(.periodic(from: .now, by: 15)) { time in
                let check = CellularHistory.shared.checks[device.id]
                let opening = check?.recentOpening(at: time.date)
                let reading = opening?.reading ?? check?.recent(.monitor, at: time.date)
                let video = device.healthOnly ? nil : check?.recent(.desktop, at: time.date)
                VStack(alignment: .leading, spacing: 16) {
                    Label(
                        usingCell ? "Cellular data is active" : "Switch to cellular data",
                        systemImage: "antenna.radiowaves.left.and.right"
                    ).font(.headline).foregroundStyle(HorizonStyle.text)
                    Text(
                        usingCell
                            ? "Keep the Mac awake and signed in. Come back here after each test."
                            : "Turn off Wi-Fi on this phone. Leave the Mac online. Restore Wi-Fi when done."
                    )
                    step(
                        "Monitor", symbol: "waveform.path.ecg", sample: reading,
                        detail: "Get a live health reading. Your display stays private.", opening: opening)
                    Button(reading == nil ? "Test Monitor" : "Check Monitor Again") {
                        CellularHistory.shared.beginTest(.monitor, id: device.id)
                        monitor()
                    }.buttonStyle(HorizonAction()).disabled(!usingCell)
                    if !device.healthOnly {
                        Divider()
                        step(
                            video == nil ? "Desktop" : "Desktop video received", symbol: "display", sample: video,
                            detail: "Check video and try typing on the unlocked Mac. If it’s locked, check Monitor for available options.")
                        if video != nil {
                            Text("On the Mac’s sharing screen, open Connection → Advanced → Test Control. Use this device to click the test area and type H.").font(.callout)
                        }
                        Button {
                            CellularHistory.shared.beginTest(.desktop, id: device.id)
                            desktop()
                        } label: {
                            Label(video == nil ? "Test Desktop" : "Open Desktop Again", systemImage: "display")
                                .frame(maxWidth: .infinity, minHeight: 32)
                        }.buttonStyle(.bordered).controlSize(.large).disabled(!usingCell)
                    }
                    Divider()
                    step(
                        "Monitor after 24 hours", symbol: "clock", sample: check?.recentOvernight(at: time.date),
                        detail:
                            "Leave Horizon running on an awake Mac for a day. Then start a new Monitor session over cellular. A gap in Mac readings resets the timer."
                    )
                    Text(
                        "This verifies a fresh check after a day of Mac readings. It can’t confirm continuous network access or desktop control."
                    )
                    RemindAboutWork(id: device.id, overnight: true)
                    if reading != nil || video != nil {
                        Text(
                            "Results clear after 24 hours or when you quit. Test again on a new network."
                        )
                    }
                    if reading?.route == .fallbackOnMobile || video?.route == .fallbackOnMobile {
                        Text(
                            "Cellular was active. iOS can’t confirm the exact route used by the fallback."
                        )
                    }
                }.font(.callout).foregroundStyle(HorizonStyle.secondaryText)
                    .multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
            }
        }

        private func step(
            _ title: String, symbol: String, sample: AwayCheck.Sample?, detail: String,
            opening: AwayCheck.Opening? = nil
        ) -> some View {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: sample == nil ? symbol : "checkmark.circle.fill")
                    .font(.title3).dynamicTypeSize(...DynamicTypeSize.xxxLarge).frame(minWidth: 26)
                    .foregroundStyle(
                        sample == nil ? HorizonStyle.secondaryText : HorizonStyle.success
                    )
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.headline).foregroundStyle(HorizonStyle.text)
                    if let sample {
                        if let opening {
                            let duration = opening.elapsed.formatted(
                                .units(
                                    allowed: [.seconds], width: .abbreviated,
                                    fractionalPart: .show(length: 3, rounded: .up)))
                            Text("First reading in \(duration)").monospacedDigit().foregroundStyle(
                                HorizonStyle.text)
                            Text(sample.at, format: .dateTime.month().day().hour().minute()).monospacedDigit()
                            Text(sample.route.title)
                            if opening.locked == true { Label("Mac was locked", systemImage: "lock") }
                            Text("Includes verification. Only new Monitor sessions are timed.").font(.footnote)
                        } else {
                            Text("Last success · \(sample.at, format: .dateTime.month().day().hour().minute())")
                                .monospacedDigit().foregroundStyle(HorizonStyle.text)
                            Text(sample.route.title)
                        }
                    } else {
                        Text(detail)
                    }
                }
            }.accessibilityElement(children: .combine)
        }
    }
#endif
