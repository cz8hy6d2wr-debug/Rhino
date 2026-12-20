import Foundation
import WhoopStore

public enum CardioModality: String, Equatable, Sendable, CaseIterable, Codable {
    case foot, cycling, swimming, rowing, other, strength, unknown

    public var isCardio: Bool {
        switch self {
        case .strength: return false
        default:        return true
        }
    }

    public enum Readout: Equatable, Sendable { case pace, speed, none }

    public var readout: Readout {
        switch self {
        case .foot, .swimming:      return .pace
        case .cycling, .rowing:     return .speed
        case .other, .unknown:      return .none
        case .strength:             return .none
        }
    }

    public var usesPerHundredMetres: Bool { self == .swimming }

    public var label: String {
        switch self {
        case .foot:      return "On foot"
        case .cycling:   return "Cycling"
        case .swimming:  return "Swimming"
        case .rowing:    return "Rowing"
        case .other:     return "Other cardio"
        case .strength:  return "Strength"
        case .unknown:   return "Unclassified"
        }
    }

    public static func of(sport: String) -> CardioModality {
        let key = sport.lowercased().filter { $0.isLetter || $0.isNumber }
        func has(_ needle: String) -> Bool { key.contains(needle) }

        if has("strength") || has("weightlifting") || has("bodybuilding") || has("powerlifting")
            || has("lifting") { return .strength }
        if has("run") || has("jog") || has("walk") || has("hike") || has("hiking")
            || has("trail") || has("treadmill") { return .foot }
        if has("cycl") || has("bike") || has("biking") || has("spinning") || has("peloton") { return .cycling }
        if has("swim") { return .swimming }
        if has("row") || has("kayak") || has("canoe") || has("paddle") { return .rowing }
        if has("elliptical") || has("hiit") || has("cardio") || has("stair") || has("ski")
            || has("skating") || has("rope") { return .other }
        return .unknown
    }
}

public struct CardioSessionMetrics: Equatable, Sendable {
    public let startTs: Int
    public let endTs: Int
    public let day: String
    public let sport: String
    public let source: String
    public let modality: CardioModality
    public let durationS: Double?
    public let distanceM: Double?
    public let avgHr: Int?
    public let maxHr: Int?
    public let energyKcal: Double?
    public let strain: Double?
    public let steps: Int?

    public let cardioLoad: Double?

    public init(startTs: Int, endTs: Int, day: String, sport: String, source: String,
                modality: CardioModality, durationS: Double?, distanceM: Double?,
                avgHr: Int?, maxHr: Int?, energyKcal: Double?, strain: Double?, steps: Int?,
                cardioLoad: Double? = nil) {
        self.startTs = startTs
        self.endTs = endTs
        self.day = day
        self.sport = sport
        self.source = source
        self.modality = modality
        self.durationS = durationS
        self.distanceM = distanceM
        self.avgHr = avgHr
        self.maxHr = maxHr
        self.energyKcal = energyKcal
        self.strain = strain
        self.steps = steps
        self.cardioLoad = cardioLoad
    }

    public static let minimumDistanceM = 100.0

    public static let minimumDurationS = 60.0

    public var paceSecPerKm: Double? {
        guard let d = distanceM, d >= Self.minimumDistanceM,
              let t = durationS, t >= Self.minimumDurationS else { return nil }
        return t / (d / 1000)
    }

    public var paceSecPer100m: Double? {
        paceSecPerKm.map { $0 / 10 }
    }

    public var speedKmh: Double? {
        guard let d = distanceM, d >= Self.minimumDistanceM,
              let t = durationS, t >= Self.minimumDurationS else { return nil }
        return (d / 1000) / (t / 3600)
    }

    public var beatsPerKm: Double? {
        guard let hr = avgHr, hr > 0,
              let d = distanceM, d >= Self.minimumDistanceM,
              let t = durationS, t >= Self.minimumDurationS else { return nil }
        return Double(hr) * (t / 60) / (d / 1000)
    }

    public var minutes: Double {
        (durationS ?? Double(max(0, endTs - startTs))) / 60
    }
}

public struct CardioSportTotal: Equatable, Sendable {
    public let sport: String
    public let modality: CardioModality
    public let sessionCount: Int
    public let minutes: Double
    public let distanceM: Double
    public let energyKcal: Double

    public init(sport: String, modality: CardioModality, sessionCount: Int, minutes: Double,
                distanceM: Double, energyKcal: Double) {
        self.sport = sport
        self.modality = modality
        self.sessionCount = sessionCount
        self.minutes = minutes
        self.distanceM = distanceM
        self.energyKcal = energyKcal
    }
}

public struct CardioWeekSummary: Equatable, Sendable {
    public let mondayKey: String
    public let sessionCount: Int
    public let minutes: Double
    public let distanceM: Double
    public let energyKcal: Double

    public let effort: Double?

    public let sessionsWithDistance: Int
    public let bySport: [CardioSportTotal]

    public init(mondayKey: String, sessionCount: Int, minutes: Double, distanceM: Double,
                energyKcal: Double, effort: Double?, sessionsWithDistance: Int,
                bySport: [CardioSportTotal]) {
        self.mondayKey = mondayKey
        self.sessionCount = sessionCount
        self.minutes = minutes
        self.distanceM = distanceM
        self.energyKcal = energyKcal
        self.effort = effort
        self.sessionsWithDistance = sessionsWithDistance
        self.bySport = bySport
    }
}

public enum CardioDistanceBand: String, Equatable, Sendable, CaseIterable, Codable {
    case short, medium, long, veryLong

    public static func of(distanceM: Double, modality: CardioModality) -> CardioDistanceBand? {
        guard distanceM >= CardioSessionMetrics.minimumDistanceM else { return nil }
        let km = distanceM / 1000
        switch modality {
        case .foot:
            if km < 5 { return .short }
            if km < 10 { return .medium }
            if km < 21.1 { return .long }
            return .veryLong
        case .cycling:
            if km < 20 { return .short }
            if km < 50 { return .medium }
            if km < 100 { return .long }
            return .veryLong
        case .swimming:
            if km < 1 { return .short }
            if km < 2 { return .medium }
            if km < 4 { return .long }
            return .veryLong
        case .rowing:
            if km < 5 { return .short }
            if km < 10 { return .medium }
            if km < 21.1 { return .long }
            return .veryLong
        case .other, .strength, .unknown:
            return nil
        }
    }

    public var label: String {
        switch self {
        case .short:    return "Short"
        case .medium:   return "Medium"
        case .long:     return "Long"
        case .veryLong: return "Very long"
        }
    }
}

public struct CardioBest: Equatable, Sendable {

    public let value: Double
    public let day: String
    public let startTs: Int
    public let sport: String
    public let distanceM: Double?
    public let durationS: Double?

    public init(value: Double, day: String, startTs: Int, sport: String,
                distanceM: Double?, durationS: Double?) {
        self.value = value
        self.day = day
        self.startTs = startTs
        self.sport = sport
        self.distanceM = distanceM
        self.durationS = durationS
    }
}

public struct CardioBests: Equatable, Sendable {
    public let farthest: CardioBest?
    public let longest: CardioBest?

    public let fastestPaceByBand: [CardioDistanceBand: CardioBest]

    public init(farthest: CardioBest?, longest: CardioBest?,
                fastestPaceByBand: [CardioDistanceBand: CardioBest]) {
        self.farthest = farthest
        self.longest = longest
        self.fastestPaceByBand = fastestPaceByBand
    }

    public var isEmpty: Bool { farthest == nil && longest == nil && fastestPaceByBand.isEmpty }
}

public enum CardioSession {

    public static func metrics(for row: WorkoutRow, tzOffsetSeconds: Int = 0,
                               cardioLoad: Double? = nil) -> CardioSessionMetrics {
        CardioSessionMetrics(
            startTs: row.startTs, endTs: row.endTs,
            day: AnalyticsEngine.dayString(row.startTs, offsetSec: tzOffsetSeconds),
            sport: row.sport, source: row.source,
            modality: CardioModality.of(sport: row.sport),
            durationS: row.durationS, distanceM: row.distanceM,
            avgHr: row.avgHr, maxHr: row.maxHr, energyKcal: row.energyKcal,
            strain: row.strain, steps: row.steps, cardioLoad: cardioLoad)
    }

    public static func sessions(_ rows: [WorkoutRow], tzOffsetSeconds: Int = 0,
                                cardioLoadByStart: [Int: Double] = [:]) -> [CardioSessionMetrics] {
        rows.map { metrics(for: $0, tzOffsetSeconds: tzOffsetSeconds,
                           cardioLoad: cardioLoadByStart[$0.startTs]) }
            .filter { $0.modality.isCardio }
            .sorted { $0.startTs > $1.startTs }
    }

    public static func week(containing anchorDay: String,
                            sessions: [CardioSessionMetrics]) -> CardioWeekSummary {
        guard let monday = WeeklyDigestEngine.mondayOfWeek(containing: anchorDay) else {
            return CardioWeekSummary(mondayKey: anchorDay, sessionCount: 0, minutes: 0, distanceM: 0,
                                     energyKcal: 0, effort: nil, sessionsWithDistance: 0, bySport: [])
        }
        let sunday = WeeklyDigestEngine.addDays(monday, 6)
        let inWeek = sessions.filter { $0.day >= monday && $0.day <= sunday }

        var minutes = 0.0, distance = 0.0, kcal = 0.0
        var effort: Double?
        var withDistance = 0

        let usesCardioLoad = totalsUseCardioLoad(sessions)

        struct Accumulator {
            var modality: CardioModality
            var sessionCount = 0
            var minutes = 0.0
            var distanceM = 0.0
            var energyKcal = 0.0
        }
        var bySport: [String: Accumulator] = [:]
        for session in inWeek {
            minutes += session.minutes
            if let d = session.distanceM, d > 0 { distance += d; withDistance += 1 }
            if let k = session.energyKcal { kcal += k }
            if let s = additiveLoad(session, usingCardioLoad: usesCardioLoad) { effort = (effort ?? 0) + s }
            var entry = bySport[session.sport] ?? Accumulator(modality: session.modality)
            entry.sessionCount += 1
            entry.minutes += session.minutes
            entry.distanceM += session.distanceM ?? 0
            entry.energyKcal += session.energyKcal ?? 0
            bySport[session.sport] = entry
        }

        var totals: [CardioSportTotal] = []
        for (sport, entry) in bySport {
            totals.append(CardioSportTotal(sport: sport, modality: entry.modality,
                                           sessionCount: entry.sessionCount, minutes: entry.minutes,
                                           distanceM: entry.distanceM, energyKcal: entry.energyKcal))
        }
        totals.sort { $0.minutes == $1.minutes ? $0.sport < $1.sport : $0.minutes > $1.minutes }

        return CardioWeekSummary(mondayKey: monday, sessionCount: inWeek.count, minutes: minutes,
                                 distanceM: distance, energyKcal: kcal, effort: effort,
                                 sessionsWithDistance: withDistance, bySport: totals)
    }

    public static func dailyTotals(_ sessions: [CardioSessionMetrics])
        -> (minutesByDay: [String: Double], distanceByDay: [String: Double]) {
        var minutes: [String: Double] = [:]
        var distance: [String: Double] = [:]
        for session in sessions {
            minutes[session.day, default: 0] += session.minutes
            distance[session.day, default: 0] += session.distanceM ?? 0
        }
        return (minutes, distance)
    }

    public static func totalsUseCardioLoad(_ sessions: [CardioSessionMetrics]) -> Bool {
        sessions.contains { $0.cardioLoad != nil }
    }

    public static func additiveLoad(_ session: CardioSessionMetrics, usingCardioLoad: Bool) -> Double? {
        usingCardioLoad ? session.cardioLoad : session.strain
    }

    public static func cardioLoadTrend(_ sessions: [CardioSessionMetrics],
                                       asOf now: Date = Date(),
                                       tzOffsetSeconds: Int = 0) -> LoadTrend? {
        var effortByDay: [String: Double] = [:]
        let usesCardioLoad = totalsUseCardioLoad(sessions)
        for session in sessions {
            guard let effort = additiveLoad(session, usingCardioLoad: usesCardioLoad),
                  effort.isFinite, effort >= 0 else { continue }
            effortByDay[session.day, default: 0] += effort
        }
        let today = AnalyticsEngine.dayString(Int(now.timeIntervalSince1970), offsetSec: tzOffsetSeconds)
        return TrainingLoad.trend(dailyByDay: effortByDay, through: today)
    }

    public static func history(sport: String,
                               sessions: [CardioSessionMetrics]) -> [CardioSessionMetrics] {
        sessions
            .filter { $0.sport.caseInsensitiveCompare(sport) == .orderedSame }
            .sorted { $0.startTs < $1.startTs }
    }

    public static func sportFrequency(_ sessions: [CardioSessionMetrics]) -> [(sport: String, sessions: Int)] {
        var counts: [String: Int] = [:]
        for session in sessions { counts[session.sport, default: 0] += 1 }
        return counts
            .sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }
            .map { (sport: $0.key, sessions: $0.value) }
    }

    public static func bests(sport: String, sessions: [CardioSessionMetrics]) -> CardioBests {
        let mine = history(sport: sport, sessions: sessions)
        var farthest: CardioBest?
        var longest: CardioBest?
        var byBand: [CardioDistanceBand: CardioBest] = [:]

        for session in mine {
            func best(_ value: Double) -> CardioBest {
                CardioBest(value: value, day: session.day, startTs: session.startTs,
                           sport: session.sport, distanceM: session.distanceM,
                           durationS: session.durationS)
            }
            if let d = session.distanceM, d >= CardioSessionMetrics.minimumDistanceM,
               d > (farthest?.value ?? 0) {
                farthest = best(d)
            }
            if let t = session.durationS, t >= CardioSessionMetrics.minimumDurationS,
               t > (longest?.value ?? 0) {
                longest = best(t)
            }
            if let pace = session.paceSecPerKm, let d = session.distanceM,
               let band = CardioDistanceBand.of(distanceM: d, modality: session.modality),
               pace < (byBand[band]?.value ?? .greatestFiniteMagnitude) {
                byBand[band] = best(pace)
            }
        }
        return CardioBests(farthest: farthest, longest: longest, fastestPaceByBand: byBand)
    }

    public static func beatsPerKmSeries(sport: String,
                                        sessions: [CardioSessionMetrics]) -> [(startTs: Int, day: String, value: Double)] {
        history(sport: sport, sessions: sessions).compactMap { session in
            session.beatsPerKm.map { (session.startTs, session.day, $0) }
        }
    }
}
