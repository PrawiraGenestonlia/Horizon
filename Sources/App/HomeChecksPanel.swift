#if os(macOS)
    import AppKit
    import UniformTypeIdentifiers
    import LocalAuthentication
    import SwiftUI
    import HorizonKit

    /// Use one picker for Home, Health, the menu bar window and a live session.
    /// The full check editor is still available for drives, backups and services.
    struct AddAppCheckButton: View {
        enum Placement { case link, prominent, row }
        var placement: Placement = .link
        var onAdded: (String) -> Void = { _ in }
        @State private var adding = false
        private let checks = Watchlist.shared

        private var button: some View {
            Button("Add App Check…", systemImage: "plus") { adding = true }
                .accessibilityIdentifier("checks.addApp")
        }

        var body: some View {
            Group {
                switch placement {
                case .row:
                    Button {
                        adding = true
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "plus").frame(width: 20).accessibilityHidden(true)
                            Text("Add App Check…")
                        }.frame(minHeight: 36).foregroundStyle(HorizonStyle.action)
                    }.buttonStyle(DashboardRowStyle()).accessibilityIdentifier("checks.addApp")
                case .prominent:
                    button.horizonProminent().controlSize(.large)
                case .link:
                    button.horizonLink().frame(minHeight: 28)
                }
            }
            .disabled(checks.items.count >= HomeCheck.limit)
            .help(
                checks.items.count >= HomeCheck.limit
                    ? "Remove a check to make room for another." : "Choose an open or installed app"
            )
            .sheet(isPresented: $adding) {
                AddHomeCheck(appOnly: true, cancel: { adding = false }) { name in
                    adding = false
                    onAdded(name)
                }
                .padding(24).frame(width: 494).horizonTheme()
            }
        }
    }

    extension View {
        func removeCheckAlert(_ removing: Binding<HomeCheck?>, onRemove: @escaping () -> Void = {}) -> some View {
            alert(
                "Remove this check?",
                isPresented: Binding(
                    get: { removing.wrappedValue != nil }, set: { if !$0 { removing.wrappedValue = nil } }),
                presenting: removing.wrappedValue
            ) { item in
                Button("Remove Check", role: .destructive) {
                    guard Watchlist.shared.items.contains(where: { $0.id == item.id }) else { return }
                    onRemove()
                    Watchlist.shared.remove(item.id)
                }
                Button("Cancel", role: .cancel) {}
            } message: { item in
                Text(
                    "This clears the check for \(item.name) and its history. Everything on your Mac keeps running."
                )
            }
        }
    }

    struct HomeChecksPanel: View {
        @Bindable private var checks = Watchlist.shared
        @State private var showHistory = false
        @State private var sharing: HomeCheck?
        @State private var restarting: HomeCheck?
        @State private var actionResult: String?
        @State private var addedName: String?
        @State private var restartingID: UUID?
        @State private var removing: HomeCheck?
        let devices: [TrustedDevice]
        let permissions: (() -> Void)?
        @Environment(\.scenePhase) private var phase
        private let server = ServerWatch.shared
        enum Page { case list, add, tasks }
        @Binding var page: Page
        var focusedCheck: UUID? = nil
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        private var task: TaskWatch { TaskWatch.shared }
        private var readers: [UUID] {
            devices.compactMap { device in
                guard device.isViewer, device.key.remoteAccessOn, let id = device.key.statusApproval,
                    HealthSharing.monitoring(id)
                else { return nil }
                return id
            }
        }

        var body: some View {
            Group {
                switch page {
                case .list: overview
                case .add:
                    AddHomeCheck(cancel: { page = .list }) { name in
                        addedName = name
                        page = .list
                    }
                case .tasks:
                    VStack(alignment: .leading, spacing: 20) {
                        back
                        TaskPanel()
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: page)
            .task(id: phase) {
                if phase == .active { await server.refreshPermission() }
            }
            .sheet(item: $sharing) { check in
                CheckSharing(check: check, devices: devices) {
                    sharing = nil
                    permissions?()
                }
            }
            .sheet(isPresented: $showHistory) {
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        Text("Recent changes").font(.title2.bold())
                        Spacer()
                        Button("Done") { showHistory = false }.keyboardShortcut(.defaultAction)
                    }
                    Text("Up to 30 changes since opening Horizon.").foregroundStyle(.secondary)
                    List(checks.events) { change in
                        if let item = checks.items.first(where: { $0.id == change.check }) {
                            HStack {
                                Image(
                                    systemName: change.event == .recovered
                                        ? "checkmark.circle.fill" : "exclamationmark.triangle.fill"
                                )
                                .foregroundStyle(
                                    change.event == .recovered ? HorizonStyle.success : HorizonStyle.warning)
                                Text(item.name).lineLimit(1).privacySensitive()
                                Spacer()
                                Text(change.event == .recovered ? "Restored" : "Unavailable")
                                Text(change.time, format: .dateTime.month().day().hour().minute()).foregroundStyle(
                                    .secondary)
                            }.padding(.vertical, 4)
                        }
                    }
                    Button("Clear History") {
                        checks.clearEvents()
                        showHistory = false
                    }
                }.padding(20).frame(width: 535, height: 375)
            }
            .confirmationDialog(
                "Restart this container?",
                isPresented: Binding(get: { restarting != nil }, set: { if !$0 { restarting = nil } }),
                presenting: restarting
            ) { item in
                Button("Restart \(item.name)", role: .destructive) {
                    guard case .container(let id) = item.target, restartingID == nil else { return }
                    restartingID = item.id
                    Task {
                        defer { restartingID = nil }
                        guard
                            (try? await LAContext().evaluatePolicy(
                                .deviceOwnerAuthenticationWithBiometrics,
                                localizedReason: "Restart the selected Docker container")) == true,
                            checks.items.contains(where: { $0.id == item.id && $0.target == item.target })
                        else {
                            actionResult = "Restart cancelled. Approve with Touch ID on this Mac."
                            return
                        }
                        actionResult =
                            await LocalContainers.restart(id: id)
                            ? "Restart requested." : "Couldn’t confirm the restart. Check Docker Desktop."
                        checks.refresh()
                    }
                }
            } message: { _ in
                Text("This interrupts work inside the container. Confirm with Touch ID on this Mac.")
            }
            .removeCheckAlert($removing) {
                actionResult = nil
                addedName = nil
            }
        }

        private var back: some View {
            Button("Checks", systemImage: "chevron.backward") { page = .list }
                .buttonStyle(.borderless).keyboardShortcut(.cancelAction)
        }

        private var addButton: some View {
            AddAppCheckButton(placement: .prominent) { name in
                actionResult = nil
                addedName = name
            }
        }

        private var otherChecks: some View {
            Button("Other Checks…", systemImage: "checklist") {
                actionResult = nil
                addedName = nil
                page = .add
            }.help("Check a drive, backup, local service or container")
                .disabled(checks.items.count >= HomeCheck.limit)
                .accessibilityIdentifier("checks.add")
        }

        private var overview: some View {
            VStack(alignment: .leading, spacing: 18) {
                if !checks.items.isEmpty {
                    HStack(spacing: 12) {
                        Text(checks.headline).font(DashboardText.section).accessibilityAddTraits(.isHeader)
                        Spacer(minLength: 4)
                        addButton
                        Menu {
                            otherChecks
                            Divider()
                            Button("Check Now", systemImage: "arrow.clockwise") { checks.refresh() }.disabled(
                                checks.checking)
                            Button("Recent Changes", systemImage: "clock.arrow.circlepath") { showHistory = true }
                                .disabled(checks.events.isEmpty)
                        } label: {
                            Image(systemName: "ellipsis.circle").font(.title2)
                        }
                        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().accessibilityLabel(
                            "Check options")
                    }
                }
                if let addedName {
                    Label("\(addedName) added.", systemImage: "checkmark.circle.fill")
                        .font(.callout.weight(.medium)).foregroundStyle(.secondary)
                        .privacySensitive()
                        .task(id: addedName) {
                            do { try await Task.sleep(for: .seconds(4)) } catch { return }
                            if self.addedName == addedName { self.addedName = nil }
                        }
                }
                if let actionResult { Text(actionResult).foregroundStyle(.secondary).font(.callout) }
                if checks.items.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Check if an app is running").font(DashboardText.section)
                            .foregroundStyle(HorizonStyle.text).fixedSize(horizontal: false, vertical: true)
                        Text(
                            "Choose an app to track on this Mac. Other checks can track a drive, a backup or a local service."
                        )
                        .foregroundStyle(HorizonStyle.secondaryText).fixedSize(
                            horizontal: false, vertical: true)
                        HStack(spacing: 12) {
                            addButton
                            otherChecks.horizonLink()
                        }.padding(.top, 4)
                    }.padding(.vertical, 4)
                    Divider()
                } else {
                    let sharedIDs = Set(
                        readers.flatMap { HealthSharing.sharedLabels(for: $0, entries: checks.items).keys })
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(checks.items) { item in
                            if item.id != checks.items.first?.id {
                                Divider().padding(.leading, 36 + DashboardRowStyle.inset)
                            }
                            checkRow(item, shared: sharedIDs.contains(item.id.uuidString)).frame(minHeight: 60)
                                .padding(.horizontal, DashboardRowStyle.inset)
                                .background(
                                    focusedCheck == item.id ? HorizonStyle.selection : .clear,
                                    in: .rect(cornerRadius: 8)
                                )
                                .accessibilityAddTraits(focusedCheck == item.id ? .isSelected : [])
                                .id(item.id)
                        }
                    }
                    if checks.items.count >= HomeCheck.limit {
                        Text("All 12 checks are in use. Remove one to add another.").foregroundStyle(.secondary)
                    }
                    HStack {
                        if let date = checks.lastCheck {
                            Text("Checked \(date,format:.dateTime.hour().minute().second())").monospacedDigit()
                        } else {
                            Text("Checking…")
                        }
                        Spacer()
                        PanelButton(topic: .health, title: "Alerts & Sharing…")
                    }.font(.callout).foregroundStyle(.secondary)
                }
                if task.watching || task.status != nil {
                    Button {
                        page = .tasks
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "clock").foregroundStyle(
                                task.watching ? HorizonStyle.action : Color.secondary)
                            Text(task.label).fontWeight(.medium)
                            Spacer()
                            if let name = task.localName {
                                Text(name).lineLimit(1).foregroundStyle(.secondary).privacySensitive()
                            }
                            Image(systemName: "chevron.right").font(.callout).foregroundStyle(.secondary)
                        }.frame(minHeight: 38)
                    }.buttonStyle(DashboardRowStyle())
                } else {
                    DisclosureGroup("One-time checks") {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Follow an app until it closes or a command until it finishes.").foregroundStyle(
                                HorizonStyle.secondaryText)
                            Button("Track a task…", systemImage: "clock") { page = .tasks }.controlSize(.large)
                        }.frame(maxWidth: .infinity, alignment: .leading).padding(.top, 8)
                    }
                }
            }
        }

        private func checkRow(_ item: HomeCheck, shared: Bool) -> some View {
            let state = item.current(at: checks.now)
            let tint: Color =
                state == .missing
                ? HorizonStyle.warning
                : state == .checking ? .secondary : HorizonStyle.success
            return HStack(spacing: 12) {
                Image(systemName: item.symbol).font(.title3).frame(width: 24).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.name).font(.headline).fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 5) {
                        Text(item.kind)
                        if shared {
                            Text("·")
                            Text("Shared in Monitor")
                        }
                        if let date = item.changed, state != .checking {
                            Text("·")
                            Text(date, style: .relative)
                        }
                    }.foregroundStyle(.secondary).font(.callout)
                    if state == .available, let bytes = checks.driveFree[item.id], bytes >= 0 {
                        let low = bytes < 5_000_000_000
                        Label(
                            "\(ByteCountFormatter.string(fromByteCount:Int64(bytes),countStyle:.file)) free",
                            systemImage: low ? "exclamationmark.triangle.fill" : "internaldrive"
                        )
                        .font(.callout).foregroundStyle(low ? HorizonStyle.warning : Color.secondary)
                    }
                    if state == .missing {
                        Text(item.guidance).foregroundStyle(.secondary).font(.callout).fixedSize(
                            horizontal: false, vertical: true)
                    }
                }.privacySensitive()
                Spacer(minLength: 4)
                Label(
                    item.status(at: checks.now),
                    systemImage: state == .available
                        ? "checkmark.circle.fill" : state == .missing ? "exclamationmark.triangle.fill" : "clock"
                )
                .font(.callout.weight(.medium)).foregroundStyle(tint).fixedSize()
                Menu {
                    if case .app(let bundle) = item.target,
                        let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundle).first
                    {
                        Button("Show App", systemImage: "macwindow") { app.activate(options: []) }
                    }
                    if case .app(let id) = item.target, state == .missing,
                        let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id),
                        Bundle(url: url)?.bundleIdentifier == id
                    {
                        Button("Reopen App", systemImage: "arrow.clockwise") {
                            guard NSRunningApplication.runningApplications(withBundleIdentifier: id).isEmpty else {
                                return
                            }
                            NSWorkspace.shared.openApplication(at: url, configuration: .init()) { _, _ in
                                Task { @MainActor in Watchlist.shared.refresh() }
                            }
                        }
                    }
                    if case .container = item.target {
                        Button("Restart Container…", systemImage: "arrow.clockwise") { restarting = item }
                            .disabled(restartingID != nil)
                    }
                    Button(shared ? "Manage Sharing…" : "Share Check…", systemImage: "iphone") { sharing = item }
                        .disabled(permissions == nil)
                    Button("Remove Check…", systemImage: "minus.circle", role: .destructive) { removing = item }
                } label: {
                    Image(systemName: "ellipsis.circle").font(.title3).frame(width: 28, height: 28)
                }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                .accessibilityLabel("Options for \(item.name)")
            }.padding(.vertical, 13)
        }
    }

    private struct CheckSharing: View {
        let check: HomeCheck
        let devices: [TrustedDevice]
        let manage: () -> Void
        @Environment(\.dismiss) private var dismiss
        @State private var selection: UUID?
        @State private var label = ""
        @State private var error: String?
        private var readers: [TrustedDevice] {
            devices.filter {
                $0.isViewer && $0.key.remoteAccessOn && $0.key.statusApproval.map(HealthSharing.monitoring) == true
            }
        }
        private func sharedLabel(_ grant: UUID) -> String? {
            HealthSharing.sharedLabels(for: grant, entries: Watchlist.shared.items)[check.id.uuidString]
        }
        private func save(_ value: String?, useAppName: Bool = false) {
            guard StandbyAccess.unlocked, let grant = selection,
                let device = readers.first(where: { $0.key.statusApproval == grant }),
                let (_, current) = try? PairSecret.restore(host: true, peer: device.peer),
                current.statusApproval == grant, current.remoteAccessOn,
                Watchlist.shared.items.contains(where: { $0.id == check.id && $0.target == check.target }),
                !useAppName || (check.isApp && HealthSharing.syncsApps(grant)),
                HealthSharing.setLabel(
                    value, check: check.id, grant: grant,
                    excludeFromSync: value == nil && check.isApp && !useAppName)
            else {
                error = "Choose a unique label or check the device’s Monitor access."
                return
            }
            ServerWatch.shared.publishSnapshot()
            dismiss()
        }
        var body: some View {
            VStack(alignment: .leading, spacing: 14) {
                Text("Share a check").font(.title2.bold())
                Text(check.name).privacySensitive().lineLimit(2)
                if readers.isEmpty {
                    Text("Enable Monitor this Mac in Devices → Device Settings → Health & power first.")
                } else {
                    Picker("Device", selection: $selection) {
                        Text("Choose a device").tag(UUID?.none)
                        ForEach(readers) { device in Text(device.title).tag(device.key.statusApproval) }
                    }
                    .onChange(of: selection) {
                        error = nil
                        label = selection.flatMap(sharedLabel) ?? ""
                    }
                    if check.isApp, let grant = selection, HealthSharing.syncsApps(grant) {
                        HStack {
                            if sharedLabel(grant) == nil {
                                Text("Hidden from app sync.").foregroundStyle(.secondary)
                                Button("Include in Sync") { save(nil, useAppName: true) }
                            } else if HealthSharing.labels(for: grant)[check.id.uuidString] != nil {
                                Text("Using a custom label.").foregroundStyle(.secondary)
                                Button("Use App Name") { save(nil, useAppName: true) }
                            } else {
                                Text("Included in app sync.").foregroundStyle(.secondary)
                            }
                        }
                    }
                    TextField("Phone label, such as Nightly backup", text: $label).disabled(selection == nil)
                    Text(
                        "Monitor will show this label, the kind of check, its result and last passing time. Use up to 32 letters, numbers, spaces, dashes or underscores. Leave out private details."
                    )
                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    if let error { Text(error).foregroundStyle(HorizonStyle.warning) }
                }
                HStack {
                    if let grant = selection, sharedLabel(grant) != nil {
                        Button("Stop Sharing", role: .destructive) { save(nil) }
                    }
                    Spacer()
                    Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                    if readers.isEmpty {
                        Button("Manage Devices", action: manage)
                    } else {
                        Button("Save") { save(label) }.keyboardShortcut(.defaultAction)
                            .disabled(
                                !SharedCheck.accepts(label) || selection == nil
                                    || label == selection.flatMap(sharedLabel))
                    }
                }
            }.padding(22).frame(width: 425)
                .onAppear { if readers.count == 1 { selection = readers.first?.key.statusApproval } }
        }
    }

    struct AddHomeCheck: View {
        let appOnly: Bool
        let cancel: () -> Void
        let added: (String) -> Void
        private enum Kind: String, CaseIterable {
            case app = "App"
            case drive = "Drive"
            case backup = "Backup"
            case service = "Local service"
            case docker = "Docker container"

            var prompt: String {
                switch self {
                case .app: "Choose an app to continue."
                case .drive: "Choose a drive to continue."
                case .backup: "Choose a backup file to continue."
                case .service: "Choose a preset or enter a port."
                case .docker: "Choose a container to continue."
                }
            }
        }
        struct AppChoice: Identifiable {
            let id: String
            let name: String
            let icon: NSImage?
        }
        @State private var kind: Kind
        @State private var apps: [AppChoice] = []
        @State private var filter = ""
        struct Choice {
            private(set) var item: HomeCheck?
            var problem: String?

            mutating func select(_ name: String, _ target: CheckTarget) {
                item = HomeCheck(name: name, target: target)
                problem = item == nil ? "Choose another item." : nil
            }

            mutating func filterChanged(_ text: String) {
                if !text.isEmpty, let item, !item.name.localizedCaseInsensitiveContains(text) {
                    self.item = nil
                }
                problem = nil
            }

            @MainActor mutating func save(_ candidate: HomeCheck?, to checks: Watchlist) -> String? {
                guard let candidate, problem == nil else { return nil }
                guard checks.add(name: candidate.name, target: candidate.target) else {
                    problem = "Couldn’t save this check. Choose another item or try again."
                    return nil
                }
                return candidate.name
            }
        }
        @State private var choice: Choice
        @State private var containers: [LocalContainers.Instance]?
        @State private var age = 24
        @State private var drives: [LocalDrive]?
        @State private var port = ""
        @State private var name = ""
        @State private var verifyModels = false
        @State private var file: URL?
        private let checks: Watchlist
        private let openApps: @MainActor () -> [AppChoice]
        init(
            appOnly: Bool = false, checks: Watchlist = .shared, choice: Choice = .init(),
            openApps: @escaping @MainActor () -> [AppChoice] = AddHomeCheck.runningApps,
            cancel: @escaping () -> Void, added: @escaping (String) -> Void
        ) {
            self.appOnly = appOnly
            self.checks = checks
            _choice = State(initialValue: choice)
            self.openApps = openApps
            self.cancel = cancel
            self.added = added
            _kind = State(initialValue: appOnly ? .app : .drive)
        }
        private var supportsCatalog: Bool { port == "11434" || port == "1234" }
        private var candidate: HomeCheck? {
            switch kind {
            case .service:
                guard let number = CheckTarget.port(port) else { return nil }
                let label = name.trimmingCharacters(in: .whitespacesAndNewlines)
                return HomeCheck(
                    name: label.isEmpty ? "Service on \(String(number))" : label,
                    target: verifyModels && supportsCatalog ? .modelServer(number) : .service(number))
            case .backup:
                guard let file else { return nil }
                return HomeCheck(name: file.lastPathComponent, target: .completionFile(file.path, age))
            case .app, .docker, .drive: return choice.item
            }
        }
        private var validation: String? {
            if checks.items.count >= HomeCheck.limit {
                return "All 12 checks are in use. Remove one to add another."
            }
            if kind == .service && !port.isEmpty && CheckTarget.port(port) == nil {
                return "Enter a port from 1 to 65535."
            }
            if let candidate, contains(candidate.target) { return "\(candidate.name) is already on the list." }
            return choice.problem
        }
        var body: some View {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text(appOnly ? "Add an app check" : "Add a check").font(DashboardText.title)
                        .accessibilityAddTraits(.isHeader)
                    Spacer()
                    if !appOnly { Button("Cancel", action: cancel).keyboardShortcut(.cancelAction) }
                }
                VStack(alignment: .leading, spacing: 14) {
                    if !appOnly {
                        HStack {
                            Text("What to check").font(.headline)
                            Spacer()
                            Picker("What to check", selection: $kind) {
                                ForEach(Kind.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                            }.labelsHidden().fixedSize().controlSize(.large)
                        }
                        Divider()
                    }
                    switch kind {
                    case .app:
                        appChoices
                        Label(
                            "Devices with app sync on can see its name, status and last successful check.",
                            systemImage: "iphone"
                        )
                        .font(.callout).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    case .drive: driveChoices
                    case .service: service
                    case .docker: docker
                    case .backup: backup
                    }
                    if let message = validation {
                        Label(message, systemImage: "exclamationmark.triangle").foregroundStyle(
                            HorizonStyle.warning
                        )
                        .fixedSize(horizontal: false, vertical: true).privacySensitive()
                    }
                    Divider()
                    HStack(spacing: 12) {
                        Text(candidate?.name ?? kind.prompt).lineLimit(2)
                            .foregroundStyle(HorizonStyle.secondaryText).privacySensitive()
                        Spacer()
                        if appOnly { Button("Cancel", action: cancel).keyboardShortcut(.cancelAction) }
                        Button("Add Check") {
                            if validation == nil, let name = choice.save(candidate, to: checks) {
                                added(name)
                            }
                        }
                        .keyboardShortcut(.defaultAction).controlSize(.large).horizonProminent()
                        .disabled(candidate == nil || validation != nil)
                        .accessibilityIdentifier("checks.save")
                    }
                }
            }
            .onChange(of: kind) {
                choice = Choice()
                filter = ""
            }
            .task(id: kind) {
                switch kind {
                case .app: apps = openApps()
                case .docker:
                    containers = nil
                    let result = await LocalContainers.list()
                    if !Task.isCancelled { containers = result ?? [] }
                case .drive:
                    drives = nil
                    let result = await LocalDrive.mounted()
                    if !Task.isCancelled { drives = result ?? [] }
                case .backup, .service: break
                }
            }
        }
        private static func runningApps() -> [AppChoice] {
            var used = Set<String>()
            return NSWorkspace.shared.runningApplications.compactMap { app -> AppChoice? in
                guard app.activationPolicy == .regular, !app.isTerminated, let id = app.bundleIdentifier,
                    id != Bundle.main.bundleIdentifier, used.insert(id).inserted
                else { return nil }
                return AppChoice(id: id, name: app.localizedName ?? id, icon: app.icon)
            }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        }
        private func browse() {
            let panel = NSOpenPanel()
            panel.canChooseDirectories = false
            panel.allowsMultipleSelection = false
            panel.allowedContentTypes = [.applicationBundle]
            panel.directoryURL = URL(fileURLWithPath: "/Applications")
            panel.prompt = "Choose"
            guard panel.runModal() == .OK, let url = panel.url?.resolvingSymlinksInPath() else { return }
            guard (try? url.resourceValues(forKeys: [.volumeIsLocalKey]))?.volumeIsLocal == true,
                let bundle = Bundle(url: url), let id = bundle.bundleIdentifier,
                id != Bundle.main.bundleIdentifier, bundle.executableURL != nil
            else {
                choice.problem = "Choose another application installed on this Mac."
                return
            }
            let item = AppChoice(
                id: id, name: url.deletingPathExtension().lastPathComponent,
                icon: NSWorkspace.shared.icon(forFile: url.path))
            filter = ""
            apps.removeAll { $0.id == item.id }
            apps.insert(item, at: 0)
            choice.select(item.name, .app(id))
        }

        private var appChoices: some View {
            let matches = apps.filter { filter.isEmpty || $0.name.localizedCaseInsensitiveContains(filter) }
            return VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    TextField("Search open apps", text: $filter).textFieldStyle(.roundedBorder)
                        .accessibilityLabel("Search open apps")
                    Button("Browse Apps…", action: browse)
                }
                choiceList {
                    if matches.isEmpty {
                        Text(
                            filter.isEmpty
                                ? "No open apps. Choose Browse Apps to find one."
                                : "No match. Try another name or browse installed apps."
                        )
                        .foregroundStyle(.secondary).frame(maxWidth: .infinity).padding(.vertical, 30)
                    }
                    ForEach(matches) { app in
                        choice(app.name, .app(app.id)) {
                            if let icon = app.icon {
                                Image(nsImage: icon).resizable().frame(width: 26, height: 26)
                            } else {
                                Image(systemName: "macwindow")
                            }
                        }
                    }
                }
                Text("Horizon checks every 15 seconds whether the app is open. It won’t launch or quit the app.")
                    .font(
                        .callout
                    ).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            .onChange(of: filter) { choice.filterChanged(filter) }
        }

        @ViewBuilder private var driveChoices: some View {
            Text("Select a drive to check its connection and free space. Files stay private.").foregroundStyle(
                .secondary)
            if let drives {
                if drives.isEmpty {
                    Label("Connect an external drive, then refresh.", systemImage: "externaldrive")
                    Button("Refresh") { Task { self.drives = await LocalDrive.mounted() ?? [] } }
                } else {
                    choiceList {
                        ForEach(drives) { drive in
                            choice(drive.name, .drive(drive.id)) { Image(systemName: "externaldrive.fill") }
                        }
                    }
                }
            } else {
                ProgressView("Looking for drives…")
            }
        }

        @ViewBuilder private var docker: some View {
            Text("Choose a container to check whether it’s running.").foregroundStyle(.secondary)
            if let containers {
                if containers.isEmpty {
                    Label("No containers found. Open Docker Desktop and try again.", systemImage: "shippingbox")
                    Button("Refresh") { Task { self.containers = await LocalContainers.list() ?? [] } }
                } else {
                    choiceList {
                        ForEach(containers) { item in
                            choice(item.name, .container(item.id)) { Image(systemName: "shippingbox") }
                        }
                    }
                }
            } else {
                ProgressView("Checking Docker Desktop…")
            }
        }

        @ViewBuilder private var backup: some View {
            Text("Choose a file updated after each successful backup. Only its date is checked.").foregroundStyle(
                .secondary)
            Picker("Expect an update within", selection: $age) {
                Text("24 hours").tag(24)
                Text("48 hours").tag(48)
                Text("7 days").tag(168)
            }.fixedSize()
            Button(file == nil ? "Choose File…" : "Change File…") {
                let panel = NSOpenPanel()
                panel.canChooseDirectories = false
                panel.allowsMultipleSelection = false
                guard panel.runModal() == .OK, let url = panel.url else { return }
                let location = url.resolvingSymlinksInPath()
                guard let info = try? location.resourceValues(forKeys: [.isRegularFileKey, .volumeIsLocalKey]),
                    info.volumeIsLocal == true, info.isRegularFile == true,
                    HomeCheck(name: location.lastPathComponent, target: .completionFile(location.path, age)) != nil
                else {
                    choice.problem = "Choose a file stored on this Mac."
                    return
                }
                choice.problem = nil
                file = location
            }
        }

        @ViewBuilder private var service: some View {
            Text("Choose a preset or enter the port from the app’s settings.").foregroundStyle(.secondary)
            HStack {
                ForEach(
                    [("Plex", "32400"), ("Web app", "3000"), ("Ollama", "11434"), ("LM Studio", "1234")], id: \.1
                ) { preset in
                    Button(preset.0) {
                        name = preset.0
                        port = preset.1
                        verifyModels = false
                        choice.problem = nil
                    }
                }
            }
            Grid(alignment: .leading, verticalSpacing: 10) {
                GridRow {
                    Text("Port")
                    TextField("Required", text: $port)
                }
                GridRow {
                    Text("Name")
                    TextField("Optional", text: $name)
                }
            }.textFieldStyle(.roundedBorder).controlSize(.large)
            if supportsCatalog { Toggle("Verify the model API", isOn: $verifyModels) }
            Text(
                verifyModels && supportsCatalog
                    ? "Checks the local model list without an API key. No prompts are sent."
                    : "Checks whether the local port is open."
            ).font(.callout).foregroundStyle(.secondary)
        }

        private func choiceList<Content: View>(@ViewBuilder content: () -> Content) -> some View {
            let choices = VStack(spacing: 2, content: content)
            return HorizonScroll {
                choices.padding(4).frame(maxWidth: .infinity)
            }.frame(height: 202).scrollBounceBehavior(.basedOnSize)
                .overlay {
                    RoundedRectangle(cornerRadius: 10).strokeBorder(HorizonStyle.rule).allowsHitTesting(false)
                }
        }
        private func contains(_ target: CheckTarget) -> Bool { checks.items.contains { $0.target == target } }
        private func choice<Icon: View>(_ name: String, _ target: CheckTarget, @ViewBuilder icon: () -> Icon)
            -> some View
        {
            let existing = contains(target)
            let chosen = choice.item?.target == target
            return Button {
                choice.select(name, target)
            } label: {
                HStack(spacing: 10) {
                    icon().frame(width: 28, height: 28)
                    Text(name).fontWeight(.medium).lineLimit(1).privacySensitive()
                    Spacer()
                    if existing {
                        Text("Added").foregroundStyle(.secondary)
                    } else {
                        Image(systemName: chosen ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(chosen ? HorizonStyle.action : Color.secondary)
                    }
                }.frame(minHeight: 44)
            }.buttonStyle(DashboardRowStyle(selected: chosen)).disabled(existing)
                .accessibilityLabel(existing ? "\(name), already added" : name)
                .accessibilityAddTraits(chosen ? .isSelected : [])
        }
    }
#endif
