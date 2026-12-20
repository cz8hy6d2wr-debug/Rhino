import Foundation

public struct StrengthLoad: Equatable, Sendable {

    public let weightedSets: Double

    public let workingSets: Int

    public let ratedSets: Int

    public let ratedShare: Double

    public let usedPersonalUnratedEstimate: Bool

    public let unratedWeight: Double

    public var isMostlyUnrated: Bool { ratedShare < TrainingLoad.trustedRatedShare }
}

public struct SessionLoad: Equatable, Sendable {

    public let arbitraryUnits: Double

    public let ratedSessions: Int
    public let totalSessions: Int
}

public struct LoadTrend: Equatable, Sendable {

    public let recentPerDay: Double

    public let baselinePerDay: Double

    public let percentChange: Double

    public var ratio: Double { baselinePerDay > 0 ? recentPerDay / baselinePerDay : 0 }
}

public struct LoadDistribution: Equatable, Sendable {

    public let monotony: Double

    public let strain: Double

    public let total: Double

    public let knownDays: Int
}

public enum TrainingLoadMaturity: String, Equatable, Sendable, Codable {
    case immediate
    case earlyEstimate
    case baselineGrowing
    case personalBaseline
}

public enum RelativeLoadBand: String, Equatable, Sendable, Codable {
    case below
    case usual
    case higher
    case muchHigher
}

public struct PersonalLoadRange: Equatable, Sendable {
    public let median: Double
    public let medianAbsoluteDeviation: Double
    public let usualLowerBound: Double
    public let usualUpperBound: Double
    public let muchHigherBound: Double
}

public struct RelativeLoadReading: Equatable, Sendable {
    public let maturity: TrainingLoadMaturity
    public let trend: LoadTrend?
    public let band: RelativeLoadBand?
    public let completeDays: Int
    public let completeWeeks: Int
    public let personalRange: PersonalLoadRange?
}

public enum ProvisionalStrengthLoadBand: String, Equatable, Sendable, Codable {
    case low
    case moderate
    case high
    case veryHigh
}

public enum LoadRingSource: String, Equatable, Sendable, Codable {
    case personalRelativeLoad
    case provisionalSessionLoad
    case provisionalWeightedSets
}

public struct ProvisionalStrengthRingReading: Equatable, Sendable {
    public let band: ProvisionalStrengthLoadBand

    public let fraction: Double
    public let source: LoadRingSource

    public let value: Double

    public let isLowerBound: Bool

    public init(band: ProvisionalStrengthLoadBand, fraction: Double, source: LoadRingSource,
                value: Double, isLowerBound: Bool = false) {
        self.band = band
        self.fraction = min(1, max(0, fraction))
        self.source = source
        self.value = max(0, value)
        self.isLowerBound = isLowerBound
    }
}

public enum TrainingLoad {

    public static let recentWindow = 7

    public static let baselineWindow = 28

    public static let comparisonWindow = baselineWindow + recentWindow

    public static let minimumBaselineDays = 14

    public static let trustedRatedShare = 0.5

    public static let minimumDistributionDays = recentWindow

    public static let earlyComparisonDays = 21

    public static let growingBaselineDays = comparisonWindow

    public static let personalBaselineWeeks = 8

    public static let minimumPersonalRPERatings = 3

    public static let neutralUnratedWeight = 0.6

    public static func provisionalStrengthRing(sessionLoads: [Double?],
                                               weightedMuscleSets: [String: Double],
                                               hasUnmappedSets: Bool = false)
    -> ProvisionalStrengthRingReading? {
        guard !sessionLoads.isEmpty else { return nil }
        if sessionLoads.allSatisfy({ $0 != nil }) {
            let total = sessionLoads.compactMap { $0 }.reduce(0, +)
            guard total > 0 else { return nil }
            return provisionalReading(value: total, thresholds: [300, 900, 1_500], cap: 2_400,
                                      source: .provisionalSessionLoad, isLowerBound: false)
        }
        guard let maximum = weightedMuscleSets.values.max(), maximum > 0 else { return nil }
        return provisionalReading(value: maximum, thresholds: [5, 10, 20], cap: 30,
                                  source: .provisionalWeightedSets,
                                  isLowerBound: hasUnmappedSets)
    }

    private static func provisionalReading(value: Double, thresholds: [Double], cap: Double,
                                           source: LoadRingSource, isLowerBound: Bool)
    -> ProvisionalStrengthRingReading {
        let band: ProvisionalStrengthLoadBand
        if value < thresholds[0] { band = .low }
        else if value < thresholds[1] { band = .moderate }
        else if value < thresholds[2] { band = .high }
        else { band = .veryHigh }
        return ProvisionalStrengthRingReading(band: band, fraction: min(1, value / cap),
                                              source: source, value: value,
                                              isLowerBound: isLowerBound)
    }

    public static func strengthLoad(setRpes: [Double?], historicalRpes: [Double] = []) -> StrengthLoad {
        let ratedWeights = setRpes.compactMap { $0 }.map { MuscleStimulus.proximityFactor(rpe: $0) }
        let historyWeights = historicalRpes.filter { $0.isFinite && (1...10).contains($0) }
            .map { MuscleStimulus.proximityFactor(rpe: $0) }
        let usesPersonal = historyWeights.count >= minimumPersonalRPERatings
        let unratedWeight = usesPersonal ? (median(historyWeights) ?? neutralUnratedWeight)
                                         : neutralUnratedWeight
        let weighted = setRpes.reduce(0.0) { total, rpe in
            total + (rpe == nil ? unratedWeight : MuscleStimulus.proximityFactor(rpe: rpe))
        }
        let rated = ratedWeights.count
        return StrengthLoad(
            weightedSets: weighted,
            workingSets: setRpes.count,
            ratedSets: rated,
            ratedShare: setRpes.isEmpty ? 0 : Double(rated) / Double(setRpes.count),
            usedPersonalUnratedEstimate: usesPersonal,
            unratedWeight: unratedWeight)
    }

    public static func relativeLoad(daily: [Double?]) -> RelativeLoadReading {
        let completeDays = daily.compactMap { $0 }.count
        let completeWeeks = stride(from: 0, to: daily.count, by: recentWindow).reduce(0) { count, start in
            let end = min(start + recentWindow, daily.count)
            return count + (end - start == recentWindow && daily[start..<end].allSatisfy { $0 != nil } ? 1 : 0)
        }

        var maturity: TrainingLoadMaturity
        if daily.count >= personalBaselineWeeks * recentWindow,
           daily.suffix(personalBaselineWeeks * recentWindow).allSatisfy({ $0 != nil }) {
            maturity = .personalBaseline
        } else if completeDays >= growingBaselineDays {
            maturity = .baselineGrowing
        } else if completeDays >= earlyComparisonDays {
            maturity = .earlyEstimate
        } else {
            maturity = .immediate
        }

        let comparison: LoadTrend?
        if maturity == .earlyEstimate {
            comparison = strictTrend(daily: daily, recent: recentWindow, baseline: 14)
        } else if maturity == .baselineGrowing || maturity == .personalBaseline {
            comparison = strictTrend(daily: daily, recent: recentWindow, baseline: baselineWindow)
        } else {
            comparison = nil
        }

        var range: PersonalLoadRange?
        var relativeBand: RelativeLoadBand?
        if maturity == .personalBaseline {
            let window = Array(daily.suffix(personalBaselineWeeks * recentWindow)).compactMap { $0 }
            let totals = stride(from: 0, to: window.count, by: recentWindow).map {
                window[$0..<($0 + recentWindow)].reduce(0, +)
            }
            if let current = totals.last, totals.count == personalBaselineWeeks,
               let centre = median(Array(totals.dropLast())), centre > 0 {
                let deviations = totals.dropLast().map { abs($0 - centre) }
                if let mad = median(deviations), mad > 0 {
                    let robustSpread = 1.4826 * mad
                    let lower = max(0, centre - robustSpread)
                    let upper = centre + robustSpread
                    let high = centre + 2 * robustSpread
                    range = PersonalLoadRange(median: centre, medianAbsoluteDeviation: mad,
                                              usualLowerBound: lower, usualUpperBound: upper,
                                              muchHigherBound: high)
                    if current < lower { relativeBand = .below }
                    else if current <= upper { relativeBand = .usual }
                    else if current <= high { relativeBand = .higher }
                    else { relativeBand = .muchHigher }
                } else {

                    maturity = .baselineGrowing
                }
            } else {
                maturity = .baselineGrowing
            }
        }

        return RelativeLoadReading(maturity: maturity, trend: comparison, band: relativeBand,
                                   completeDays: completeDays, completeWeeks: completeWeeks,
                                   personalRange: range)
    }

    public static func relativeLoad(dailyByDay: [String: Double], through day: String,
                                    unknownDays: Set<String> = []) -> RelativeLoadReading {
        guard let firstDay = (Set(dailyByDay.keys).union(unknownDays)).min() else {
            return relativeLoad(daily: [])
        }
        let available = max(0, StrengthSession.daysBetween(firstDay, and: day)) + 1
        let count = min(personalBaselineWeeks * recentWindow, available)
        var cursor = WeeklyDigestEngine.addDays(day, -(count - 1))
        var daily: [Double?] = []
        daily.reserveCapacity(count)
        for _ in 0..<count {
            daily.append(unknownDays.contains(cursor) ? nil : (dailyByDay[cursor] ?? 0))
            cursor = WeeklyDigestEngine.addDays(cursor, 1)
        }
        return relativeLoad(daily: daily)
    }

    public static func sessionLoad(_ sessions: [(rpe: Double?, minutes: Double)]) -> SessionLoad {
        var au = 0.0
        var rated = 0
        for session in sessions {
            guard let rpe = session.rpe, rpe > 0, session.minutes > 0,
                  rpe.isFinite, session.minutes.isFinite else { continue }
            au += rpe * session.minutes
            rated += 1
        }
        return SessionLoad(arbitraryUnits: au, ratedSessions: rated, totalSessions: sessions.count)
    }

    public static func trend(daily: [Double], recent: Int = recentWindow,
                             baseline: Int = baselineWindow,
                             minimumBaseline: Int = minimumBaselineDays) -> LoadTrend? {
        trend(daily: daily.map { Optional($0) }, recent: recent, baseline: baseline,
              minimumBaseline: minimumBaseline)
    }

    public static func trend(daily: [Double?], recent: Int = recentWindow,
                             baseline: Int = baselineWindow,
                             minimumBaseline: Int = minimumBaselineDays) -> LoadTrend? {
        let recentKnown = daily.suffix(recent).compactMap { $0 }
        let baselineKnown = daily.dropLast(min(recent, daily.count)).suffix(baseline).compactMap { $0 }
        guard baselineKnown.count >= minimumBaseline, !recentKnown.isEmpty else { return nil }
        let r = recentKnown.reduce(0, +) / Double(recentKnown.count)
        let b = baselineKnown.reduce(0, +) / Double(baselineKnown.count)

        guard b > 0 else { return nil }
        return LoadTrend(recentPerDay: r, baselinePerDay: b, percentChange: (r - b) / b * 100)
    }

    public static func trend(dailyByDay: [String: Double], through day: String,
                             unknownDays: Set<String> = [],
                             recent: Int = recentWindow, baseline: Int = baselineWindow,
                             minimumBaseline: Int = minimumBaselineDays) -> LoadTrend? {
        guard let series = denseSeries(dailyByDay: dailyByDay, through: day,
                                       unknownDays: unknownDays, span: baseline + recent,
                                       minimumSpan: minimumBaseline + recent) else { return nil }
        return trend(daily: series, recent: recent, baseline: baseline, minimumBaseline: minimumBaseline)
    }

    public static func distribution(daily: [Double?], window: Int = recentWindow,
                                    minimumDays: Int = minimumDistributionDays) -> LoadDistribution? {
        let known = daily.suffix(window).compactMap { $0 }
        guard known.count >= minimumDays else { return nil }
        let total = known.reduce(0, +)
        let mean = total / Double(known.count)
        let variance = known.reduce(0.0) { $0 + ($1 - mean) * ($1 - mean) } / Double(known.count)
        let deviation = variance.squareRoot()
        guard deviation > 0 else { return nil }
        let monotony = mean / deviation
        return LoadDistribution(monotony: monotony, strain: total * monotony,
                                total: total, knownDays: known.count)
    }

    public static func distribution(dailyByDay: [String: Double], through day: String,
                                    unknownDays: Set<String> = [],
                                    window: Int = recentWindow,
                                    minimumDays: Int = minimumDistributionDays) -> LoadDistribution? {
        guard let series = denseSeries(dailyByDay: dailyByDay, through: day,
                                       unknownDays: unknownDays, span: window,
                                       minimumSpan: minimumDays) else { return nil }
        return distribution(daily: series, window: window, minimumDays: minimumDays)
    }

    public static func weekOverWeek(daily: [Double?], week: Int = recentWindow) -> Double? {
        guard daily.count >= week * 2 else { return nil }
        let thisSlice = daily.suffix(week)
        let lastSlice = daily.suffix(week * 2).prefix(week)
        guard thisSlice.allSatisfy({ $0 != nil }), lastSlice.allSatisfy({ $0 != nil }) else { return nil }
        let thisWeek = thisSlice.compactMap { $0 }
        let lastWeek = lastSlice.compactMap { $0 }
        let previous = lastWeek.reduce(0, +)
        guard previous > 0 else { return nil }
        return (thisWeek.reduce(0, +) - previous) / previous * 100
    }

    public static func weekOverWeek(dailyByDay: [String: Double], through day: String,
                                    unknownDays: Set<String> = [],
                                    week: Int = recentWindow) -> Double? {
        guard let series = denseSeries(dailyByDay: dailyByDay, through: day,
                                       unknownDays: unknownDays, span: week * 2,
                                       minimumSpan: week * 2) else { return nil }
        return weekOverWeek(daily: series, week: week)
    }

    private static func denseSeries(dailyByDay: [String: Double], through day: String,
                                    unknownDays: Set<String>, span: Int,
                                    minimumSpan: Int) -> [Double?]? {
        guard let firstDay = dailyByDay.keys.min() else { return nil }
        let availableDays = StrengthSession.daysBetween(firstDay, and: day) + 1
        guard availableDays >= minimumSpan else { return nil }
        let dayCount = min(span, availableDays)
        var dense: [Double?] = []
        dense.reserveCapacity(dayCount)
        var cursor = WeeklyDigestEngine.addDays(day, -(dayCount - 1))
        for _ in 0..<dayCount {
            dense.append(unknownDays.contains(cursor) ? nil : (dailyByDay[cursor] ?? 0))
            cursor = WeeklyDigestEngine.addDays(cursor, 1)
        }
        return dense
    }

    private static func median(_ values: [Double]) -> Double? {
        guard !values.isEmpty else { return nil }
        let sorted = values.sorted()
        let middle = sorted.count / 2
        return sorted.count.isMultiple(of: 2) ? (sorted[middle - 1] + sorted[middle]) / 2 : sorted[middle]
    }

    private static func strictTrend(daily: [Double?], recent: Int, baseline: Int) -> LoadTrend? {
        guard daily.count >= recent + baseline else { return nil }
        let recentSlice = daily.suffix(recent)
        let baselineSlice = daily.dropLast(recent).suffix(baseline)
        guard recentSlice.allSatisfy({ $0 != nil }), baselineSlice.allSatisfy({ $0 != nil }) else { return nil }
        let recentValues = recentSlice.compactMap { $0 }
        let baselineValues = baselineSlice.compactMap { $0 }
        let recentMean = recentValues.reduce(0, +) / Double(recent)
        let baselineMean = baselineValues.reduce(0, +) / Double(baseline)
        guard baselineMean > 0 else { return nil }
        return LoadTrend(recentPerDay: recentMean, baselinePerDay: baselineMean,
                         percentChange: (recentMean - baselineMean) / baselineMean * 100)
    }
}
