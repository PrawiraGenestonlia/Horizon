#if os(iOS)
    import SwiftUI
    #if SWIFT_PACKAGE
        import HorizonKit
    #endif

    struct MacActions: View {
        let session: PrivateSession
        let tag: String?
        private enum Tab: String, CaseIterable {
            case apps = "Apps"
            case menu = "Menu"
            case windows = "Windows"
            case keys = "Keys"
            var request: DeskQuery {
                switch self {
                case .apps, .keys: .apps
                case .menu: .menu
                case .windows: .windows
                }
            }
        }
        @Environment(\.dismiss) private var dismiss
        @Environment(\.scenePhase) private var phase
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @State private var tab: Tab
        init(session: PrivateSession, tag: String?, showMenu: Bool = false) {
            self.session = session
            self.tag = tag
            _tab = State(initialValue: showMenu && session.hasMacWindowActions ? .menu : .apps)
        }
        @State private var search = ""
        @State private var page: DeskPage?
        @State private var failure: String?
        @State private var retry = 0
        @State private var busy = false
        @State private var pendingPower: PowerAction?
        @State private var authorizing = false
        @State private var sending: Task<Void, Never>?
        @State private var editing: KeySequence?
        @State private var sequences: [KeySequence] = []
        @State private var showCancel = false
        private var storage: String? { tag.map { "sequences." + $0 } }
        @State private var pins = [String]()
        @State private var editingPins = false
        private var pinKey: String? { tag.map { "actionPins." + $0 } }
        // Pin a label only for ranking. Sending an action still needs a fresh
        // selection token from the active Mac and all normal host checks.
        private func token(_ row: DeskRow) -> String {
            DesktopShortcuts.pin(
                tag: tag ?? "", section: tab.rawValue, app: tab == .menu ? (page?.name ?? "") : "", row: row)
        }
        private func pinned(_ row: DeskRow) -> Bool { pins.contains(token(row)) }
        private func togglePin(_ row: DeskRow) {
            guard let pinKey else { return }
            let id = token(row)
            if pins.contains(id) {
                pins.removeAll { $0 == id }
            } else {
                pins.insert(id, at: 0)
                pins = Array(pins.prefix(32))
            }
            UserDefaults.standard.set(pins, forKey: pinKey)
        }
        private func pinLabel(_ row: DeskRow) -> String { (pinned(row) ? "Unpin " : "Pin ") + row.title }
        private var visible: [DeskRow] {
            let rows = (page?.rows ?? []).filter { row in
                matches(row.title + " " + row.detail + " " + row.keys)
            }
            guard tab == .apps || tab == .menu, !editingPins, !pins.isEmpty else { return rows }
            return rows.filter { pinned($0) } + rows.filter { !pinned($0) }
        }

        private func matches(_ text: String) -> Bool {
            search.isEmpty || text.localizedStandardContains(search)
        }

        var body: some View {
            NavigationStack {
                VStack(spacing: 10) {
                    Picker("Actions", selection: $tab) {
                        ForEach(Tab.allCases.filter { session.hasMacWindowActions || $0 == .apps || $0 == .keys },
                                id: \.self) { Text($0.rawValue).tag($0) }
                    }.pickerStyle(.segmented).padding(.horizontal).disabled(busy)
                    if tag != nil, !visible.isEmpty, tab == .apps || tab == .menu {
                        HStack {
                            Text(
                                editingPins
                                    ? "Tap items to pin or unpin"
                                    : (tab == .menu ? (page?.name ?? "Menu") : "Quick access")
                            ).font(.footnote.weight(.medium)).foregroundStyle(.secondary)
                            Spacer()
                            Button(
                                editingPins ? "Finish" : "Edit Pins",
                                systemImage: editingPins ? "checkmark" : "pin"
                            ) { editingPins.toggle() }.font(.subheadline).frame(minHeight: 40)
                        }.padding(.horizontal, 18).disabled(busy)
                    }
                    if tab == .keys {
                        keyList
                    } else if let failure {
                        ContentUnavailableView {
                            Label("Refresh Mac Actions", systemImage: "arrow.clockwise")
                        } description: {
                            Text(failure)
                        } actions: {
                            Button("Try Again") { retry += 1 }
                        }
                    } else if let page {
                        content(page)
                    } else {
                        Spacer()
                        ProgressView("Checking your Mac…")
                        Spacer()
                    }
                }
                .overlay(alignment: .bottom) {
                    if busy {
                        HStack {
                            ProgressView().controlSize(.small)
                            if showCancel {
                                Button("Stop Sequence", role: .cancel) {
                                    sending?.cancel()
                                    showCancel = false
                                    busy = false
                                }
                            } else {
                                Text("Waiting for your Mac…")
                            }
                        }.padding().background(.regularMaterial, in: Capsule()).padding()
                    }
                }
                .navigationTitle("Mac Actions").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
                    if tab != .keys {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button("Refresh", systemImage: "arrow.clockwise") { retry += 1 }.disabled(busy)
                        }
                    }
                }
                .searchable(
                    text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search actions")
            }
            .privacySensitive()
            .presentationDetents([.large])
            .onAppear {
                if let pinKey {
                    pins = Array((UserDefaults.standard.stringArray(forKey: pinKey) ?? []).prefix(32))
                }
                if let storage, let data = UserDefaults.standard.data(forKey: storage) {
                    sequences = KeySequence.load(data)
                }
            }
            .task(id: tab.rawValue + String(retry)) {
                failure = nil
                page = nil
                guard tab != .keys else { return }
                // Debounce tab changes before enumerating another application's menu.
                try? await Task.sleep(for: .milliseconds(155))
                guard !Task.isCancelled, phase == .active else { return }
                let value = await session.macActions(tab.request)
                guard !Task.isCancelled else { return }
                if let value, value.result == .ready {
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.16)) { page = value }
                } else {
                    failure = "Check that your Mac is unlocked and control is on."
                }
            }
            .onChange(of: tab) {
                editingPins = false
                search = ""
                page = nil
                failure = nil
            }
            .onChange(of: phase) {
                if phase == .background || (phase == .inactive && !authorizing) {
                    sending?.cancel()
                    dismiss()
                }
            }
            .alert(
                pendingPower?.label ?? "Power",
                isPresented: Binding(get: { pendingPower != nil }, set: { if !$0 { pendingPower = nil } }),
                presenting: pendingPower
            ) { action in
                Button(action.label, role: .destructive) { performPower(action) }
                Button("Cancel", role: .cancel) {}
            } message: { action in
                Text(action.warning)
            }
            .onDisappear {
                sending?.cancel()
                page = nil
            }
            .sheet(item: $editing) { item in
                SequenceEditor(sequence: item) { saved in
                    if let i = sequences.firstIndex(where: { $0.id == saved.id }) {
                        sequences[i] = saved
                    } else if sequences.count < 12 {
                        sequences.append(saved)
                    }
                    persist()
                }
            }
        }

        private func performPower(_ action: PowerAction) {
            guard !busy, let tag, let nonce = page?.powerNonce, nonce.count == 32, session.hasMacActions else {
                return
            }
            busy = true
            authorizing = true
            sending = Task { @MainActor in
                defer {
                    busy = false
                    authorizing = false
                }
                do {
                    let proof = try await BiometricAccess.sign(action.challenge(nonce), tag: tag, power: action)
                    try Task.checkCancellation()
                    guard phase != .background, session.hasMacActions else { return }
                    let reply = await session.macActions(.power(action, proof))
                    if reply?.result == .done {
                        dismiss()
                    } else {
                        failure =
                            "Mac didn’t confirm the request. Check its screen and refresh before trying again."
                    }
                } catch { return }
            }
        }
        private func persist() {
            guard let storage, let data = try? JSONEncoder().encode(sequences) else { return }
            UserDefaults.standard.set(data, forKey: storage)
        }

        private func perform(_ item: DeskRow) {
            if editingPins {
                if tab == .apps || tab == .menu { togglePin(item) }
                return
            }
            guard !busy, session.hasMacActions else { return }
            busy = true
            sending = Task { @MainActor in
                let status = await session.macActions(.use(item.id))
                guard !Task.isCancelled else { return }
                busy = false
                if status?.result == .done {
                    dismiss()
                } else if status == nil {
                    failure = "The Mac didn’t confirm the action. Check the screen before trying again."
                } else {
                    failure = "The selected item changed or is no longer available."
                }
            }
        }

        @ViewBuilder private func content(_ info: DeskPage) -> some View {
            if !search.isEmpty && visible.isEmpty {
                ContentUnavailableView.search(text: search)
            } else if visible.isEmpty {
                ContentUnavailableView(
                    tab == .menu ? "No menu shortcuts" : "Nothing available",
                    systemImage: tab == .windows ? "macwindow" : "command",
                    description: Text(
                        tab == .menu
                            ? "Focus a window on the shared display and refresh. Some apps don’t expose menu shortcuts."
                            : "Open an app on the Mac and refresh."))
            } else if tab == .apps {
                ScrollView {
                    HStack {
                        Label("On your Mac", systemImage: "desktopcomputer")
                        Spacer()
                        if let plugged = info.plugged {
                            Label(
                                info.battery.map { "\($0)% · " + (plugged ? "Plugged in" : "Battery") }
                                    ?? (plugged ? "Plugged in" : "Battery"),
                                systemImage: plugged ? "powerplug.fill" : "battery.50percent")
                        }
                    }.font(.subheadline).foregroundStyle(.secondary).padding(.vertical, 6).padding(.horizontal, 18)
                    if info.powerNonce != nil, tag != nil, !editingPins, search.isEmpty {
                        HStack(spacing: 8) {
                            ForEach(PowerAction.allCases) { action in
                                Button {
                                    pendingPower = action
                                } label: {
                                    VStack(spacing: 5) {
                                        Image(systemName: action.symbol).font(.title3)
                                        Text(action.label).font(.caption.weight(.medium))
                                    }.frame(maxWidth: .infinity, minHeight: 57)
                                }.buttonStyle(.bordered).disabled(busy)
                            }
                        }.padding(.horizontal, 16)
                    }
                    if info.health != nil {
                        NavigationLink {
                            MobileHealth(session: session, legacyActions: !session.hasMacHealth)
                        } label: {
                            HStack {
                                Label("Mac Health", systemImage: "waveform.path.ecg")
                                Spacer()
                                Image(systemName: "chevron.right").font(.caption)
                            }.frame(minHeight: 44).padding(.horizontal, 14)
                                .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 14))
                        }.padding(.horizontal, 16)
                    }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 10)], spacing: 10) {
                        ForEach(visible) { row in
                            Button {
                                perform(row)
                            } label: {
                                VStack(spacing: 9) {
                                    Image(systemName: symbol(row.title)).font(.title2).foregroundStyle(.tint)
                                    Text(row.title).font(.subheadline.weight(.medium)).foregroundStyle(.primary)
                                        .lineLimit(2).multilineTextAlignment(.center)
                                }.frame(maxWidth: .infinity, minHeight: 84).padding(4)
                                    .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 18))
                            }.buttonStyle(.plain).accessibilityLabel(
                                editingPins ? pinLabel(row) : "Open \(row.title)"
                            )
                            .overlay(alignment: .topTrailing) {
                                if editingPins || pinned(row) {
                                    Image(systemName: pinned(row) ? "pin.fill" : "pin").foregroundStyle(.tint)
                                        .padding(7).allowsHitTesting(false).accessibilityHidden(true)
                                }
                            }
                        }
                    }.padding(.horizontal, 16).disabled(busy)
                }
            } else {
                List {
                    Section {
                        ForEach(visible) { row in
                            Button {
                                perform(row)
                            } label: {
                                HStack(spacing: 12) {
                                    Image(
                                        systemName: tab == .windows
                                            ? "macwindow"
                                            : (pinned(row) ? "pin.fill" : editingPins ? "pin" : "command")
                                    ).foregroundStyle(
                                        .tint)
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(row.title).fontWeight(.medium)
                                        Text(row.detail).font(.caption).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    if !row.keys.isEmpty {
                                        Text(row.keys).font(.body.monospaced()).foregroundStyle(.secondary)
                                    }
                                }.frame(minHeight: 45).contentShape(Rectangle())
                            }.buttonStyle(.plain).accessibilityLabel(
                                editingPins ? pinLabel(row) : row.title + " " + row.detail + " " + row.keys)
                        }
                    } header: {
                        Text(tab == .menu ? info.name : "Choose a window")
                    } footer: {
                        Text(
                            tab == .menu
                                ? (editingPins
                                    ? "Pins stay on this phone for the selected Mac and app."
                                    : "Tap an enabled shortcut to run it in the active app.")
                                : "Tap a window to show it. Windows on other screens move and resize to fit the shared display. Document titles stay on the Mac."
                        )
                    }
                }.disabled(busy)
            }
        }

        private var keyList: some View {
            List {
                Section {
                    ForEach(sequences.filter { matches($0.name + " " + $0.summary) }) { sequence in
                        Button {
                            run(sequence)
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Label(sequence.name, systemImage: "play.circle.fill").font(.headline)
                                Text(sequence.summary).font(.subheadline).foregroundStyle(.secondary)
                            }.frame(minHeight: 44)
                        }.swipeActions {
                            Button("Delete", role: .destructive) {
                                sequences.removeAll { $0.id == sequence.id }
                                persist()
                            }
                            Button("Edit") { editing = sequence }.tint(HorizonStyle.action)
                        }
                    }
                    if sequences.count < 12 {
                        Button("New Sequence", systemImage: "plus.circle") { editing = KeySequence() }
                    }
                } header: {
                    Text("Sequences")
                } footer: {
                    Text(
                        storage == nil
                            ? "These sequences last until you close Mac Actions."
                            : "Saved on this device for this Mac. Swipe to edit or delete.")
                }
                Section("Shortcuts") {
                    ForEach(QuickChord.allCases.filter { matches($0.rawValue) }, id: \.self) { key in
                        Button(key.rawValue) { run(.init(name: key.rawValue, steps: [key])) }.frame(minHeight: 36)
                    }
                }
            }.disabled(busy)
        }

        private func run(_ sequence: KeySequence) {
            guard !busy, session.hasMacActions else { return }
            showCancel = sequence.steps.count > 1
            busy = true
            sending = Task { @MainActor in
                let complete = await session.runKeys(sequence)
                guard !Task.isCancelled else { return }
                busy = false
                showCancel = false
                if complete { dismiss() }
            }
        }

        private func symbol(_ title: String) -> String {
            switch title {
            case "Terminal", "iTerm", "iTerm2": "terminal.fill"
            case "Code", "Visual Studio Code", "Xcode": "chevron.left.forwardslash.chevron.right"
            case "Codex", "Claude": "sparkles"
            case "Firefox", "Google Chrome", "Arc": "globe"
            case "Finder": "folder.fill"
            case "Safari": "safari.fill"
            case "Notes": "note.text"
            case "Calendar": "calendar"
            case "Messages": "message.fill"
            case "Mail": "envelope.fill"
            case "Music": "music.note"
            case "Photos": "photo.on.rectangle"
            case "Preview": "doc.richtext"
            case "TextEdit": "doc.text"
            case "Maps": "map.fill"
            case "Activity Monitor": "waveform.path.ecg"
            case "System Settings": "gearshape.fill"
            case "Calculator": "plus.forwardslash.minus"
            default: "checklist"
            }
        }
    }

    private struct SequenceEditor: View {
        @Environment(\.dismiss) private var dismiss
        @State var sequence: KeySequence
        let save: (KeySequence) -> Void
        var body: some View {
            NavigationStack {
                Form {
                    Section("Name") { TextField("For example, Find copied text", text: $sequence.name) }
                    Section {
                        ForEach(sequence.steps.indices, id: \.self) { i in
                            HStack {
                                Text("\(i+1)").monospacedDigit().foregroundStyle(.secondary)
                                Text(sequence.steps[i].rawValue)
                            }
                        }.onDelete { sequence.steps.remove(atOffsets: $0) }
                        if sequence.steps.count < 6 {
                            Menu("Add Step", systemImage: "plus.circle") {
                                ForEach(QuickChord.allCases, id: \.self) { key in
                                    Button(key.rawValue) { sequence.steps.append(key) }
                                }
                            }
                        }
                    } header: {
                        Text("Steps")
                    } footer: {
                        Text(
                            "Up to six shortcuts run in order. Swipe a step to remove it. Check which Mac app has focus before running."
                        )
                    }
                }.horizonForm().navigationTitle("Shortcut Sequence").navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Save") {
                                save(sequence)
                                dismiss()
                            }.disabled(!sequence.valid)
                        }
                    }
            }
        }
    }
#endif
