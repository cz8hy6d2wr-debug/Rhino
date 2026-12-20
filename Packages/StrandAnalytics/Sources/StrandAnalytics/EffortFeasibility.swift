import Foundation

public enum EffortFeasibility {

    public struct Range: Equatable, Sendable {

        public let low: Double

        public let typical: Double

        public let high: Double

        public init(low: Double, typical: Double, high: Double) {
            self.low = low
            self.typical = typical
            self.high = high
        }

        public func contains(_ effort: Double) -> Bool { effort >= low && effort <= high }

        public func clamped(_ effort: Double) -> Double { Swift.min(Swift.max(effort, low), high) }

        public func distanceFromTypical(_ effort: Double) -> Double { abs(effort - typical) }
    }

    public static let targetTolerance: Double = 5.0

    public static func sessionEffortRange(zoneLowerBpm: Double,
                                          zoneUpperBpm: Double,
                                          minutes: Double,
                                          restingHR: Double,
                                          hrMax: Double) -> Range? {
        guard minutes > 0, hrMax > restingHR else { return nil }
        let reserve = hrMax - restingHR

        let topInside = Swift.max(zoneLowerBpm, zoneUpperBpm - 1)

        func effort(atWeight weight: Double) -> Double {
            StrainScorer.trimpToStrain(weight * minutes)
        }
        func weight(at bpm: Double) -> Double {
            Double(StrainScorer.zoneWeight(bpm, restingHR: restingHR, hrReserve: reserve))
        }

        var weightSum = 0.0
        for i in 0..<Self.bandSamples {
            let t = (Double(i) + 0.5) / Double(Self.bandSamples)
            weightSum += weight(at: zoneLowerBpm + t * (topInside - zoneLowerBpm))
        }
        let meanWeight = weightSum / Double(Self.bandSamples)

        return Range(low: effort(atWeight: weight(at: zoneLowerBpm)),
                     typical: effort(atWeight: meanWeight),
                     high: effort(atWeight: weight(at: topInside)))
    }

    static let bandSamples = 256

    public static func sessionEffortRange(zone: Int,
                                          minutes: Double,
                                          zoneSet: HRZoneSet,
                                          restingHR: Double) -> Range? {
        guard zone >= 1, zone <= zoneSet.zones.count else { return nil }
        let band = zoneSet.zones[zone - 1]
        return sessionEffortRange(zoneLowerBpm: band.lower, zoneUpperBpm: band.upper,
                                  minutes: minutes, restingHR: restingHR, hrMax: zoneSet.maxHR)
    }

    public static func sentence(zone: Int, minutes: Double, range: Range) -> String {
        let mins = minutes.rounded()
        if range.low == range.high {
            return String(format: "%.0f min in Zone %d is worth about %.0f Effort.", mins, zone, range.typical)
        }
        return String(format: "%.0f min in Zone %d is worth about %.0f Effort (%.0f–%.0f depending on "
                      + "where in the band it sits).",
                      mins, zone, range.typical, range.low, range.high)
    }
}
