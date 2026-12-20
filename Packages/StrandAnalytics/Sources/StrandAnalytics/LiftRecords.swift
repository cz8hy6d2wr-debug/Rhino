import Foundation
import WhoopStore

public enum LiftRecords {

    public enum Kind: String, CaseIterable, Sendable {

        case heaviestWeight

        case bestOneRepMax

        case bestSetVolume

        case bestSessionVolume

        case mostReps

        case mostSessionReps

        public static let perSet: [Kind] = [.heaviestWeight, .bestOneRepMax, .bestSetVolume, .mostReps]
    }

    public struct Value: Equatable, Sendable {
        public let value: Double
        public let weightKg: Double?
        public let reps: Int?

        public let setId: String?
        public let sessionId: String
        public let sessionStartTs: Int
    }

    public struct SessionPoint: Equatable, Sendable {
        public let sessionId: String
        public let startTs: Int
        public let workingSets: Int
        public let heaviestKg: Double?
        public let bestOneRepMaxKg: Double?
        public let volumeKg: Double?
        public let totalReps: Int

        public let bestWeightKg: Double?
        public let bestReps: Int?
    }

    public struct Exercise: Equatable, Sendable {
        public let records: [Kind: Value]

        public let repBests: [Int: Value]

        public let sessions: [SessionPoint]

        public let isBodyweight: Bool

        public static let empty = Exercise(records: [:], repBests: [:], sessions: [], isBodyweight: true)
    }

    public static let repTableCeiling = 12

    public static func exercise(_ history: [LiftHistorySet]) -> Exercise {
        let working = history.filter { !$0.set.isWarmup && LiftMetrics.isPerformed(reps: $0.set.reps) }
        var records: [Kind: Value] = [:]
        var repBests: [Int: Value] = [:]

        func offer(_ kind: Kind, _ value: Double?, _ h: LiftHistorySet, setLevel: Bool = true) {
            guard let value, value > 0 else { return }
            if let held = records[kind], held.value >= value { return }
            records[kind] = Value(value: value, weightKg: h.set.weightKg, reps: h.set.reps,
                                  setId: setLevel ? h.set.id : nil, sessionId: h.set.sessionId,
                                  sessionStartTs: h.sessionStartTs)
        }

        for h in working {
            let s = h.set
            offer(.heaviestWeight, s.weightKg, h)
            offer(.bestOneRepMax, LiftMetrics.estimatedOneRepMaxKg(weightKg: s.weightKg, reps: s.reps), h)
            offer(.bestSetVolume, s.volumeKg, h)
            offer(.mostReps, s.reps.map(Double.init), h)
            if let reps = s.reps, (1...repTableCeiling).contains(reps), let w = s.weightKg, w > 0,
               (repBests[reps]?.value ?? 0) < w {
                repBests[reps] = Value(value: w, weightKg: w, reps: reps, setId: s.id,
                                       sessionId: s.sessionId, sessionStartTs: h.sessionStartTs)
            }
        }

        var order: [String] = []
        var bySession: [String: [LiftHistorySet]] = [:]
        for h in working {
            if bySession[h.set.sessionId] == nil { order.append(h.set.sessionId) }
            bySession[h.set.sessionId, default: []].append(h)
        }
        var sessions: [SessionPoint] = []
        for id in order {
            let sets = bySession[id] ?? []
            guard let first = sets.first else { continue }
            let volume = LiftMetrics.volumeLoadKg(sets.map(\.set))
            let reps = sets.compactMap(\.set.reps).reduce(0, +)
            let best = sets.max { rank($0.set) < rank($1.set) }?.set
            sessions.append(SessionPoint(
                sessionId: id, startTs: first.sessionStartTs, workingSets: sets.count,
                heaviestKg: sets.compactMap(\.set.weightKg).filter { $0 > 0 }.max(),
                bestOneRepMaxKg: sets.compactMap { LiftMetrics.estimatedOneRepMaxKg(weightKg: $0.set.weightKg, reps: $0.set.reps) }.max(),
                volumeKg: volume, totalReps: reps, bestWeightKg: best?.weightKg, bestReps: best?.reps))
            if let volume { offer(.bestSessionVolume, volume, first, setLevel: false) }
            if reps > 0 { offer(.mostSessionReps, Double(reps), first, setLevel: false) }
        }

        let bodyweight = !working.contains { ($0.set.weightKg ?? 0) > 0 }
        return Exercise(records: records, repBests: repBests, sessions: sessions, isBodyweight: bodyweight)
    }

    public static func broken(by set: LiftSetRow, against before: Exercise) -> [Kind] {
        guard !before.sessions.isEmpty, !set.isWarmup, LiftMetrics.isPerformed(reps: set.reps) else { return [] }
        let candidates: [(Kind, Double?)] = [
            (.heaviestWeight, set.weightKg),
            (.bestOneRepMax, LiftMetrics.estimatedOneRepMaxKg(weightKg: set.weightKg, reps: set.reps)),
            (.bestSetVolume, set.volumeKg),

            (.mostReps, (before.isBodyweight || (set.weightKg ?? 0) >= (before.records[.heaviestWeight]?.value ?? 0))
                ? set.reps.map(Double.init) : nil),
        ]
        return candidates.compactMap { kind, value in
            guard let value, value > 0 else { return nil }
            if before.isBodyweight, kind != .mostReps { return nil }
            guard let held = before.records[kind]?.value else { return nil }
            return value > held + 1e-9 ? kind : nil
        }
    }

    public struct Event: Equatable, Sendable {
        public let kind: Kind
        public let set: LiftSetRow
        public let sessionStartTs: Int
    }

    public static func events(in history: [LiftHistorySet], fromTs: Int, toTs: Int) -> [Event] {
        var out: [Event] = []
        var before: [LiftHistorySet] = []
        var order: [String] = []
        var bySession: [String: [LiftHistorySet]] = [:]
        for h in history {
            if bySession[h.set.sessionId] == nil { order.append(h.set.sessionId) }
            bySession[h.set.sessionId, default: []].append(h)
        }
        for id in order {
            let sets = bySession[id] ?? []
            guard let start = sets.first?.sessionStartTs else { continue }
            if start >= fromTs, start < toTs {
                var running = before
                for h in sets {
                    let kinds = broken(by: h.set, against: exercise(running))
                    out += kinds.map { Event(kind: $0, set: h.set, sessionStartTs: start) }
                    running.append(h)
                }
            }
            before += sets
        }
        return out
    }

    private static func rank(_ s: LiftSetRow) -> (Double, Double, Int) {
        (LiftMetrics.estimatedOneRepMaxKg(weightKg: s.weightKg, reps: s.reps) ?? 0, s.weightKg ?? 0, s.reps ?? 0)
    }
}
