#if os(macOS)
    import AppKit
    import SwiftUI
    import HorizonKit
    import UserNotifications

    @MainActor @Observable final class TaskWatch {
        static let shared = TaskWatch()
        private var app: NSRunningApplication?
        private var signal: TaskSignal?
        private(set) var status: WatchedState? {
            didSet {
                if oldValue != status && retainHistory {
                    history.record(status)
                    saveHistory()
                }
            }
        }
        private static let historyKey = "taskJournal.v1"
        private(set) var history = TaskJournal()
        var retainHistory = UserDefaults.standard.bool(forKey: "keepTaskJournal") {
            didSet {
                UserDefaults.standard.set(retainHistory, forKey: "keepTaskJournal")
                if retainHistory, let status { history.record(status) }
                if !retainHistory { history = TaskJournal() }
                saveHistory()
            }
        }
        private init() {
            if retainHistory {
                history = TaskJournal.restore(UserDefaults.standard.data(forKey: Self.historyKey))
                saveHistory()
            }
        }
        private func saveHistory() {
            if retainHistory {
                UserDefaults.standard.set(try? JSONEncoder().encode(history), forKey: Self.historyKey)
            } else {
                UserDefaults.standard.removeObject(forKey: Self.historyKey)
            }
        }
        private(set) var started: Date?
        private(set) var ended: Date?
        private(set) var issue: String?
        private(set) var copied = false
        var sharing = UserDefaults.standard.bool(forKey: "shareTaskOutcome") {
            didSet {
                UserDefaults.standard.set(sharing, forKey: "shareTaskOutcome")
                if !sharing { phoneAlerts = false }
                ServerWatch.shared.publishSnapshot()
            }
        }
        var canRequestPhoneAlerts: Bool {
            #if HORIZON_APP_STORE
                TaskAlerts.production == true && InternetDiscovery.configured
            #else
                TaskAlerts.configured
            #endif
        }
        var phoneAlerts = UserDefaults.standard.bool(forKey: "allowTaskAlerts") {
            didSet {
                UserDefaults.standard.set(phoneAlerts, forKey: "allowTaskAlerts")
                #if HORIZON_APP_STORE
                    StoreRegistration.shared.preferencesChanged()
                #endif
                refreshPhoneAlerts()
            }
        }
        @ObservationIgnored private var deliveries: [UUID: Task<Void, Never>] = [:]
        var notify = UserDefaults.standard.bool(forKey: "taskNotify") {
            didSet {
                UserDefaults.standard.set(notify, forKey: "taskNotify")
                if !notify { dismissNotice() }
            }
        }
        var watching: Bool { signal != nil || app != nil }
        var label: String { status?.label ?? (watching ? "Waiting for command" : "Track a task") }
        var localName: String? { app?.localizedName }
        var script: URL? { Bundle.main.url(forResource: "horizon-watch", withExtension: nil) }
        func watch(_ selection: NSRunningApplication) {
            guard !watching, !selection.isTerminated else { return }
            if phoneAlerts && sharing && TaskAlerts.configured { TaskAlerts.begin() }
            app = selection
            started = Date()
            status = .appOpen
            ServerWatch.shared.publishSnapshot()
        }
        func prepare() {
            guard !watching else { return }
            do {
                signal = try TaskSignal()
                if phoneAlerts && sharing && TaskAlerts.configured { TaskAlerts.begin() }
                issue = nil
            } catch { issue = "Couldn’t prepare a private task. Try again." }
        }
        func copy() {
            guard let signal, let script, status == nil else { return }
            let board = NSPasteboard.general
            board.clearContents()
            // Keep the one-use local prefix out of Universal Clipboard.
            board.prepareForNewContents(with: .currentHostOnly)
            copied = board.setString(signal.prefix(for: script), forType: .string)
        }
        private func dismissNotice() {
            guard Bundle.main.bundleIdentifier != nil else { return }
            let center = UNUserNotificationCenter.current()
            center.removePendingNotificationRequests(withIdentifiers: ["server.task"])
            center.removeDeliveredNotifications(withIdentifiers: ["server.task"])
        }
        func refreshPhoneAlerts() {
            cancelPhoneAlerts()
            if phoneAlerts && watching && sharing && ended == nil && TaskAlerts.configured {
                TaskAlerts.begin()
            }
        }
        func cancelPhoneAlerts() {
            for delivery in deliveries.values { delivery.cancel() }
            deliveries.removeAll()
            TaskAlerts.clear()
        }
        private func sendPhoneAlert(_ batch: TaskAlerts.Pending) {
            // A task may finish while another phone's needs-input alert is
            // still in flight. Only revocation or clearing the task cancels it.
            guard deliveries.count < 4 else {
                issue = "Too many alerts at once. Check Monitor for the latest status."
                return
            }
            let id = UUID()
            deliveries[id] = Task {
                defer { deliveries[id] = nil }
                if !(await batch.deliver()), !Task.isCancelled {
                    issue = "Couldn’t confirm a phone alert. Check Monitor for the latest status."
                }
            }
        }
        func clear() {
            cancelPhoneAlerts()
            dismissNotice()
            signal?.clear()
            signal = nil
            app = nil
            status = nil
            started = nil
            ended = nil
            copied = false
            issue = nil
            ServerWatch.shared.publishSnapshot()
        }
        func poll() {
            guard watching, ended == nil else { return }
            var next: WatchedState?
            if let app {
                next = app.isTerminated ? .appClosed : .appOpen
            } else if let signal {
                next = signal.read() ?? (started == nil ? nil : .unknown)
            }
            guard let next, next != status else { return }
            if started == nil { started = Date() }
            if status == .waiting { dismissNotice() }
            if status == .unknown && next == .running { refreshPhoneAlerts() }
            status = next
            if phoneAlerts && sharing {
                if next == .unknown {
                    cancelPhoneAlerts()
                } else if let batch = TaskAlerts.take(next) {
                    sendPhoneAlert(batch)
                }
            }
            if [.finished, .failed, .appClosed].contains(next) {
                ended = Date()
            } else if next != .waiting {
                return
            }
            guard notify, ServerWatch.shared.notifications, Bundle.main.bundleIdentifier != nil else { return }
            let content = UNMutableNotificationContent()
            content.title = next.label
            content.body = "On your Mac, open Mac health and choose Checks."
            let request = UNNotificationRequest(identifier: "server.task", content: content, trigger: nil)
            Task {
                guard status == next, notify, ServerWatch.shared.notifications else { return }
                do {
                    try await UNUserNotificationCenter.current().add(request)
                    if !notify || !ServerWatch.shared.notifications || status == nil || status == .running
                        || status == .unknown
                    {
                        dismissNotice()
                    }
                } catch {
                    issue = "Check notification permissions in System Settings."
                }
            }
        }
    }

    struct TaskLabel: View {
        private let watch = TaskWatch.shared
        var body: some View {
            if let start = watch.started {
                if let end = watch.ended {
                    let seconds = max(0, Int(end.timeIntervalSince(start)))
                    Text(
                        seconds < 3
                            ? "Ended at \(end,format:.dateTime.hour().minute().second())"
                            : "Observed for \(Duration.seconds(seconds).formatted(.units(allowed:[.hours,.minutes,.seconds],width:.abbreviated,maximumUnitCount:2)))"
                    )
                } else if watch.status == .unknown {
                    Text("Check the original app before relying on this task.")
                } else {
                    HStack(spacing: 4) {
                        Text("Watching for")
                        Text(start, style: .timer).monospacedDigit().fixedSize()
                    }
                }
            } else {
                if watch.status?.needsReview == true {
                    Text("Review this task before leaving.")
                } else {
                    Text(
                        watch.watching
                            ? "Paste the prefix before your command."
                            : "Watch an app or follow a command to completion.")
                }
            }
        }
    }

    struct TaskPanel: View {
        @Bindable private var watch = TaskWatch.shared
        @State private var picking = false
        @State private var copiedHooks = false
        @State private var apps: [NSRunningApplication] = []
        @State private var confirm = false
        var body: some View {
            VStack(alignment: .leading, spacing: 18) {
                Text("One-time task").font(.title3.bold()).accessibilityAddTraits(.isHeader)
                HorizonPanel {
                    VStack(alignment: .leading, spacing: 14) {
                        if watch.watching {
                            HStack(spacing: 12) {
                                HorizonSymbol(symbol: "checklist", color: HorizonStyle.action)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(watch.label).font(.title3.bold())
                                    TaskLabel().foregroundStyle(.secondary)
                                }
                            }
                        }
                        if let name = watch.localName {
                            Text(name).font(.headline).privacySensitive()
                            Text(
                                "This tracks whether the app stays open. Check the app itself for export progress or prompts."
                            ).foregroundStyle(.secondary)
                        }
                        if watch.watching {
                            if watch.status == nil {
                                Text(
                                    "In Terminal, paste this one-use prefix, then type the command you normally run. For a pipeline or a shell built-in, use your own script."
                                )
                                Button(
                                    watch.copied ? "Copy Prefix Again" : "Copy Command Prefix",
                                    systemImage: "doc.on.doc"
                                ) { watch.copy() }.horizonProminent()
                                Text(
                                    "Try it with /bin/sleep 10. The command runs in your Terminal. Horizon only checks a local signal every few seconds."
                                ).font(.callout).foregroundStyle(.secondary)
                                if let script = watch.script,
                                    let hooks = try? TaskSignal.agentHooks(script: script)
                                {
                                    DisclosureGroup("Codex and Claude Code prompts") {
                                        VStack(alignment: .leading, spacing: 8) {
                                            Text(
                                                "Merge the hooks into .codex/hooks.json or .claude/settings.local.json in a trusted project. Keep your existing hooks. Restart the agent with the command prefix above."
                                            )
                                            Text(
                                                "Horizon sees permission requests and resume signals. It never approves a request or saves prompt text. Some prompts have no matching signal."
                                            )
                                            Button(
                                                copiedHooks ? "Copy Hooks Again" : "Copy Agent Hooks",
                                                systemImage: "doc.on.doc"
                                            ) {
                                                let board = NSPasteboard.general
                                                board.prepareForNewContents(with: .currentHostOnly)
                                                copiedHooks = board.setString(hooks, forType: .string)
                                            }
                                        }.font(.callout).padding(.top, 8)
                                    }
                                }
                            } else if watch.status == .running {
                                Text(
                                    "Watching for an exit code. Supported scripts can also signal when they need input."
                                )
                            } else if watch.status == .waiting {
                                Text("This command is waiting for you. Open its original window to continue.")
                            } else if watch.status == .failed {
                                Text("The command returned a nonzero exit code. Open Terminal to see why.")
                            } else if watch.status == .finished {
                                Text("The command returned exit code zero. Check its output in the original app.")
                            }
                            Button(watch.ended == nil ? "Stop Watching…" : "Clear Result") {
                                if watch.ended == nil { confirm = true } else { watch.clear() }
                            }
                        } else {
                            Text("Follow a command to its exit result or watch an app until it closes.")
                                .foregroundStyle(.secondary)
                            HStack(spacing: 12) {
                                if watch.script != nil {
                                    Button("Track a Command", systemImage: "terminal") { watch.prepare() }
                                        .help(
                                            "For scripts and local agents. Horizon checks the exit result without reading the output."
                                        )
                                }
                                Button("Watch an App Once…", systemImage: "macwindow") {
                                    apps = NSWorkspace.shared.runningApplications.filter {
                                        $0.activationPolicy == .regular
                                            && $0.processIdentifier != ProcessInfo.processInfo.processIdentifier
                                            && !$0.isTerminated
                                    }.sorted { ($0.localizedName ?? "") < ($1.localizedName ?? "") }
                                    picking = true
                                }
                            }.controlSize(.large)
                        }
                        if let issue = watch.issue { Text(issue).foregroundStyle(HorizonStyle.warning) }
                    }.padding(.vertical, 18).frame(maxWidth: .infinity, alignment: .leading)
                }
                if watch.retainHistory {
                    DisclosureGroup("Task history") {
                        VStack(alignment: .leading, spacing: 10) {
                            ForEach(watch.history.entries) { entry in
                                HStack {
                                    Text(entry.text)
                                    Spacer()
                                    Text(entry.date, format: .dateTime.month().day().hour().minute())
                                        .foregroundStyle(
                                            .secondary)
                                }.privacySensitive()
                            }
                        }.padding(.vertical, 10)
                    }
                }
                PanelButton(topic: .health, title: "Alerts & Sharing…")
                Text("This one-time watch ends when you quit Horizon. Stopping it leaves your work running.").font(
                    .callout
                )
                .foregroundStyle(.secondary)
            }
            .alert("Stop watching this task?", isPresented: $confirm) {
                Button("Stop Watching", role: .destructive) { watch.clear() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Your app or command will keep running. The status and local signal will be cleared.")
            }
            .sheet(isPresented: $picking) {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("Choose an open app").font(.title2.bold())
                        Spacer()
                        Button("Cancel") { picking = false }.keyboardShortcut(.cancelAction)
                    }
                    if apps.isEmpty {
                        ContentUnavailableView("Open an app to watch", systemImage: "macwindow")
                    } else {
                        List(apps, id: \.processIdentifier) { item in
                            Button {
                                watch.watch(item)
                                picking = false
                            } label: {
                                HStack(spacing: 10) {
                                    if let icon = item.icon {
                                        Image(nsImage: icon).resizable().frame(width: 26, height: 26)
                                    }
                                    Text(item.localizedName ?? "App").privacySensitive()
                                    Spacer()
                                }.contentShape(Rectangle()).padding(.vertical, 4)
                            }.buttonStyle(.plain)
                        }
                    }
                }.padding(20).frame(width: 360, height: 420)
            }.onChange(of: picking) { if !picking { apps = [] } }
        }
    }
#endif
