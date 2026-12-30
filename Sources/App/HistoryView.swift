#if os(macOS)
    import HorizonKit
    import Charts
    import SwiftUI

    @MainActor @Observable final class HistoryLog {
        static let shared = HistoryLog()
        private let url = URL.applicationSupportDirectory.appending(path: "Horizon/Health/trends.json")
        private(set) var data = HealthHistory()
        private(set) var enabled = UserDefaults.standard.bool(forKey: "macHistoryEnabled")
        private(set) var error = false
        private var lastWrite: Date?
        private init() {
            if enabled, let bytes = try? Data(contentsOf: url), bytes.count <= 1_500_000,
                let history = try? JSONDecoder().decode(HealthHistory.self, from: bytes),
                history.values.count <= 2880
            {
                data = history
            }
        }
        func setEnabled(_ on: Bool) {
            UserDefaults.standard.set(on, forKey: "macHistoryEnabled")
            enabled = on
            lastWrite = nil
            clear()
        }
        func clear() {
            data = HealthHistory()
            error = false
            if FileManager.default.fileExists(atPath: url.path) {
                do { try FileManager.default.removeItem(at: url) } catch { self.error = true }
            }
        }
        func record(_ sample: ServerReading, gap: TimeInterval) {
            guard enabled else { return }
            data.record(sample.vitals, at: sample.measured, gap: gap)
            if let lastWrite, (0..<300).contains(sample.measured.timeIntervalSince(lastWrite)) { return }
            lastWrite = sample.measured
            do {
                var dir = url.deletingLastPathComponent()
                try FileManager.default.createDirectory(
                    at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
                var flags = URLResourceValues()
                flags.isExcludedFromBackup = true
                try dir.setResourceValues(flags)
                try JSONEncoder().encode(data).write(to: url, options: .atomic)
                error = false
            } catch { self.error = true }
        }
    }

    struct TrendPreferences: View {
        private let log = HistoryLog.shared
        @AppStorage("localEnergyPrice") private var price = 0.0
        @State private var confirm = false
        var body: some View {
            Section("Health trends") {
                Toggle(
                    "Keep 30 days of history",
                    isOn: Binding(
                        get: { log.enabled },
                        set: { on in
                            if on { log.setEnabled(true) } else { confirm = true }
                        })
                ).toggleStyle(.switch)
                    .confirmationDialog("Turn off history and delete these readings?", isPresented: $confirm) {
                        Button("Delete History", role: .destructive) { log.setEnabled(false) }
                    }
                Text(
                    "Stores 15-minute summaries of CPU, memory, temperature and estimated power locally. No app names or network addresses."
                ).font(.callout).foregroundStyle(.secondary)
                if log.enabled {
                    LabeledContent(
                        "Price per kWh (\(Locale.current.currency?.identifier ?? "local currency"))"
                    ) {
                        TextField("Rate", value: $price, format: .number).frame(width: 94)
                    }
                }
            }
        }
    }

    struct HistoryView: View {
        let log = HistoryLog.shared
        @State private var days = 1
        @AppStorage("localEnergyPrice") private var price = 0.0
        var body: some View {
            HealthBlock("Trends on this Mac") {
                if !log.enabled {
                    Text("Turn on history to see how your Mac runs over time.").foregroundStyle(HorizonStyle.secondaryText)
                    PanelButton(topic: .privacy, title: "Privacy & History…")
                }
                if log.error {
                    Label("Couldn’t update the local history file.", systemImage: "exclamationmark.triangle")
                        .foregroundStyle(HorizonStyle.warning)
                }
                if log.enabled {
                    Picker("Period", selection: $days) {
                        Text("24 hours").tag(1)
                        Text("7 days").tag(7)
                        Text("30 days").tag(30)
                    }.pickerStyle(.segmented).labelsHidden()
                    let rows = log.data.recent(days: days)
                    let total = HealthHistory.Estimate(rows)
                    if rows.isEmpty {
                        ProgressView("Waiting for a reading…")
                    } else {
                        Chart(rows) { point in
                            if let cpu = point.cpu {
                                BarMark(x: .value("Time", point.time), y: .value("CPU", cpu)).foregroundStyle(
                                    HorizonStyle.cpu)
                            }
                            if let memory = point.memory {
                                PointMark(x: .value("Time", point.time), y: .value("Memory", memory)).symbolSize(9)
                                    .foregroundStyle(HorizonStyle.memory)
                            }
                        }.chartYScale(domain: 0...100).frame(height: 150)
                            .chartXScale(domain: Date.now.addingTimeInterval(-Double(days) * 86400)...Date.now)
                        HStack {
                            Label("CPU %", systemImage: "chart.bar.fill").foregroundStyle(HorizonStyle.cpu)
                            Label("Memory %", systemImage: "circle.fill").foregroundStyle(HorizonStyle.memory)
                            Spacer()
                            if let high = rows.compactMap(\.peakC).max() { Text("Peak CPU temp \(high)°C") }
                        }.font(.callout)
                        if total.seconds > 0 {
                            Divider()
                            LabeledContent(
                                "Estimated energy",
                                value: "\(total.kwh.formatted(.number.precision(.fractionLength(3)))) kWh")
                            Text(
                                "Measured for \(total.seconds/3600,format:.number.precision(.fractionLength(2))) hours. Gaps are excluded. System readings may differ from wall power."
                            ).font(.callout).foregroundStyle(.secondary)
                            if let forecast = total.monthlyKWh {
                                LabeledContent(
                                    "30 days at this load",
                                    value: "\(forecast.formatted(.number.precision(.fractionLength(1)))) kWh")
                                if price.isFinite && price > 0 && price < 100000 {
                                    LabeledContent(
                                        "Estimated cost",
                                        value: (forecast * price).formatted(
                                            .currency(code: Locale.current.currency?.identifier ?? "XXX")))
                                }
                            } else {
                                Text("Monthly projection available after 15 minutes of readings.").foregroundStyle(
                                    .secondary)
                            }
                        } else {
                            Text("Power readings unavailable.").foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
    }
#endif
