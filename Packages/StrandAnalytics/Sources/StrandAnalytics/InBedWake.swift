import Foundation
import WhoopProtocol

public enum InBedWake {

    public static let raisedFraction = 0.10
    public static let minRiseBpm = 5.0

    public static let highFraction = 0.20

    public static let sleepingPercentile = 0.40

    public static let moveMultiple = 2.5
    public static let minMoveG = 0.01

    public static let sustainedSleepMin = 5

    public static let tailAwakeShare = 0.6
    public static let headAwakeShare = 0.5

    public static let minEdgeMin = 5

    public static let minRemainingSleepMin = 60

    static let bandWake = 0, bandAsleep = 2, bandUp = 3

    public struct Edges: Equatable, Sendable {

        public let latencyMin: Int
        public let afterWakeMin: Int
    }

    enum Evidence: Equatable { case awake, asleep, undecided }

    public static func refine(_ stages: [StageSegment], start: Int, end: Int,
                              hr: [HRSample], grav: [GravitySample],
                              bandSleepState: [(ts: Int, state: Int)] = []) -> [StageSegment] {
        guard let (wakeEnd, wakeStart) = edges(stages, start: start, end: end, hr: hr, grav: grav,
                                               bandSleepState: bandSleepState) else { return stages }
        return relabel(stages, wakeUntil: wakeEnd, wakeFrom: wakeStart)
    }

    public static func measure(_ stages: [StageSegment], start: Int, end: Int,
                               hr: [HRSample], grav: [GravitySample],
                               bandSleepState: [(ts: Int, state: Int)] = []) -> Edges {
        guard let (wakeEnd, wakeStart) = edges(stages, start: start, end: end, hr: hr, grav: grav,
                                               bandSleepState: bandSleepState) else {
            return Edges(latencyMin: 0, afterWakeMin: 0)
        }
        return Edges(latencyMin: max(0, wakeEnd - start) / 60, afterWakeMin: max(0, end - wakeStart) / 60)
    }

    static func edges(_ stages: [StageSegment], start: Int, end: Int,
                      hr: [HRSample], grav: [GravitySample],
                      bandSleepState: [(ts: Int, state: Int)]) -> (Int, Int)? {
        guard end - start >= 2 * 3600, !stages.isEmpty else { return nil }
        let n = (end - start) / 60
        let minuteHR = smoothed(perMinuteHR(hr, start: start, n: n))
        guard minuteHR.compactMap({ $0 }).count >= n / 2 else { return nil }
        let staged = stagedAsleep(stages, start: start, n: n)
        let sleepHRs = (0..<n).compactMap { staged[$0] ? minuteHR[$0] : nil }.sorted()
        guard sleepHRs.count >= 30 else { return nil }
        let sleeping = sleepHRs[Int(Double(sleepHRs.count - 1) * sleepingPercentile)]
        let raised = sleeping + max(minRiseBpm, sleeping * raisedFraction)
        let high = sleeping + max(minRiseBpm * 2, sleeping * highFraction)

        let move = perMinuteMovement(grav, start: start, n: n)
        let sleepMoves = (0..<n).compactMap { staged[$0] ? move[$0] : nil }.sorted()
        let moveLine: Double? = sleepMoves.count >= 30
            ? max(minMoveG, sleepMoves[sleepMoves.count / 2] * moveMultiple) : nil
        let band = perMinuteBand(pulseCheckedBand(bandSleepState, hr: hr, grav: grav), start: start, n: n)

        let evidence: [Evidence] = (0..<n).map { m in
            if let b = band[m] {
                if b == bandWake || b == bandUp { return .awake }
                if b == bandAsleep { return .asleep }
            }
            guard let h = minuteHR[m] else { return .undecided }
            let moving: Bool? = moveLine.flatMap { line in move[m].map { $0 >= line } }
            if h >= high { return .awake }
            if h >= raised, moving == true { return .awake }
            if h < raised, moving != true { return .asleep }
            return .undecided
        }

        var tail = n
        if let lastRun = lastSustainedRunEnd(evidence) {
            if let first = (lastRun..<n).first(where: { evidence[$0] == .awake }),
               dominated(evidence[first..<n], share: tailAwakeShare), n - first >= minEdgeMin {
                tail = first
            }
        }

        var head = 0
        if let firstRun = firstSustainedRunStart(evidence), firstRun > 0,
           let last = (0..<firstRun).last(where: { evidence[$0] == .awake }),
           dominated(evidence[0...last], share: headAwakeShare), last + 1 >= minEdgeMin {
            head = last + 1
        }

        if let strap = strapOnset(band) { head = max(head, strap) }
        guard head > 0 || tail < n else { return nil }

        let remaining = { (h: Int, t: Int) in (h..<max(h, t)).filter { staged[$0] }.count }
        if remaining(head, tail) < minRemainingSleepMin { head = 0 }
        if remaining(head, tail) < minRemainingSleepMin { tail = n }
        guard head > 0 || tail < n else { return nil }
        return (start + head * 60, tail >= n ? end : start + tail * 60)
    }

    public static let strapSustainedAsleepMin = 10

    public static let strapCoverage = 0.8

    static func strapOnset(_ band: [Int?]) -> Int? {
        var run = 0, onset: Int?
        for m in band.indices {
            run = band[m] == bandAsleep ? run + 1 : 0
            if run >= strapSustainedAsleepMin { onset = m - run + 1; break }
        }
        guard let onset, onset > 0 else { return nil }
        let recorded = band[0..<onset].compactMap { $0 }.count
        guard Double(recorded) >= Double(onset) * strapCoverage else { return nil }
        return (0..<onset).last(where: { band[$0] == bandWake || band[$0] == bandUp }).map { $0 + 1 }
    }

    public static func strapNeverAsleep(_ band: [(ts: Int, state: Int)], start: Int, end: Int) -> Bool {
        let n = (end - start) / 60
        guard n > 0, !band.isEmpty else { return false }
        let minutes = perMinuteBand(band, start: start, n: n)
        guard Double(minutes.compactMap { $0 }.count) >= Double(n) * strapCoverage else { return false }
        var run = 0
        for b in minutes {
            run = b == bandAsleep ? run + 1 : 0
            if run >= strapSustainedAsleepMin { return false }
        }
        return true
    }

    static func dominated(_ e: ArraySlice<Evidence>, share: Double) -> Bool {
        let awake = e.filter { $0 == .awake }.count, asleep = e.filter { $0 == .asleep }.count
        return awake + asleep > 0 && Double(awake) / Double(awake + asleep) >= share
    }

    static func lastSustainedRunEnd(_ e: [Evidence]) -> Int? {
        var run = 0
        for m in stride(from: e.count - 1, through: 0, by: -1) {
            run = e[m] == .asleep ? run + 1 : 0
            if run >= sustainedSleepMin { return m + run }
        }
        return nil
    }

    static func firstSustainedRunStart(_ e: [Evidence]) -> Int? {
        var run = 0
        for m in e.indices {
            run = e[m] == .asleep ? run + 1 : 0
            if run >= sustainedSleepMin { return m - run + 1 }
        }
        return nil
    }

    static func perMinuteHR(_ hr: [HRSample], start: Int, n: Int) -> [Double?] {
        var sum = [Double](repeating: 0, count: n), count = [Int](repeating: 0, count: n)
        for s in hr where s.ts >= start && s.bpm > 25 && s.bpm < 230 {
            let m = (s.ts - start) / 60
            guard m < n else { continue }
            sum[m] += Double(s.bpm); count[m] += 1
        }
        return (0..<n).map { count[$0] >= 5 ? sum[$0] / Double(count[$0]) : nil }
    }

    static func smoothed(_ x: [Double?]) -> [Double?] {
        x.indices.map { i in
            guard x[i] != nil else { return nil }
            let w = (max(0, i - 1)...min(x.count - 1, i + 1)).compactMap { x[$0] }.sorted()
            return w[w.count / 2]
        }
    }

    static func perMinuteMovement(_ grav: [GravitySample], start: Int, n: Int) -> [Double?] {
        var sum = [Double](repeating: 0, count: n), count = [Int](repeating: 0, count: n)
        var prev: GravitySample?
        for g in grav where g.ts >= start {
            defer { prev = g }
            let m = (g.ts - start) / 60
            guard m < n else { break }
            count[m] += 1
            guard let p = prev, g.ts - p.ts <= 60 else { continue }
            let dx = p.x - g.x, dy = p.y - g.y, dz = p.z - g.z
            sum[m] += (dx * dx + dy * dy + dz * dz).squareRoot()
        }
        return (0..<n).map { count[$0] >= 2 ? sum[$0] : nil }
    }

    static func pulseCheckedBand(_ band: [(ts: Int, state: Int)], hr: [HRSample],
                                 grav: [GravitySample] = []) -> [(ts: Int, state: Int)] {
        let sorted = band.sorted { $0.ts < $1.ts }
        var out: [(ts: Int, state: Int)] = [], run: [(ts: Int, state: Int)] = []
        func flush() {
            if let first = run.first, SleepStager.upConfirmed(at: first.ts, hr: hr, grav: grav) { out += run }
            run = []
        }
        for b in sorted {
            if b.state == bandUp {
                if let last = run.last, b.ts - last.ts > SleepStager.bandUpMaxGapS { flush() }
                run.append(b)
            } else {
                flush()
                out.append(b)
            }
        }
        flush()
        return out
    }

    static func perMinuteBand(_ band: [(ts: Int, state: Int)], start: Int, n: Int) -> [Int?] {
        guard !band.isEmpty else { return [Int?](repeating: nil, count: n) }
        var tally = [[Int: Int]](repeating: [:], count: n)
        for b in band where b.ts >= start {
            let m = (b.ts - start) / 60
            guard m < n else { continue }
            tally[m][b.state, default: 0] += 1
        }
        return tally.map { $0.max { $0.value < $1.value }?.key }
    }

    static func stagedAsleep(_ stages: [StageSegment], start: Int, n: Int) -> [Bool] {
        (0..<n).map { m in
            let t = start + m * 60 + 30
            guard let s = stages.first(where: { $0.start <= t && t < $0.end }) else { return false }
            return !SleepStageVocabulary.isWake(s.stage)
        }
    }

    static func relabel(_ stages: [StageSegment], wakeUntil: Int, wakeFrom: Int) -> [StageSegment] {
        var out: [StageSegment] = []
        func add(_ s: Int, _ e: Int, _ stage: String) {
            guard e > s else { return }
            if let last = out.last, last.stage == stage, last.end == s {
                out[out.count - 1].end = e
            } else {
                out.append(StageSegment(start: s, end: e, stage: stage))
            }
        }
        for seg in stages {
            let wakeHead = (seg.start, min(seg.end, wakeUntil))
            let middle = (max(seg.start, wakeUntil), min(seg.end, wakeFrom))
            let wakeTail = (max(seg.start, wakeFrom), seg.end)
            add(wakeHead.0, wakeHead.1, "wake")
            add(middle.0, middle.1, seg.stage)
            add(wakeTail.0, wakeTail.1, "wake")
        }
        return out
    }
}
