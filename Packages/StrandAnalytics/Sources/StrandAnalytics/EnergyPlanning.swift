import Foundation

public enum ActivityLevel: String, Codable, Equatable, Sendable, CaseIterable {
    case sedentary
    case light
    case moderate
    case high
    case veryHigh

    public var factor: Double {
        switch self {
        case .sedentary: return 1.2
        case .light: return 1.375
        case .moderate: return 1.55
        case .high: return 1.725
        case .veryHigh: return 1.9
        }
    }
}

public enum MeasuredBurnQuality: String, Equatable, Sendable {

    case measured

    case mixed

    case mostlyModelled
}

public struct BurnDay: Equatable, Sendable {
    public let day: String
    public let totalKcal: Double
    public let source: EnergySource

    public let coverage: Double?

    public init(day: String, totalKcal: Double, source: EnergySource, coverage: Double?) {
        self.day = day
        self.totalKcal = totalKcal
        self.source = source
        self.coverage = coverage
    }

    public var isMeasured: Bool {
        source == .appleSplit || source == .strapWornTime
    }
}

public struct MeasuredBurn: Equatable, Sendable {

    public let measuredMeanKcal: Double?

    public let allDaysMeanKcal: Double?
    public let measuredDays: Int
    public let totalDays: Int
    public let composition: [EnergySource: Int]
    public let quality: MeasuredBurnQuality
}

public struct EnergyCorridor: Equatable, Sendable {

    public let formulaKcal: Double?

    public let measuredKcal: Double?

    public let balanceKcal: Double?

    public var present: [Double] {
        [formulaKcal, measuredKcal, balanceKcal].compactMap { $0 }.sorted()
    }

    public var spreadKcal: Double? {
        let values = present
        guard values.count >= 2, let low = values.first, let high = values.last else { return nil }
        return high - low
    }

    public init(formulaKcal: Double?, measuredKcal: Double?, balanceKcal: Double?) {
        self.formulaKcal = formulaKcal
        self.measuredKcal = measuredKcal
        self.balanceKcal = balanceKcal
    }
}

public enum EnergyPlanning {

    public static let wishnofskyKcalPerKg = 7_700.0

    public static let plausibleKcalPerKg: ClosedRange<Double> = 4_000...15_000

    public static let measuredDayFraction = 0.70

    public static let modelledDayFraction = 0.30

    public static let minimumDayCoverage = 0.5

    public static func formulaTdee(basalKcal: Double, activity: ActivityLevel) -> Double? {
        guard basalKcal > 0, basalKcal.isFinite else { return nil }
        return basalKcal * activity.factor
    }

    public static func measuredBurn(days: [BurnDay]) -> MeasuredBurn {
        let usable = days.filter { $0.totalKcal > 0 && $0.totalKcal.isFinite }
        var composition: [EnergySource: Int] = [:]
        for day in usable { composition[day.source, default: 0] += 1 }

        let measured = usable.filter { day in
            day.isMeasured && (day.coverage.map { $0 >= minimumDayCoverage } ?? true)
        }
        let measuredMean = measured.isEmpty
            ? nil : measured.reduce(0) { $0 + $1.totalKcal } / Double(measured.count)
        let allMean = usable.isEmpty
            ? nil : usable.reduce(0) { $0 + $1.totalKcal } / Double(usable.count)

        let fraction = usable.isEmpty ? 0 : Double(measured.count) / Double(usable.count)
        let quality: MeasuredBurnQuality
        if fraction >= measuredDayFraction {
            quality = .measured
        } else if fraction <= modelledDayFraction {
            quality = .mostlyModelled
        } else {
            quality = .mixed
        }

        return MeasuredBurn(measuredMeanKcal: measuredMean, allDaysMeanKcal: allMean,
                            measuredDays: measured.count, totalDays: usable.count,
                            composition: composition, quality: quality)
    }

    public static func dailyEnergyDelta(targetKgPerWeek: Double,
                                        kcalPerKg: Double = wishnofskyKcalPerKg) -> Double? {
        guard targetKgPerWeek.isFinite, kcalPerKg > 0, kcalPerKg.isFinite else { return nil }
        return targetKgPerWeek * kcalPerKg / 7
    }

    public static func weeklyRate(dailyDeltaKcal: Double,
                                  kcalPerKg: Double = wishnofskyKcalPerKg) -> Double? {
        guard dailyDeltaKcal.isFinite, kcalPerKg > 0, kcalPerKg.isFinite else { return nil }
        return dailyDeltaKcal * 7 / kcalPerKg
    }

    public static func observedKcalPerKg(intakeKcal: Double, burnKcal: Double, weightChangeKg: Double,
                                         minimumWeightChangeKg: Double = 0.5) -> Double? {
        guard intakeKcal.isFinite, burnKcal.isFinite, weightChangeKg.isFinite,
              abs(weightChangeKg) >= minimumWeightChangeKg else { return nil }
        let value = (intakeKcal - burnKcal) / weightChangeKg
        guard value.isFinite, plausibleKcalPerKg.contains(value) else { return nil }
        return value
    }
}
