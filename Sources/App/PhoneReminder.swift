#if os(iOS)
    import SwiftUI
    import UserNotifications

    /// Install before launch completes so a tap that cold-starts the app
    /// survives the asynchronous Keychain load. Never start a session here.
    final class PhoneApplication: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
        func application(
            _ application: UIApplication,
            didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
        ) -> Bool {
            UNUserNotificationCenter.current().delegate = self
            return true
        }

        func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken token: Data) {
            TaskAlertRegistration.shared.finish(token)
        }

        func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
            TaskAlertRegistration.shared.finish(nil)
        }

        nonisolated func userNotificationCenter(
            _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
            withCompletionHandler completionHandler: @escaping @Sendable () -> Void
        ) {
            let request = response.notification.request
            if response.actionIdentifier == UNNotificationDefaultActionIdentifier,
                request.trigger is UNPushNotificationTrigger,
                request.content.userInfo["horizon"] as? String == "check-in",
                TaskAlerts.production != nil {
                Task { @MainActor in
                    // An alert can only open the current saved Mac chooser.
                    // Payload fields can never select or authorize a device.
                    ReminderInbox.shared.pending = ReminderReview(target: .checkIn, jobAlert: true)
                    completionHandler()
                }
                return
            }
            guard response.actionIdentifier == UNNotificationDefaultActionIdentifier,
                request.trigger is UNTimeIntervalNotificationTrigger,
                let target = MonitorReminder(identifier: request.identifier)
            else {
                completionHandler()
                return
            }
            Task { @MainActor in
                ReminderInbox.shared.pending = ReminderReview(target: target)
                completionHandler()
            }
        }
    }

    @MainActor @Observable final class ReminderInbox {
        static let shared = ReminderInbox()
        var pending: ReminderReview?
    }

    struct ReminderReview: Identifiable {
        let id = UUID()
        let target: MonitorReminder
        let opened = ContinuousClock.now
        var jobAlert = false
        var message: String {
            if jobAlert { return "Check the latest task status in Monitor." }
            return switch target {
            case .work: "Check whether your task needs attention."
            case .overnight:
                "Turn off Wi-Fi on this iPhone for a fresh cellular test. Check the result in Advanced → Run diagnostics."
            case .stale: "Your last reading is out of date. Check the Mac again to see how it’s doing."
            case .checkIn: "It’s time for your scheduled check-in."
            }
        }
    }

    struct ReminderSheet: View {
        let review: ReminderReview
        let devices: [TrustedDevice]
        let check: (TrustedDevice) -> Void
        @Environment(\.dismiss) private var dismiss
        @Environment(\.scenePhase) private var phase
        @Environment(\.dynamicTypeSize) private var typeSize

        var body: some View {
            let available = devices.filter { !$0.isViewer && review.target.includes($0.id) }
            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    Text("Check-in").font(.headline).accessibilityAddTraits(.isHeader)
                    Spacer()
                    Button {
                        dismiss()
                    } label: {
                        if typeSize.isAccessibilitySize {
                            Image(systemName: "xmark").font(.system(size: 22, weight: .medium))
                                .frame(minWidth: 44, minHeight: 44)
                        } else {
                            Text("Cancel").frame(minHeight: 44)
                        }
                    }.accessibilityLabel("Cancel")
                }.padding(.horizontal, 20).padding(.top, 8)
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        if available.isEmpty {
                            ContentUnavailableView(
                                "Pairing unavailable", systemImage: "desktopcomputer",
                                description: Text(
                                    "This reminder can’t find a saved Mac. Check your devices on Home."))
                        } else {
                            Text(review.message).font(.title2.bold()).fixedSize(horizontal: false, vertical: true)
                            ForEach(available) { device in
                                if available.count == 1 {
                                    MacIdentity(name: device.title) {
                                        Label("Screen stays private", systemImage: "lock")
                                            .font(.subheadline).foregroundStyle(HorizonStyle.secondaryText)
                                    }
                                    Button {
                                        check(device)
                                    } label: {
                                        if typeSize.isAccessibilitySize {
                                            Text("Open Monitor").multilineTextAlignment(.center).padding(12)
                                        } else {
                                            Label("Open Monitor", systemImage: "waveform.path.ecg")
                                        }
                                    }.buttonStyle(HorizonAction())
                                } else {
                                    Button {
                                        check(device)
                                    } label: {
                                        HStack(spacing: 12) {
                                            Image(systemName: "desktopcomputer").accessibilityHidden(true)
                                            Text(device.title).font(.body.weight(.semibold))
                                                .multilineTextAlignment(.leading)
                                            Spacer()
                                            Image(systemName: "chevron.forward").font(.footnote)
                                                .accessibilityHidden(true)
                                        }.frame(minHeight: 48).contentShape(Rectangle())
                                    }.accessibilityHint("Open Monitor")
                                    Divider()
                                }
                            }
                            Text(
                                "Monitor uses Face ID or Touch ID to get a current reading. This reminder hasn’t checked your Mac."
                            )
                            .font(.footnote).foregroundStyle(HorizonStyle.secondaryText)
                        }
                    }.padding(20).frame(maxWidth: 540, alignment: .leading)
                }
            }
            .background(HorizonStyle.canvas)
            .presentationDetents(
                typeSize > .large || available.count > 3 ? [.large] : [.medium, .large]
            )
            .privacySensitive().accessibilityHidden(phase != .active)
            .overlay { if phase != .active { SessionPrivacyCover() } }
        }
    }
#endif
