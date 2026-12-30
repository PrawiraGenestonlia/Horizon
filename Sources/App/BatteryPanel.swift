import SwiftUI

#if SWIFT_PACKAGE
    import HorizonKit
#endif

/// Charge is the level right now. Health is the maximum capacity reported
/// by macOS. A missing health reading must never look like an empty battery.
struct BatterySummary: View {
    let data: ServerVitals
    let levels: [Int?]
    var local = false
    var compact = false
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        VStack(spacing: 14) {
            if compact {
                if let level = data.battery {
                    bar(
                        "Battery", level: level,
                        color: data.plugged == false && level <= 15 ? HorizonStyle.warning : HorizonStyle.action)
                }
                if let health = data.batteryHealth {
                    bar("Maximum capacity", level: health, color: HorizonStyle.success)
                }
            } else {
                let layout =
                    size.isAccessibilitySize
                    ? AnyLayout(VStackLayout(spacing: 14)) : AnyLayout(HStackLayout(spacing: 16))
                layout {
                    if let level = data.battery {
                        meter(
                            "Charge", level: level,
                            color: data.plugged == false && level <= 15
                                ? HorizonStyle.warning : HorizonStyle.action)
                    }
                    if let health = data.batteryHealth {
                        meter("Health", level: health, color: HorizonStyle.success)
                            .help("Maximum battery capacity compared with when it was new.")
                    }
                }
            }
            if !compact, let level = data.battery, levels.compactMap({ $0 }).count > 1 {
                VStack(spacing: 6) {
                    ChargeBars(levels: levels)
                        .frame(height: 40)
                        .accessibilityHidden(true)
                    HStack {
                        Text(local ? "Last hour" : "This check-in")
                        Spacer()
                        Text("Now").monospacedDigit()
                    }.font(.caption).foregroundStyle(HorizonStyle.secondaryText)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Charge history")
                .accessibilityValue(
                    "Started at \(levels.compactMap { $0 }.first ?? level) percent, now \(level) percent")
            }
            VStack(spacing: 10) {
                HStack(spacing: 6) {
                    Label(
                        data.powerSourceLabel,
                        systemImage: data.plugged == true ? "powerplug.fill" : "battery.50percent"
                    )
                    .fontWeight(.medium)
                    Spacer(minLength: 4)
                    if let watts = data.watts, local {
                        Text(VitalText.measurement(watts, "W")).monospacedDigit()
                            .accessibilityLabel("System power, \(VitalText.measurement(watts, "watts"))")
                            .help("System power")
                    }
                }
                if let mode = data.energyMode {
                    LabeledContent("Energy mode", value: mode.rawValue)
                        .labeledContentStyle(VitalRowStyle())
                }
            }
        }
    }

    private func bar(_ title: String, level: Int, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            LabeledContent(title, value: VitalText.percent(level))
                .labeledContentStyle(VitalRowStyle()).font(.headline).monospacedDigit()
            ProgressView(value: Double(level), total: 100)
                .progressViewStyle(.linear).tint(color)
                .animation(reduced ? nil : .smooth(duration: 0.42), value: level)
                .accessibilityHidden(true)
        }
    }

    @ViewBuilder private func meter(_ name: String, level: Int, color: Color) -> some View {
        if size.isAccessibilitySize {
            LabeledContent(name, value: VitalText.percent(level)).labeledContentStyle(VitalRowStyle())
        } else {
            VStack(spacing: 8) {
                HorizonMeter(value: level, color: color)
                Text(name).font(.subheadline.weight(.semibold))
            }
            .padding(.vertical, 5).frame(maxWidth: .infinity)
            .accessibilityElement(children: .ignore).accessibilityLabel(name).accessibilityValue(
                "\(level) percent")
        }
    }
}

private struct ChargeBars: View {
    let levels: [Int?]
    var body: some View {
        Canvas { context, size in
            let slot = size.width / CGFloat(max(1, levels.count))
            let width = max(1, slot * 0.68)
            for (index, value) in levels.enumerated() {
                let x = slot * (CGFloat(index) + 0.5) - width / 2
                let track = CGRect(x: x, y: 0, width: width, height: size.height)
                context.fill(
                    Path(roundedRect: track, cornerRadius: 2),
                    with: .color(HorizonStyle.secondaryText.opacity(0.09)))
                guard let value else { continue }
                let height = max(2, size.height * CGFloat(value) / 100)
                let bar = CGRect(x: x, y: size.height - height, width: width, height: height)
                context.fill(Path(roundedRect: bar, cornerRadius: 2), with: .color(HorizonStyle.action))
            }
        }
    }
}

#if os(macOS)
    struct MacEnergyPanel: View {
        let reading: ServerReading
        private let watch = ServerWatch.shared
        var body: some View {
            let data = reading.vitals
            VStack(alignment: .leading, spacing: 12) {
                if data.battery != nil {
                    BatterySummary(data: data, levels: watch.charge.levels, local: true)
                    if let minutes = reading.minutesRemaining {
                        LabeledContent(
                            data.charging == true ? "Until full" : "Time remaining",
                            value: Duration.seconds(minutes * 60).formatted(
                                .units(allowed: [.hours, .minutes], width: .narrow)))
                    }
                    if let count = reading.cycles { LabeledContent("Cycle count", value: count.formatted()) }
                } else if let mode = data.energyMode {
                    LabeledContent("Energy mode", value: mode.rawValue)
                }
                if data.battery == nil, let power = data.watts {
                    LabeledContent("System power", value: VitalText.measurement(power, "W"))
                }
                Divider()
                EnergyApps()
            }.labeledContentStyle(VitalRowStyle())
        }
    }

    /// Resolve names and icons on the Mac only while displaying the ranking.
    /// Counters are local to this view and never enter ServerVitals or history.
    private struct EnergyApps: View {
        @State private var ranks: [AppEnergy.Rank]?
        @State private var unavailable = false
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        var body: some View {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Recent app energy").font(.headline)
                    Spacer()
                    Text("Up to 30 sec").font(.caption).foregroundStyle(.secondary)
                }
                .help(
                    "Relative energy recorded for open apps over the last 30 seconds. Some background helpers are excluded."
                )
                if let ranks, !ranks.isEmpty {
                    ForEach(ranks) { row in
                        if let app = NSRunningApplication(processIdentifier: row.id), let name = app.localizedName
                        {
                            HStack(spacing: 8) {
                                if let icon = app.icon {
                                    Image(nsImage: icon).resizable().frame(width: 20, height: 20)
                                }
                                Text(name).lineLimit(1).truncationMode(.middle).privacySensitive()
                                Spacer(minLength: 4)
                                GeometryReader { geo in
                                    Capsule().fill(HorizonStyle.action.opacity(0.14))
                                        .overlay(alignment: .leading) {
                                            Capsule().fill(HorizonStyle.action)
                                                .frame(width: max(2, geo.size.width * row.fraction))
                                        }
                                }.frame(width: 74, height: 5)
                            }
                            .accessibilityElement(children: .combine)
                            .accessibilityValue(
                                "\(Int((row.fraction * 100).rounded())) percent of the most active app")
                        }
                    }
                } else {
                    Text(
                        unavailable
                            ? "Energy counters unavailable"
                            : ranks == nil ? "Measuring app activity…" : "No notable app activity"
                    )
                    .font(.callout).foregroundStyle(.secondary)
                }
            }
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.24), value: ranks?.map(\.id))
            .task {
                var meter = AppEnergy()
                var previous = ContinuousClock.now
                while !Task.isCancelled {
                    let apps = NSWorkspace.shared.runningApplications
                    let owners: [(prefix: String, pid: Int32)] = apps.compactMap { app in
                        guard app.activationPolicy == .regular, !app.isTerminated,
                            let path = app.bundleURL?.path
                        else { return nil }
                        return (path + "/Contents/", app.processIdentifier)
                    }
                    var counters = [Int32: AppEnergy.Reading]()
                    for app in apps where !app.isTerminated {
                        let pid = app.processIdentifier
                        let owner: Int32
                        if app.activationPolicy == .regular {
                            owner = pid
                        } else if let path = app.bundleURL?.path,
                            let parent = owners.first(where: { path.hasPrefix($0.prefix) })
                        {
                            owner = parent.pid
                        } else {
                            continue
                        }
                        counters[pid] = AppEnergy.Reading.sample(pid: pid, owner: owner)
                    }
                    let now = ContinuousClock.now
                    let elapsed = previous.duration(to: now).components
                    previous = now
                    unavailable = counters.isEmpty
                    ranks = meter.update(
                        counters, seconds: Double(elapsed.seconds) + Double(elapsed.attoseconds) / 1e18)
                    do { try await Task.sleep(for: .seconds(3)) } catch { break }
                }
            }.onDisappear { ranks = nil }
        }
    }
#endif
