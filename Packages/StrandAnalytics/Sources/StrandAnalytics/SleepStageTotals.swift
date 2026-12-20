import Foundation

public enum SleepStageTotals {

    public struct Minutes: Equatable {
        public var awake: Double, light: Double, deep: Double, rem: Double
        public var asleep: Double { light + deep + rem }
        public var inBed: Double { asleep + awake }
        public init(awake: Double = 0, light: Double = 0, deep: Double = 0, rem: Double = 0) {
            self.awake = awake; self.light = light; self.deep = deep; self.rem = rem
        }
    }

    public static func minutes(fromStagesJSON json: String?) -> Minutes? {
        guard let json, let data = json.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) else { return nil }
        if let arr = obj as? [[String: Any]] {
            var m = Minutes()
            for seg in arr {
                guard let s = (seg["start"] as? NSNumber)?.intValue,
                      let e = (seg["end"] as? NSNumber)?.intValue, e > s,
                      let name = seg["stage"] as? String else { continue }
                let mins = Double(e - s) / 60.0
                switch name {
                case "wake", "awake": m.awake += mins
                case "light": m.light += mins
                case "deep": m.deep += mins
                case "rem": m.rem += mins
                default: continue
                }
            }
            return m.inBed > 0 ? m : nil
        }
        if let dict = obj as? [String: Any] {
            func v(_ k: String) -> Double { (dict[k] as? NSNumber)?.doubleValue ?? 0 }
            let m = Minutes(awake: v("awake"), light: v("light"), deep: v("deep"), rem: v("rem"))
            return m.inBed > 0 ? m : nil
        }
        return nil
    }

    public static func clampStagesToOnset(_ stagesJSON: String?, onsetSec: Int) -> String? {
        guard let stagesJSON, let data = stagesJSON.data(using: .utf8),
              let arr = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]] else {
            return stagesJSON
        }
        var out: [[String: Any]] = []
        for seg in arr {

            guard let rawS = (seg["start"] as? NSNumber)?.intValue,
                  let e = (seg["end"] as? NSNumber)?.intValue else { return stagesJSON }
            let name = seg["stage"] as? String ?? ""
            let s = max(rawS, onsetSec)
            guard e > s else { continue }
            out.append(["start": s, "end": e, "stage": name])
        }
        guard let outData = try? JSONSerialization.data(withJSONObject: out),
              let str = String(data: outData, encoding: .utf8) else { return stagesJSON }
        return str
    }

    public struct DailySleep: Equatable {
        public let totalSleepMin: Double, efficiency: Double
        public let deepMin: Double, remMin: Double, lightMin: Double
    }

    public static func dailyAggregate(_ stagesJSONs: [String?]) -> DailySleep? {
        dailyAggregate(stagesJSONs, interFragmentAwakeSeconds: 0)
    }

    public static func dailyAggregate(_ stagesJSONs: [String?],
                                      interFragmentAwakeSeconds: Double) -> DailySleep? {
        var total = Minutes()
        var any = false
        for j in stagesJSONs {
            if let m = minutes(fromStagesJSON: j) {
                total.awake += m.awake; total.light += m.light
                total.deep += m.deep; total.rem += m.rem
                any = true
            }
        }
        if interFragmentAwakeSeconds > 0 { total.awake += interFragmentAwakeSeconds / 60.0 }
        guard any, total.inBed > 0 else { return nil }
        return DailySleep(totalSleepMin: total.asleep, efficiency: total.asleep / total.inBed,
                          deepMin: total.deep, remMin: total.rem, lightMin: total.light)
    }

    public static func interFragmentAwakeSeconds(_ spans: [(start: Int, end: Int)]) -> Double {
        guard spans.count > 1 else { return 0 }
        let sorted = spans.sorted { $0.start < $1.start }
        var gap = 0
        for i in 1..<sorted.count {
            let g = sorted[i].start - sorted[i - 1].end
            if g > 0 { gap += g }
        }
        return Double(gap)
    }

    public static var overnightStartHour: Int { SleepSchedule.current.sleepWindow.startHour }

    public static var overnightEndHour: Int { SleepSchedule.current.sleepWindow.endHour }

    public static let secondsPerDay = 86_400

    public static let alignmentBonusMin: Double = 90.0

    public static let alignmentFullWindowSec = 2 * 3_600

    public static let alignmentZeroSec = 5 * 3_600

    public static let gapBridgeMaxMin = 60

    public static let nightTailBridgeMaxMin = 90

    public struct NightBlock: Codable {
        public let start: Int, end: Int
        public init(start: Int, end: Int) { self.start = start; self.end = end }
        public var durationS: Int { end - start }
        public var midpointSec: Int { start + (end - start) / 2 }
    }

    public enum MainNightReason: String, Equatable {

        case onlyBlock

        case longest

        case longestNearUsual

        case alignedToUsual
    }

    static let meaningfulBonusEpsilon: Double = 1e-9

    public struct MainNightSelection: Equatable {
        public let index: Int
        public let reason: MainNightReason

        public let asleepSeconds: Int
        public init(index: Int, reason: MainNightReason, asleepSeconds: Int) {
            self.index = index; self.reason = reason; self.asleepSeconds = asleepSeconds
        }

        public var asleepMinutes: Double { Double(asleepSeconds) / 60.0 }
    }

    public static func isOvernightOnset(_ ts: Int, offsetSec: Int) -> Bool {
        let local = ts + offsetSec
        let secOfDay = ((local % secondsPerDay) + secondsPerDay) % secondsPerDay
        let hour = secOfDay / 3_600

        return SleepStager.hourInBand(hour, start: overnightStartHour, end: overnightEndHour)
    }

    static func localSecOfDay(_ ts: Int, offsetSec: Int) -> Int {
        let local = ts + offsetSec
        return ((local % secondsPerDay) + secondsPerDay) % secondsPerDay
    }

    static func circularDistanceSec(_ a: Int, _ b: Int) -> Int {
        let raw = abs(a - b) % secondsPerDay
        return min(raw, secondsPerDay - raw)
    }

    static var coldStartAnchorSec: Int {
        let startSec = overnightStartHour * 3_600
        let span = ((overnightEndHour - overnightStartHour) * 3_600 + secondsPerDay) % secondsPerDay
        return (startSec + span / 2) % secondsPerDay
    }

    static func alignmentBonusMinutes(blockMidSec: Int, targetMidSec: Int) -> Double {
        let d = circularDistanceSec(blockMidSec, targetMidSec)
        if d <= alignmentFullWindowSec { return alignmentBonusMin }
        if d >= alignmentZeroSec { return 0 }
        let frac = Double(alignmentZeroSec - d) / Double(alignmentZeroSec - alignmentFullWindowSec)
        return alignmentBonusMin * frac
    }

    static func targetMidsleepSec(_ habitualMidsleepSec: Int?) -> Int {
        habitualMidsleepSec ?? coldStartAnchorSec
    }

    public static func bridgeAdjacent(_ blocks: [NightBlock]) -> [NightBlock] {
        guard blocks.count > 1 else { return blocks }
        let sorted = blocks.sorted { $0.start < $1.start }
        let bridgeS = gapBridgeMaxMin * 60
        var out: [NightBlock] = [sorted[0]]
        for b in sorted.dropFirst() {
            let last = out[out.count - 1]
            let gap = b.start - last.end
            if gap >= 0 && gap < bridgeS {
                out[out.count - 1] = NightBlock(start: last.start, end: max(last.end, b.end))
            } else {
                out.append(b)
            }
        }
        return out
    }

    public struct BridgedNightGroup: Equatable {
        public let indices: [Int]
        public let gaps: [GapSpan]

        public struct GapSpan: Equatable {
            public let start: Int, end: Int
            public init(start: Int, end: Int) { self.start = start; self.end = end }
        }
        public init(indices: [Int], gaps: [GapSpan]) { self.indices = indices; self.gaps = gaps }
    }

    public static func bridgedNightGroups(_ blocks: [NightBlock], offsetSec: Int) -> [BridgedNightGroup] {
        guard !blocks.isEmpty else { return [] }

        let order = blocks.indices.sorted { blocks[$0].start < blocks[$1].start }
        let bridgeS = gapBridgeMaxMin * 60
        let nightTailBridgeS = nightTailBridgeMaxMin * 60

        var bridged: [NightBlock] = []
        var groups: [[Int]] = []
        var gaps: [[BridgedNightGroup.GapSpan]] = []
        for idx in order {
            let b = blocks[idx]
            if let last = bridged.last {
                let gap = b.start - last.end

                let bridges = gap >= 0
                    && (gap < bridgeS
                        || (gap < nightTailBridgeS && isOvernightOnset(b.start, offsetSec: offsetSec)))
                if bridges {
                    if gap > 0 {
                        gaps[gaps.count - 1].append(.init(start: last.end, end: b.start))
                    }
                    bridged[bridged.count - 1] = NightBlock(start: last.start, end: max(last.end, b.end))
                    groups[groups.count - 1].append(idx)
                    continue
                }
            }
            bridged.append(b)
            groups.append([idx])
            gaps.append([])
        }
        return zip(groups, gaps).map { BridgedNightGroup(indices: $0.sorted(), gaps: $1) }
    }

    public static func mainNightGroupIndices(_ blocks: [NightBlock], offsetSec: Int,
                                             habitualMidsleepSec: Int? = nil) -> [Int]? {
        guard !blocks.isEmpty else { return nil }
        let all = bridgedNightGroups(blocks, offsetSec: offsetSec)

        let bridgedSpans = all.map { g -> NightBlock in
            NightBlock(start: g.indices.map { blocks[$0].start }.min() ?? 0,
                       end: g.indices.map { blocks[$0].end }.max() ?? 0)
        }
        guard let winner = mainNightIndex(bridgedSpans, offsetSec: offsetSec,
                                          habitualMidsleepSec: habitualMidsleepSec) else { return nil }
        return all[winner].indices
    }

    public static func mainNightIndex(_ blocks: [NightBlock], offsetSec: Int,
                                      habitualMidsleepSec: Int? = nil) -> Int? {
        guard !blocks.isEmpty else { return nil }
        let target = targetMidsleepSec(habitualMidsleepSec)
        func score(_ b: NightBlock) -> Double {
            let asleepMin = Double(b.durationS) / 60.0
            let midSec = localSecOfDay(b.midpointSec, offsetSec: offsetSec)
            return asleepMin + alignmentBonusMinutes(blockMidSec: midSec, targetMidSec: target)
        }
        var bestIdx = 0
        for i in 1..<blocks.count {
            let cand = blocks[i], best = blocks[bestIdx]
            let cs = score(cand), bs = score(best)
            let candWins: Bool
            if cs != bs {
                candWins = cs > bs
            } else {
                candWins = cand.start < best.start
            }
            if candWins { bestIdx = i }
        }
        return bestIdx
    }

    public static func mainNightSelection(_ blocks: [NightBlock], offsetSec: Int,
                                          habitualMidsleepSec: Int? = nil) -> MainNightSelection? {
        guard let idx = mainNightIndex(blocks, offsetSec: offsetSec,
                                       habitualMidsleepSec: habitualMidsleepSec) else { return nil }
        let chosen = blocks[idx]
        let reason = mainNightReason(
            chosenAsleepSec: chosen.durationS, chosenOnset: chosen.start,
            chosenMidLocalSec: localSecOfDay(chosen.midpointSec, offsetSec: offsetSec),
            blockCount: blocks.count,

            longestAsleepSec: blocks.map(\.durationS).max() ?? chosen.durationS,
            longestOnset: durationOnlyWinnerOnset(asleepSecs: blocks.map(\.durationS),
                                                  onsets: blocks.map(\.start)),
            chosenIsDurationWinnerOnset: chosen.start,
            habitualMidsleepSec: habitualMidsleepSec)
        return MainNightSelection(index: idx, reason: reason, asleepSeconds: chosen.durationS)
    }

    static func durationOnlyWinnerOnset(asleepSecs: [Int], onsets: [Int]) -> Int {
        guard !asleepSecs.isEmpty else { return 0 }
        var bestIdx = 0
        for i in 1..<asleepSecs.count {
            let candDur = asleepSecs[i], bestDur = asleepSecs[bestIdx]
            let candWins: Bool
            if candDur != bestDur {
                candWins = candDur > bestDur
            } else {
                candWins = onsets[i] < onsets[bestIdx]
            }
            if candWins { bestIdx = i }
        }
        return onsets[bestIdx]
    }

    static func mainNightReason(chosenAsleepSec: Int, chosenOnset: Int, chosenMidLocalSec: Int,
                                blockCount: Int, longestAsleepSec: Int, longestOnset: Int,
                                chosenIsDurationWinnerOnset: Int, habitualMidsleepSec: Int?) -> MainNightReason {
        if blockCount <= 1 { return .onlyBlock }
        let chosenIsLongest = (chosenAsleepSec == longestAsleepSec)
            && (chosenIsDurationWinnerOnset == longestOnset)
        if !chosenIsLongest {

            return .alignedToUsual
        }

        if let habitual = habitualMidsleepSec {
            let bonus = alignmentBonusMinutes(blockMidSec: chosenMidLocalSec, targetMidSec: habitual)
            if bonus > meaningfulBonusEpsilon { return .longestNearUsual }
        }
        return .longest
    }

    public static func dailyAggregateHonoringEdits(
        detected: [(startTs: Int, stagesJSON: String?)],
        edited: [Int: String?],
        manual: [(startTs: Int, stagesJSON: String?)] = [],

        onsetByStart: [Int: Int]? = nil,
        offsetSec: Int = 0,

        habitualMidsleepSec: Int? = nil
    ) -> (sleep: DailySleep, editApplied: Bool)? {

        var applied = false

        var blocks: [(startTs: Int, stagesJSON: String?)] = detected.map { d in
            if let stages = edited[d.startTs] ?? nil {
                applied = true
                return (startTs: d.startTs, stagesJSON: stages)
            }
            return (startTs: d.startTs, stagesJSON: d.stagesJSON)
        }

        let detectedStarts = Set(detected.map(\.startTs))
        for m in manual where !detectedStarts.contains(m.startTs) {
            if let stages = m.stagesJSON {
                blocks.append((startTs: m.startTs, stagesJSON: stages))
                applied = true
            }
        }

        if let onsetByStart {

            let group = mainNightGroupIndicesByStages(blocks, onsetByStart: onsetByStart, offsetSec: offsetSec,
                                                      habitualMidsleepSec: habitualMidsleepSec)

            if let group {

                let clampedStages: [String?] = group.map { i in
                    if let onset = onsetByStart[blocks[i].startTs] {
                        return clampStagesToOnset(blocks[i].stagesJSON, onsetSec: onset)
                    }
                    return blocks[i].stagesJSON
                }
                let spans: [(start: Int, end: Int)] = group.enumerated().map { (gi, i) in
                    let onset = onsetByStart[blocks[i].startTs] ?? blocks[i].startTs
                    let inBedSec = Int((minutes(fromStagesJSON: clampedStages[gi])?.inBed ?? 0) * 60.0)
                    return (start: onset, end: onset + inBedSec)
                }
                let gapAwakeS = interFragmentAwakeSeconds(spans)
                if let agg = dailyAggregate(clampedStages, interFragmentAwakeSeconds: gapAwakeS) {
                    return (agg, applied)
                }
            }
            return nil
        }
        guard let agg = dailyAggregate(blocks.map(\.stagesJSON)) else { return nil }
        return (agg, applied)
    }

    static func mainNightGroupIndicesByStages(_ blocks: [(startTs: Int, stagesJSON: String?)],
                                              onsetByStart: [Int: Int], offsetSec: Int,
                                              habitualMidsleepSec: Int? = nil) -> [Int]? {
        guard !blocks.isEmpty else { return nil }
        func onset(_ b: (startTs: Int, stagesJSON: String?)) -> Int { onsetByStart[b.startTs] ?? b.startTs }
        func effEnd(_ b: (startTs: Int, stagesJSON: String?)) -> Int {
            onset(b) + Int((minutes(fromStagesJSON: b.stagesJSON)?.inBed ?? 0) * 60.0)
        }

        let order = blocks.indices.sorted { onset(blocks[$0]) < onset(blocks[$1]) }
        let bridgeS = gapBridgeMaxMin * 60
        let nightTailBridgeS = nightTailBridgeMaxMin * 60

        var groups: [[Int]] = []
        var groupEnd: [Int] = []
        for idx in order {
            let b = blocks[idx]
            if let last = groupEnd.last {
                let gap = onset(b) - last

                let bridges = gap >= 0
                    && (gap < bridgeS
                        || (gap < nightTailBridgeS && isOvernightOnset(onset(b), offsetSec: offsetSec)))
                if bridges {
                    groups[groups.count - 1].append(idx)
                    groupEnd[groupEnd.count - 1] = max(last, effEnd(b))
                    continue
                }
            }
            groups.append([idx])
            groupEnd.append(effEnd(b))
        }

        let groupBlocks: [(startTs: Int, stagesJSON: String?)] = groups.map { g in

            let summed = SleepStageTotals.summedStagesJSON(g.map { blocks[$0].stagesJSON })
            let anchor = g.min(by: { onset(blocks[$0]) < onset(blocks[$1]) }) ?? g[0]
            return (startTs: blocks[anchor].startTs, stagesJSON: summed)
        }

        var groupOnsets: [Int: Int] = [:]
        for (gi, g) in groups.enumerated() {
            let anchor = g.min(by: { onset(blocks[$0]) < onset(blocks[$1]) }) ?? g[0]
            groupOnsets[groupBlocks[gi].startTs] = onset(blocks[anchor])
        }
        guard let winner = mainNightIndexByStages(groupBlocks, onsetByStart: groupOnsets, offsetSec: offsetSec,
                                                  habitualMidsleepSec: habitualMidsleepSec) else { return nil }
        return groups[winner].sorted()
    }

    static func summedStagesJSON(_ stagesJSONs: [String?]) -> String? {
        var total = Minutes()
        var any = false
        for j in stagesJSONs {
            if let m = minutes(fromStagesJSON: j) {
                total.awake += m.awake; total.light += m.light
                total.deep += m.deep; total.rem += m.rem
                any = true
            }
        }
        guard any else { return nil }
        let dict: [String: Double] = ["awake": total.awake, "light": total.light,
                                      "deep": total.deep, "rem": total.rem]
        return (try? JSONSerialization.data(withJSONObject: dict, options: [.sortedKeys]))
            .flatMap { String(data: $0, encoding: .utf8) }
    }

    static func mainNightIndexByStages(_ blocks: [(startTs: Int, stagesJSON: String?)],
                                       onsetByStart: [Int: Int], offsetSec: Int,
                                       habitualMidsleepSec: Int? = nil) -> Int? {
        guard !blocks.isEmpty else { return nil }
        let target = targetMidsleepSec(habitualMidsleepSec)
        func onset(_ b: (startTs: Int, stagesJSON: String?)) -> Int { onsetByStart[b.startTs] ?? b.startTs }
        func score(_ b: (startTs: Int, stagesJSON: String?)) -> Double {
            let m = minutes(fromStagesJSON: b.stagesJSON)
            let asleepMin = m?.asleep ?? 0
            let inBedSec = Int((m?.inBed ?? 0) * 60.0)
            let midSec = localSecOfDay(onset(b) + inBedSec / 2, offsetSec: offsetSec)
            return asleepMin + alignmentBonusMinutes(blockMidSec: midSec, targetMidSec: target)
        }
        var bestIdx = 0
        for i in 1..<blocks.count {
            let cand = blocks[i], best = blocks[bestIdx]
            let cs = score(cand), bs = score(best)
            let candWins: Bool
            if cs != bs {
                candWins = cs > bs
            } else {
                candWins = onset(cand) < onset(best)
            }
            if candWins { bestIdx = i }
        }
        return bestIdx
    }

    static func mainNightSelectionByStages(_ blocks: [(startTs: Int, stagesJSON: String?)],
                                           onsetByStart: [Int: Int], offsetSec: Int,
                                           habitualMidsleepSec: Int? = nil) -> MainNightSelection? {
        guard let idx = mainNightIndexByStages(blocks, onsetByStart: onsetByStart, offsetSec: offsetSec,
                                               habitualMidsleepSec: habitualMidsleepSec) else { return nil }
        func onset(_ b: (startTs: Int, stagesJSON: String?)) -> Int { onsetByStart[b.startTs] ?? b.startTs }

        let asleepSecs: [Int] = blocks.map { Int((minutes(fromStagesJSON: $0.stagesJSON)?.asleep ?? 0) * 60.0) }
        let onsets: [Int] = blocks.map(onset)
        let chosen = blocks[idx]
        let chosenAsleepSec = asleepSecs[idx]
        let chosenInBedSec = Int((minutes(fromStagesJSON: chosen.stagesJSON)?.inBed ?? 0) * 60.0)
        let chosenMidLocalSec = localSecOfDay(onset(chosen) + chosenInBedSec / 2, offsetSec: offsetSec)
        let reason = mainNightReason(
            chosenAsleepSec: chosenAsleepSec, chosenOnset: onset(chosen),
            chosenMidLocalSec: chosenMidLocalSec, blockCount: blocks.count,
            longestAsleepSec: asleepSecs.max() ?? chosenAsleepSec,
            longestOnset: durationOnlyWinnerOnset(asleepSecs: asleepSecs, onsets: onsets),
            chosenIsDurationWinnerOnset: onset(chosen),
            habitualMidsleepSec: habitualMidsleepSec)
        return MainNightSelection(index: idx, reason: reason, asleepSeconds: chosenAsleepSec)
    }

    public struct HistoryBlock {
        public let start: Int, end: Int, dayKey: String
        public init(start: Int, end: Int, dayKey: String) {
            self.start = start; self.end = end; self.dayKey = dayKey
        }
        public var durationS: Int { end - start }
        public var midpointSec: Int { start + (end - start) / 2 }
    }

    public static let habitualMinDays = 14

    public static func habitualMidsleepSec(_ history: [HistoryBlock], offsetSec: Int,
                                           minDays: Int = habitualMinDays) -> Int? {
        habitualTimeOfDay(history, minDays: minDays) {
            localSecOfDay($0.midpointSec, offsetSec: offsetSec)
        }
    }

    public static func habitualWakeSec(_ history: [HistoryBlock], offsetSec: Int,
                                       minDays: Int = habitualMinDays) -> Int? {
        habitualTimeOfDay(history, minDays: minDays) {
            localSecOfDay($0.end, offsetSec: offsetSec)
        }
    }

    private static func habitualTimeOfDay(_ history: [HistoryBlock], minDays: Int,
                                          _ timeOfDay: (HistoryBlock) -> Int) -> Int? {
        guard !history.isEmpty else { return nil }
        var longestByDay: [String: HistoryBlock] = [:]
        for b in history {
            if let cur = longestByDay[b.dayKey] {
                if b.durationS > cur.durationS || (b.durationS == cur.durationS && b.start < cur.start) {
                    longestByDay[b.dayKey] = b
                }
            } else {
                longestByDay[b.dayKey] = b
            }
        }
        guard longestByDay.count >= minDays else { return nil }

        return circularMeanSec(longestByDay.values.map(timeOfDay))
    }

    static let circularMeanMinResultant = 1e-9

    static func circularMeanSec(_ secs: [Int]) -> Int? {
        guard !secs.isEmpty else { return nil }
        var sumSin = 0.0, sumCos = 0.0
        let k = 2.0 * Double.pi / Double(secondsPerDay)
        for s in secs {
            let a = Double(s) * k
            sumSin += sin(a); sumCos += cos(a)
        }

        let resultant = (sumSin * sumSin + sumCos * sumCos).squareRoot() / Double(secs.count)
        guard resultant >= circularMeanMinResultant else { return nil }
        var ang = atan2(sumSin, sumCos)
        if ang < 0 { ang += 2.0 * Double.pi }
        let sec = Int((ang / k).rounded()) % secondsPerDay
        return (sec + secondsPerDay) % secondsPerDay
    }
}
