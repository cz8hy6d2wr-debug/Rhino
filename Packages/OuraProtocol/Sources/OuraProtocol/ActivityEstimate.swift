import Foundation

public struct OuraActivityEstimate: Equatable, Sendable {

    public let sampleCount: Int

    public let epochSeconds: Double

    public let meanMET: Double

    public let maxMET: Double

    public let metMinutes: Double

    public let activeMinutes: Double

    public let estActiveKcal: Double?

    public let estTotalKcal: Double?

    public init(sampleCount: Int, epochSeconds: Double, meanMET: Double, maxMET: Double,
                metMinutes: Double, activeMinutes: Double, estActiveKcal: Double?, estTotalKcal: Double?) {
        self.sampleCount = sampleCount
        self.epochSeconds = epochSeconds
        self.meanMET = meanMET
        self.maxMET = maxMET
        self.metMinutes = metMinutes
        self.activeMinutes = activeMinutes
        self.estActiveKcal = estActiveKcal
        self.estTotalKcal = estTotalKcal
    }
}

public enum OuraActivityEstimator {

    public static func estimate(metSamples: [Double],
                                epochSeconds: Double,
                                bodyMassKg: Double? = nil,
                                moderateThresholdMET: Double = 3.0) -> OuraActivityEstimate {
        let epochMinutes = epochSeconds / 60.0
        let epochHours = epochSeconds / 3600.0
        let count = metSamples.count

        let sum = metSamples.reduce(0, +)
        let mean = count > 0 ? sum / Double(count) : 0
        let peak = metSamples.max() ?? 0

        let metMinutes = sum * epochMinutes
        let activeCount = metSamples.reduce(into: 0) { acc, m in if m >= moderateThresholdMET { acc += 1 } }
        let activeMinutes = Double(activeCount) * epochMinutes

        let activeKcal: Double?
        let totalKcal: Double?
        if let mass = bodyMassKg {

            let aboveResting = metSamples.reduce(0) { $0 + max($1 - 1.0, 0) }
            activeKcal = aboveResting * mass * epochHours
            totalKcal = sum * mass * epochHours
        } else {
            activeKcal = nil
            totalKcal = nil
        }

        func r2(_ x: Double) -> Double { (x * 100).rounded() / 100 }
        return OuraActivityEstimate(
            sampleCount: count,
            epochSeconds: epochSeconds,
            meanMET: r2(mean),
            maxMET: r2(peak),
            metMinutes: r2(metMinutes),
            activeMinutes: r2(activeMinutes),
            estActiveKcal: activeKcal.map(r2),
            estTotalKcal: totalKcal.map(r2)
        )
    }

    public static func estimate(from records: [OuraActivityInfo],
                                epochSeconds: Double,
                                bodyMassKg: Double? = nil,
                                moderateThresholdMET: Double = 3.0) -> OuraActivityEstimate {
        estimate(metSamples: records.flatMap { $0.met },
                 epochSeconds: epochSeconds,
                 bodyMassKg: bodyMassKg,
                 moderateThresholdMET: moderateThresholdMET)
    }
}
