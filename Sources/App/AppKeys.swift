#if os(iOS)
    import SwiftUI

    /// The strip is opened explicitly. Reuse the normal menu query, short-lived
    /// tokens and host-side focus checks. No polling while a person is typing.
    struct AppKeys: View {
        let session: PrivateSession
        let tag: String?
        let done, more: () -> Void
        @Environment(\.scenePhase) private var phase
        @State private var items: [DeskRow] = []
        @State private var name = ""
        @State private var message: String?
        @State private var cycle = 0
        @State private var busy = false
        @State private var submission: Task<Void, Never>?

        var body: some View {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    if busy {
                        ProgressView("Waiting for the Mac…").controlSize(.small)
                    } else if let message {
                        Text(message).accessibilityAddTraits(.isStaticText)
                        Button("Refresh", systemImage: "arrow.clockwise") { cycle += 1 }.frame(minHeight: 44)
                    } else if name.isEmpty {
                        ProgressView("Reading shortcuts…").controlSize(.small)
                    } else {
                        Text(name).foregroundStyle(.secondary).privacySensitive()
                        ForEach(items) { row in
                            Button {
                                perform(row)
                            } label: {
                                Text(row.title).fontWeight(.semibold).padding(.horizontal, 10)
                                    .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                            }.background(.quaternary, in: .rect(cornerRadius: 8))
                                .accessibilityLabel("\(name), \(row.title), \(row.keys)")
                                .privacySensitive()
                        }
                    }
                    if !busy {
                        Button("All Shortcuts", systemImage: "list.bullet", action: more)
                            .frame(minHeight: 44).foregroundStyle(HorizonStyle.action)
                    }
                }.font(.callout).fixedSize(horizontal: true, vertical: false)
            }
            .task(id: cycle) {
                message = nil
                name = ""
                items = []
                guard phase == .active, session.hasMacActions else { return }
                let page = await session.macActions(.menu)
                guard !Task.isCancelled, phase == .active else { return }
                guard let page, page.result == .ready, session.hasMacActions else {
                    message = "Couldn’t read this app’s shortcuts."
                    return
                }
                let pins = tag.flatMap { UserDefaults.standard.stringArray(forKey: "actionPins." + $0) } ?? []
                items = DesktopShortcuts.suggestions(for: page, tag: tag, pins: Array(pins.prefix(32)))
                name = page.name
                if items.isEmpty { message = "No quick shortcuts here." }
            }
            .onDisappear { submission?.cancel() }
        }

        private func perform(_ row: DeskRow) {
            guard !busy, session.hasMacActions, phase == .active else { return }
            busy = true
            submission = Task { @MainActor in
                guard !Task.isCancelled, phase == .active, session.hasMacActions else { return }
                let result = await session.macActions(.use(row.id))
                guard !Task.isCancelled, phase == .active else { return }
                busy = false
                if result?.result == .done {
                    done()
                } else {
                    items = []
                    message = result == nil ? "No confirmation. Check the Mac." : "Shortcut unavailable."
                    if let message { AccessibilityNotification.Announcement(message).post() }
                }
            }
        }
    }
#endif
