import Foundation
import WhoopStore

enum ShortcutHealthImport {

    static let targetSource = WorkoutSource.appleHealthSource

    static let forbiddenSources: Set<String> = ["my-whoop", "my-whoop-noop"]

    static let scheme = "noop"
    static let host = "import-health"
    static let payloadParam = "payload"
    static let versionParam = "v"
    static let supportedVersion = 1
    static let maxPayloadBytes = 1 << 20

    enum Outcome: Error, Equatable {
        case imported(days: Int, workouts: Int)
        case nothingToImport
        case rejected(String)
    }

    struct ParsedDay: Equatable {
        let day: String
        var steps: Int? = nil
        var activeKcal: Double? = nil
        var restingHr: Int? = nil
        var hrvMs: Double? = nil
        var avgHr: Int? = nil
        var asleepMin: Double? = nil
        var vo2max: Double? = nil
        var weightKg: Double? = nil

        var hasAnyMetric: Bool {
            steps != nil || activeKcal != nil || restingHr != nil || hrvMs != nil
                || avgHr != nil || asleepMin != nil || vo2max != nil || weightKg != nil
        }
    }

    struct ParsedWorkout: Equatable {
        let startTs: Int
        let endTs: Int
        let sport: String
        var durationS: Double? = nil
        var energyKcal: Double? = nil
        var distanceM: Double? = nil
    }

    struct Parsed: Equatable {
        var days: [ParsedDay] = []
        var workouts: [ParsedWorkout] = []
        var isEmpty: Bool { days.isEmpty && workouts.isEmpty }
    }

    struct PendingImport: Identifiable, Equatable {
        let id = UUID()
        let text: String
        let parsed: Parsed

        var daysCount: Int { parsed.days.count }
        var workoutsCount: Int { parsed.workouts.count }
    }

    static func decodePayload(from url: URL) -> Result<String, Outcome> {
        guard url.scheme?.lowercased() == scheme else {
            return .failure(.rejected("Not a noop:// link."))
        }
        guard url.host?.lowercased() == host else {
            return .failure(.rejected("Unsupported noop:// action."))
        }
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let params = Dictionary(items.map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { a, _ in a })
        if let v = params[versionParam], let n = Int(v), n != supportedVersion {
            return .failure(.rejected(String(localized: "This Shortcut uses import version \(n), which this app can't read.")))
        }
        guard let b64 = params[payloadParam], !b64.isEmpty else {
            return .failure(.rejected(String(localized: "The Shortcut sent no data.")))
        }
        let maxBase64Length = ((maxPayloadBytes + 2) / 3) * 4 + 4
        guard b64.utf8.count <= maxBase64Length else {
            return .failure(.rejected(String(localized: "The Shortcut sent too much data at once.")))
        }

        guard let data = decodeBase64(b64), data.count <= maxPayloadBytes,
              let text = String(data: data, encoding: .utf8) else {
            return .failure(.rejected(String(localized: "The Shortcut's data couldn't be read.")))
        }
        return .success(text)
    }

    static func decodeBase64(_ s: String) -> Data? {
        var t = s.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        let pad = t.count % 4
        if pad != 0 { t += String(repeating: "=", count: 4 - pad) }
        return Data(base64Encoded: t)
    }

    static func parse(_ text: String) -> Parsed {
        var out = Parsed()

        for raw in text.split(whereSeparator: { $0.isNewline }) {
            let line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty else { continue }
            let f = line.components(separatedBy: ",")
            guard let kind = f.first?.uppercased() else { continue }
            switch kind {
            case "D":
                if let d = parseDay(f) { out.days.append(d) }
            case "W":
                if let w = parseWorkout(f) { out.workouts.append(w) }
            default:
                continue
            }
        }
        return out
    }

    private static func field(_ f: [String], _ i: Int) -> String? {
        guard i < f.count else { return nil }
        let v = f[i].trimmingCharacters(in: .whitespaces)
        return v.isEmpty ? nil : v
    }

    private static func parseDay(_ f: [String]) -> ParsedDay? {

        guard let day = field(f, 1), isValidDay(day) else { return nil }
        var d = ParsedDay(day: day)
        d.steps      = field(f, 2).flatMap { Int($0) }
        d.activeKcal = field(f, 3).flatMap { Double($0) }
        d.restingHr  = field(f, 4).flatMap { Int($0) }
        d.hrvMs      = field(f, 5).flatMap { Double($0) }
        d.avgHr      = field(f, 6).flatMap { Int($0) }
        d.asleepMin  = field(f, 7).flatMap { Double($0) }
        d.vo2max     = field(f, 8).flatMap { Double($0) }
        d.weightKg   = field(f, 9).flatMap { Double($0) }
        return d.hasAnyMetric ? d : nil
    }

    private static func parseWorkout(_ f: [String]) -> ParsedWorkout? {

        guard let startS = field(f, 1), let start = Int(startS),
              let endS = field(f, 2), let end = Int(endS),
              let sport = field(f, 3), end >= start else { return nil }
        var w = ParsedWorkout(startTs: start, endTs: end, sport: sport)
        w.durationS  = field(f, 4).flatMap { Double($0) } ?? Double(end - start)
        w.energyKcal = field(f, 5).flatMap { Double($0) }
        w.distanceM  = field(f, 6).flatMap { Double($0) }
        return w
    }

    static func isValidDay(_ s: String) -> Bool {
        let parts = s.split(separator: "-")
        guard parts.count == 3,
              parts[0].count == 4, parts[1].count == 2, parts[2].count == 2,
              parts.allSatisfy({ $0.allSatisfy(\.isNumber) }) else { return false }
        return true
    }

    static func appleDailyRows(_ days: [ParsedDay]) -> [AppleDaily] {
        days.map { d in
            AppleDaily(day: d.day, steps: d.steps, activeKcal: d.activeKcal, basalKcal: nil,
                       vo2max: d.vo2max, avgHr: d.avgHr, maxHr: nil, walkingHr: nil,
                       weightKg: d.weightKg)
        }
    }

    static func dailyMetricRows(_ days: [ParsedDay]) -> [DailyMetric] {
        days.map { d in
            DailyMetric(day: d.day,
                        totalSleepMin: d.asleepMin, efficiency: nil,
                        deepMin: nil, remMin: nil, lightMin: nil, disturbances: nil,
                        restingHr: d.restingHr, avgHrv: d.hrvMs,
                        recovery: nil, strain: nil, exerciseCount: nil,
                        spo2Pct: nil, skinTempDevC: nil, respRateBpm: nil)
        }
    }

    static func metricPointRows(_ days: [ParsedDay]) -> [MetricPoint] {
        var out: [MetricPoint] = []
        for d in days {
            func add(_ key: String, _ v: Double?) { if let v { out.append(MetricPoint(day: d.day, key: key, value: v)) } }
            add("steps", d.steps.map(Double.init))
            add("active_kcal", d.activeKcal)
            add("resting_hr", d.restingHr.map(Double.init))
            add("hrv", d.hrvMs)
            add("avg_hr", d.avgHr.map(Double.init))
            add("asleep_min", d.asleepMin)
            add("vo2max", d.vo2max)
            add("weight", d.weightKg)
        }
        return out
    }

    static func workoutRows(_ workouts: [ParsedWorkout]) -> [WorkoutRow] {
        workouts.map { w in
            WorkoutRow(startTs: w.startTs, endTs: w.endTs, sport: w.sport,
                       source: WorkoutSource.appleHealthSource,
                       durationS: w.durationS, energyKcal: w.energyKcal,
                       avgHr: nil, maxHr: nil, strain: nil,
                       distanceM: w.distanceM, zonesJSON: nil, notes: nil, steps: nil)
        }
    }

    static func prepare(url: URL) -> Result<PendingImport, Outcome> {
        let text: String
        switch decodePayload(from: url) {
        case .success(let t): text = t
        case .failure(let outcome): return .failure(outcome)
        }
        let parsed = parse(text)
        guard !parsed.isEmpty else { return .failure(.nothingToImport) }
        return .success(PendingImport(text: text, parsed: parsed))
    }

    @discardableResult
    static func ingest(url: URL, into store: WhoopStore,
                       targetSource source: String = ShortcutHealthImport.targetSource) async -> Outcome {

        guard !forbiddenSources.contains(source), source == targetSource else {
            return .rejected("Import target must be the Apple Health source, not the strap.")
        }
        let pending: PendingImport
        switch prepare(url: url) {
        case .success(let p): pending = p
        case .failure(let outcome): return outcome
        }
        return await ingest(prepared: pending, into: store, targetSource: source)
    }

    @discardableResult
    static func ingest(prepared pending: PendingImport, into store: WhoopStore,
                       targetSource source: String = ShortcutHealthImport.targetSource) async -> Outcome {
        guard !forbiddenSources.contains(source), source == targetSource else {
            return .rejected("Import target must be the Apple Health source, not the strap.")
        }
        let parsed = pending.parsed
        do {
            if !parsed.days.isEmpty {
                try await store.upsertAppleDaily(appleDailyRows(parsed.days), deviceId: source)
                try await store.upsertDailyMetrics(dailyMetricRows(parsed.days), deviceId: source)
                try await store.upsertMetricSeries(metricPointRows(parsed.days), deviceId: source)
            }
            if !parsed.workouts.isEmpty {
                try await store.upsertWorkouts(workoutRows(parsed.workouts), deviceId: source)
            }
            try? await store.checkpointWAL()
            return .imported(days: parsed.days.count, workouts: parsed.workouts.count)
        } catch {
            return .rejected(String(localized: "Import failed: \(error.localizedDescription)"))
        }
    }
}
