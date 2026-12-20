import Foundation
import WhoopProtocol
import WhoopStore

enum ActiveWorkoutPersistence {

    struct Snapshot: Codable, Equatable {

        var startSec: Int
        var sport: String
        var samples: [HRSample]
        var avgHr: Int
        var peakHr: Int
        var liveStrain: Double

        var targetZone: Int? = nil
        var pausedAtSec: Int? = nil
        var pausedDurationSec: Int? = nil

        var goal: CardioGoal? = nil
        var goalReached: Bool? = nil
    }

    static let defaultsKey = "noop.activeWorkout"

    static func encode(_ snapshot: Snapshot) -> Data? {
        try? JSONEncoder().encode(snapshot)
    }

    static func decode(_ data: Data?) -> Snapshot? {
        guard let data, !data.isEmpty,
              let raw = try? JSONDecoder().decode(Snapshot.self, from: data) else { return nil }
        guard raw.startSec > 0 else { return nil }

        let samples = raw.samples.filter { $0.ts > 0 && (1...300).contains($0.bpm) }
        return Snapshot(
            startSec: raw.startSec,
            sport: raw.sport,
            samples: samples,
            avgHr: max(0, raw.avgHr),
            peakHr: max(0, raw.peakHr),
            liveStrain: raw.liveStrain.isFinite ? max(0, raw.liveStrain) : 0,
            targetZone: raw.targetZone.flatMap { (1...5).contains($0) ? $0 : nil },
            pausedAtSec: raw.pausedAtSec.flatMap { $0 > 0 ? $0 : nil },
            pausedDurationSec: raw.pausedDurationSec.map { max(0, $0) },
            goal: raw.goal.flatMap { $0.isValid ? $0 : nil },
            goalReached: raw.goalReached,
        )
    }

    static func store(_ snapshot: Snapshot, into defaults: UserDefaults = .standard) {
        guard let data = encode(snapshot) else { return }
        defaults.set(data, forKey: defaultsKey)
    }

    static func load(from defaults: UserDefaults = .standard) -> Snapshot? {
        decode(defaults.data(forKey: defaultsKey))
    }

    static func clear(from defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: defaultsKey)
    }
}

enum ZoneTrainingPrefs {
    static let lastTargetZoneKey = "zoneTraining.lastTargetZone"

    static func lastTargetZone(_ defaults: UserDefaults = .standard) -> Int? {
        guard let value = defaults.object(forKey: lastTargetZoneKey) as? Int,
              (1...5).contains(value) else { return nil }
        return value
    }

    static func setLastTargetZone(_ zone: Int?, _ defaults: UserDefaults = .standard) {
        if let zone, (1...5).contains(zone) {
            defaults.set(zone, forKey: lastTargetZoneKey)
        } else {
            defaults.removeObject(forKey: lastTargetZoneKey)
        }
    }
}

enum PendingWorkoutSaves {
    static let defaultsKey = "noop.pendingWorkoutSaves"

    static func all(in defaults: UserDefaults = .standard) -> [WorkoutRow] {
        guard let data = defaults.data(forKey: defaultsKey),
              let rows = try? JSONDecoder().decode([WorkoutRow].self, from: data) else { return [] }
        return rows
    }

    static func add(_ row: WorkoutRow, to defaults: UserDefaults = .standard) {
        var rows = all(in: defaults).filter { !same($0, row) }
        rows.append(row)
        write(rows, to: defaults)
    }

    static func remove(_ row: WorkoutRow, from defaults: UserDefaults = .standard) {
        write(all(in: defaults).filter { !same($0, row) }, to: defaults)
    }

    private static func same(_ a: WorkoutRow, _ b: WorkoutRow) -> Bool {
        a.startTs == b.startTs && a.sport == b.sport
    }

    private static func write(_ rows: [WorkoutRow], to defaults: UserDefaults) {
        if rows.isEmpty { defaults.removeObject(forKey: defaultsKey); return }
        if let data = try? JSONEncoder().encode(rows) { defaults.set(data, forKey: defaultsKey) }
    }
}

enum CardioGoal: Codable, Equatable, Hashable {
    case time(seconds: Int)
    case distance(meters: Double)

    var isValid: Bool {
        switch self {
        case .time(let s): (60...86_400).contains(s)
        case .distance(let m): m.isFinite && (100...500_000).contains(m)
        }
    }

    func progress(elapsedSeconds: Double, meters: Double) -> Double {
        switch self {
        case .time(let s): min(1, max(0, elapsedSeconds / Double(s)))
        case .distance(let m): min(1, max(0, meters / m))
        }
    }
}
