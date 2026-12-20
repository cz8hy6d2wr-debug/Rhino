import Foundation

public enum EnergySource: String, Equatable, Sendable, Codable {

    case appleSplit

    case strapWornTime

    case mixed

    case stepsEstimate

    case profileOnly
}

public enum EnergyCalibrationStatus: String, Equatable, Sendable, Codable {
    case off
    case learning
    case active
    case paused
}

public enum EnergyForecastStatus: String, Equatable, Sendable, Codable {
    case unavailable
    case learning
    case available
}

public struct EnergyCoverage: Equatable, Sendable {

    public let energy: Double?

    public let movement: Double?

    public let hasStrapEstimate: Bool

    public var overall: Double? {
        energy
    }

    public init(energy: Double?, movement: Double?, hasStrapEstimate: Bool) {
        self.energy = energy
        self.movement = movement
        self.hasStrapEstimate = hasStrapEstimate
    }
}

public struct DailyEnergySummary: Equatable, Sendable {
    public let day: String

    public let estimatedBMR24h: Double?

    public let basalBurnedSoFar: Double?

    public let activeBurnedSoFar: Double?

    public let totalBurnedSoFar: Double?

    public let projectedTotalBurn: Double?

    public let projectedRangeKcal: ClosedRange<Double>?
    public let forecastStatus: EnergyForecastStatus

    public let rawWhoopTotalKcal: Double?

    public let uncertaintyFraction: Double?
    public let modelWeightKg: Double?
    public let modelWeightSource: String?

    public let unresolvedElevatedHRSeconds: Int

    public let appliedCalibrationFactor: Double?
    public let calibrationStatus: EnergyCalibrationStatus
    public let source: EnergySource
    public let coverage: EnergyCoverage

    public let confidence: ScoreConfidence

    public init(day: String, estimatedBMR24h: Double?, basalBurnedSoFar: Double?, activeBurnedSoFar: Double?,
                totalBurnedSoFar: Double?, projectedTotalBurn: Double?,
                projectedRangeKcal: ClosedRange<Double>? = nil, rawWhoopTotalKcal: Double? = nil,
                uncertaintyFraction: Double? = nil,
                unresolvedElevatedHRSeconds: Int = 0,
                modelWeightKg: Double? = nil, modelWeightSource: String? = nil,
                appliedCalibrationFactor: Double? = nil, source: EnergySource,
                coverage: EnergyCoverage, confidence: ScoreConfidence,
                calibrationStatus: EnergyCalibrationStatus = .off,
                forecastStatus: EnergyForecastStatus = .unavailable) {
        self.day = day
        self.estimatedBMR24h = estimatedBMR24h
        self.basalBurnedSoFar = basalBurnedSoFar
        self.activeBurnedSoFar = activeBurnedSoFar
        self.totalBurnedSoFar = totalBurnedSoFar
        self.projectedTotalBurn = projectedTotalBurn
        self.projectedRangeKcal = projectedRangeKcal
        self.forecastStatus = forecastStatus
        self.rawWhoopTotalKcal = rawWhoopTotalKcal
        self.uncertaintyFraction = uncertaintyFraction
        self.modelWeightKg = modelWeightKg
        self.modelWeightSource = modelWeightSource
        self.unresolvedElevatedHRSeconds = unresolvedElevatedHRSeconds
        self.appliedCalibrationFactor = appliedCalibrationFactor
        self.calibrationStatus = calibrationStatus
        self.source = source
        self.coverage = coverage
        self.confidence = confidence
    }
}

public enum EnergyEngine {

    public struct DayContext: Equatable, Sendable {
        public let isToday: Bool
        public let dayDurationSeconds: Double
        public let elapsedSeconds: Double

        public init(isToday: Bool, dayDurationSeconds: Double, elapsedSeconds: Double) {
            let duration = dayDurationSeconds.isFinite && dayDurationSeconds > 0
                ? dayDurationSeconds : 86_400
            self.isToday = isToday
            self.dayDurationSeconds = duration
            self.elapsedSeconds = isToday
                ? min(duration, max(0, elapsedSeconds.isFinite ? elapsedSeconds : 0))
                : duration
        }

        public var elapsedFraction: Double {
            min(1, max(0, elapsedSeconds / dayDurationSeconds))
        }

        public static let completePastDay = DayContext(
            isToday: false, dayDurationSeconds: 86_400, elapsedSeconds: 86_400)
    }

    public struct DayInputs: Equatable, Sendable {
        public let day: String

        public let appleActiveKcal: Double?

        public let appleBasalKcal: Double?

        public let appleCoverageSeconds: Int?

        public let strapTotalKcal: Double?

        public let strapCoverageSeconds: Int?

        public let strapCalibrationFactor: Double?
        public let strapUncertaintyFraction: Double?
        public let calibrationStatus: EnergyCalibrationStatus
        public let steps: Int?

        public let hoursWithSteps: Int?
        public let unresolvedElevatedHRSeconds: Int
        public let modelWeightSource: String?

        public init(day: String, appleActiveKcal: Double? = nil, appleBasalKcal: Double? = nil,
                    appleCoverageSeconds: Int? = nil,
                    strapTotalKcal: Double? = nil, strapCoverageSeconds: Int? = nil,
                    strapCalibrationFactor: Double? = nil,
                    strapUncertaintyFraction: Double? = nil,
                    calibrationStatus: EnergyCalibrationStatus = .off,
                    steps: Int? = nil, hoursWithSteps: Int? = nil,
                    unresolvedElevatedHRSeconds: Int = 0,
                    modelWeightSource: String? = nil) {
            self.day = day
            self.appleActiveKcal = appleActiveKcal
            self.appleBasalKcal = appleBasalKcal
            self.appleCoverageSeconds = appleCoverageSeconds
            self.strapTotalKcal = strapTotalKcal
            self.strapCoverageSeconds = strapCoverageSeconds
            self.strapCalibrationFactor = strapCalibrationFactor
            self.strapUncertaintyFraction = strapUncertaintyFraction
            self.calibrationStatus = calibrationStatus
            self.steps = steps
            self.hoursWithSteps = hoursWithSteps
            self.unresolvedElevatedHRSeconds = unresolvedElevatedHRSeconds
            self.modelWeightSource = modelWeightSource
        }
    }

    public static let kcalPerStepPerKg = 0.0005

    public static let solidCoverage = 0.80

    public static let buildingCoverage = 0.40

    public static func summarize(_ inputs: DayInputs,
                                 profile: UserProfile,
                                 context: DayContext = .completePastDay,
                                 shape: ActivityShape? = nil,
                                 adaptivePriorKcal: Double? = nil) -> DailyEnergySummary {
        let bmr24h = Calories.bmrKcalPerDay(profile: profile)
        let clean = sanitized(inputs)
        let coverage = self.coverage(clean, context: context)

        let result = burn(clean, bmr24h: bmr24h, context: context, profile: profile)

        _ = adaptivePriorKcal
        let projected = projectedBurn(result: result, bmr24h: bmr24h,
                                      context: context, shape: shape)
        let uncertainty = clean.strapTotalKcal == nil ? nil : clean.strapUncertaintyFraction

        return DailyEnergySummary(
            day: inputs.day,
            estimatedBMR24h: bmr24h,
            basalBurnedSoFar: result.basal,
            activeBurnedSoFar: result.active,
            totalBurnedSoFar: result.total,
            projectedTotalBurn: projected,
            projectedRangeKcal: projectedRange(projected: projected, uncertainty: uncertainty,
                                               coverage: coverage, context: context),
            rawWhoopTotalKcal: result.rawWhoopTotalKcal,
            uncertaintyFraction: uncertainty,
            unresolvedElevatedHRSeconds: clean.unresolvedElevatedHRSeconds,
            modelWeightKg: profile.weightKg > 0 ? profile.weightKg : nil,
            modelWeightSource: clean.modelWeightSource,
            appliedCalibrationFactor: result.appliedCalibrationFactor,
            source: result.source,
            coverage: coverage,
            confidence: confidence(source: result.source, coverage: coverage),
            calibrationStatus: clean.calibrationStatus,
            forecastStatus: context.isToday ? (shape == nil ? .learning : .available) : .unavailable
        )
    }

    private struct BurnResult {
        let basal: Double?
        let active: Double?
        let total: Double?
        let source: EnergySource
        let appliedCalibrationFactor: Double?
        let rawWhoopTotalKcal: Double?

        init(basal: Double?, active: Double?, total: Double?, source: EnergySource,
             appliedCalibrationFactor: Double? = nil, rawWhoopTotalKcal: Double? = nil) {
            self.basal = basal
            self.active = active
            self.total = total
            self.source = source
            self.appliedCalibrationFactor = appliedCalibrationFactor
            self.rawWhoopTotalKcal = rawWhoopTotalKcal
        }
    }

    private static func burn(_ inputs: DayInputs, bmr24h: Double?,
                             context: DayContext,
                             profile: UserProfile) -> BurnResult {
        let elapsed = context.elapsedFraction

        if let strap = inputs.strapTotalKcal, strap > 0 {
            let factor = inputs.strapCalibrationFactor
            guard let bmr24h,
                  let covered = inputs.strapCoverageSeconds else {

                return BurnResult(basal: nil, active: nil, total: strap,
                                  source: .strapWornTime, appliedCalibrationFactor: nil,
                                  rawWhoopTotalKcal: strap)
            }
            let observedSeconds = min(context.elapsedSeconds, max(0, Double(covered)))
            let basalRate = bmr24h / context.dayDurationSeconds
            let observedBasal = basalRate * observedSeconds

            let rawActive = max(0, strap - observedBasal)
            let active = rawActive * (factor ?? 1)
            let basalElapsedValue = bmr24h * elapsed
            return BurnResult(basal: basalElapsedValue, active: active,
                              total: basalElapsedValue + active, source: .strapWornTime,
                              appliedCalibrationFactor: factor, rawWhoopTotalKcal: strap)
        }

        if let active = inputs.appleActiveKcal, let basal = inputs.appleBasalKcal, basal > 0 {
            return BurnResult(basal: basal, active: active, total: active + basal, source: .appleSplit)
        }

        if let active = inputs.appleActiveKcal, let bmr24h {
            let basal = bmr24h * elapsed
            return BurnResult(basal: basal, active: active, total: active + basal, source: .mixed)
        }

        if let steps = inputs.steps, steps > 0, let bmr24h, profile.weightKg > 0 {
            let active = Double(steps) * kcalPerStepPerKg * profile.weightKg
            let basal = bmr24h * elapsed
            return BurnResult(basal: basal, active: active, total: basal + active, source: .stepsEstimate)
        }

        return BurnResult(basal: nil, active: nil, total: nil, source: .profileOnly)
    }

    private static func projectedBurn(result: BurnResult, bmr24h: Double?,
                                      context: DayContext, shape: ActivityShape?) -> Double? {
        guard context.isToday, let total = result.total, total > 0 else { return nil }
        let elapsed = context.elapsedFraction
        guard elapsed >= 0.10 else { return nil }
        guard elapsed < 1.0 else { return total }
        guard let bmr24h, let active = result.active else { return nil }

        guard let shape,
              let expected = shape.expectedActivity(elapsedSeconds: context.elapsedSeconds,
                                                    dayDurationSeconds: context.dayDurationSeconds)
        else { return nil }
        let expectedDaily = expected.toNow + expected.remaining
        var adjustment = 1.0
        if elapsed >= 0.25, expectedDaily > 0, expected.toNow >= expectedDaily * 0.20 {
            adjustment = min(1.5, max(0.5, active / max(1, expected.toNow)))
        }
        return total + bmr24h * (1 - elapsed) + expected.remaining * adjustment
    }

    private static func projectedRange(projected: Double?, uncertainty: Double?,
                                       coverage: EnergyCoverage,
                                       context: DayContext) -> ClosedRange<Double>? {
        guard let projected, projected > 0 else { return nil }
        let measured = uncertainty ?? (coverage.overall.map { 0.10 + 0.20 * (1 - $0) } ?? 0.20)
        let unlived = 0.20 * (1 - context.elapsedFraction)
        let relative = min(0.50, max(0.04, measured + unlived))
        let half = projected * relative
        return max(0, projected - half)...(projected + half)
    }

    private static func coverage(_ inputs: DayInputs, context: DayContext) -> EnergyCoverage {
        var energy: Double?
        if inputs.strapTotalKcal != nil, let seconds = inputs.strapCoverageSeconds,
           context.elapsedSeconds > 0 {
            energy = min(1, max(0, Double(seconds) / context.elapsedSeconds))
        } else if inputs.strapTotalKcal == nil, let seconds = inputs.appleCoverageSeconds,
                  context.elapsedSeconds > 0 {

            energy = min(1, max(0, Double(seconds) / context.elapsedSeconds))
        }
        var movement: Double?
        if let hours = inputs.hoursWithSteps {
            movement = min(1.0, max(0.0, Double(hours) / 24.0))
        }
        return EnergyCoverage(energy: energy, movement: movement,
                              hasStrapEstimate: (inputs.strapTotalKcal ?? 0) > 0)
    }

    private static func sanitized(_ inputs: DayInputs) -> DayInputs {
        func kcal(_ value: Double?) -> Double? {
            guard let value, value.isFinite, value >= 0, value <= 20_000 else { return nil }
            return value
        }

        func strapKcal(_ value: Double?) -> Double? {
            guard let value = kcal(value), value > 0 else { return nil }
            return value
        }
        let steps = inputs.steps.flatMap { (0...200_000).contains($0) ? $0 : nil }
        let covered = inputs.strapCoverageSeconds.flatMap { (0...100_000).contains($0) ? $0 : nil }
        let appleCovered = inputs.appleCoverageSeconds.flatMap { (0...100_000).contains($0) ? $0 : nil }
        let hours = inputs.hoursWithSteps.flatMap { (0...25).contains($0) ? $0 : nil }
        let unresolved = min(100_000, max(0, inputs.unresolvedElevatedHRSeconds))
        let factor = inputs.strapCalibrationFactor.flatMap {
            $0.isFinite && EnergyCalibrationEngine.factorRange.contains($0) ? $0 : nil
        }
        let uncertainty = inputs.strapUncertaintyFraction.flatMap {
            $0.isFinite && (0...1).contains($0) ? $0 : nil
        }
        let calibrationStatus: EnergyCalibrationStatus =
            inputs.calibrationStatus == .active && factor == nil ? .learning : inputs.calibrationStatus
        return DayInputs(day: inputs.day,
                         appleActiveKcal: kcal(inputs.appleActiveKcal),
                         appleBasalKcal: kcal(inputs.appleBasalKcal),
                         appleCoverageSeconds: appleCovered,
                         strapTotalKcal: strapKcal(inputs.strapTotalKcal),
                         strapCoverageSeconds: covered,
                         strapCalibrationFactor: factor,
                         strapUncertaintyFraction: uncertainty,
                         calibrationStatus: calibrationStatus,
                         steps: steps,
                         hoursWithSteps: hours,
                         unresolvedElevatedHRSeconds: unresolved,
                         modelWeightSource: inputs.modelWeightSource)
    }

    private static func confidence(source: EnergySource, coverage: EnergyCoverage) -> ScoreConfidence {
        switch source {
        case .profileOnly, .stepsEstimate:
            return .calibrating
        case .appleSplit:
            guard let overall = coverage.overall else { return .solid }
            if overall >= solidCoverage { return .solid }
            return overall >= buildingCoverage ? .building : .calibrating
        case .strapWornTime, .mixed:
            guard let overall = coverage.overall else {
                return coverage.hasStrapEstimate ? .building : .calibrating
            }
            if overall >= solidCoverage { return .solid }
            return overall >= buildingCoverage ? .building : .calibrating
        }
    }
}
