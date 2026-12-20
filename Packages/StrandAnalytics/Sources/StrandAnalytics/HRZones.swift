import Foundation
import WhoopProtocol

public struct HRZone: Equatable, Sendable {

    public let number: Int

    public let lower: Double

    public let upper: Double

    public let lowerPct: Double

    public let upperPct: Double

    public init(number: Int, lower: Double, upper: Double, lowerPct: Double, upperPct: Double) {
        self.number = number
        self.lower = lower
        self.upper = upper
        self.lowerPct = lowerPct
        self.upperPct = upperPct
    }
}

public struct HRZoneSet: Equatable, Sendable {

    public let zones: [HRZone]

    public let maxHR: Double

    public let source: String

    public init(zones: [HRZone], maxHR: Double, source: String) {
        self.zones = zones
        self.maxHR = maxHR
        self.source = source
    }

    public static let edgeEpsilon: Double = 1e-9

    public func zoneNumber(forBPM bpm: Double) -> Int {
        let eps = HRZoneSet.edgeEpsilon
        for z in zones {

            if z.number == 5 {
                if bpm >= z.lower - eps { return 5 }
            } else if bpm >= z.lower - eps && bpm < z.upper - eps {
                return z.number
            }
        }
        return 0
    }
}

public struct TimeInZone: Equatable, Sendable {

    public let seconds: [Double]

    public let belowZone1: Double

    public init(seconds: [Double], belowZone1: Double) {
        self.seconds = seconds
        self.belowZone1 = belowZone1
    }

    public var total: Double { seconds.reduce(0, +) + belowZone1 }

    public func seconds(inZone zone: Int) -> Double {
        guard zone >= 1 && zone <= 5 else { return 0 }
        return seconds[zone - 1]
    }
}

public struct HRZoneConfig: Equatable, Sendable {

    public enum Mode: String, Sendable, CaseIterable {
        case auto, percent, bpm
    }

    public let mode: Mode

    public let percentLowerBounds: [Double]

    public let bpmLowerBounds: [Double]

    public init(mode: Mode = .auto,
                percentLowerBounds: [Double] = [],
                bpmLowerBounds: [Double] = []) {
        self.mode = mode
        self.percentLowerBounds = percentLowerBounds
        self.bpmLowerBounds = bpmLowerBounds
    }

    public static let auto = HRZoneConfig()

    public func isCustom(maxHR: Double) -> Bool {
        switch mode {
        case .auto:    return false
        case .percent: return HRZones.validatedEdges(lowerPercents: percentLowerBounds) != nil
        case .bpm:     return HRZones.validatedBpmEdges(lowerBpm: bpmLowerBounds, maxHR: maxHR) != nil
        }
    }
}

public enum HRZones {

    public static let zoneEdges: [Double] = [0.50, 0.60, 0.70, 0.80, 0.90, 1.00]

    public static func tanakaMaxHR(age: Double) -> Double {
        208.0 - 0.7 * age
    }

    public static func zones(age: Double, maxHROverride: Double? = nil) -> HRZoneSet {
        let maxHR: Double
        let source: String
        if let override = maxHROverride {
            maxHR = override
            source = "manual"
        } else {
            maxHR = MaxHeartRate.gellish(age: Double(age)) ?? tanakaMaxHR(age: age)
            source = "gellish"
        }
        return zones(maxHR: maxHR, source: source)
    }

    public static func zones(maxHR: Double, edges: [Double] = zoneEdges,
                             source: String = "manual") -> HRZoneSet {
        let e = edges.count == 6 ? edges : zoneEdges
        var built: [HRZone] = []
        for i in 0..<5 {
            let loPct = e[i]
            let hiPct = e[i + 1]
            built.append(HRZone(
                number: i + 1,
                lower: loPct * maxHR,
                upper: hiPct * maxHR,
                lowerPct: loPct,
                upperPct: hiPct
            ))
        }
        return HRZoneSet(zones: built, maxHR: maxHR, source: source)
    }

    public static func zones(bpmEdges: [Double], maxHR: Double,
                             source: String = "custom-bpm") -> HRZoneSet {
        guard bpmEdges.count == 6, maxHR > 0 else { return zones(maxHR: maxHR, source: source) }
        var built: [HRZone] = []
        for i in 0..<5 {
            built.append(HRZone(
                number: i + 1,
                lower: bpmEdges[i],
                upper: bpmEdges[i + 1],
                lowerPct: bpmEdges[i] / maxHR,
                upperPct: bpmEdges[i + 1] / maxHR
            ))
        }
        return HRZoneSet(zones: built, maxHR: maxHR, source: source)
    }

    public static func zones(config: HRZoneConfig, maxHR: Double,
                             autoSource: String = "manual") -> HRZoneSet {
        switch config.mode {
        case .auto:
            return zones(maxHR: maxHR, source: autoSource)
        case .percent:
            guard let edges = validatedEdges(lowerPercents: config.percentLowerBounds) else {
                return zones(maxHR: maxHR, source: autoSource)
            }
            return zones(maxHR: maxHR, edges: edges, source: "custom-percent")
        case .bpm:
            guard let edges = validatedBpmEdges(lowerBpm: config.bpmLowerBounds, maxHR: maxHR) else {
                return zones(maxHR: maxHR, source: autoSource)
            }
            return zones(bpmEdges: edges, maxHR: maxHR)
        }
    }

    public static let minEdge: Double = 0.30

    public static let minEdgeGap: Double = 0.01

    public static func validatedEdges(lowerPercents: [Double]) -> [Double]? {
        guard lowerPercents.count == 5 else { return nil }
        guard let first = lowerPercents.first, first >= minEdge else { return nil }

        for i in 1..<5 where lowerPercents[i] < lowerPercents[i - 1] + minEdgeGap { return nil }
        guard lowerPercents[4] <= 1.0 - minEdgeGap else { return nil }
        return lowerPercents + [1.0]
    }

    public static func defaultBpmLowerBounds(maxHR: Double) -> [Double] {
        zoneEdges.prefix(5).map { ($0 * maxHR).rounded(.up) }
    }

    public static func isDefaultEdges(_ edges: [Double]) -> Bool {
        guard edges.count == zoneEdges.count else { return false }
        return zip(edges, zoneEdges).allSatisfy { abs($0 - $1) < 1e-9 }
    }

    public static let minBpmEdge: Double = 40

    public static let minBpmGap: Double = 1

    public static func validatedBpmEdges(lowerBpm: [Double], maxHR: Double) -> [Double]? {
        guard lowerBpm.count == 5, maxHR > 0 else { return nil }
        guard let first = lowerBpm.first, first >= minBpmEdge else { return nil }
        for i in 1..<5 where lowerBpm[i] < lowerBpm[i - 1] + minBpmGap { return nil }
        guard lowerBpm[4] <= maxHR - minBpmGap else { return nil }
        return lowerBpm + [maxHR]
    }

    public static func timeInZone(_ hr: [HRSample], zoneSet: HRZoneSet) -> TimeInZone {
        let sorted = hr.sorted { $0.ts < $1.ts }
        var zoneSeconds = [Double](repeating: 0, count: 5)
        var below: Double = 0

        guard !sorted.isEmpty else {
            return TimeInZone(seconds: zoneSeconds, belowZone1: 0)
        }

        let tailDuration = medianInterval(sorted)

        for i in 0..<sorted.count {
            let dur: Double
            if i < sorted.count - 1 {
                let gap = Double(sorted[i + 1].ts - sorted[i].ts)

                dur = (gap > 0) ? min(gap, tailDuration) : tailDuration
            } else {
                dur = tailDuration
            }
            let z = zoneSet.zoneNumber(forBPM: Double(sorted[i].bpm))
            if z >= 1 {
                zoneSeconds[z - 1] += dur
            } else {
                below += dur
            }
        }
        return TimeInZone(seconds: zoneSeconds, belowZone1: below)
    }

    static func medianInterval(_ sorted: [HRSample]) -> Double {
        guard sorted.count >= 2 else { return 1.0 }
        var gaps: [Double] = []
        for i in 1..<sorted.count {
            let g = Double(sorted[i].ts - sorted[i - 1].ts)
            if g > 0 && g < 300 { gaps.append(g) }
        }
        guard !gaps.isEmpty else { return 1.0 }
        gaps.sort()
        return max(gaps[gaps.count / 2], 1.0)
    }
}

public enum HRZoneEdges {

    public static func encode(_ edges: [Double]) -> String {
        guard edges.count == 6, !HRZones.isDefaultEdges(edges) else { return "" }
        return encodeValues(edges.prefix(5).map { $0 * 100.0 })
    }

    public static func encodeValues<S: Sequence>(_ values: S) -> String where S.Element == Double {
        let list = Array(values)
        guard !list.isEmpty else { return "" }
        return list.map(trimmed).joined(separator: ",")
    }

    public static func decodeValues(_ raw: String) -> [Double]? {
        let parts = raw.split(separator: ",", omittingEmptySubsequences: false)
        guard parts.count == 5 else { return nil }
        var out: [Double] = []
        for p in parts {
            guard let v = Double(p.trimmingCharacters(in: .whitespaces)) else { return nil }
            out.append(v)
        }
        return out
    }

    public static func decode(_ raw: String) -> [Double]? {
        guard let values = decodeValues(raw) else { return nil }
        return HRZones.validatedEdges(lowerPercents: values.map { $0 / 100.0 })
    }

    private static func trimmed(_ value: Double) -> String {
        let rounded = (value * 10).rounded() / 10
        if abs(rounded - rounded.rounded()) < 1e-9 {
            return String(format: "%.0f", rounded.rounded())
        }
        return String(format: "%.1f", rounded)
    }
}
