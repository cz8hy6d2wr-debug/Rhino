import Foundation

public enum HealthWriteback {

    public enum HeartRateSampleEncoding: String, Codable, CaseIterable, Equatable, Sendable {
        case interval60Seconds
        case pointAtBucketMidpoint
    }

    public struct HeartRateBucket: Equatable, Sendable {
        public let startTs: Int
        public let bpm: Double
        public init(startTs: Int, bpm: Double) {
            self.startTs = startTs
            self.bpm = bpm
        }
    }

    public struct HeartRateSampleDescriptor: Equatable, Sendable {
        public let bucketTs: Int
        public let startTs: Int
        public let endTs: Int
        public let bpm: Double
        public init(bucketTs: Int, startTs: Int, endTs: Int, bpm: Double) {
            self.bucketTs = bucketTs
            self.startTs = startTs
            self.endTs = endTs
            self.bpm = bpm
        }
    }

    public static func heartRateSamples(buckets: [HeartRateBucket],
                                        encoding: HeartRateSampleEncoding,
                                        nowTs: Int) -> [HeartRateSampleDescriptor] {
        buckets.compactMap { bucket in
            guard bucket.bpm.isFinite, bucket.bpm > 0, bucket.startTs <= nowTs else { return nil }
            let start: Int
            let end: Int
            switch encoding {
            case .interval60Seconds:
                start = bucket.startTs
                end = max(start, min(bucket.startTs + 60, nowTs))
            case .pointAtBucketMidpoint:
                let point = min(bucket.startTs + 30, nowTs)
                start = point
                end = point
            }
            return HeartRateSampleDescriptor(bucketTs: bucket.startTs, startTs: start, endTs: end,
                                             bpm: bucket.bpm)
        }
    }

    public struct HeartRateExperimentWindow: Codable, Equatable, Sendable {
        public let startTs: Int
        public let endTs: Int
        public init(startTs: Int, endTs: Int) {
            self.startTs = startTs
            self.endTs = endTs
        }
    }

    public struct HeartRateMigrationChunk: Equatable, Sendable {
        public let window: HeartRateExperimentWindow
        public let completesMigration: Bool
        public init(window: HeartRateExperimentWindow, completesMigration: Bool) {
            self.window = window
            self.completesMigration = completesMigration
        }
    }

    public static func heartRateMigrationChunk(endTs: Int, floorTs: Int,
                                               chunkDays: Int = 14) -> HeartRateMigrationChunk? {
        guard endTs > floorTs, floorTs > 0, chunkDays > 0 else { return nil }
        let start = max(floorTs, endTs - chunkDays * 86_400)
        return .init(window: .init(startTs: start, endTs: endTs),
                     completesMigration: start <= floorTs)
    }

    public enum StageKind: String, Equatable {
        case awake, light, deep, rem, unspecified
    }

    public struct StageInterval: Equatable {
        public let start: Int
        public let end: Int
        public let kind: StageKind
        public init(start: Int, end: Int, kind: StageKind) {
            self.start = start; self.end = end; self.kind = kind
        }
    }

    public static func stageIntervals(stagesJSON: String?,
                                      sessionStart: Int,
                                      sessionEnd: Int) -> [StageInterval] {
        guard sessionEnd > sessionStart,
              let stagesJSON, let data = stagesJSON.data(using: .utf8),
              let segments = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]]
        else { return [] }
        var out: [StageInterval] = []
        for seg in segments {

            guard let rawStart = intValue(seg["start"]), let rawEnd = intValue(seg["end"]) else {
                return []
            }
            guard let stage = (seg["stage"] as? String)?.lowercased() else { continue }
            let kind: StageKind?
            switch stage {
            case "wake", "awake": kind = .awake
            case "light":         kind = .light
            case "deep":          kind = .deep
            case "rem":           kind = .rem
            default:              kind = nil
            }
            guard let kind else { continue }
            let start = max(rawStart, sessionStart)
            let end = min(rawEnd, sessionEnd)
            guard end > start else { continue }
            out.append(StageInterval(start: start, end: end, kind: kind))
        }
        return out.sorted { $0.start < $1.start }
    }

    private static func intValue(_ any: Any?) -> Int? {
        switch any {
        case let i as Int: return i
        case let d as Double: return Int(d)
        default: return nil
        }
    }

    public struct SleepFragment: Equatable {
        public let startTs: Int
        public let effectiveStartTs: Int
        public let endTs: Int
        public let stagesJSON: String?
        public init(startTs: Int, effectiveStartTs: Int, endTs: Int, stagesJSON: String?) {
            self.startTs = startTs; self.effectiveStartTs = effectiveStartTs
            self.endTs = endTs; self.stagesJSON = stagesJSON
        }
    }

    public struct MergedSleepEntry: Equatable {

        public let keyStartTs: Int

        public let spanStart: Int
        public let spanEnd: Int

        public let intervals: [StageInterval]

        public let timed: Bool

        public let allKeyStartTs: [Int]
        public init(keyStartTs: Int, spanStart: Int, spanEnd: Int,
                    intervals: [StageInterval], allKeyStartTs: [Int], timed: Bool = true) {
            self.keyStartTs = keyStartTs; self.spanStart = spanStart; self.spanEnd = spanEnd
            self.intervals = intervals; self.allKeyStartTs = allKeyStartTs; self.timed = timed
        }
    }

    public static func mergedSleepPlan(groups: [[SleepFragment]]) -> [MergedSleepEntry] {
        var out: [MergedSleepEntry] = []
        for group in groups where !group.isEmpty {
            let frags = group.sorted { $0.effectiveStartTs < $1.effectiveStartTs }
            var intervals: [StageInterval] = []
            var prevEnd: Int? = nil
            var spanStart: Int? = nil
            var timed = false
            for f in frags {
                guard f.endTs > f.effectiveStartTs else { continue }
                if spanStart == nil { spanStart = f.effectiveStartTs }
                if let p = prevEnd, f.effectiveStartTs > p {
                    intervals.append(StageInterval(start: p, end: f.effectiveStartTs, kind: .awake))
                }
                let stages = stageIntervals(stagesJSON: f.stagesJSON,
                                            sessionStart: f.effectiveStartTs, sessionEnd: f.endTs)
                if !stages.isEmpty { timed = true }
                intervals.append(contentsOf: stages)
                prevEnd = max(prevEnd ?? f.endTs, f.endTs)
            }
            guard let start = spanStart, let end = prevEnd, end > start else { continue }
            out.append(MergedSleepEntry(
                keyStartTs: frags.map(\.startTs).min() ?? 0,
                spanStart: start,
                spanEnd: end,
                intervals: intervals,
                allKeyStartTs: frags.map(\.startTs).sorted(),
                timed: timed))
        }
        return out
    }

    public static func appleHealthExternalUUID(kind: String, identity: String) -> String {
        "noop:\(kind):\(identity)"
    }

    public static func vitalsInstantByDay(_ entries: [MergedSleepEntry],
                                          dayOf: (Int) -> String) -> [String: Int] {
        var longest: [String: MergedSleepEntry] = [:]
        for entry in entries where entry.spanEnd > entry.spanStart {
            let day = dayOf(entry.spanEnd)
            if let current = longest[day],
               current.spanEnd - current.spanStart >= entry.spanEnd - entry.spanStart { continue }
            longest[day] = entry
        }
        return longest.mapValues { $0.spanStart + ($0.spanEnd - $0.spanStart) / 2 }
    }

    public static func appleHealthVitalKey(metricId: String, day: String) -> String {
        appleHealthExternalUUID(kind: metricId, identity: day)
    }

    public static let openNightMarginSeconds = 20 * 60

    public static let openNightMaxHoldSeconds = 2 * 3_600

    public static func nightIsStillOpen(endTs: Int, newestHeartRateTs: Int, now: Int) -> Bool {
        newestHeartRateTs - endTs < openNightMarginSeconds && now - endTs < openNightMaxHoldSeconds
    }

    public static let sleepReadLeadSeconds = 86_400

    public static func sleepEntriesOwned(_ plan: [MergedSleepEntry], fromTs: Int, toTs: Int)
        -> (write: [MergedSleepEntry], claimedKeys: [String]) {
        var write: [MergedSleepEntry] = []
        var claimed: [String] = []
        for entry in plan {
            claimed.append(contentsOf: entry.allKeyStartTs.map { appleHealthSleepKey(startTs: $0) })
            if entry.keyStartTs >= fromTs, entry.keyStartTs <= toTs { write.append(entry) }
        }
        return (write, claimed)
    }

    public static func appleHealthSleepKey(startTs: Int) -> String {
        appleHealthExternalUUID(kind: "sleep", identity: "\(startTs)")
    }

    public static let appleHealthWorkoutKeyPrefix = "noop:workout:"

    public static func appleHealthWorkoutKey(startTs: Int) -> String {
        appleHealthExternalUUID(kind: "workout", identity: "\(startTs)")
    }

    public static func appleHealthWorkoutChildSyncId(workoutKey: String, kind: String) -> String {
        workoutKey + ":" + kind
    }

    public struct TallySet: Equatable, Sendable {
        public let ts: Int
        public let end: Int?
        public let amount: Double
        public let seconds: Bool
        public init(ts: Int, end: Int? = nil, amount: Double, seconds: Bool) {
            self.ts = ts; self.end = end; self.amount = amount; self.seconds = seconds
        }

        var span: (start: Int, end: Int) {
            if let end, end > ts { return (ts, end) }
            let length = seconds ? max(1, Int(amount.rounded())) : max(60, Int((amount * 3).rounded()))
            return (ts - length, ts)
        }
    }

    public struct TallyBout: Equatable, Sendable {
        public let start: Int
        public let end: Int
        public let sets: Int

        public var key: String { HealthWriteback.tallyBoutKeyPrefix + "\(start)" }
    }

    public static let tallyBoutKeyPrefix = "noop:tally:"

    public static let tallyBoutGapSeconds = 20 * 60

    public static func tallyBouts(_ sets: [TallySet], workouts: [(start: Int, end: Int)] = []) -> [TallyBout] {
        let spans = sets.filter { $0.amount > 0 }.map(\.span).sorted { $0.start < $1.start }
        var bouts: [TallyBout] = []
        var current: (start: Int, end: Int, sets: Int)?
        for span in spans {
            if var open = current, span.start - open.end <= tallyBoutGapSeconds {
                open.end = max(open.end, span.end); open.sets += 1; current = open
            } else {
                if let open = current { bouts.append(TallyBout(start: open.start, end: open.end, sets: open.sets)) }
                current = (span.start, span.end, 1)
            }
        }
        if let open = current { bouts.append(TallyBout(start: open.start, end: open.end, sets: open.sets)) }
        return bouts.filter { bout in !workouts.contains { $0.start < bout.end && bout.start < $0.end } }
    }

    public static func isStaleKeylessWorkoutChild(syncId: String?, isOurs: Bool, startTs: Int, endTs: Int,
                                                  rewritten: Set<[Int]>) -> Bool {
        syncId == nil && isOurs && rewritten.contains([startTs, endTs])
    }

    public static func strandedSweepPending(swept: Set<String>, authorized: Set<String>) -> Set<String> {
        authorized.subtracting(swept)
    }

    public static func strandedSweepResult(swept: Set<String>, succeededThisRun: Set<String>) -> Set<String> {
        swept.union(succeededThisRun)
    }
}
