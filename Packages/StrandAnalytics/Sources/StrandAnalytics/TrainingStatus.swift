import Foundation
import WhoopStore

public enum TrainingStatus: String, Sendable, CaseIterable, Codable {

    case detraining

    case recovering

    case maintaining

    case productive

    case unproductive

    case overreaching
}

public enum TrainingLoadBand: String, Sendable, CaseIterable {

    case below

    case maintaining

    case productive

    case above
}

public enum RecoveryState: String, Sendable {

    case holding

    case strained

    case unknown
}

public enum StrengthResponse: String, Sendable {
    case rising

    case unclear
    case falling

    case unknown
}

public struct LiftTrend: Equatable, Sendable {
    public let templateId: String

    public let direction: StrengthResponse

    public let slopePerWeekKg: Double

    public let sessions: Int

    public init(templateId: String, direction: StrengthResponse, slopePerWeekKg: Double, sessions: Int) {
        self.templateId = templateId
        self.direction = direction
        self.slopePerWeekKg = slopePerWeekKg
        self.sessions = sessions
    }
}

public struct StrengthResponseReading: Equatable, Sendable {
    public let direction: StrengthResponse
    public let rising: Int
    public let falling: Int
    public let unclear: Int

    public let lifts: [LiftTrend]

    public init(direction: StrengthResponse, rising: Int, falling: Int, unclear: Int,
                lifts: [LiftTrend] = []) {
        self.direction = direction
        self.rising = rising
        self.falling = falling
        self.unclear = unclear
        self.lifts = lifts
    }

    public var evaluated: Int { rising + falling + unclear }
}

public struct RecoveryReading: Equatable, Sendable {
    public let state: RecoveryState

    public let strainedNights: Int

    public let nightsRead: Int

    public let flaggingOnLatestNight: [String]

    public let readOnLatestNight: [String]

    public init(state: RecoveryState, strainedNights: Int, nightsRead: Int, flaggingOnLatestNight: [String],
                readOnLatestNight: [String] = []) {
        self.state = state
        self.strainedNights = strainedNights
        self.nightsRead = nightsRead
        self.flaggingOnLatestNight = flaggingOnLatestNight
        self.readOnLatestNight = readOnLatestNight
    }
}

public enum FitnessDirection: String, Sendable {
    case improving

    case unclear
    case worsening

    case unknown
}

public struct VO2maxReading: Equatable, Sendable {
    public let day: String
    public let value: Double

    public let segment: String

    public init(day: String, value: Double, segment: String) {
        self.day = day
        self.value = value
        self.segment = segment
    }
}

public struct VO2maxResponse: Equatable, Sendable {
    public let direction: FitnessDirection

    public let readings: [VO2maxReading]

    public let slopePerWeek: Double?

    public let changeOverSpan: Double?
    public let spanDays: Int

    public let segmentBreak: Bool

    public init(direction: FitnessDirection, readings: [VO2maxReading], slopePerWeek: Double?,
                changeOverSpan: Double?, spanDays: Int, segmentBreak: Bool) {
        self.direction = direction
        self.readings = readings
        self.slopePerWeek = slopePerWeek
        self.changeOverSpan = changeOverSpan
        self.spanDays = spanDays
        self.segmentBreak = segmentBreak
    }

    public var latest: VO2maxReading? { readings.last }
}

public enum TrainingAdaptationState: String, Equatable, Sendable, Codable {
    case improving
    case stable
    case declining
    case unclear
    case notEnoughData
}

public enum TrainingAdaptationEvidence: String, Equatable, Sendable, Codable {
    case estimatedOneRepMax
    case vo2max
}

public struct TrainingAdaptationReading: Equatable, Sendable {
    public let state: TrainingAdaptationState
    public let evidence: TrainingAdaptationEvidence
    public let observations: Int

    public init(state: TrainingAdaptationState, evidence: TrainingAdaptationEvidence,
                observations: Int) {
        self.state = state
        self.evidence = evidence
        self.observations = observations
    }
}

public struct SustainedOverreaching: Equatable, Sendable {
    public enum Lane: String, Sendable { case strength, cardio }
    public let lanes: [Lane]

    public let weeks: Int

    public init(lanes: [Lane], weeks: Int) {
        self.lanes = lanes
        self.weeks = weeks
    }
}

public struct LaneStatus: Equatable, Sendable {
    public let status: TrainingStatus

    public let ratio: Double
    public let band: TrainingLoadBand

    public let followsRecentHighPhase: Bool

    public let daysBelowUsual: Int

    public let usedStrengthResponse: Bool

    public let usedRecovery: Bool

    public init(status: TrainingStatus, ratio: Double, band: TrainingLoadBand,
                followsRecentHighPhase: Bool, daysBelowUsual: Int = 0,
                usedStrengthResponse: Bool, usedRecovery: Bool) {
        self.status = status
        self.ratio = ratio
        self.band = band
        self.followsRecentHighPhase = followsRecentHighPhase
        self.daysBelowUsual = daysBelowUsual
        self.usedStrengthResponse = usedStrengthResponse
        self.usedRecovery = usedRecovery
    }
}

public enum TrainingStatusModel {

    public static let detrainingBelow = 0.8

    public static let productiveFrom = 1.0

    public static let overreachingAbove = 1.3

    public static let recentHighLookbackDays = 14

    public static let recentHighMinimumShare = 0.5

    public static let responseWindowDays = 42

    public static let minimumLiftsForResponse = 2

    public static let minimumRecoveryNights = 4

    public static let recoveryNights = 7

    public static let strainedNightShare = 0.5

    public static let strainedNightsFloor = 2

    public static let cardioDetrainingAfterDays = 14

    public static let strengthDetrainingAfterDays = 21

    static let belowRunLookbackDays = 60

    public static func band(ratio: Double) -> TrainingLoadBand {
        if ratio < detrainingBelow { return .below }
        if ratio < productiveFrom { return .maintaining }
        if ratio <= overreachingAbove { return .productive }
        return .above
    }

    public static func followsRecentHighPhase(dailyByDay: [String: Double], through day: String,
                                              unknownDays: Set<String> = []) -> Bool {
        var cursor = day
        var highDays = 0
        for _ in 0..<recentHighLookbackDays {
            cursor = WeeklyDigestEngine.addDays(cursor, -1)
            if let trend = TrainingLoad.trend(dailyByDay: dailyByDay, through: cursor,
                                              unknownDays: unknownDays),
               trend.ratio >= productiveFrom {
                highDays += 1
            }
        }
        return Double(highDays) >= Double(recentHighLookbackDays) * recentHighMinimumShare
    }

    public static func daysBelowUsual(dailyByDay: [String: Double], through day: String,
                                      unknownDays: Set<String> = []) -> Int {
        var run = 0
        var cursor = day
        for _ in 0..<belowRunLookbackDays {
            guard let trend = TrainingLoad.trend(dailyByDay: dailyByDay, through: cursor,
                                                 unknownDays: unknownDays),
                  trend.ratio < detrainingBelow else { break }
            run += 1
            cursor = WeeklyDigestEngine.addDays(cursor, -1)
        }
        return run
    }

    public static func cardioStatus(ratio: Double, followsRecentHighPhase: Bool,
                                    daysBelowUsual: Int = 0) -> TrainingStatus {
        switch band(ratio: ratio) {
        case .below:
            if followsRecentHighPhase { return .recovering }
            return daysBelowUsual >= cardioDetrainingAfterDays ? .detraining : .maintaining
        case .maintaining: return .maintaining
        case .productive:  return .productive
        case .above:       return .overreaching
        }
    }

    public static func cardio(dailyByDay: [String: Double], through day: String,
                              unknownDays: Set<String> = []) -> LaneStatus? {
        guard let trend = TrainingLoad.trend(dailyByDay: dailyByDay, through: day,
                                             unknownDays: unknownDays) else { return nil }
        let recentHigh = followsRecentHighPhase(dailyByDay: dailyByDay, through: day,
                                                unknownDays: unknownDays)
        let laneBand = band(ratio: trend.ratio)
        let belowRun = laneBand == .below
            ? daysBelowUsual(dailyByDay: dailyByDay, through: day, unknownDays: unknownDays) : 0
        return LaneStatus(status: cardioStatus(ratio: trend.ratio, followsRecentHighPhase: recentHigh,
                                               daysBelowUsual: belowRun),
                          ratio: trend.ratio, band: laneBand,
                          followsRecentHighPhase: recentHigh,
                          daysBelowUsual: belowRun,
                          usedStrengthResponse: false, usedRecovery: false)
    }

    public static func strengthStatus(ratio: Double, followsRecentHighPhase: Bool,
                                      response: StrengthResponse,
                                      recovery: RecoveryState,
                                      daysBelowUsual: Int = 0) -> TrainingStatus {
        switch band(ratio: ratio) {
        case .below:
            if followsRecentHighPhase { return .recovering }
            switch response {
            case .falling:            return .detraining
            case .rising:             return .maintaining
            case .unclear, .unknown:
                return daysBelowUsual >= strengthDetrainingAfterDays ? .detraining : .maintaining
            }
        case .maintaining:
            switch response {
            case .rising:             return .productive
            case .falling:            return .detraining
            case .unclear, .unknown:  return .maintaining
            }
        case .productive:
            switch response {
            case .rising, .unknown:   return .productive
            case .unclear:            return .maintaining
            case .falling:            return .unproductive
            }
        case .above:
            guard recovery == .holding else { return .overreaching }
            switch response {
            case .rising:             return .productive
            case .unclear, .falling:  return .unproductive
            case .unknown:            return .overreaching
            }
        }
    }

    public static func strength(dailyByDay: [String: Double], through day: String,
                                response: StrengthResponseReading,
                                recovery: RecoveryReading) -> LaneStatus? {
        guard let trend = TrainingLoad.trend(dailyByDay: dailyByDay, through: day) else { return nil }
        let recentHigh = followsRecentHighPhase(dailyByDay: dailyByDay, through: day)
        let laneBand = band(ratio: trend.ratio)
        let below = laneBand == .below ? daysBelowUsual(dailyByDay: dailyByDay, through: day) : 0
        let status = strengthStatus(ratio: trend.ratio, followsRecentHighPhase: recentHigh,
                                    response: response.direction, recovery: recovery.state,
                                    daysBelowUsual: below)
        return LaneStatus(status: status, ratio: trend.ratio, band: laneBand,
                          followsRecentHighPhase: recentHigh,
                          daysBelowUsual: below,
                          usedStrengthResponse: response.direction != .unknown,
                          usedRecovery: laneBand == .above && recovery.state != .unknown)
    }

    public enum TrainingStatementLane: String, Sendable, CaseIterable { case strength, cardio }
    public enum TrainingStatementSeverity: String, Sendable { case mild, sharp }

    public enum TrainingStatement: Equatable, Sendable {
        case noHistory

        case laneOnly(TrainingStatementLane, TrainingStatus)
        case aligned(TrainingStatus)

        case oneBehind(TrainingStatementLane)

        case split(low: TrainingStatementLane, high: TrainingStatementLane,
                   severity: TrainingStatementSeverity)
        case excessive(TrainingStatementLane, recoveryStrained: Bool)
        case bothExcessive(recoveryStrained: Bool)
        case spinning(cardioAlsoHigh: Bool)
        case strainedRecovery
    }

    private enum Tendency { case behind, holding, building, spinning, excessive }

    private static func tendency(_ status: TrainingStatus) -> Tendency {
        switch status {
        case .detraining, .recovering: return .behind
        case .maintaining:             return .holding
        case .productive:              return .building
        case .unproductive:            return .spinning
        case .overreaching:            return .excessive
        }
    }

    public static func statement(strength: TrainingStatus?, cardio: TrainingStatus?,
                                 recovery: RecoveryState) -> TrainingStatement {
        let strained = recovery == .strained
        switch (strength, cardio) {
        case (nil, nil):                     return .noHistory
        case let (value?, nil):              return .laneOnly(.strength, value)
        case let (nil, value?):              return .laneOnly(.cardio, value)
        case let (strengthStatus?, cardioStatus?):
            let lifting = tendency(strengthStatus)
            let running = tendency(cardioStatus)
            switch (lifting, running) {
            case (.spinning, .excessive):    return .spinning(cardioAlsoHigh: true)
            case (.spinning, _):             return .spinning(cardioAlsoHigh: false)
            case (.excessive, .excessive):   return .bothExcessive(recoveryStrained: strained)
            case (.excessive, .behind):
                return .split(low: .cardio, high: .strength, severity: .sharp)
            case (.behind, .excessive):
                return .split(low: .strength, high: .cardio, severity: .sharp)
            case (.excessive, _):            return .excessive(.strength, recoveryStrained: strained)
            case (_, .excessive):            return .excessive(.cardio, recoveryStrained: strained)
            case (.behind, .building):
                return .split(low: .strength, high: .cardio, severity: .mild)
            case (.building, .behind):
                return .split(low: .cardio, high: .strength, severity: .mild)
            case (.behind, .behind):

                return .aligned(strengthStatus == .detraining || cardioStatus == .detraining
                                ? .detraining : .recovering)
            case (.behind, .holding):        return .oneBehind(.strength)
            case (.holding, .behind):        return .oneBehind(.cardio)

            case (.behind, .spinning):
                return .split(low: .strength, high: .cardio, severity: .mild)
            case (.holding, .spinning):
                return strained ? .strainedRecovery : .aligned(.productive)
            case (.building, _), (_, .building):
                return strained ? .strainedRecovery : .aligned(.productive)
            case (.holding, .holding):
                return strained ? .strainedRecovery : .aligned(.maintaining)
            }
        }
    }

    public struct WeeklyStatus: Equatable, Sendable {
        public let day: String
        public let strength: TrainingStatus?
        public let cardio: TrainingStatus?
    }

    public static func weeklyHistory(weeks: Int, through day: String,
                                     strengthDaily: [String: Double], cardioDaily: [String: Double],
                                     cardioUnknownDays: Set<String> = [],
                                     workouts: [HevyWorkout], templates: [String: HevyExerciseTemplate],
                                     days: [DailyMetric], tzOffsetSeconds: Int = 0) -> [WeeklyStatus] {
        guard weeks > 0 else { return [] }
        return (0..<weeks).reversed().map { back in
            let asOf = WeeklyDigestEngine.addDays(day, -7 * back)
            let response = strengthResponse(workouts: workouts, templates: templates, through: asOf,
                                            tzOffsetSeconds: tzOffsetSeconds)
            let recoveryReading = recovery(days: days, through: asOf)
            return WeeklyStatus(
                day: asOf,
                strength: strength(dailyByDay: strengthDaily, through: asOf,
                                   response: response, recovery: recoveryReading)?.status,
                cardio: cardio(dailyByDay: cardioDaily, through: asOf,
                               unknownDays: cardioUnknownDays)?.status)
        }
    }

    public static func strengthResponse(workouts: [HevyWorkout],
                                        templates: [String: HevyExerciseTemplate],
                                        through day: String,
                                        tzOffsetSeconds: Int = 0) -> StrengthResponseReading {
        let first = WeeklyDigestEngine.addDays(day, -(responseWindowDays - 1))
        let inWindow = workouts.filter {
            let workoutDay = AnalyticsEngine.dayString($0.startTs, offsetSec: tzOffsetSeconds)
            return workoutDay >= first && workoutDay <= day
        }
        let templateIds = Set(inWindow.flatMap { $0.exercises.compactMap(\.templateId) })

        var rising = 0, falling = 0, unclear = 0
        var lifts: [LiftTrend] = []
        for id in templateIds.sorted() {
            let points = StrengthSession.exerciseHistory(templateId: id, workouts: inWindow,
                                                         templates: templates,
                                                         tzOffsetSeconds: tzOffsetSeconds)
            guard let line = StrengthProgress.e1rmTrend(points) else { continue }
            let liftDirection: StrengthResponse
            if line.directionIsUnclear { unclear += 1; liftDirection = .unclear }
            else if line.slopePerWeek > 0 { rising += 1; liftDirection = .rising }
            else { falling += 1; liftDirection = .falling }
            lifts.append(LiftTrend(templateId: id, direction: liftDirection,
                                   slopePerWeekKg: line.slopePerWeek, sessions: line.pointCount))
        }

        lifts.sort { ($0.sessions, $1.templateId) > ($1.sessions, $0.templateId) }

        let evaluated = rising + falling + unclear
        let direction: StrengthResponse
        if evaluated < minimumLiftsForResponse {
            direction = .unknown
        } else {
            let quorum = max(1, Int((Double(evaluated) / 3).rounded(.up)))
            if rising >= quorum && rising > falling { direction = .rising }
            else if falling >= quorum && falling > rising { direction = .falling }
            else { direction = .unclear }
        }
        return StrengthResponseReading(direction: direction, rising: rising, falling: falling, unclear: unclear,
                                       lifts: lifts)
    }

    public static let vo2maxWindowDays = 56

    public static let vo2maxMinimumChange = 1.5

    public static func strengthAdaptation(_ response: StrengthResponseReading) -> TrainingAdaptationReading {
        let state: TrainingAdaptationState
        switch response.direction {
        case .rising: state = .improving
        case .falling: state = .declining
        case .unclear: state = .unclear
        case .unknown: state = .notEnoughData
        }
        return TrainingAdaptationReading(state: state, evidence: .estimatedOneRepMax,
                                         observations: response.evaluated)
    }

    public static func cardiovascularAdaptation(_ response: VO2maxResponse) -> TrainingAdaptationReading {
        let state: TrainingAdaptationState
        switch response.direction {
        case .improving: state = .improving
        case .worsening: state = .declining
        case .unclear: state = .unclear
        case .unknown: state = .notEnoughData
        }
        return TrainingAdaptationReading(state: state, evidence: .vo2max,
                                         observations: response.readings.count)
    }

    public static func vo2maxResponse(readings: [VO2maxReading], through day: String) -> VO2maxResponse {
        let first = WeeklyDigestEngine.addDays(day, -(vo2maxWindowDays - 1))
        let inWindow = readings
            .filter { $0.day >= first && $0.day <= day && $0.value > 0 }
            .sorted { $0.day < $1.day }
        guard let segment = inWindow.last?.segment else {
            return VO2maxResponse(direction: .unknown, readings: [], slopePerWeek: nil,
                                  changeOverSpan: nil, spanDays: 0, segmentBreak: false)
        }
        var kept: [VO2maxReading] = []
        for reading in inWindow.reversed() {
            guard reading.segment == segment else { break }
            kept.insert(reading, at: 0)
        }
        let points = kept.map { reading in
            ExercisePerformancePoint(day: reading.day,
                                     startTs: StrengthSession.daysBetween("1970-01-01", and: reading.day) * 86_400 + 43_200,
                                     workoutId: "", bestE1RMKg: reading.value, heaviestSetKg: nil,
                                     workingSetCount: 0, totalReps: 0, volumeLoadKg: 0, meanRpe: nil, rpeSetCount: 0)
        }
        let line = StrengthProgress.e1rmTrend(points)
        let direction: FitnessDirection
        if let line {
            if line.directionIsUnclear || abs(line.changeOverSpan) < vo2maxMinimumChange {
                direction = .unclear
            } else {
                direction = line.slopePerWeek > 0 ? .improving : .worsening
            }
        } else {
            direction = .unknown
        }
        return VO2maxResponse(direction: direction, readings: kept, slopePerWeek: line?.slopePerWeek,
                              changeOverSpan: line?.changeOverSpan, spanDays: line?.spanDays ?? 0,
                              segmentBreak: kept.count < inWindow.count)
    }

    public static let sustainedOverreachingWeeks = 3

    public static func sustainedOverreaching(history: [WeeklyStatus],
                                             strengthResponse: StrengthResponseReading,
                                             cardioDirection: FitnessDirection,
                                             recovery: RecoveryReading) -> SustainedOverreaching? {
        guard recovery.state == .strained, history.count >= sustainedOverreachingWeeks else { return nil }

        func run(_ status: (WeeklyStatus) -> TrainingStatus?) -> Int {
            var count = 0
            for week in history.reversed() {
                guard status(week) == .overreaching else { break }
                count += 1
            }
            return count
        }

        var lanes: [SustainedOverreaching.Lane] = []
        var weeks = 0
        let strengthRun = run { $0.strength }
        if strengthRun >= sustainedOverreachingWeeks, strengthResponse.direction == .falling {
            lanes.append(.strength)
            weeks = max(weeks, strengthRun)
        }
        let cardioRun = run { $0.cardio }
        if cardioRun >= sustainedOverreachingWeeks, cardioDirection == .worsening {
            lanes.append(.cardio)
            weeks = max(weeks, cardioRun)
        }
        return lanes.isEmpty ? nil : SustainedOverreaching(lanes: lanes, weeks: weeks)
    }

    public static func strainedNightsNeeded(ofNightsRead nightsRead: Int) -> Int {
        max(strainedNightsFloor, Int((Double(nightsRead) * strainedNightShare).rounded(.up)))
    }

    public static func recovery(days: [DailyMetric], through day: String) -> RecoveryReading {
        let recoveryKeys: Set<String> = ["hrv", "rhr", "respRate"]
        var strainedNights = 0
        var nightsRead = 0
        var latestFlagging: [String]?
        var latestRead: [String] = []
        var cursor = day
        for _ in 0..<recoveryNights {
            let readiness = ReadinessEngine.evaluate(days: days, today: cursor)
            let signals = readiness.signals.filter { recoveryKeys.contains($0.key) }
            if !signals.isEmpty {
                nightsRead += 1
                let bad = signals.filter { $0.flag == .bad }.count
                let watch = signals.filter { $0.flag == .watch }.count
                if bad >= 1 || watch >= 2 { strainedNights += 1 }
                if latestFlagging == nil {
                    latestFlagging = signals.filter { $0.flag == .bad || $0.flag == .watch }.map(\.key)
                    latestRead = signals.map(\.key)
                }
            }
            cursor = WeeklyDigestEngine.addDays(cursor, -1)
        }
        let state: RecoveryState
        if nightsRead < minimumRecoveryNights { state = .unknown }
        else if strainedNights >= strainedNightsNeeded(ofNightsRead: nightsRead) { state = .strained }
        else { state = .holding }
        return RecoveryReading(state: state, strainedNights: strainedNights, nightsRead: nightsRead,
                               flaggingOnLatestNight: latestFlagging ?? [], readOnLatestNight: latestRead)
    }
}
