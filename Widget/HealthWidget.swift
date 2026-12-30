import SwiftUI
import WidgetKit

struct HealthEntry: TimelineEntry {
    let date: Date
    let value: PhoneSummary?
}

struct HealthProvider: TimelineProvider {
    func placeholder(in context: Context) -> HealthEntry {
        HealthEntry(
            date: .now,
            value: PhoneSummary(
                name: "Mac", measured: .now, cpu: 15, memory: 42, degrees: 45, warning: false, task: nil))
    }
    func getSnapshot(in context: Context, completion: @escaping (HealthEntry) -> Void) {
        completion(
            context.isPreview ? placeholder(in: context) : HealthEntry(date: .now, value: PhoneSummary.read()))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<HealthEntry>) -> Void) {
        let now = Date()
        let value = PhoneSummary.read(now: now)
        var entries = [HealthEntry(date: now, value: value)]
        if let value { entries.append(HealthEntry(date: value.expiry, value: nil)) }
        completion(Timeline(entries: entries, policy: .after(value?.expiry ?? now.addingTimeInterval(3600))))
    }
}
struct HealthWidgetView: View {
    let entry: HealthEntry
    @Environment(\.widgetFamily) var family
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let value = entry.value {
                Label(value.name, systemImage: value.warning ? "exclamationmark.triangle.fill" : "desktopcomputer")
                    .foregroundStyle(value.warning ? HorizonStyle.warning : .primary).font(.headline).lineLimit(1)
                HStack(spacing: 2) {
                    Text("Checked")
                    Text(value.measured, style: .relative)
                    Text("ago")
                }.foregroundStyle(HorizonStyle.secondaryText).font(.caption).minimumScaleFactor(0.75).lineLimit(1)
                Spacer(minLength: 0)
                if let task = value.task { Text(task).font(.caption.weight(.medium)).lineLimit(1) }
                if family == .systemMedium {
                    HStack(spacing: 26) {
                        metric("CPU", value.cpu, "%", HorizonStyle.cpu)
                        metric("Memory", value.memory, "%", HorizonStyle.memory)
                        metric("CPU temp", value.degrees, "°C", HorizonStyle.temperature)
                    }
                } else {
                    HStack {
                        metric("CPU", value.cpu, "%", HorizonStyle.cpu)
                        Spacer()
                        metric("RAM", value.memory, "%", HorizonStyle.memory)
                    }
                }
            } else {
                Label("Mac Health", systemImage: "desktopcomputer").font(.headline)
                Text("Enable Health Summary in Settings, then open Monitor.").font(.caption).foregroundStyle(
                    .secondary)
            }
        }.frame(maxWidth: .infinity, alignment: .leading).privacySensitive().foregroundStyle(HorizonStyle.text)
            .containerBackground(for: .widget) {
                HorizonStyle(dark: scheme == .dark).background
                LinearGradient(
                    colors: [HorizonStyle.action.opacity(0.07), .clear],
                    startPoint: .topLeading, endPoint: .bottomTrailing)
            }
    }
    func metric(_ label: String, _ value: Int?, _ unit: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label).font(.caption.weight(.medium)).foregroundStyle(color)
            Text(value.map { "\($0)\(unit)" } ?? "—").font(.title3.bold()).monospacedDigit().minimumScaleFactor(
                0.7
            ).lineLimit(1)
        }
    }
}

@main struct HorizonHealth: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: PhoneSummary.kind, provider: HealthProvider()) { entry in
            HealthWidgetView(entry: entry)
        }
        .configurationDisplayName("Mac Health")
        .description("Last reading from Monitor. Tap to open Horizon.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}
