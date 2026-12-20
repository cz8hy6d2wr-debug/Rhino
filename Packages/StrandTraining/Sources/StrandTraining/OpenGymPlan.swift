import Foundation

public enum OpenGymPlan {

    public struct Line: Equatable, Sendable {

        public var exerciseId: String
        public var title: String
        public var plan: RoutineExercise
    }

    public struct Routine: Equatable, Sendable {

        public var sourceId: String
        public var title: String
        public var lines: [Line]
    }

    public struct Read: Equatable, Sendable {
        public var name: String?
        public var routines: [Routine]

        public var leftOut: Int
    }

    public static func isPlan(_ data: Data) -> Bool {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return false }
        return root["opengym_plan"] != nil && root["routines"] is [Any]
    }

    public static func read(_ data: Data, catalogue: (String) -> String?) -> Read? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              root["opengym_plan"] != nil, let list = root["routines"] as? [Any] else { return nil }
        let pounds = ((root["unit"] ?? root["weightUnit"]) as? String)?.lowercased().hasPrefix("lb") == true
        let kg: (Double) -> Double = { pounds ? $0 * 0.45359237 : $0 }
        var custom: [String: String] = [:]
        for case let c as [String: Any] in (root["customEx"] as? [Any]) ?? [] {
            if let id = string(c["id"]), let name = (c["n"] as? String)?.trimmingCharacters(in: .whitespaces), !name.isEmpty {
                custom[id] = name
            }
        }
        var leftOut = 0
        var routines: [Routine] = []
        for case let r as [String: Any] in list {
            var groups: [String: UUID] = [:]
            var lines: [Line] = []
            for case let e as [String: Any] in (r["ex"] as? [Any]) ?? [] {
                guard let id = string(e["id"]), (e["mode"] as? String) != "cardio" else { leftOut += 1; continue }
                let exerciseId: String, title: String
                if let name = catalogue("exdb:\(id)") { (exerciseId, title) = ("exdb:\(id)", name) }
                else if let name = catalogue("og:\(id)") { (exerciseId, title) = ("og:\(id)", name) }
                else if let name = custom[id] { (exerciseId, title) = ("opengym:\(id)", name) }
                else { leftOut += 1; continue }
                let sets = workingSets(e, kg: kg)
                guard !sets.isEmpty else { leftOut += 1; continue }
                let group = string(e["sg"]).map { tag in groups[tag] ?? { let u = UUID(); groups[tag] = u; return u }() }
                let note = (e["note"] as? String).flatMap { $0.isEmpty ? nil : $0 }
                lines.append(Line(exerciseId: exerciseId, title: title, plan: RoutineExercise(
                    exerciseId: exerciseId, sets: sets, restSeconds: positive(e["restSec"]) ?? 120,
                    warmupRestSeconds: positive(e["warmupRestSec"]), supersetId: group, note: note)))
            }
            guard !lines.isEmpty else { continue }
            let title = (r["name"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "OpenGym routine"
            routines.append(Routine(sourceId: string(r["id"]) ?? title, title: title, lines: lines))
        }
        let name = (root["name"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        return Read(name: name, routines: routines, leftOut: leftOut)
    }

    static func workingSets(_ e: [String: Any], kg: (Double) -> Double) -> [RoutineSetPlan] {
        let timed = (e["mode"] as? String) == "time"
        let weight = number(e["weight"]).flatMap { $0 > 0 ? kg($0) : nil }
        let rest = positive(e["restSec"])
        var out: [RoutineSetPlan]
        if !timed, let pyramid = e["pyramid"] as? [Any], !pyramid.isEmpty {
            let weights = (e["pyramidWeight"] as? [Any]) ?? []
            out = pyramid.prefix(50).enumerated().map { i, raw in
                let reps = number(raw).map { Int($0.rounded()) }.flatMap { $0 > 0 ? $0 : nil }
                let w = weights.indices.contains(i) ? number(weights[i]).flatMap { $0 > 0 ? kg($0) : nil } ?? weight : weight
                return RoutineSetPlan(intensifier: reps == nil ? .amrap : .none, targetWeightKg: w,
                                      repsMin: reps, repsMax: reps, restSeconds: rest)
            }
        } else {
            let count = min(50, max(0, positive(e["sets"]) ?? 1))
            let low = positive(e["repsMin"]), high = positive(e["repsMax"])
            let single = positive(e["reps"])
            let (repsMin, repsMax): (Int?, Int?) = timed ? (nil, nil)
                : low != nil && high != nil && low! < high! ? (low, high) : (single ?? low ?? high, single ?? low ?? high)
            out = (0..<count).map { _ in
                RoutineSetPlan(targetWeightKg: weight, repsMin: repsMin, repsMax: repsMax,
                               targetDurationS: timed ? positive(e["sec"]) : nil, restSeconds: rest)
            }
        }
        guard !out.isEmpty else { return out }
        let last = out.count - 1
        if let x = e["intensifier"] as? [String: Any] {
            switch x["type"] as? String {
            case "dropset":
                out[last].intensifier = .dropSet
                out[last].intensifierConfiguration = .init(segmentCount: 1 + max(1, positive(x["count"]) ?? 1),
                                                           loadReductionPercent: Double(max(5, positive(x["pct"]) ?? 20)))
            case "restpause":
                out[last].intensifier = .restPause
                out[last].intensifierConfiguration = .init(restPauseSeconds: max(5, positive(x["restSec"]) ?? 15))
            default: break
            }
        } else if e["lastToFailure"] as? Bool == true, !timed {
            out[last].intensifier = .failure
        }
        return out
    }

    private static func number(_ any: Any?) -> Double? {
        if let n = any as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID() { return n.doubleValue.isFinite ? n.doubleValue : nil }
        if let s = any as? String, let d = Double(s.trimmingCharacters(in: .whitespaces)), d.isFinite { return d }
        return nil
    }

    private static func positive(_ any: Any?) -> Int? {
        number(any).flatMap { $0 >= 1 && $0 < 100_000 ? Int($0.rounded()) : nil }
    }

    private static func string(_ any: Any?) -> String? {
        if let s = any as? String { return s.isEmpty ? nil : s }
        if let n = number(any) { return String(Int(n)) }
        return nil
    }
}
