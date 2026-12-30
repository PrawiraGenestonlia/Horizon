#if os(macOS)
    import SwiftUI
    import HorizonKit

    enum ServerSection: String, CaseIterable {
        case overview = "Overview"
        case status = "Status"
        case activity = "Activity"
        case tasks = "Tasks"
        case readiness = "Diagnostics"
        case power = "Power & Startup"
        case remote = "Remote Access"
        case network = "Private Network"

        // Keep the old identifiers for windows restored by macOS.
        var title: String {
            switch self {
            case .overview: "Home"
            case .activity: "Activity"
            case .status: "Health"
            case .tasks: "Checks"
            case .remote: "Devices"
            case .power: "Power & Startup"
            case .readiness: "Diagnostics"
            case .network: "Advanced"
            }
        }
        static let main: [Self] = [.overview, .remote, .activity]
        static let destinations = main + [.status, .tasks]

        // Use the same gate for clicks, restored windows, commands and search.
        func isAvailable(hosting: Bool) -> Bool {
            switch self {
            case .remote, .network, .readiness: hosting
            case .overview, .activity, .status, .tasks, .power: true
            }
        }

        func restored(hosting: Bool) -> Self {
            isAvailable(hosting: hosting) ? self : .overview
        }

        func neighbor(in items: [Self], direction: MoveCommandDirection, hosting: Bool) -> Self? {
            guard direction == .up || direction == .down else { return nil }
            let enabled = items.filter { $0.isAvailable(hosting: hosting) }
            guard let index = enabled.firstIndex(of: self) else { return nil }
            let next = index + (direction == .up ? -1 : 1)
            return enabled.indices.contains(next) ? enabled[next] : nil
        }

        var symbol: String {
            switch self {
            case .overview: "house"
            case .activity: "clock.arrow.circlepath"
            case .status: "waveform.path.ecg"
            case .tasks: "checklist"
            case .readiness: "checkmark.circle"
            case .power: "powerplug.fill"
            case .remote: "desktopcomputer.and.macbook"
            case .network: "lock.shield.fill"
            }
        }
    }

    /// Only a running host supplies connection actions. A local dashboard
    /// doesn't construct a scanner, a pairing flow or a remote session.
    struct DashboardHosting {
        let pair, scan: () -> Void
        let connectHost, configureDisplay: (TrustedDevice) -> Void
    }

    struct ServerDashboard<Remote: View>: View {
        let devices: [TrustedDevice]
        let available: Set<String>
        var monitoring: Set<String> = []
        let local: Bool
        let issue: String?
        let hosting: DashboardHosting?
        let present: (HomePanel) -> Void
        @Binding var showDiagnostics: Bool
        @Binding var selection: String
        @ViewBuilder let remote: () -> Remote
        @State private var focusedCheck: UUID?
        @State private var checksPage = HomeChecksPanel.Page.list
        @State private var health = HealthNavigation(.status)
        // Measure before presenting either column. A compact window must not
        // collapse the sidebar twice or change the user's wider layout.
        @State private var visibility = NavigationSplitViewVisibility.all
        @State private var compactVisibility = NavigationSplitViewVisibility.detailOnly
        @State private var history = ReadingHistory()
        @State private var showActions = false
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        private let watch = ServerWatch.shared
        private var destination: ServerSection {
            (ServerSection(rawValue: selection) ?? .overview).restored(hosting: hosting != nil)
        }
        // Restore windows saved on the old Power page to Home.
        private var section: ServerSection {
            switch destination {
            case .power: .overview
            case .tasks: .status
            case .network: .remote
            default: destination
            }
        }
        private func open(
            _ target: ServerSection, pane: ServerHealth.Pane = .status, checks: HomeChecksPanel.Page = .list,
            checkID: UUID? = nil
        ) {
            guard target.isAvailable(hosting: hosting != nil) else { return }
            if target == .power || target == .network {
                present(target == .power ? .power : .connection)
                return
            }
            focusedCheck = checkID
            checksPage = checks
            health.pane = target == .tasks ? .tasks : pane
            selection = (target == .tasks ? ServerSection.status : target).rawValue
        }

        var body: some View {
            GeometryReader { bounds in
                dashboard(width: bounds.size.width)
            }
        }

        private func dashboard(width: CGFloat) -> some View {
            NavigationSplitView(columnVisibility: width < 760 ? $compactVisibility : $visibility) {
                GeometryReader { column in
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 8) {
                            BrandMark(size: 34)
                            Text("Home server").font(.system(size: 16, weight: .semibold))
                                .lineLimit(1).minimumScaleFactor(0.9)
                                .foregroundStyle(HorizonStyle.text)
                                .accessibilityIdentifier("sidebar.server")
                        }.padding(.horizontal, 16)
                        // On macOS the split view can extend the sidebar beneath
                        // the toolbar. Reserve only the space the system didn't.
                        .padding(.top, max(12, 60 - column.safeAreaInsets.top))
                        DashboardSidebarRows(
                            current: section == .readiness || section == .status ? .overview : section,
                            hosting: hosting != nil,
                            homeIssues: watch.issues.count + Watchlist.shared.missing.count
                                + (TaskWatch.shared.status?.needsReview == true ? 1 : 0)
                        ) { open($0) }
                        .padding(.horizontal, 12)
                        VStack(alignment: .leading, spacing: 4) {
                            Divider().padding(.vertical, 6)
                            HomeMenu(open: present, compact: false, hosting: hosting != nil)
                        }.labelStyle(.titleAndIcon).foregroundStyle(HorizonStyle.text).padding(.horizontal, 12)
                            .padding(.bottom, 12)
                    }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
                    .background(HorizonStyle.panel.ignoresSafeArea())
                    .navigationSplitViewColumnWidth(min: 174, ideal: 208, max: 260)
            } detail: {
                VStack(spacing: 0) {
                    Group {
                        switch section {
                        case .overview:
                            content(width: width)
                        case .status:
                            VStack(alignment: .leading, spacing: 12) {
                                Button("Home", systemImage: "chevron.backward") { open(.overview) }
                                    .horizonLink().keyboardShortcut("[", modifiers: .command)
                                ServerHealth(
                                    dashboard: health,
                                    checks: HomeChecksPanel(
                                        devices: devices, permissions: hosting == nil ? nil : { open(.remote) },
                                        page: $checksPage,
                                        focusedCheck: focusedCheck
                                    )
                                )
                            }.padding(24)
                        case .activity:
                            GeometryReader { area in
                                let margin: CGFloat = width < 760 ? 24 : 32
                                HorizonScroll {
                                    activity(minimum: max(0, area.size.height - margin * 2))
                                        .frame(maxWidth: 820, alignment: .leading)
                                        .padding(margin).frame(maxWidth: .infinity)
                                }.scrollBounceBehavior(.basedOnSize)
                            }
                        default:
                            HorizonScroll {
                                content(width: width).frame(maxWidth: 820, alignment: .leading)
                                    .padding(width < 760 ? 24 : 32).frame(maxWidth: .infinity)
                            }.scrollBounceBehavior(.basedOnSize).id(section)
                        }
                    }
                    .transition(reduceMotion ? .identity : .opacity.combined(with: .offset(y: 4)))
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: section)
                    #if HORIZON_APP_STORE
                        if hosting != nil { HostingNotices() }
                    #endif
                }
                .background(HorizonStyle.canvas.ignoresSafeArea())
                .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
                .toolbar {
                    if width < 760 {
                        ToolbarItem(placement: .navigation) {
                            Menu {
                                ForEach(ServerSection.main, id: \.self) { item in
                                    Button(item.isAvailable(hosting: hosting != nil) ? item.title : "Devices · Subscription required",
                                           systemImage: item.isAvailable(hosting: hosting != nil) ? item.symbol : "lock") {
                                        open(item)
                                    }
                                        .disabled(!item.isAvailable(hosting: hosting != nil))
                                }
                            } label: {
                                Label(section.title, systemImage: section.symbol)
                            }
                        }
                        ToolbarItem { HomeMenu(open: present, hosting: hosting != nil) }
                    }
                    ToolbarItem(placement: .navigation) {
                        Button("Go to…", systemImage: "magnifyingglass") { showActions = true }.help(
                            "Go to… (⌘K)")
                    }
                }
            }.navigationSplitViewStyle(.balanced)
                .onChange(of: watch.latest?.measured, initial: true) { _, date in
                    if let date, hosting == nil || !devices.isEmpty {
                        history.record(
                            date, critical: watch.issues.contains(.criticalHeat),
                            warning: watch.issues.first?.label)
                    }
                }
                .onChange(of: devices.isEmpty) { _, empty in if empty { history = ReadingHistory() } }
                .focusedSceneValue(
                    \.dashboardRoutes,
                    DashboardRoutes(hosting: hosting != nil, list: { showActions = true }, open: { open($0) })
                )
                .sheet(isPresented: $showActions) {
                    DestinationPicker(hosting: hosting != nil) { target in
                        showActions = false
                        open(target)
                    }
                }
                .onAppear {
                    if selection != destination.rawValue { selection = destination.rawValue }
                    if issue != nil { open(.remote) } else if destination == .tasks { open(.tasks) }
                }
                .onChange(of: health.pane) { old, new in
                    if old == .tasks && new != .tasks {
                        focusedCheck = nil
                        checksPage = .list
                    }
                }
                .onChange(of: Watchlist.shared.openChecks, initial: true) { _, requested in
                    if requested {
                        Watchlist.shared.openChecks = false
                        open(.tasks, checks: TaskWatch.shared.status?.needsReview == true ? .tasks : .list)
                    }
                }
                .onChange(of: showDiagnostics, initial: true) {
                    if showDiagnostics {
                        showDiagnostics = false
                        open(.readiness)
                    }
                }
                .onChange(of: issue) { _, next in if next != nil { open(.remote) } }
        }

        @ViewBuilder private func content(width: CGFloat) -> some View {
            switch destination {
            case .overview, .power:
                HomeOverview(
                    devices: devices, available: available, monitoring: monitoring, hosting: hosting,
                    status: { open(.status, pane: $0) },
                    tasks: { open(.tasks, checks: $0) },
                    remote: { open(.remote) },
                    powerSettings: { present(.power) }, margin: width >= 860 ? 32 : 24,
                    history: history)
            case .status, .tasks:
                EmptyView()
            case .activity:
                EmptyView()  // Laid out relative to the available viewport above.
            case .readiness:
                VStack(alignment: .leading, spacing: 16) {
                    Button("Home", systemImage: "chevron.backward") { open(.overview) }
                        .horizonLink().keyboardShortcut("[", modifiers: .command)
                    ReadinessPanel(
                        devices: devices, available: available, monitoring: monitoring, local: local,
                        open: { open($0) })
                }
            case .remote, .network:
                remote()
            }
        }

        private func activity(minimum: CGFloat) -> some View {
            DashboardActivity(
                minimum: minimum, checkHealth: { open(.status) },
                open: { item in
                    if item.target == .status {
                        open(.status, pane: .alerts)
                    } else if let id = item.checkID {
                        guard Watchlist.shared.items.contains(where: { $0.id == id }) else { return }
                        open(.tasks, checkID: id)
                    } else {
                        open(.tasks, checks: .tasks)
                    }
                })
        }
    }

    struct HistoryReset { let reset: () -> Void }
    struct DashboardRoutes {
        let hosting: Bool
        let list: () -> Void
        let open: (ServerSection) -> Void
    }
    extension FocusedValues {
        @Entry var dashboardRoutes: DashboardRoutes?
        @Entry var historyReset: HistoryReset?
    }
    struct DashboardCommands: Commands {
        @FocusedValue(\.dashboardRoutes) private var routes
        @FocusedValue(\.historyReset) private var history
        var body: some Commands {
            CommandMenu("Go") {
                Button("Go to…") { routes?.list() }.keyboardShortcut("k").disabled(routes == nil)
                ForEach(ServerSection.destinations, id: \.self) { item in
                    Button(item.title) { routes?.open(item) }
                        .disabled(routes == nil || !item.isAvailable(hosting: routes?.hosting == true))
                }
                Divider()
                Button("Return to Now") { history?.reset() }.keyboardShortcut(.escape, modifiers: []).disabled(
                    history == nil)
            }
        }
    }
    private struct DestinationPicker: View {
        let hosting: Bool
        let choose: (ServerSection) -> Void
        @State private var search = ""
        @Environment(\.dismiss) private var dismiss
        private var choices: [ServerSection] {
            (ServerSection.destinations + [.power, .readiness, .network]).filter {
                $0.isAvailable(hosting: hosting)
                    && (search.isEmpty || $0.title.localizedStandardContains(search)
                        || ($0 == .tasks && "Apps and tasks".localizedStandardContains(search)))
            }
        }
        var body: some View {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    TextField("Find a screen", text: $search).textFieldStyle(.roundedBorder)
                        .onSubmit { if let first = choices.first { choose(first) } }
                    Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                }
                if choices.isEmpty { Text("No matching screens").foregroundStyle(.secondary) }
                ForEach(choices, id: \.self) { item in
                    Button {
                        choose(item)
                    } label: {
                        Label(item.title, systemImage: item.symbol).frame(
                            maxWidth: .infinity, minHeight: 32, alignment: .leading
                        ).contentShape(Rectangle())
                    }.buttonStyle(DashboardRowStyle())
                }
            }.padding(24).frame(width: 408).horizonTheme()
        }
    }

    private struct DashboardActivity: View {
        let minimum: CGFloat
        let checkHealth: () -> Void
        let open: (Entry) -> Void
        struct Entry: Identifiable {
            let id: UUID
            let title, detail: String
            let time: Date
            let target: ServerSection
            var checkID: UUID? = nil
        }
        private var entries: [Entry] {
            var rows = ServerWatch.shared.events.map {
                Entry(
                    id: $0.id, title: $0.issue.label, detail: $0.resolved ? "Resolved" : $0.issue.advice,
                    time: $0.time, target: .status)
            }
            for event in Watchlist.shared.events {
                if let item = Watchlist.shared.items.first(where: { $0.id == event.check }) {
                    rows.append(
                        Entry(
                            id: event.id, title: item.name,
                            detail: event.event == .recovered ? "Restored" : "Check failed", time: event.time,
                            target: .tasks, checkID: item.id))
                }
            }
            rows += TaskWatch.shared.history.entries.map {
                Entry(id: $0.id, title: "Task", detail: $0.text, time: $0.date, target: .tasks)
            }
            return rows.sorted { $0.time > $1.time }
        }
        var body: some View {
            let groups = Dictionary(grouping: entries, by: { Calendar.current.startOfDay(for: $0.time) })
            VStack(alignment: .leading, spacing: 24) {
                Text("Activity").font(DashboardText.title).accessibilityAddTraits(.isHeader)
                if groups.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "clock.badge.checkmark").font(.system(size: 38, weight: .light))
                            .foregroundStyle(HorizonStyle.secondaryText).accessibilityHidden(true)
                        Text("No recent activity").font(DashboardText.section)
                        Text("Health alerts, check results and task changes will appear here.")
                            .foregroundStyle(HorizonStyle.secondaryText)
                            .multilineTextAlignment(.center).frame(maxWidth: 300)
                        Button("View Mac health", action: checkHealth).horizonLink().frame(minHeight: 32)
                    }
                    .padding(.vertical, 20)
                    .frame(maxWidth: .infinity, minHeight: max(0, minimum - 104))
                }
                ForEach(groups.keys.sorted(by: >), id: \.self) { day in
                    VStack(alignment: .leading, spacing: 0) {
                        Text(day.formatted(date: .long, time: .omitted)).font(DashboardText.section).padding(
                            .bottom, 8)
                        ForEach(groups[day] ?? []) { item in
                            Button {
                                open(item)
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: item.target.symbol).frame(width: 24)
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(item.title).fontWeight(.semibold)
                                        Text(item.detail).foregroundStyle(HorizonStyle.secondaryText)
                                    }
                                    Spacer()
                                    Text(item.time, style: .time).monospacedDigit().foregroundStyle(
                                        HorizonStyle.secondaryText)
                                    Image(systemName: "chevron.forward").foregroundStyle(
                                        HorizonStyle.secondaryText)
                                }.frame(minHeight: 60).contentShape(Rectangle())
                            }.buttonStyle(DashboardRowStyle())
                            Divider().padding(.leading, 36 + DashboardRowStyle.inset)
                        }
                    }
                }
            }.frame(maxWidth: .infinity, alignment: .leading).privacySensitive()
        }
    }
    /// Share the row geometry, selection and pointer feedback with the live session.
    private struct DashboardSidebarRows: View {
        let current: ServerSection
        var sharing = false
        var hosting = true
        var homeIssues = 0
        let open: (ServerSection) -> Void
        @FocusState private var focused: ServerSection?

        private var items: [ServerSection] {
            sharing ? [.overview, .status, .tasks] : ServerSection.main
        }

        var body: some View {
            ViewThatFits(in: .vertical) {
                rows.fixedSize(horizontal: false, vertical: true)
                HorizonScroll { rows }.scrollBounceBehavior(.basedOnSize)
            }
            .frame(maxHeight: .infinity, alignment: .top)
            .onMoveCommand { direction in
                guard let next = focused?.neighbor(in: items, direction: direction, hosting: hosting) else { return }
                focused = next
                open(next)
            }
        }

        private var rows: some View {
            VStack(alignment: .leading, spacing: 5) {
                ForEach(items, id: \.self) { item in
                    row(item).focused($focused, equals: item)
                }
            }
        }

        private func row(_ item: ServerSection) -> some View {
            let session = sharing && item == .overview
            let title = session ? "Sharing" : item.title
            let selected = current == item
            let locked = !item.isAvailable(hosting: hosting)
            return Button { open(item) } label: {
                HStack(spacing: 10) {
                    Image(systemName: session ? "rectangle.on.rectangle" : item.symbol)
                        .font(.system(size: 15, weight: .medium)).frame(width: 21)
                        .foregroundStyle(selected ? HorizonStyle.action : HorizonStyle.secondaryText)
                        .accessibilityHidden(true)
                    Text(title).fontWeight(selected ? .semibold : .medium)
                        .foregroundStyle(locked ? HorizonStyle.secondaryText : HorizonStyle.text)
                        .lineLimit(1).minimumScaleFactor(0.9)
                    Spacer(minLength: 0)
                    if locked {
                        Image(systemName: "lock").font(.callout).foregroundStyle(HorizonStyle.secondaryText)
                            .accessibilityLabel("Subscription required")
                    } else if item == .overview && homeIssues > 0 {
                        Text(homeIssues, format: .number).monospacedDigit().foregroundStyle(HorizonStyle.warning)
                    } else if item == .tasks && (!Watchlist.shared.missing.isEmpty
                        || TaskWatch.shared.status?.needsReview == true) {
                        Image(systemName: "exclamationmark.circle.fill").foregroundStyle(HorizonStyle.warning)
                            .accessibilityLabel("Work needs attention")
                    }
                }.frame(minHeight: 38)
            }
            .buttonStyle(DashboardRowStyle(selected: selected))
            .disabled(locked)
            .accessibilityIdentifier("sidebar.\(item.rawValue)")
            .accessibilityAddTraits(selected ? .isSelected : [])
            .accessibilityHint(locked ? "Use Subscribe or Restore Purchases at the bottom of the window to pair a device." : "")
            .help(locked ? "To pair a device, subscribe or restore purchases below." : title)
        }
    }

    struct DashboardRail: View {
        let section: ServerSection
        let open: (ServerSection) -> Void
        var present: ((HomePanel) -> Void)?
        private var sharing: Bool { present == nil }
        var body: some View {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 10) {
                    BrandMark(size: 32)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Home server").font(.system(size: 15, weight: .semibold))
                        Text("This Mac").font(.callout).foregroundStyle(.secondary)
                    }
                }.padding(.horizontal, 9).padding(.bottom, 25)
                DashboardSidebarRows(current: section, sharing: sharing, open: open)
                if let present {
                    Divider().padding(.vertical, 12)
                    HomeMenu(open: present, compact: false)
                }
            }
            .padding(.horizontal, 12).padding(.vertical, 22).frame(width: 192)
            .background(HorizonStyle.panel)
        }
    }
#endif
