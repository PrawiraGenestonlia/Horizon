import Foundation

/// Local counters only. Never assume a computer used power across a gap.
public struct HealthHistory: Codable, Sendable {
    public struct Bucket: Codable, Sendable, Identifiable {
        public var id: Date { time }
        public let time: Date
        var load = 0, samples = 0
        var ram = 0, ramSamples = 0
        public fileprivate(set) var peakC: Int?
        public fileprivate(set) var seconds = 0.0
        public fileprivate(set) var wattSeconds = 0.0
        public var cpu: Int? { samples > 0 ? load / samples : nil }
        public var memory: Int? { ramSamples > 0 ? ram / ramSamples : nil }
    }
    public fileprivate(set) var values = [Bucket]()
    public init() {}
    public mutating func record(_ sample: ServerVitals, at date: Date, gap: TimeInterval) {
        let start = Date(timeIntervalSince1970: floor(date.timeIntervalSince1970 / 900) * 900)
        if values.last?.time != start {
            values.removeAll { $0.time <= start.addingTimeInterval(-30 * 86400) || $0.time > start }
            if values.last?.time != start { values.append(Bucket(time: start)) }
        }
        let index = values.count - 1
        if let cpu = sample.cpu, (0...100).contains(cpu) {
            values[index].load += cpu
            values[index].samples += 1
        }
        if let ram = sample.memory, (0...100).contains(ram) {
            values[index].ram += ram
            values[index].ramSamples += 1
        }
        if let temp = sample.cpuC {
            values[index].peakC = max(values[index].peakC ?? temp, temp)
        }
        if let watts = sample.watts, watts.isFinite, (0...3000).contains(watts), gap > 0, gap <= 10 {
            values[index].seconds += gap
            values[index].wattSeconds += watts * gap
        }
    }
    public func recent(days: Int, now: Date = .now) -> [Bucket] {
        values.filter { $0.time > now.addingTimeInterval(-86400 * Double(days)) && $0.time <= now }
    }
    public struct Estimate {
        public let seconds, kwh: Double
        public var monthlyKWh: Double? { seconds >= 900 ? kwh * 30 * 86400 / seconds : nil }
        public init(_ values: [Bucket]) {
            seconds = values.reduce(0) { $0 + $1.seconds }
            kwh = values.reduce(0) { $0 + $1.wattSeconds } / 3_600_000
        }
    }
}
