import Foundation
import WhoopProtocol

public enum WhoopStrain {

    public static let hrMaxBump: Double = 3.0

    public static let reserveFloor: Double = 0.3

    public static let curveAmplitude: Double = 16.0
    public static let curveSteepness: Double = 0.15

    public static let bucketSeconds: Int = 60

    public static let bucketPercentile: Double = 25.0

    public static let rawDivisor: Double = 691_200.0

    static let smoothingGapSeconds: Double = 30.0
    static let smoothingRadius: Int = 30
    static let maxReadingDurationSeconds: Double = 3.0

    public struct ScaleRow: Equatable, Sendable {
        public let raw: Double
        public let strain: Double
        public init(raw: Double, strain: Double) { self.raw = raw; self.strain = strain }
    }

    public struct TargetRow: Equatable, Sendable {
        public let recovery: Int

        public let lower: Double
        public let target: Double
        public let upper: Double
        public init(recovery: Int, lower: Double, target: Double, upper: Double) {
            self.recovery = recovery; self.lower = lower; self.target = target; self.upper = upper
        }
    }

    public struct Tables: Equatable, Sendable {

        public let scale: [ScaleRow]

        public let targets: [TargetRow]?
        public init(scale: [ScaleRow], targets: [TargetRow]?) {
            self.scale = scale; self.targets = targets
        }

        public static func parse(scaleData: Data, targetsData: Data?) throws -> Tables {
            let scaleJSON = try JSONSerialization.jsonObject(with: scaleData) as? [[Double]]
            guard let scaleRaw = scaleJSON, scaleRaw.count >= 2,
                  scaleRaw.allSatisfy({ $0.count == 2 }) else { throw WhoopStrainError.tableShape }
            let scale = scaleRaw.map { ScaleRow(raw: $0[0], strain: $0[1]) }
            var targets: [TargetRow]? = nil
            if let targetsData {
                struct Row: Decodable {
                    let recovery: Int
                    let lower_rec_strain: Double
                    let rec_strain: Double
                    let upper_rec_strain: Double
                }
                targets = try JSONDecoder().decode([Row].self, from: targetsData).map {
                    TargetRow(recovery: $0.recovery, lower: $0.lower_rec_strain,
                              target: $0.rec_strain, upper: $0.upper_rec_strain)
                }
            }
            return Tables(scale: scale, targets: targets)
        }

        public static func load(from bundle: Bundle) -> Tables? {
            guard let scaleURL = bundle.url(forResource: "strain_raw_scale_lookup", withExtension: "json"),
                  let scaleData = try? Data(contentsOf: scaleURL) else { return nil }
            let targetsData = bundle.url(forResource: "recovery_to_strain", withExtension: "json")
                .flatMap { try? Data(contentsOf: $0) }
            return try? Tables.parse(scaleData: scaleData, targetsData: targetsData)
        }

        public static func load(scaleAt scaleURL: URL, targetsAt: URL?) throws -> Tables {
            let scaleData = try Data(contentsOf: scaleURL)
            let targetsData = targetsAt.flatMap { try? Data(contentsOf: $0) }
            return try Tables.parse(scaleData: scaleData, targetsData: targetsData)
        }
    }

    enum WhoopStrainError: Error { case tableShape }

    public nonisolated(unsafe) static var tables: Tables?

    public static var exactTablesInstalled: Bool { tables != nil }

    struct SmoothedReading: Equatable {
        let ts: Int
        let hr: Double
    }

    static func trimSmoothingWindow(_ window: [HRSample]) -> [HRSample] {
        guard window.count > 1 else { return window }
        for index in 0..<(window.count - 1) {
            let gap = Double(window[index + 1].ts) - Double(window[index].ts)
            if gap >= smoothingGapSeconds {
                return index < 31 ? Array(window[(index + 1)...]) : Array(window[...index])
            }
        }
        return window
    }

    static func smoothedReadings(_ hr: [HRSample], endTimestamp: Double? = nil) -> [SmoothedReading] {

        let available = endTimestamp.map { end in hr.filter { Double($0.ts) < end } } ?? hr
        let ordered = available.enumerated().sorted {
            $0.element.ts == $1.element.ts ? $0.offset < $1.offset : $0.element.ts < $1.element.ts
        }.map(\.element)
        var minutes: [Int: [HRSample]] = [:]
        for reading in ordered {
            let minute = reading.ts / bucketSeconds - (reading.ts % bucketSeconds < 0 ? 1 : 0)
            minutes[minute, default: []].append(reading)
        }
        var output: [SmoothedReading] = []
        output.reserveCapacity(ordered.count)
        for minute in minutes.keys.sorted() {
            let current = minutes[minute] ?? []
            let previous = Array((minutes[minute - 1] ?? []).suffix(smoothingRadius))
            let following = (minutes[minute + 1] ?? []).prefix(smoothingRadius + 1)
            let context = previous + current + following
            for index in current.indices {
                let center = previous.count + index
                let lower = max(0, center - smoothingRadius)
                let upper = min(context.count, center + smoothingRadius)
                let retained = trimSmoothingWindow(Array(context[lower..<upper]))
                guard !retained.isEmpty else { continue }
                let sortedHR = retained.map { Double($0.bpm) }.sorted()
                output.append(SmoothedReading(ts: current[index].ts,
                    hr: StrainScorer.percentile(sortedHR, bucketPercentile)))
            }
        }
        return output
    }

    static func readingDurations(_ timestamps: [Double], endTimestamp: Double? = nil) -> [Double] {
        guard !timestamps.isEmpty else { return [0] }
        var dates = timestamps
        if let endTimestamp { dates.append(endTimestamp) }
        guard dates.count > 1 else { return [1] }
        var durations = zip(dates, dates.dropFirst()).map { previous, next in
            min(((next - previous) * 1_000).rounded(.toNearestOrAwayFromZero) / 1_000,
                maxReadingDurationSeconds)
        }
        if endTimestamp == nil, let last = durations.last { durations.append(last) }
        return durations
    }

    static func reserve(_ hr: Double, restingHR: Double, hrMax: Double) -> Double {
        let share = (hr - restingHR) / ((hrMax + hrMaxBump) - restingHR)
        let clamped = min(max(share, 0), 1)
        return clamped <= reserveFloor ? 0 : clamped
    }

    static func curveWeight(_ share: Double) -> Double {
        curveAmplitude / (1.0 + Foundation.exp((1.0 - share) / curveSteepness))
    }

    public static func rawStrain(_ hr: [HRSample], restingHR: Double, hrMax: Double,
                                 endTimestamp: Double? = nil) -> Double {
        accumulatedRawStrain(smoothedReadings(hr, endTimestamp: endTimestamp), restingHR: restingHR, hrMax: hrMax,
                              endTimestamp: endTimestamp)
    }

    private static func accumulatedRawStrain(_ readings: [SmoothedReading], restingHR: Double,
                                             hrMax: Double, endTimestamp: Double?) -> Double {
        guard hrMax + hrMaxBump > restingHR else { return 0 }
        let durations = readingDurations(readings.map { Double($0.ts) }, endTimestamp: endTimestamp)
        var total = 0.0
        for (reading, duration) in zip(readings, durations) {
            let share = reserve(reading.hr, restingHR: restingHR, hrMax: hrMax)
            if share <= 0 { continue }
            total += max((curveWeight(share) / rawDivisor) * duration, 0)
        }
        return total
    }

    public static func scaleLookup(raw: Double, table: [ScaleRow]) -> Double {
        guard let first = table.first else { return 0 }
        if raw <= first.raw { return first.strain }
        for pair in zip(table, table.dropFirst()) {
            if raw < pair.1.raw {
                let midpoint = (pair.0.raw + pair.1.raw) / 2
                return raw >= midpoint ? pair.1.strain : pair.0.strain
            }
        }
        return 21.0
    }

    public static func dayStrain21(_ hr: [HRSample], restingHR: Double, hrMax: Double,
                                   tables: Tables? = WhoopStrain.tables,
                                   endTimestamp: Double? = nil) -> Double? {
        guard let tables, !tables.scale.isEmpty, !hr.isEmpty, hrMax > restingHR else { return nil }
        let readings = smoothedReadings(hr, endTimestamp: endTimestamp)
        guard !readings.isEmpty else { return nil }
        let raw = accumulatedRawStrain(readings, restingHR: restingHR, hrMax: hrMax,
                                       endTimestamp: endTimestamp)
        return scaleLookup(raw: raw, table: tables.scale)
    }

    public static func targetStrain21(recovery: Double,
                                      tables: Tables? = WhoopStrain.tables) -> (target: Double, band: ClosedRange<Double>)? {
        guard let rows = tables?.targets, let first = rows.first, let last = rows.last else { return nil }
        let clamped = min(max(recovery, Double(first.recovery)), Double(last.recovery))
        for pair in zip(rows, rows.dropFirst()) {
            if clamped <= Double(pair.1.recovery) {
                let width = Double(pair.1.recovery - pair.0.recovery)
                if width <= 0 { return (pair.0.target, pair.0.lower...pair.0.upper) }
                let frac = (clamped - Double(pair.0.recovery)) / width
                let target = pair.0.target + frac * (pair.1.target - pair.0.target)
                let lower = pair.0.lower + frac * (pair.1.lower - pair.0.lower)
                let upper = pair.0.upper + frac * (pair.1.upper - pair.0.upper)
                return (target, lower...upper)
            }
        }
        return (last.target, last.lower...last.upper)
    }
}
