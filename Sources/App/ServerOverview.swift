import SwiftUI

#if SWIFT_PACKAGE
    import HorizonKit
#endif

extension ServerTopic {
    var symbol: String {
        switch self {
        case .desktop: "display.2"
        case .power: "powerplug"
        case .health: "waveform.path.ecg"
        case .network: "network"
        case .work: "checklist"
        }
    }
}

extension ReadingTone {
    var color: Color {
        switch self {
        case .good: HorizonStyle.success
        case .caution: HorizonStyle.warning
        case .critical: HorizonStyle.bad
        default: HorizonStyle.secondaryText
        }
    }
    var symbol: String {
        switch self {
        case .good: "checkmark.circle"
        case .caution: "exclamationmark.triangle"
        case .critical: "xmark.circle"
        case .waiting: "clock"
        case .paused: "pause.circle"
        case .unknown: "questionmark.circle"
        case .normal: "info.circle"
        }
    }
}

#if os(macOS)
    extension ServerReadiness {
        var label: String {
            switch self {
            case .monitor: "Monitor enabled"
            case .desktop: "Desktop enabled"
            case .review: "Review access"
            case .paused: "Paused"
            case .finishLocally: "Finish pairing on Wi-Fi"
            case .unpaired: "Not paired"
            }
        }
        var tone: ReadingTone {
            switch self {
            case .monitor, .desktop: .good
            case .paused: .paused
            case .finishLocally, .review: .caution
            case .unpaired: .normal
            }
        }
    }
#endif

struct ReadingLabel: View {
    let text: String
    let tone: ReadingTone
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.colorSchemeContrast) private var contrast
    var body: some View {
        HStack(spacing: 6) {
            if tone == .waiting {
                ProgressView().controlSize(.small).accessibilityHidden(true)
            } else {
                Image(systemName: tone.symbol).accessibilityHidden(true)
                    .contentTransition(.opacity).animation(reduced ? nil : .easeOut(duration: 0.14), value: tone)
            }
            Text(text).monospacedDigit()
        }.foregroundStyle(contrast == .increased ? HorizonStyle.text : tone.color)
            .font(DashboardText.small.weight(.medium)).fixedSize(horizontal: false, vertical: true)
    }
}

private struct ServerRow: View {
    let line: ServerLine
    let selected: Bool
    var sideBySide = false
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.dynamicTypeSize) private var type
    #if os(iOS)
        @State private var hovered = false
    #endif
    private var label: some View { ReadingLabel(text: line.value, tone: line.tone) }
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: line.id.symbol).font(.title3).frame(width: 24).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                ViewThatFits(in: .horizontal) {
                    if !type.isAccessibilitySize {
                        HStack(spacing: 12) {
                            Text(line.title).fontWeight(.semibold).fixedSize()
                            Spacer(minLength: 0)
                            label.fixedSize()
                        }
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text(line.title).fontWeight(.semibold).fixedSize(horizontal: false, vertical: true)
                        label
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
                if let supporting = line.supporting, sideBySide || !selected || line.id == .work {
                    Text(supporting).font(DashboardText.time).monospacedDigit()
                        .foregroundStyle(HorizonStyle.secondaryText).lineLimit(nil)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Image(systemName: sideBySide ? "chevron.forward" : selected ? "chevron.down" : "chevron.forward")
                .font(.footnote.weight(.semibold)).frame(width: 14)
                .opacity(sideBySide && selected ? 0 : 1)
                .contentTransition(reduced ? .identity : .symbolEffect(.replace))
                .foregroundStyle(HorizonStyle.secondaryText).accessibilityHidden(true)
        }.padding(.horizontal, sideBySide ? 12 : 0).padding(.vertical, 12).foregroundStyle(HorizonStyle.text)
            .frame(maxWidth: .infinity, minHeight: DashboardText.rowHeight, alignment: .leading)
            .contentShape(Rectangle())
            #if os(iOS)
                .background {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(selected ? HorizonStyle.selection : hovered ? HorizonStyle.panel : .clear)
                        .padding(.vertical, 2)
                        .animation(reduced ? nil : .easeOut(duration: 0.09), value: hovered)
                }
                .onHover { hovered = $0 }
            #endif
            .accessibilityElement(children: .combine).accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Rows keep their identities across readings, including when the main
/// message changes. Inspections are keyed by date rather than a screen index.
struct ServerOverview<Actions: View, Details: View, Footer: View>: View {
    let page: ServerPage
    let history: ReadingHistory
    let margin: CGFloat
    var close: (() -> Void)? = nil
    var hostName: String? = nil
    var localMac: String? = nil
    @Binding var path: [ServerTopic]
    var openHealth: (() -> Void)? = nil
    var wide = false
    @ViewBuilder let actions: () -> Actions
    @ViewBuilder let details: (ServerTopic) -> Details
    @ViewBuilder let footer: () -> Footer
    @State private var selection: ServerTopic?
    @State private var minute: MinuteReading?
    @FocusState private var focused: ServerTopic?
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.accessibilityReduceMotion) private var reduced
    private var now: Date { page.date ?? .now }
    private var rowInset: CGFloat {
        #if os(macOS)
            DashboardRowStyle.inset
        #else
            0
        #endif
    }
    private func open(_ topic: ServerTopic) {
        guard page.rows.contains(where: { $0.id == topic }) else { return }
        if wide { path = [topic]; return }
        if topic == .health, let openHealth {
            openHealth()
            return
        }
        #if os(macOS)
            withAnimation(reduced ? nil : .smooth(duration: 0.22)) {
                selection = selection == topic ? nil : topic
            }
        #else
            path = [topic]
        #endif
    }

    var body: some View {
        stack
            #if os(macOS)
                .focusedSceneValue(\.historyReset, minute == nil ? nil : HistoryReset { minute = nil })
            #endif
            .onChange(of: page.rows.map(\.id)) { _, ids in
                if let last = path.last, !ids.contains(last) { path = [] }
                if let selection, !ids.contains(selection) { self.selection = nil }
            }
            .onChange(of: page.headline) { _, value in
                if (wide || path.isEmpty) && minute == nil { AccessibilityNotification.Announcement(value).post() }
            }
            .onChange(of: path) { old, new in
                if new.isEmpty, let topic = old.last {
                    focused = topic
                }
            }
    }
    private var impact: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(page.headline).font(DashboardText.impact)
                .foregroundStyle(HorizonStyle.text)
                .fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
            Text(page.guidance).foregroundStyle(HorizonStyle.secondaryText).lineSpacing(1)
                .fixedSize(horizontal: false, vertical: true)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private var introduction: some View {
        #if os(macOS)
            HStack(alignment: .center, spacing: 16) {
                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 8) {
                        if page.tone == .caution || page.tone == .critical || page.tone == .paused {
                            ReadingLabel(text: page.state, tone: page.tone)
                        } else if let identity = localMac ?? hostName {
                            Text(identity).font(.system(size: 13, weight: .medium))
                                .lineLimit(2).truncationMode(.middle).help(identity)
                                .foregroundStyle(HorizonStyle.secondaryText).privacySensitive()
                        }
                        impact
                    }
                    actions()
                }.frame(maxWidth: .infinity, alignment: .leading)
                DevicePortrait(mac: localMac ?? hostName ?? "")
                    .containerRelativeFrame(.horizontal) { width, _ in
                        min(196, width * 0.29)
                    }
            }
        #else
            VStack(alignment: .leading, spacing: 16) {
                if let hostName {
                    MacIdentity(name: hostName) { checked }
                } else {
                    checked
                }
                impact
                actions()
            }.frame(maxWidth: .infinity, alignment: .leading)
        #endif
    }

    private var stack: some View {
        #if os(macOS)
            NavigationStack(path: $path) { content }
        #else
            content
        #endif
    }
    private var activeTopic: ServerTopic? {
        if let selection, page.rows.contains(where: { $0.id == selection }) { return selection }
        return wide ? page.inspectedTopic(path.last) : nil
    }

    private var content: some View {
        HStack(alignment: .top, spacing: 0) {
            overviewList
            #if os(iOS)
                if wide, let selected = page.rows.first(where: { $0.id == activeTopic }) {
                    Divider()
                    detail(selected, alongside: true)
                        .frame(maxWidth: 530, maxHeight: .infinity, alignment: .topLeading)
                }
            #endif
        }.background(HorizonStyle.canvas)
            #if os(iOS)
                .navigationTitle("Monitor")
                .navigationBarTitleDisplayMode(.inline)
                .safeAreaPadding(.bottom, 24)
            #else
                .navigationTitle(page.title)
            #endif
            .toolbar {
                if let close {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done", action: close).accessibilityHint("Closes Monitor.")
                    }
                }
            }
            .navigationDestination(for: ServerTopic.self) { id in
                if let line = page.rows.first(where: { $0.id == id }) {
                    detail(line).navigationTitle(line.title)
                        #if os(iOS)
                            .navigationBarTitleDisplayMode(type.isAccessibilitySize ? .inline : .automatic)
                        #endif
                        .toolbar {
                            if let close {
                                ToolbarItem(placement: .confirmationAction) {
                                    Button("Done", action: close).accessibilityHint("Closes Monitor.")
                                }
                            }
                        }
                }
            }
            .privacySensitive()
    }

    private var overviewList: some View {
        HorizonScroll {
            VStack(alignment: .leading, spacing: 20) {
                introduction
                #if os(macOS)
                    MinuteHistory(entries: history.completed(at: now), now: now, selected: $minute)
                #endif
                VStack(alignment: .leading, spacing: 0) {
                    HStack {
                        Text("Status").font(DashboardText.section).foregroundStyle(HorizonStyle.text)
                            .accessibilityAddTraits(.isHeader)
                        #if os(macOS)
                            Spacer()
                            checked
                        #endif
                    }.padding(.bottom, 6)
                    ForEach(page.rows) { line in
                        Button {
                            open(line.id)
                        } label: {
                            ServerRow(line: line, selected: activeTopic == line.id, sideBySide: wide)
                        }
                            #if os(macOS)
                                .buttonStyle(DashboardRowStyle(selected: selection == line.id))
                            #else
                                .buttonStyle(.plain)
                            #endif
                            .focused($focused, equals: line.id)
                            .accessibilityIdentifier("status." + line.id.rawValue)
                            .contextMenu {
                                Button(
                                    !wide && selection == line.id ? "Hide details" : "Show details",
                                    systemImage: "info.circle"
                                ) { open(line.id) }
                            }
                            #if os(macOS)
                                .accessibilityValue(selection == line.id ? "Expanded" : "Collapsed")
                            #endif
                        #if os(macOS)
                            if selection == line.id {
                                VStack(alignment: .leading, spacing: 12) {
                                    if !line.note.isEmpty {
                                        Text(line.note).font(DashboardText.small).foregroundStyle(
                                            HorizonStyle.secondaryText)
                                    }
                                    details(line.id).labeledContentStyle(VitalRowStyle())
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.leading, 36 + rowInset).padding(.trailing, 26 + rowInset).padding(.vertical, 16)
                                .transition(reduced ? .identity : .opacity.combined(with: .offset(y: -5)))
                            }
                        #endif
                        if line.id != page.rows.last?.id {
                            Rectangle().fill(HorizonStyle.rule).frame(height: 1).padding(.leading, 36 + rowInset)
                                .accessibilityHidden(true)
                        }
                    }
                }
                footer()
            }.frame(maxWidth: 780, alignment: .leading)
                .padding(.horizontal, margin).padding(.vertical, 24)
                .frame(maxWidth: .infinity)
        }
    }
    @ViewBuilder private var checked: some View {
        if let date = page.date {
            HStack(spacing: 6) {
                if !page.snapshot && hostName != nil { StatusLight(tint: HorizonStyle.success, size: 6) }
                Text(
                    (page.snapshot ? "Snapshot · " : hostName == nil ? "Updated " : "Live · ")
                        + DashboardText.time(date, relativeTo: .now, seconds: true)
                )
                .monospacedDigit().font(DashboardText.small).foregroundStyle(HorizonStyle.secondaryText)
            }
        }
    }
    private func detail(_ line: ServerLine, alongside: Bool = false) -> some View {
        HorizonScroll {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 8) {
                    #if os(iOS)
                        if alongside {
                            Text(line.title).font(DashboardText.section)
                                .foregroundStyle(HorizonStyle.text).accessibilityAddTraits(.isHeader)
                        }
                    #else
                        Text(line.title).font(DashboardText.title).foregroundStyle(HorizonStyle.text)
                            .accessibilityAddTraits(.isHeader)
                    #endif
                    if line.id != .desktop || line.tone != .good {
                        ReadingLabel(text: line.value, tone: line.tone)
                    }
                    if !line.note.isEmpty {
                        Text(line.note).foregroundStyle(HorizonStyle.text).fixedSize(
                            horizontal: false, vertical: true)
                    }
                    if let time = line.time {
                        Text("Updated " + DashboardText.time(time, relativeTo: .now, seconds: true))
                            .monospacedDigit().font(DashboardText.small).foregroundStyle(
                                HorizonStyle.secondaryText)
                    }
                }
                details(line.id)
                    .labeledContentStyle(VitalRowStyle())
            }.padding(.horizontal, margin).padding(.vertical, 24)
                .frame(maxWidth: .infinity, alignment: .leading)
        }.background(alongside ? HorizonStyle.panel : HorizonStyle.canvas)
            .id(line.id)
    }
}
