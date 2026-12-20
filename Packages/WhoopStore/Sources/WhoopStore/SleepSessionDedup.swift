import Foundation

public enum SleepSessionDedup {

    public static let minOverlapSeconds = 30 * 60

    public static let minOverlapFractionOfShorter = 0.5

    public static let nearAdjacentSeconds = 15 * 60

    public static let fragmentFractionOfLonger = 0.10

    static func overlapSeconds(_ a: CachedSleepSession, _ b: CachedSleepSession) -> Int {
        max(0, min(a.endTs, b.endTs) - max(a.effectiveStartTs, b.effectiveStartTs))
    }

    static func edgeGapSeconds(_ a: CachedSleepSession, _ b: CachedSleepSession) -> Int {
        max(0, max(a.effectiveStartTs, b.effectiveStartTs) - min(a.endTs, b.endTs))
    }

    public static func isDuplicate(_ a: CachedSleepSession, _ b: CachedSleepSession) -> Bool {
        let overlap = overlapSeconds(a, b)
        if overlap >= minOverlapSeconds { return true }
        let aDur = max(a.endTs - a.effectiveStartTs, 0)
        let bDur = max(b.endTs - b.effectiveStartTs, 0)
        let shorter = min(aDur, bDur)
        if overlap > 0, shorter > 0, Double(overlap) >= minOverlapFractionOfShorter * Double(shorter) {
            return true
        }

        let longer = max(aDur, bDur)
        let isFragment = shorter > 0 && Double(shorter) <= fragmentFractionOfLonger * Double(longer)
        return isFragment && (overlap > 0 || edgeGapSeconds(a, b) <= nearAdjacentSeconds)
    }

    static func rankKey(_ s: CachedSleepSession, freshStarts: Set<Int>) -> (Int, Int, Int, Int, Int) {
        (s.userEdited ? 1 : 0,
         freshStarts.contains(s.startTs) ? 1 : 0,
         s.endTs - s.effectiveStartTs,
         s.endTs,
         s.startTs)
    }

    public static func dedupe(_ sessions: [CachedSleepSession], freshStarts: Set<Int> = [])
        -> (kept: [CachedSleepSession], dropped: [CachedSleepSession]) {
        guard sessions.count > 1 else { return (sessions, []) }
        let ordered = sessions.sorted { rankKey($0, freshStarts: freshStarts) > rankKey($1, freshStarts: freshStarts) }
        var kept: [CachedSleepSession] = []
        var dropped: [CachedSleepSession] = []
        for s in ordered {
            if !s.userEdited, kept.contains(where: { isDuplicate($0, s) }) {
                dropped.append(s)
            } else {
                kept.append(s)
            }
        }
        return (kept.sorted { $0.startTs < $1.startTs },
                dropped.sorted { $0.startTs < $1.startTs })
    }

    public static func healWitness(for healId: String, computedId: String, keptStarts: Set<Int>) -> Set<Int> {
        healId == computedId ? keptStarts : []
    }

    public static let onsetKeyGridSeconds = 60

    public static func keyedStart(onsetUnixSeconds: Int, gridSeconds: Int = onsetKeyGridSeconds) -> Int {
        let g = max(1, gridSeconds)
        return ((onsetUnixSeconds + g / 2) / g) * g
    }

    public static func safeKeyedStart(onset: Int, mapped: CachedSleepSession) -> Int? {
        guard onset <= mapped.startTs else { return nil }
        let keyed = keyedStart(onsetUnixSeconds: onset)
        return keyed < mapped.endTs ? keyed : nil
    }

    public static func planBank(candidate: CachedSleepSession, existing: [CachedSleepSession])
        -> (bank: Bool, supersededStarts: [Int]) {
        let sameNight = existing.filter { isDuplicate(candidate, $0) }
        let candidateRank = rankKey(candidate, freshStarts: [])

        if sameNight.contains(where: { rankKey($0, freshStarts: []) >= candidateRank }) {
            return (bank: false, supersededStarts: [])
        }

        return (bank: true, supersededStarts: sameNight.filter { $0.startTs != candidate.startTs }.map(\.startTs))
    }
}
