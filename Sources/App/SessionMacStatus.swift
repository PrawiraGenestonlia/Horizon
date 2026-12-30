#if os(macOS)
    import SwiftUI
    import HorizonKit

    /// Uses the Mac's local samples regardless of the viewer's health permissions.
    /// Names and individual checks appear only when someone opens the full report.
    struct SessionMacStatus: View {
        @Environment(\.openWindow) private var openWindow
        var navigate: ((ServerHealth.Pane) -> Void)?
        private func open(_ pane: ServerHealth.Pane) {
            if let navigate { navigate(pane) } else { HealthNavigation.show(pane, using: openWindow) }
        }
        private let watch = ServerWatch.shared
        private let checks = Watchlist.shared
        private let task = TaskWatch.shared
        private var data: ServerVitals? { watch.latest?.vitals }

        private enum Shortcut: Hashable {
            case alert, network, task, checks

            var pane: ServerHealth.Pane {
                switch self {
                case .alert: .alerts
                case .network: .network
                case .task, .checks: .tasks
                }
            }
        }

        // A row keeps its identity when a warning appears or a reading changes.
        private var shortcuts: [Shortcut] {
            var rows: [Shortcut] = []
            if !watch.issues.isEmpty { rows.append(.alert) }
            if data?.upload != nil || data?.download != nil { rows.append(.network) }
            if task.watching || task.status != nil { rows.append(.task) }
            if !checks.items.isEmpty && (task.status?.needsReview != true || !checks.missing.isEmpty) {
                rows.append(.checks)
            }
            return rows
        }

        var body: some View {
            let rows = shortcuts
            VStack(spacing: 0) {
                Button {
                    HealthNavigation.show(.status, using: openWindow)
                } label: {
                    VStack(alignment: .leading, spacing: 16) {
                        HStack {
                            Text("Mac status").font(DashboardText.section)
                            Spacer(minLength: 4)
                            HStack(spacing: 5) {
                                Text("Open Health")
                                Image(systemName: "arrow.up.right.square").accessibilityHidden(true)
                            }.foregroundStyle(HorizonStyle.action)
                        }
                        HStack(spacing: 12) {
                            metric("CPU", VitalText.percent(data?.cpu), HorizonStyle.cpu, \.cpu)
                            separator
                            metric("Memory", VitalText.percent(data?.memory), HorizonStyle.memory, \.memory)
                            separator
                            if let temperature = data?.cpuC {
                                metric(
                                    "CPU temp.", "\(temperature)°C",
                                    (data?.heat ?? 0) >= 2 ? HorizonStyle.warning : HorizonStyle.temperature,
                                    \.cpuC)
                            } else {
                                metric("Thermal", data?.heatLabel ?? "—", HorizonStyle.temperature, nil)
                            }
                        }
                    }.padding(.vertical, 16)
                }
                .buttonStyle(DashboardRowStyle(placement: .grouped(first: true, last: rows.isEmpty)))
                .help("Open Mac Health in a separate window")
                .accessibilityIdentifier("session.health")

                ForEach(rows, id: \.self) { item in
                    Rectangle().fill(HorizonStyle.rule).frame(height: 1).padding(.horizontal, 16)
                        .accessibilityHidden(true)
                    Button {
                        open(item.pane)
                    } label: {
                        HStack(spacing: 8) {
                            shortcutLabel(item)
                            Image(systemName: navigate == nil ? "arrow.up.right.square" : "chevron.forward")
                                .font(.caption.weight(.semibold)).frame(width: 14)
                                .foregroundStyle(HorizonStyle.secondaryText).accessibilityHidden(true)
                        }
                        .padding(.vertical, 8).frame(minHeight: 40)
                    }
                    .buttonStyle(DashboardRowStyle(placement: .grouped(first: false, last: item == rows.last)))
                    .help("Open " + item.pane.rawValue)
                    .accessibilityIdentifier("session.\(item)")
                }
            }
            .font(.callout).foregroundStyle(HorizonStyle.text).multilineTextAlignment(.leading)
            .background(HorizonStyle.panel, in: .rect(cornerRadius: 12))
            .privacySensitive()
        }

        private var separator: some View {
            Rectangle().fill(HorizonStyle.rule).frame(width: 1, height: 36).accessibilityHidden(true)
        }

        private func metric(_ title: String, _ value: String, _ color: Color, _ path: KeyPath<ServerVitals, Int?>?)
            -> some View
        {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).foregroundStyle(HorizonStyle.secondaryText)
                    Text(value).font(.system(size: 20, weight: .semibold)).monospacedDigit()
                        .lineLimit(1).minimumScaleFactor(0.7)
                }.layoutPriority(1)
                if let path {
                    let values = watch.history.suffix(40).map { $0[keyPath: path] }
                    ViewThatFits(in: .horizontal) {
                        VitalTrend(values: values, tint: color)
                            .frame(minWidth: 48, idealWidth: 48, maxWidth: .infinity, minHeight: 32, maxHeight: 32)
                            .accessibilityHidden(true)
                        Color.clear.frame(width: 0, height: 0)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
        }

        @ViewBuilder private func shortcutLabel(_ item: Shortcut) -> some View {
            switch item {
            case .network:
                Image(systemName: "network").frame(width: 18).accessibilityHidden(true)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 16) {
                        Text("Network").fontWeight(.medium)
                        Spacer(minLength: 0)
                        rates
                    }
                    rates.frame(maxWidth: .infinity, alignment: .trailing)
                }
            case .alert:
                shortcut(watch.issues.first?.label ?? "", "exclamationmark.triangle.fill", warning: true)
            case .task:
                shortcut(task.label, "terminal", warning: task.status?.needsReview == true)
            case .checks:
                shortcut(checks.headline, "checklist", warning: !checks.missing.isEmpty)
            }
        }

        private var rates: some View {
            HStack(spacing: 16) {
                Label(VitalText.speed(data?.download), systemImage: "arrow.down")
                    .accessibilityLabel("Download \(VitalText.speed(data?.download))")
                Label(VitalText.speed(data?.upload), systemImage: "arrow.up")
                    .accessibilityLabel("Upload \(VitalText.speed(data?.upload))")
            }.monospacedDigit().foregroundStyle(HorizonStyle.secondaryText)
        }

        private func shortcut(_ title: String, _ symbol: String, warning: Bool) -> some View {
            HStack(spacing: 8) {
                Image(systemName: warning ? "exclamationmark.triangle.fill" : symbol)
                    .frame(width: 18).accessibilityHidden(true)
                Text(title).fontWeight(.medium).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }.foregroundStyle(warning ? HorizonStyle.warning : HorizonStyle.text)
        }
    }
#endif
