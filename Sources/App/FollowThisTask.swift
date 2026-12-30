#if os(iOS)
    import SwiftUI
    import UserNotifications

    /// Never persist or log an APNs token. Request it on the phone that
    /// explicitly follows a job, using only the current authenticated channel.
    @MainActor final class TaskAlertRegistration {
        static let shared = TaskAlertRegistration()
        private var result: CheckedContinuation<Data?, Never>?
        private var ticket: UUID?
        private var timeout: Task<Void, Never>?

        func finish(_ token: Data?) {
            timeout?.cancel()
            timeout = nil
            let receiver = result
            result = nil
            ticket = nil
            receiver?.resume(returning: token)
        }

        func request() async -> Data? {
            guard TaskAlerts.production != nil, result == nil,
                (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]))
                    == true,
                !Task.isCancelled, result == nil
            else { return nil }
            let id = UUID()
            return await withTaskCancellationHandler {
                await withCheckedContinuation { receiver in
                    ticket = id
                    result = receiver
                    timeout = Task {
                        do { try await Task.sleep(for: .seconds(12)) } catch { return }
                        finish(nil)
                    }
                    UIApplication.shared.registerForRemoteNotifications()
                }
            } onCancel: {
                Task { @MainActor in
                    if self.ticket == id { self.finish(nil) }
                }
            }
        }
    }

    struct FollowThisTask: View {
        let session: PrivateSession
        let offer: TaskAlertOffer
        @State private var review = false
        @State private var requested: Bool?
        @State private var issue: String?
        @State private var notificationsOff = false
        @Environment(\.openURL) private var openURL
        @Environment(\.scenePhase) private var scenePhase

        var body: some View {
            VStack(alignment: .leading, spacing: 4) {
                if offer.atCapacity == true && !offer.following {
                    Label("Task alert limit reached", systemImage: "bell.slash").font(.headline)
                } else if notificationsOff && !offer.following,
                    let settings = URL(string: UIApplication.openNotificationSettingsURLString)
                {
                    Button("Open Notification Settings", systemImage: "bell.badge") {
                        openURL(settings)
                    }.frame(minHeight: 44)
                } else {
                    HStack(spacing: 8) {
                        Button(
                            offer.following ? "Cancel task alert" : "Notify me once",
                            systemImage: offer.following ? "bell.slash" : "bell.badge"
                        ) {
                            issue = nil
                            if offer.following { requested = false } else { review = true }
                        }.frame(minHeight: 44).disabled(requested != nil)
                        if requested != nil { ProgressView().accessibilityLabel("Waiting for confirmation") }
                    }
                }
                Text(
                    offer.atCapacity == true && !offer.following
                        ? "Keep Monitor open for updates or try again when a spot opens."
                        : issue
                        ?? (requested != nil
                            ? "Waiting for confirmation…"
                            : offer.following
                                ? "Following this task until the next alert, up to 24 hours. Keep Horizon running on the Mac."
                                : "Get an alert when this task needs input or ends, even if you close this app.")
                )
                .font(.footnote).foregroundStyle(HorizonStyle.secondaryText)
            }
            .confirmationDialog("Get one task alert?", isPresented: $review, titleVisibility: .visible) {
                Button("Notify Me Once") { requested = true }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text(
                    "Your Mac keeps a notification token in memory for up to 24 hours. Cloudflare and Apple handle delivery. If you’re offline, Apple can retry for five minutes. Task names, commands and results stay private."
                )
            }
            .task(id: scenePhase) {
                guard scenePhase == .active, notificationsOff else { return }
                let status = await UNUserNotificationCenter.current().notificationSettings()
                if !Task.isCancelled, status.authorizationStatus != .denied {
                    notificationsOff = false
                    issue = nil
                }
            }
            .task(id: requested) {
                guard let enabled = requested else { return }
                defer { requested = nil }
                var token: Data?
                if enabled {
                    guard let value = await TaskAlertRegistration.shared.request() else {
                        let status = await UNUserNotificationCenter.current().notificationSettings()
                        guard !Task.isCancelled else { return }
                        notificationsOff = status.authorizationStatus == .denied
                        issue = notificationsOff
                            ? "Notifications are off. Allow them in Settings, then choose Notify me once."
                            : "Couldn’t reach Apple for notifications. Check your connection and try again."
                        return
                    }
                    token = value
                }
                guard !Task.isCancelled, UIApplication.shared.applicationState == .active,
                    let current = session.currentTaskAlert, current.id == offer.id
                else {
                    issue = "Open Monitor for a fresh reading."
                    return
                }
                guard !enabled || current.atCapacity != true else { return }
                session.followTask(offer.id, token: token)
                for _ in 0..<36 {
                    do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
                    if let current = session.currentTaskAlert, current.id == offer.id,
                        current.following == enabled || (enabled && current.atCapacity == true)
                    {
                        return
                    }
                }
                issue = "The Mac hasn’t confirmed this change. Check Monitor again."
            }
        }
    }
#endif
