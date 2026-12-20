import Foundation
import WhoopStore
import WhoopProtocol
import StrandImport

enum ShortcutSessionExport {

    static let enabledKey = ShortcutHealthExport.enabledKey

    static let sleepWatermarkKey = "noop.shortcutSync.lastSleepStartTs"
    static let workoutWatermarkKey = "noop.shortcutSync.lastWorkoutStartTs"

    static let sleepPendingKey = "noop.shortcutSync.pendingSleepStartTs"
    static let workoutPendingKey = "noop.shortcutSync.pendingWorkoutStartTs"

    static let sleepFileName = "noop_sleep.txt"
    static let workoutFileName = "noop_workouts.txt"

    static let vitalsFileName = "noop_vitals.txt"

    enum Vital: String {

        case respiratoryRate = "respiratory_rate"

        case restingHR = "resting_hr"
    }

    static let lookbackSeconds = ShortcutHealthExport.lookbackSeconds

    static let settleSeconds = 2 * 3_600

    static let readLimit = 10_000

    enum Outcome: Equatable {
        case written(sleepLines: Int, workoutLines: Int)
        case nothingNew
        case failure(String)
    }

    @MainActor
    static func writeIfEnabled(repo: Repository) async {
        guard UserDefaults.standard.bool(forKey: enabledKey) else { return }
        _ = await writeNow(repo: repo)
    }

    @MainActor
    @discardableResult
    static func writeNow(repo: Repository) async -> Outcome {
        guard let store = await repo.storeHandle() else {
            return .failure("Couldn't open the local store.")
        }
        guard let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else {
            return .failure("No Documents directory.")
        }
        return await export(source: store, deviceId: repo.deviceId, now: Date(),
                            defaults: .standard, directory: docs, timeZone: .current)
    }

    @discardableResult
    static func export(source: ShortcutSessionReads, deviceId: String, now: Date,
                       defaults: UserDefaults, directory: URL, timeZone: TimeZone) async -> Outcome {

        acknowledgeDeletedFiles(defaults: defaults, directory: directory)

        let nowTs = Int(now.timeIntervalSince1970)
        let horizon = nowTs - settleSeconds
        let floor = nowTs - lookbackSeconds
        let ids = sourceIds(deviceId: deviceId)

        let sleepMark = defaults.integer(forKey: sleepWatermarkKey)
        let workoutMark = defaults.integer(forKey: workoutWatermarkKey)

        do {

            var sleeps: [CachedSleepSession] = []
            var seenSleep = Set<String>()
            for id in ids {
                for s in try await source.sleepSessions(deviceId: id, from: floor, to: horizon,
                                                        limit: readLimit)
                where seenSleep.insert("\(s.startTs)|\(s.endTs)").inserted { sleeps.append(s) }
            }
            var workouts: [WorkoutRow] = []
            var seenWorkout = Set<String>()
            for id in ids {
                for w in try await source.workouts(deviceId: id, from: floor, to: horizon,
                                                   limit: readLimit)
                where seenWorkout.insert("\(w.startTs)|\(w.sport)").inserted { workouts.append(w) }
            }

            let freshSleep = selectSleep(sleeps, watermark: sleepMark, horizon: horizon)
            let freshWorkouts = selectWorkouts(workouts, watermark: workoutMark, horizon: horizon)

            var dailies: [DailyMetric] = []
            if let first = freshSleep.first, let last = freshSleep.last {
                let fromDay = dayString(first.effectiveStartTs, timeZone: timeZone)
                let toDay = dayString(last.endTs, timeZone: timeZone)
                for id in ids {
                    dailies += try await source.dailyMetrics(deviceId: id, from: fromDay, to: toDay)
                }
            }

            let sleepLines = renderSleep(freshSleep, timeZone: timeZone)
            let workoutLines = renderWorkouts(freshWorkouts, timeZone: timeZone)
            let vitalsLines = renderVitals(freshSleep, dailies: dailies, timeZone: timeZone)

            try Data(sleepLines.joined(separator: "\n").utf8)
                .write(to: directory.appendingPathComponent(sleepFileName), options: .atomic)
            try Data(workoutLines.joined(separator: "\n").utf8)
                .write(to: directory.appendingPathComponent(workoutFileName), options: .atomic)
            try Data(vitalsLines.joined(separator: "\n").utf8)
                .write(to: directory.appendingPathComponent(vitalsFileName), options: .atomic)

            if let newest = freshSleep.map(\.startTs).max() {
                defaults.set(newest, forKey: sleepPendingKey)
            }
            if let newest = freshWorkouts.map(\.startTs).max() {
                defaults.set(newest, forKey: workoutPendingKey)
            }

            if sleepLines.isEmpty && workoutLines.isEmpty { return .nothingNew }
            return .written(sleepLines: sleepLines.count, workoutLines: workoutLines.count)
        } catch {
            return .failure("Shortcut session export failed: \(error.localizedDescription)")
        }
    }

    static func resetWatermarks(defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: sleepWatermarkKey)
        defaults.removeObject(forKey: workoutWatermarkKey)
        defaults.removeObject(forKey: sleepPendingKey)
        defaults.removeObject(forKey: workoutPendingKey)
    }

    static func confirm(defaults: UserDefaults = .standard) {
        for (pendingKey, watermarkKey) in [(sleepPendingKey, sleepWatermarkKey),
                                           (workoutPendingKey, workoutWatermarkKey)] {
            let pending = defaults.integer(forKey: pendingKey)
            guard pending > 0 else { continue }
            if pending > defaults.integer(forKey: watermarkKey) {
                defaults.set(pending, forKey: watermarkKey)
            }
            defaults.removeObject(forKey: pendingKey)
        }
    }

    static func sourceIds(deviceId: String) -> [String] { [deviceId, deviceId + "-noop"] }

    static func acknowledgeDeletedFiles(defaults: UserDefaults, directory: URL) {
        let fm = FileManager.default
        for (file, pendingKey, watermarkKey) in [
            (sleepFileName, sleepPendingKey, sleepWatermarkKey),
            (workoutFileName, workoutPendingKey, workoutWatermarkKey),
        ] {
            let pending = defaults.integer(forKey: pendingKey)
            guard pending > 0,
                  !fm.fileExists(atPath: directory.appendingPathComponent(file).path) else { continue }
            if pending > defaults.integer(forKey: watermarkKey) {
                defaults.set(pending, forKey: watermarkKey)
            }
            defaults.removeObject(forKey: pendingKey)
        }
    }

    static func renderVitals(_ sessions: [CachedSleepSession], dailies: [DailyMetric],
                             timeZone: TimeZone) -> [String] {
        let byDay = Dictionary(dailies.map { ($0.day, $0) }, uniquingKeysWith: { a, b in

            a.respRateBpm != nil ? a : b
        })
        return sessions.flatMap { s -> [String] in
            let start = s.effectiveStartTs
            guard s.endTs > start else { return [] }
            let stamps = "\(stamp(start, timeZone)),\(stamp(s.endTs, timeZone))"
            var out: [String] = []
            if let resp = byDay[dayString(start, timeZone: timeZone)]?.respRateBpm {
                out.append("\(Vital.respiratoryRate.rawValue),\(String(format: "%.1f", resp)),\(stamps)")
            }
            if let rhr = s.restingHr {
                out.append("\(Vital.restingHR.rawValue),\(rhr),\(stamps)")
            }
            return out
        }
    }

    static func dayString(_ ts: Int, timeZone: TimeZone) -> String {
        dayFormatter.timeZone = timeZone
        return dayFormatter.string(from: Date(timeIntervalSince1970: TimeInterval(ts)))
    }

    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    static func selectSleep(_ all: [CachedSleepSession], watermark: Int,
                            horizon: Int) -> [CachedSleepSession] {
        all.filter { $0.startTs > watermark && $0.endTs <= horizon }
           .sorted { $0.startTs < $1.startTs }
    }

    static func selectWorkouts(_ all: [WorkoutRow], watermark: Int, horizon: Int) -> [WorkoutRow] {
        all.filter { $0.startTs > watermark && $0.endTs <= horizon }
           .sorted { $0.startTs < $1.startTs }
    }

    static func renderSleep(_ sessions: [CachedSleepSession], timeZone: TimeZone) -> [String] {
        sessions.flatMap { s -> [String] in
            let start = s.effectiveStartTs
            guard s.endTs > start else { return [] }
            let intervals = HealthWriteback.stageIntervals(stagesJSON: s.stagesJSON,
                                                           sessionStart: start,
                                                           sessionEnd: s.endTs)
            guard !intervals.isEmpty else {
                return ["unspecified,\(stamp(start, timeZone)),\(stamp(s.endTs, timeZone))," +
                        "\(healthState(for: .unspecified))"]
            }
            return intervals.map {
                "\($0.kind.rawValue),\(stamp($0.start, timeZone)),\(stamp($0.end, timeZone))," +
                "\(healthState(for: $0.kind))"
            }
        }
    }

    static func healthState(for kind: HealthWriteback.StageKind) -> String {
        switch kind {
        case .awake: return "Awake"
        case .light, .deep, .rem, .unspecified: return "Asleep"
        }
    }

    static func renderWorkouts(_ workouts: [WorkoutRow], timeZone: TimeZone) -> [String] {
        workouts.compactMap { w -> String? in
            guard w.endTs > w.startTs else { return nil }

            let sport = w.sport
                .replacingOccurrences(of: ",", with: " ")
                .split(whereSeparator: \.isWhitespace)
                .joined(separator: " ")
            let kcal = w.energyKcal.map { String(Int($0.rounded())) } ?? ""
            let avg = w.avgHr.map(String.init) ?? ""
            let max = w.maxHr.map(String.init) ?? ""
            let dist = w.distanceM.map { String(Int($0.rounded())) } ?? ""
            return "\(sport.isEmpty ? "workout" : sport),\(stamp(w.startTs, timeZone))," +
                   "\(stamp(w.endTs, timeZone)),\(kcal),\(avg),\(max),\(dist)"
        }
    }

    private static let lineFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return f
    }()

    static func stamp(_ ts: Int, _ timeZone: TimeZone) -> String {
        lineFormatter.timeZone = timeZone
        return lineFormatter.string(from: Date(timeIntervalSince1970: TimeInterval(ts)))
    }
}

protocol ShortcutSessionReads {
    func sleepSessions(deviceId: String, from: Int, to: Int, limit: Int) async throws -> [CachedSleepSession]
    func workouts(deviceId: String, from: Int, to: Int, limit: Int) async throws -> [WorkoutRow]

    func dailyMetrics(deviceId: String, from: String, to: String) async throws -> [DailyMetric]
}

extension WhoopStore: ShortcutSessionReads {}
