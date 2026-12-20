import Foundation

public struct StepLengthEstimate: Equatable, Sendable {

    public let metersPerStep: Double

    public let sampleCount: Int

    public init(metersPerStep: Double, sampleCount: Int) {
        self.metersPerStep = metersPerStep
        self.sampleCount = sampleCount
    }
}

public enum StrideLength {

    public static let populationAverageM = 0.75

    public static let plausibleRangeM: ClosedRange<Double> = 0.5...1.1

    public static let minimumSamples = 5

    public static func personal(from samples: [Double]) -> StepLengthEstimate? {
        let usable = samples.filter { $0.isFinite && plausibleRangeM.contains($0) }.sorted()
        guard usable.count >= minimumSamples else { return nil }
        return StepLengthEstimate(metersPerStep: median(usable), sampleCount: usable.count)
    }

    public static func metersPerStep(_ measured: Double?) -> Double {
        guard let measured, measured.isFinite, plausibleRangeM.contains(measured) else {
            return populationAverageM
        }
        return measured
    }

    private static func median(_ sorted: [Double]) -> Double {
        let middle = sorted.count / 2
        return sorted.count.isMultiple(of: 2)
            ? (sorted[middle - 1] + sorted[middle]) / 2
            : sorted[middle]
    }
}

public struct StepLengthTimeline: Sendable {

    public static let carryForwardDays = 30

    private let points: [(day: String, estimate: StepLengthEstimate)]

    public init(samplesByDay: [String: [Double]]) {
        points = samplesByDay
            .compactMap { day, samples in
                StrideLength.personal(from: samples).map { (day: day, estimate: $0) }
            }
            .sorted { $0.day < $1.day }
    }

    public var isEmpty: Bool { points.isEmpty }

    public func estimate(onDay day: String) -> StepLengthEstimate? {

        var low = 0
        var high = points.count
        while low < high {
            let mid = (low + high) / 2
            if points[mid].day <= day { low = mid + 1 } else { high = mid }
        }
        guard low > 0 else { return nil }
        let candidate = points[low - 1]
        guard StrengthSession.daysBetween(candidate.day, and: day) <= Self.carryForwardDays else {
            return nil
        }
        return candidate.estimate
    }

    public func metersPerStep(onDay day: String) -> Double {
        StrideLength.metersPerStep(estimate(onDay: day)?.metersPerStep)
    }
}
