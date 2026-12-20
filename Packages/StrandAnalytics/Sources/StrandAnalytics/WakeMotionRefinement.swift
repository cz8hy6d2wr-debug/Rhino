import Foundation
import WhoopProtocol

public enum WakeMotionRefinement {

    public static let minWakeSegmentSeconds: Int = 5 * 60

    public static let sustainedWalkTicksPerMinute: Int = 10
    public static let sustainedWalkMinConsecutiveMinutes: Int = 2

    public static let singleMinuteWalkTicks: Int = 40

    public static let stablePostureVarianceG2: Double = 0.05

    public static let minStableMinuteFraction: Double = 0.80

    public static let burstPadMinutes: Int = 1

    public static let minGravitySamplesPerMinuteForVariance: Int = 2

    public static let minStepSamplesPerMinuteForDensity: Int = 1

    public static let minDenseMinuteCoverageFraction: Double = 0.80

    private static let locomotionActivityClasses: Set<Int> = [1 , 2 ]

    public static func refine(_ segments: [StageSegment], grav: [GravitySample], steps: [StepSample]) -> [StageSegment] {
        guard let windowStart = segments.first?.start, let windowEnd = segments.last?.end, windowEnd > windowStart else {
            return segments
        }
        guard isMotionDense(start: windowStart, end: windowEnd, grav: grav, steps: steps) else { return segments }

        let gravByMinute = bucketByMinute(grav) { $0.ts }
        let ticksByMinute = walkClassTicksPerMinute(steps)

        var out: [StageSegment] = []
        out.reserveCapacity(segments.count)
        for seg in segments {
            for piece in refineSegment(seg, gravByMinute: gravByMinute, ticksByMinute: ticksByMinute) {
                appendMerging(piece, into: &out)
            }
        }
        return out
    }

    public static func apply(_ segments: [StageSegment], grav: [GravitySample], steps: [StepSample],
                             enabled: Bool) -> [StageSegment] {
        enabled ? refine(segments, grav: grav, steps: steps) : segments
    }

    public static func refine(_ session: SleepSession, grav: [GravitySample], steps: [StepSample]) -> SleepSession {
        let newStages = refine(session.stages, grav: grav, steps: steps)
        guard newStages != session.stages else { return session }
        let newEfficiency = SleepStager.efficiency(start: session.start, end: session.end, stages: newStages)

        return SleepSession(start: session.start, end: session.end, efficiency: newEfficiency,
                            stages: newStages, restingHR: session.restingHR, avgHRV: session.avgHRV,
                            hrOnly: session.hrOnly)
    }

    public static func apply(_ session: SleepSession, grav: [GravitySample], steps: [StepSample],
                             enabled: Bool) -> SleepSession {
        enabled ? refine(session, grav: grav, steps: steps) : session
    }

    static func isMotionDense(start: Int, end: Int, grav: [GravitySample], steps: [StepSample]) -> Bool {
        let gravDensity = denseMinuteFraction(grav, from: start, to: end,
                                              minPerMinute: minGravitySamplesPerMinuteForVariance, ts: { $0.ts })
        let stepDensity = denseMinuteFraction(steps, from: start, to: end,
                                              minPerMinute: minStepSamplesPerMinuteForDensity, ts: { $0.ts })
        return gravDensity >= minDenseMinuteCoverageFraction && stepDensity >= minDenseMinuteCoverageFraction
    }

    static func denseMinuteFraction<T>(_ samples: [T], from start: Int, to end: Int, minPerMinute: Int,
                                       ts: (T) -> Int) -> Double {
        guard end > start else { return 0 }
        let firstMinute = start / 60
        let lastMinute = (end - 1) / 60
        guard lastMinute >= firstMinute else { return 0 }
        var counts: [Int: Int] = [:]
        for s in samples {
            let m = ts(s) / 60
            if m >= firstMinute && m <= lastMinute { counts[m, default: 0] += 1 }
        }
        let totalMinutes = lastMinute - firstMinute + 1
        var denseMinutes = 0
        for m in firstMinute...lastMinute where (counts[m] ?? 0) >= minPerMinute { denseMinutes += 1 }
        return Double(denseMinutes) / Double(totalMinutes)
    }

    static func refineSegment(_ seg: StageSegment, gravByMinute: [Int: [GravitySample]],
                              ticksByMinute: [Int: Int]) -> [StageSegment] {
        guard SleepStageVocabulary.isWake(seg.stage), seg.end - seg.start >= minWakeSegmentSeconds else { return [seg] }
        let mins = minutes(from: seg.start, to: seg.end)
        guard !mins.isEmpty else { return [seg] }

        guard !hasLocomotion(mins, ticksByMinute: ticksByMinute) else { return [seg] }

        guard let burstMinutes = stableBurstMinutes(mins, gravByMinute: gravByMinute) else { return [seg] }

        let firstMinute = mins[0], lastMinute = mins[mins.count - 1]
        var keepWake: Set<Int> = []
        for m in burstMinutes {
            let lo = max(firstMinute, m - burstPadMinutes)
            let hi = min(lastMinute, m + burstPadMinutes)
            if lo <= hi { for p in lo...hi { keepWake.insert(p) } }
        }

        var result: [StageSegment] = []
        for (idx, m) in mins.enumerated() {
            let stage = keepWake.contains(m) ? "wake" : "light"
            let minuteStart = idx == 0 ? seg.start : m * 60
            let minuteEnd = idx == mins.count - 1 ? seg.end : (m + 1) * 60
            appendMerging(StageSegment(start: minuteStart, end: minuteEnd, stage: stage), into: &result)
        }
        return result
    }

    static func hasLocomotion(_ mins: [Int], ticksByMinute: [Int: Int]) -> Bool {
        var consecutive = 0
        for m in mins {
            let ticks = ticksByMinute[m] ?? 0
            if ticks >= singleMinuteWalkTicks { return true }
            if ticks >= sustainedWalkTicksPerMinute {
                consecutive += 1
                if consecutive >= sustainedWalkMinConsecutiveMinutes { return true }
            } else {
                consecutive = 0
            }
        }
        return false
    }

    static func stableBurstMinutes(_ mins: [Int], gravByMinute: [Int: [GravitySample]]) -> Set<Int>? {
        var burstMinutes: Set<Int> = []
        var stableCount = 0
        for m in mins {
            if let variance = postureVariance(gravByMinute[m] ?? []), variance < stablePostureVarianceG2 {
                stableCount += 1
            } else {
                burstMinutes.insert(m)
            }
        }
        guard Double(stableCount) / Double(mins.count) >= minStableMinuteFraction else { return nil }
        return burstMinutes
    }

    static func postureVariance(_ samples: [GravitySample]) -> Double? {
        guard samples.count >= minGravitySamplesPerMinuteForVariance else { return nil }
        let n = Double(samples.count)
        var sx = 0.0, sy = 0.0, sz = 0.0
        for s in samples { sx += s.x; sy += s.y; sz += s.z }
        let mx = sx / n, my = sy / n, mz = sz / n
        var sumSq = 0.0
        for s in samples {
            let dx = s.x - mx, dy = s.y - my, dz = s.z - mz
            sumSq += dx * dx + dy * dy + dz * dz
        }
        return sumSq / n
    }

    static func walkClassTicksPerMinute(_ steps: [StepSample]) -> [Int: Int] {
        let sorted = steps.sorted { $0.ts < $1.ts }
        guard sorted.count >= 2 else { return [:] }
        var out: [Int: Int] = [:]
        for i in 1..<sorted.count {
            let cur = sorted[i]
            guard let cls = cur.activityClass, locomotionActivityClasses.contains(cls) else { continue }
            let delta = (cur.counter - sorted[i - 1].counter) & 0xFFFF
            out[cur.ts / 60, default: 0] += delta
        }
        return out
    }

    static func minutes(from start: Int, to end: Int) -> [Int] {
        guard end > start else { return [] }
        let first = start / 60
        let last = (end - 1) / 60
        guard last >= first else { return [] }
        return Array(first...last)
    }

    static func bucketByMinute<T>(_ samples: [T], ts: (T) -> Int) -> [Int: [T]] {
        var out: [Int: [T]] = [:]
        for s in samples { out[ts(s) / 60, default: []].append(s) }
        return out
    }

    static func appendMerging(_ piece: StageSegment, into out: inout [StageSegment]) {
        if let lastIdx = out.indices.last, out[lastIdx].stage == piece.stage, out[lastIdx].end == piece.start {
            out[lastIdx].end = piece.end
        } else {
            out.append(piece)
        }
    }
}
