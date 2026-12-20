import Foundation
import WhoopProtocol

public struct InactivityPeriod: Equatable, Sendable {
    public let start: Int
    public let end: Int
    public let durationS: Double
    public init(start: Int, end: Int, durationS: Double) {
        self.start = start; self.end = end; self.durationS = durationS
    }
}

public struct SedentaryState: Equatable, Sendable {

    public var lastProcessedGravityTs: Int

    public var lastBuzzAt: Int

    public var lastBuzzedBoutStart: Int

    public var lastBuzzedBoutEnd: Int

    public init(lastProcessedGravityTs: Int = 0, lastBuzzAt: Int = 0,
                lastBuzzedBoutStart: Int = 0, lastBuzzedBoutEnd: Int = 0) {
        self.lastProcessedGravityTs = lastProcessedGravityTs
        self.lastBuzzAt = lastBuzzAt
        self.lastBuzzedBoutStart = lastBuzzedBoutStart
        self.lastBuzzedBoutEnd = lastBuzzedBoutEnd
    }

    public static let initial = SedentaryState()
}

public struct SedentaryDecision: Equatable, Sendable {

    public let shouldBuzz: Bool

    public let buzzLoops: Int

    public let bout: InactivityPeriod?

    public let nextState: SedentaryState

    public init(shouldBuzz: Bool, buzzLoops: Int, bout: InactivityPeriod?, nextState: SedentaryState) {
        self.shouldBuzz = shouldBuzz; self.buzzLoops = buzzLoops
        self.bout = bout; self.nextState = nextState
    }
}

public struct SedentaryConfig: Equatable, Sendable {

    public var enabled: Bool

    public var notificationsMasterOn: Bool

    public var moveThresholdG: Double

    public var thresholdMinutes: Int

    public var smoothWindowSeconds: Double

    public var reNudgeMinutes: Int

    public var buzzLoops: Int

    public var activeHoursEnabled: Bool

    public var activeStartMinutes: Int

    public var activeEndMinutes: Int

    public var quietHoursEnabled: Bool

    public var quietStartMinutes: Int

    public var quietEndMinutes: Int

    public var onlyWhenWorn: Bool

    public init(enabled: Bool = false,
                notificationsMasterOn: Bool = false,
                moveThresholdG: Double = SedentaryDetector.defaultMoveThresholdG,
                thresholdMinutes: Int = SedentaryDetector.defaultThresholdMinutes,
                smoothWindowSeconds: Double = SedentaryDetector.defaultSmoothWindowS,
                reNudgeMinutes: Int = SedentaryDetector.defaultReNudgeMinutes,
                buzzLoops: Int = SedentaryDetector.defaultBuzzLoops,
                activeHoursEnabled: Bool = true,
                activeStartMinutes: Int = SedentaryDetector.defaultActiveStartMin,
                activeEndMinutes: Int = SedentaryDetector.defaultActiveEndMin,
                quietHoursEnabled: Bool = false,
                quietStartMinutes: Int = SedentaryDetector.defaultQuietStartMin,
                quietEndMinutes: Int = SedentaryDetector.defaultQuietEndMin,
                onlyWhenWorn: Bool = true) {
        self.enabled = enabled
        self.notificationsMasterOn = notificationsMasterOn
        self.moveThresholdG = moveThresholdG
        self.thresholdMinutes = thresholdMinutes
        self.smoothWindowSeconds = smoothWindowSeconds
        self.reNudgeMinutes = reNudgeMinutes
        self.buzzLoops = buzzLoops
        self.activeHoursEnabled = activeHoursEnabled
        self.activeStartMinutes = activeStartMinutes
        self.activeEndMinutes = activeEndMinutes
        self.quietHoursEnabled = quietHoursEnabled
        self.quietStartMinutes = quietStartMinutes
        self.quietEndMinutes = quietEndMinutes
        self.onlyWhenWorn = onlyWhenWorn
    }
}

public enum SedentaryDetector {

    public static let defaultMoveThresholdG: Double = 0.15

    public static let defaultSmoothWindowS: Double = 240.0

    public static let maxGapS: Int = 20 * 60

    public static let defaultThresholdMinutes: Int = 45

    public static let defaultMinMinutes: Int = 15

    public static let defaultReNudgeMinutes: Int = 30
    public static let defaultBuzzLoops: Int = 2
    public static let defaultActiveStartMin: Int = 9 * 60
    public static let defaultActiveEndMin: Int = 17 * 60
    public static let defaultQuietStartMin: Int = 22 * 60
    public static let defaultQuietEndMin: Int = 7 * 60

    public static func detectSedentaryBouts(_ gravity: [GravitySample],
                                            moveThresholdG: Double = defaultMoveThresholdG,
                                            minMinutes: Int = defaultMinMinutes,
                                            smoothWindowSeconds: Double = defaultSmoothWindowS) -> [InactivityPeriod] {
        let rows = gravity.sorted { $0.ts < $1.ts }
        if rows.count < 2 { return [] }
        let motion = WorkoutDetector.activitySeries(rows)
        let smoothed = WorkoutDetector.smoothedIntensity(motion, windowS: smoothWindowSeconds)
        let ts = motion.map { $0.ts }
        let n = ts.count
        let minS = minMinutes * 60

        var out: [InactivityPeriod] = []
        var runStart = -1
        func closeRun(_ endIdx: Int) {
            if runStart >= 0 && runStart <= endIdx {
                let s = ts[runStart]
                let e = ts[endIdx]
                if e - s >= minS { out.append(InactivityPeriod(start: s, end: e, durationS: Double(e - s))) }
            }
            runStart = -1
        }
        for i in 0..<n {
            if i > 0 && ts[i] - ts[i - 1] > maxGapS { closeRun(i - 1) }
            if smoothed[i] > moveThresholdG {
                closeRun(i - 1)
            } else if runStart < 0 {
                runStart = i
            }
        }
        closeRun(n - 1)
        return out
    }

    public static func localMinuteOfDay(_ epochSec: Int, tzOffsetSec: Int) -> Int {
        let mod = ((epochSec + tzOffsetSec) % 86_400 + 86_400) % 86_400
        return mod / 60
    }

    public static func windowContains(_ minuteOfDay: Int, startMin: Int, endMin: Int) -> Bool {
        if startMin <= endMin { return minuteOfDay >= startMin && minuteOfDay < endMin }
        return minuteOfDay >= startMin || minuteOfDay < endMin
    }

    public static func mayBuzz(_ config: SedentaryConfig, worn: Bool, boutEndEpochSec: Int, tzOffsetSec: Int) -> Bool {
        if !config.enabled { return false }
        if !config.notificationsMasterOn { return false }
        if config.quietHoursEnabled {
            let mod = localMinuteOfDay(boutEndEpochSec, tzOffsetSec: tzOffsetSec)
            if windowContains(mod, startMin: config.quietStartMinutes, endMin: config.quietEndMinutes) { return false }
        }
        if config.onlyWhenWorn && !worn { return false }
        if config.activeHoursEnabled {
            let mod = localMinuteOfDay(boutEndEpochSec, tzOffsetSec: tzOffsetSec)
            if !windowContains(mod, startMin: config.activeStartMinutes, endMin: config.activeEndMinutes) { return false }
        }
        return true
    }

    public static func evaluate(_ gravity: [GravitySample],
                                state: SedentaryState,
                                config: SedentaryConfig,
                                worn: Bool,
                                nowSec: Int,
                                tzOffsetSec: Int) -> SedentaryDecision {
        func noBuzz(_ next: SedentaryState, _ bout: InactivityPeriod? = nil) -> SedentaryDecision {
            SedentaryDecision(shouldBuzz: false, buzzLoops: config.buzzLoops, bout: bout, nextState: next)
        }

        if !config.enabled { return noBuzz(state) }

        let newestGravityTs = gravity.map { $0.ts }.max()
        guard let newest = newestGravityTs else { return noBuzz(state) }

        if newest <= state.lastProcessedGravityTs { return noBuzz(state) }
        var next = state
        next.lastProcessedGravityTs = newest

        let bouts = detectSedentaryBouts(gravity, moveThresholdG: config.moveThresholdG,
                                         minMinutes: config.thresholdMinutes,
                                         smoothWindowSeconds: config.smoothWindowSeconds)
        guard let bout = bouts.max(by: { $0.end < $1.end }) else { return noBuzz(next) }

        if newest - bout.end > maxGapS { return noBuzz(next, bout) }
        if !mayBuzz(config, worn: worn, boutEndEpochSec: bout.end, tzOffsetSec: tzOffsetSec) { return noBuzz(next, bout) }

        let reNudgeS = config.reNudgeMinutes * 60

        let continues = bout.start <= state.lastBuzzedBoutEnd
        let shouldBuzz = state.lastBuzzAt == 0 || !continues || (nowSec - state.lastBuzzAt >= reNudgeS)
        if !shouldBuzz { return noBuzz(next, bout) }

        next.lastBuzzAt = nowSec
        next.lastBuzzedBoutStart = bout.start
        next.lastBuzzedBoutEnd = bout.end
        return SedentaryDecision(shouldBuzz: true, buzzLoops: config.buzzLoops, bout: bout, nextState: next)
    }
}
