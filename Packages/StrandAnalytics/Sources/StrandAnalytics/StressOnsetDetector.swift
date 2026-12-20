import Foundation

public enum StressOnsetDetector {

    public static let baselineEmaAlpha: Double = 0.98

    public static let dropRatio: Double = 0.6

    public static let restingHRLow: Double = 55.0
    public static let restingHRHigh: Double = 100.0

    public static let fastWindowBeats: Int = 60

    public static let minBeats: Int = HRVAnalyzer.minBeats

    public static let minSecondsBetweenFires: Int = 900

    public static let sustainSeconds: Int = 60

    public static let motionGateG: Double = SedentaryDetector.defaultMoveThresholdG

    public struct Config: Equatable, Sendable {

        public var enabled: Bool

        public var autoNudge: Bool

        public var quietHoursEnabled: Bool

        public var quietStartMinutes: Int
        public var quietEndMinutes: Int

        public var buzzLoops: Int

        public init(enabled: Bool = false,
                    autoNudge: Bool = false,
                    quietHoursEnabled: Bool = false,
                    quietStartMinutes: Int = SedentaryDetector.defaultQuietStartMin,
                    quietEndMinutes: Int = SedentaryDetector.defaultQuietEndMin,
                    buzzLoops: Int = 1) {
            self.enabled = enabled
            self.autoNudge = autoNudge
            self.quietHoursEnabled = quietHoursEnabled
            self.quietStartMinutes = quietStartMinutes
            self.quietEndMinutes = quietEndMinutes
            self.buzzLoops = buzzLoops
        }
    }

    public struct State: Equatable, Sendable {

        public var baselineRMSSD: Double

        public var wasBelow: Bool

        public var lastFireAt: Int

        public var pendingEdgeAt: Int

        public init(baselineRMSSD: Double = 0, wasBelow: Bool = false, lastFireAt: Int = 0,
                    pendingEdgeAt: Int = 0) {
            self.baselineRMSSD = baselineRMSSD
            self.wasBelow = wasBelow
            self.lastFireAt = lastFireAt
            self.pendingEdgeAt = pendingEdgeAt
        }

        public static let initial = State()
    }

    public enum Reason: String, Equatable, Sendable {

        case onset

        case disabled

        case insufficientData

        case noDip

        case notAnEdge

        case awaitingSustain

        case exerciseGated

        case suppressed
    }

    public struct Decision: Equatable, Sendable {

        public let shouldNudge: Bool

        public let reason: Reason

        public let buzzLoops: Int

        public let fastRMSSD: Double?

        public let baselineRMSSD: Double?

        public let nextState: State

        public init(shouldNudge: Bool, reason: Reason, buzzLoops: Int,
                    fastRMSSD: Double?, baselineRMSSD: Double?, nextState: State) {
            self.shouldNudge = shouldNudge; self.reason = reason; self.buzzLoops = buzzLoops
            self.fastRMSSD = fastRMSSD; self.baselineRMSSD = baselineRMSSD; self.nextState = nextState
        }
    }

    public static func evaluate(rrBuffer: [Int],
                                currentHR: Double?,
                                recentMotionG: Double?,
                                sessionActive: Bool,
                                state: State,
                                config: Config,
                                nowSec: Int,
                                tzOffsetSec: Int) -> Decision {

        if !config.enabled || !config.autoNudge {
            return Decision(shouldNudge: false, reason: .disabled, buzzLoops: config.buzzLoops,
                            fastRMSSD: nil, baselineRMSSD: state.baselineRMSSD > 0 ? state.baselineRMSSD : nil,
                            nextState: state)
        }

        let cleanAll = HRVAnalyzer.cleanRR(rrBuffer.map { Double($0) })
        let fastWindow = cleanAll.count > fastWindowBeats
            ? Array(cleanAll.suffix(fastWindowBeats))
            : cleanAll
        guard fastWindow.count >= minBeats, let fast = HRVAnalyzer.rmssdRaw(fastWindow), fast > 0 else {

            return Decision(shouldNudge: false, reason: .insufficientData, buzzLoops: config.buzzLoops,
                            fastRMSSD: nil, baselineRMSSD: state.baselineRMSSD > 0 ? state.baselineRMSSD : nil,
                            nextState: state)
        }

        var next = state
        next.baselineRMSSD = state.baselineRMSSD == 0
            ? fast
            : state.baselineRMSSD * baselineEmaAlpha + fast * (1.0 - baselineEmaAlpha)
        let baseline = next.baselineRMSSD

        let threshold = baseline * dropRatio
        let isBelow = fast < threshold

        let isEdge = isBelow && !state.wasBelow
        next.wasBelow = isBelow

        if isEdge { next.pendingEdgeAt = nowSec }
        if !isBelow { next.pendingEdgeAt = 0 }

        func decide(_ nudge: Bool, _ reason: Reason) -> Decision {
            Decision(shouldNudge: nudge, reason: reason, buzzLoops: config.buzzLoops,
                     fastRMSSD: fast, baselineRMSSD: baseline, nextState: next)
        }

        if !isBelow { return decide(false, .noDip) }

        guard next.pendingEdgeAt != 0 else { return decide(false, .notAnEdge) }
        if nowSec - next.pendingEdgeAt < sustainSeconds { return decide(false, .awaitingSustain) }
        next.pendingEdgeAt = 0

        let hrInBand: Bool = {
            guard let hr = currentHR else { return false }
            return hr >= restingHRLow && hr <= restingHRHigh
        }()
        let moving: Bool = {
            guard let m = recentMotionG else { return false }
            return m >= motionGateG
        }()
        if !hrInBand || moving { return decide(false, .exerciseGated) }

        if sessionActive { return decide(false, .suppressed) }
        if state.lastFireAt != 0 && (nowSec - state.lastFireAt) < minSecondsBetweenFires {
            return decide(false, .suppressed)
        }
        if config.quietHoursEnabled {
            let mod = SedentaryDetector.localMinuteOfDay(nowSec, tzOffsetSec: tzOffsetSec)
            if SedentaryDetector.windowContains(mod, startMin: config.quietStartMinutes,
                                                endMin: config.quietEndMinutes) {
                return decide(false, .suppressed)
            }
        }

        next.lastFireAt = nowSec
        return decide(true, .onset)
    }
}
