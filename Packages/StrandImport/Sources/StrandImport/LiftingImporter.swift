import Foundation

public struct LiftingSession: Sendable, Equatable {

    public var start: Date

    public var end: Date

    public var volumeLoadKg: Double

    public var setCount: Int

    public var exerciseCount: Int

    public var totalReps: Int

    public var topSetKg: Double?

    public var title: String?

    public init(
        start: Date,
        end: Date,
        volumeLoadKg: Double,
        setCount: Int,
        exerciseCount: Int,
        totalReps: Int,
        topSetKg: Double?,
        title: String?
    ) {
        self.start = start
        self.end = end
        self.volumeLoadKg = volumeLoadKg
        self.setCount = setCount
        self.exerciseCount = exerciseCount
        self.totalReps = totalReps
        self.topSetKg = topSetKg
        self.title = title
    }

    public var durationS: Double? {
        let d = end.timeIntervalSince(start)
        return d > 0 ? d : nil
    }
}

public struct LiftingImportResult: Sendable, Equatable {

    public var sessions: [LiftingSession]

    public var skipped: Int
    public var earliest: Date?
    public var latest: Date?

    public init(sessions: [LiftingSession], skipped: Int, earliest: Date?, latest: Date?) {
        self.sessions = sessions
        self.skipped = skipped
        self.earliest = earliest
        self.latest = latest
    }

    public var sessionCount: Int { sessions.count }
}

public enum LiftingImporter {

    public static let sourceId = "lifting"

    public static let sport = "Strength Training"

    static let lbToKg = 0.45359237

    public enum Format: Sendable, Equatable { case hevyCsv, liftosaurJson }

    public static func detectFormat(data: Data) -> Format {
        for byte in data.prefix(64) {
            switch byte {
            case 0x20, 0x09, 0x0A, 0x0D, 0xEF, 0xBB, 0xBF: continue
            case UInt8(ascii: "{"), UInt8(ascii: "["): return .liftosaurJson
            default: return .hevyCsv
            }
        }
        return .hevyCsv
    }

    public static func parse(data: Data, zone: TimeZone = .current) -> LiftingImportResult {
        switch detectFormat(data: data) {
        case .hevyCsv:        return parseHevy(data: data, zone: zone)
        case .liftosaurJson:  return parseLiftosaur(data: data)
        }
    }

    public static func parseHevy(data: Data, zone: TimeZone = .current) -> LiftingImportResult {
        parseHevy(table: CSVTable(data: data), zone: zone)
    }

    public static func parseHevy(text: String, zone: TimeZone = .current) -> LiftingImportResult {
        parseHevy(table: CSVTable(text: text), zone: zone)
    }

    private static func parseHevy(table: CSVTable, zone: TimeZone) -> LiftingImportResult {

        var order: [String] = []
        var byKey: [String: HevyAccumulator] = [:]
        var skipped = 0

        for row in table.rows {
            let startRaw = row.cell("start_time", "start", "date")
            guard let startRaw, let start = parseDate(startRaw, zone: zone) else { skipped += 1; continue }

            let title = row.cell("title", "workout_name", "name")
            let exercise = row.cell("exercise_title", "exercise_name", "exercise") ?? ""
            let setType = (row.cell("set_type", "type") ?? "").lowercased()

            let weightKg: Double? = (row.double("weight_kg", "weight", "weight_kgs")
                ?? row.double("weight_lb", "weight_lbs", "weight_lbf").map { $0 * lbToKg })
                .flatMap { $0.isFinite ? $0 : nil }
            let reps = boundedReps(row.double("reps", "rep_count"))

            let key = "\(title ?? "")|\(startRaw)"
            if byKey[key] == nil {
                byKey[key] = HevyAccumulator(start: start, title: title, zone: zone)
                order.append(key)
            }
            byKey[key]?.endRaw = row.cell("end_time", "end") ?? byKey[key]?.endRaw
            byKey[key]?.add(exercise: exercise, setType: setType, weightKg: weightKg, reps: reps)
        }

        return finish(order.compactMap { byKey[$0] }, skipped: skipped)
    }

    static func hevyAccumulator(from w: [String: Any], zone: TimeZone) -> HevyAccumulator? {
        guard let startStr = w["start_time"] as? String,
              let start = parseDate(startStr, zone: zone) else { return nil }
        let rawTitle = (w["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let acc = HevyAccumulator(start: start,
                                  title: (rawTitle?.isEmpty == false) ? rawTitle : nil,
                                  zone: zone)

        acc.endRaw = w["end_time"] as? String
        for e in (w["exercises"] as? [Any]) ?? [] {
            guard let ex = e as? [String: Any] else { continue }
            let title = (ex["title"] as? String) ?? ""
            for st in (ex["sets"] as? [Any]) ?? [] {
                guard let set = st as? [String: Any] else { continue }
                acc.add(
                    exercise: title,
                    setType: ((set["type"] as? String) ?? "normal").lowercased(),
                    weightKg: jsonDouble(set["weight_kg"]),
                    reps: boundedReps(jsonDouble(set["reps"]))
                )
            }
        }
        return acc
    }

    final class HevyAccumulator {
        let start: Date
        let title: String?

        let zone: TimeZone
        var endRaw: String?
        var volume = 0.0
        var sets = 0
        var reps = 0
        var top: Double?
        var exercises = Set<String>()

        init(start: Date, title: String?, zone: TimeZone) {
            self.start = start
            self.title = title
            self.zone = zone
        }

        func add(exercise: String, setType: String, weightKg: Double?, reps: Int?) {
            if !exercise.isEmpty { exercises.insert(exercise.lowercased()) }
            if setType == "warmup" || setType == "warm_up" || setType == "warm-up" { return }
            sets += 1
            if let r = reps, r > 0 { self.reps += r }
            if let w = weightKg, w > 0 {
                top = max(top ?? 0, w)
                if let r = reps, r > 0 { volume += w * Double(r) }
            }
        }

        var session: LiftingSession? {
            guard sets > 0 else { return nil }
            let end = endRaw.flatMap { LiftingImporter.parseDate($0, zone: zone) } ?? start
            return LiftingSession(
                start: start,
                end: end >= start ? end : start,
                volumeLoadKg: volume,
                setCount: sets,
                exerciseCount: exercises.count,
                totalReps: reps,
                topSetKg: top,
                title: title
            )
        }
    }

    public static func parseHevyAPI(data: Data, zone: TimeZone = .current) -> LiftingImportResult {
        let empty = LiftingImportResult(sessions: [], skipped: 0, earliest: nil, latest: nil)
        guard let root = try? JSONSerialization.jsonObject(with: BOM.stripUTF8(data)) else { return empty }
        let raw: [Any]
        if let obj = root as? [String: Any], let list = obj["workouts"] as? [Any] {
            raw = list
        } else if let list = root as? [Any] {
            raw = list
        } else {
            return empty
        }

        var accumulators: [HevyAccumulator] = []
        var skipped = 0
        for element in raw {
            guard let w = element as? [String: Any],
                  let acc = hevyAccumulator(from: w, zone: zone) else { skipped += 1; continue }
            accumulators.append(acc)
        }

        return finish(accumulators, skipped: skipped)
    }

    static func boundedReps(_ d: Double?) -> Int? {
        guard let d, d.isFinite, d >= 0, d < 1e6 else { return nil }
        return Int(d)
    }

    public static func parseLiftosaur(data: Data) -> LiftingImportResult {

        guard let obj = try? JSONSerialization.jsonObject(with: BOM.stripUTF8(data)) else {
            return LiftingImportResult(sessions: [], skipped: 0, earliest: nil, latest: nil)
        }

        let history = liftosaurHistory(in: obj)

        var sessions: [LiftingSession] = []
        var skipped = 0
        for element in history {
            guard let record = element as? [String: Any] else { skipped += 1; continue }
            if let s = liftosaurSession(record) { sessions.append(s) } else { skipped += 1 }
        }
        return finish(sessions, skipped: skipped)
    }

    private static func liftosaurHistory(in obj: Any) -> [Any] {
        if let arr = obj as? [Any] { return arr }
        guard let dict = obj as? [String: Any] else { return [] }
        if let h = dict["history"] as? [Any] { return h }
        if let storage = dict["storage"] as? [String: Any], let h = storage["history"] as? [Any] { return h }
        return []
    }

    private static func liftosaurSession(_ record: [String: Any]) -> LiftingSession? {
        guard let start = liftosaurDate(record["startTime"] ?? record["date"] ?? record["ts"]) else { return nil }
        let end = liftosaurDate(record["endTime"]) ?? start

        var volume = 0.0
        var sets = 0
        var reps = 0
        var top: Double?
        var exercises = 0

        let entries = (record["entries"] as? [Any]) ?? []
        for case let entry as [String: Any] in entries {
            exercises += 1

            let entryUnit = (entry["unit"] as? String)?.lowercased()
            let setList = (entry["sets"] as? [Any]) ?? []
            for case let set as [String: Any] in setList {

                guard let r = liftosaurInt(set["completedReps"]), r > 0 else { continue }
                sets += 1
                reps += r
                if let w = liftosaurWeightKg(set, entryUnit: entryUnit), w > 0 {
                    top = max(top ?? 0, w)
                    volume += w * Double(r)
                }
            }
        }

        guard sets > 0 else { return nil }
        return LiftingSession(
            start: start,
            end: end >= start ? end : start,
            volumeLoadKg: volume,
            setCount: sets,
            exerciseCount: exercises,
            totalReps: reps,
            topSetKg: top,
            title: (record["programName"] as? String) ?? (record["dayName"] as? String)
        )
    }

    private static func liftosaurWeightKg(_ set: [String: Any], entryUnit: String?) -> Double? {
        let raw = set["weight"] ?? set["weightValue"]
        if let obj = raw as? [String: Any] {
            guard let v = jsonDouble(obj["value"]) else { return nil }
            let unit = (obj["unit"] as? String)?.lowercased() ?? entryUnit
            return unit == "lb" || unit == "lbs" ? v * lbToKg : v
        }
        guard let v = jsonDouble(raw) else { return nil }
        return entryUnit == "lb" || entryUnit == "lbs" ? v * lbToKg : v
    }

    static func jsonDouble(_ any: Any?) -> Double? {
        let raw: Double?
        if let d = any as? Double { raw = d }
        else if let n = any as? NSNumber { raw = n.doubleValue }
        else if let s = any as? String { raw = Double(s) }
        else { raw = nil }

        guard let raw, raw.isFinite else { return nil }
        return raw
    }

    private static func liftosaurInt(_ any: Any?) -> Int? {
        if let i = any as? Int { return i }
        if let n = any as? NSNumber { return n.intValue }

        if let d = any as? Double { return safeInt(d) }
        if let s = any as? String { return Int(s) ?? Double(s).flatMap(safeInt) }
        return nil
    }

    private static func safeInt(_ d: Double) -> Int? {
        guard d.isFinite, d >= -9e18, d <= 9e18 else { return nil }
        return Int(d)
    }

    private static func liftosaurDate(_ any: Any?) -> Date? {
        if let ms = jsonDouble(any), ms > 0 {

            return ms > 1_000_000_000_000 ? Date(timeIntervalSince1970: ms / 1000)
                                           : Date(timeIntervalSince1970: ms)
        }

        if let s = any as? String { return parseDate(s, zone: .current) }
        return nil
    }

    static func parseDate(_ raw: String, zone: TimeZone) -> Date? {
        let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return nil }

        if let d = WhoopTime.parseISOWithOffset(t) { return d }

        let fmt = hevyFormatter
        fmt.timeZone = zone
        for pattern in hevyPatterns {
            fmt.dateFormat = pattern
            if let d = fmt.date(from: t) { return d }
        }
        return nil
    }

    private static let hevyPatterns = ["d MMM yyyy, HH:mm", "yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd HH:mm", "yyyy/MM/dd HH:mm:ss", "MM/dd/yyyy HH:mm:ss"]

    private static let hevyFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Calendar(identifier: .gregorian)
        f.isLenient = false
        return f
    }()

    private static func finish(_ raw: [HevyAccumulator], skipped: Int) -> LiftingImportResult {
        var sessions = raw.compactMap { $0.session }
        let extraSkipped = raw.count - sessions.count
        sessions.sort { $0.start < $1.start }
        return LiftingImportResult(
            sessions: sessions,
            skipped: skipped + extraSkipped,
            earliest: sessions.first?.start,
            latest: sessions.last?.start
        )
    }

    private static func finish(_ raw: [LiftingSession], skipped: Int) -> LiftingImportResult {
        let sessions = raw.sorted { $0.start < $1.start }
        return LiftingImportResult(
            sessions: sessions,
            skipped: skipped,
            earliest: sessions.first?.start,
            latest: sessions.last?.start
        )
    }
}

public extension LiftingSession {

    func volumeLoadNote(title includeTitle: Bool = true) -> String {
        var parts: [String] = []
        if volumeLoadKg > 0 {
            parts.append("volume load \(LiftingImporter.groupedKg(volumeLoadKg)) kg")
        }
        parts.append("\(setCount) set\(setCount == 1 ? "" : "s")")
        if exerciseCount > 0 { parts.append("\(exerciseCount) exercise\(exerciseCount == 1 ? "" : "s")") }
        var note = "Strength · " + parts.joined(separator: " · ")
        if includeTitle, let title, !title.isEmpty { note = "\(title): " + note }
        return note
    }
}

extension LiftingImporter {

    public static func groupedKg(_ kg: Double) -> String {

        guard let n = safeInt(kg.rounded()) else { return "0" }
        return groupedFormatter.string(from: NSNumber(value: n)) ?? "\(n)"
    }
    private static let groupedFormatter: NumberFormatter = {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.locale = Locale(identifier: "en_US_POSIX")

        f.usesGroupingSeparator = true
        f.groupingSeparator = ","
        f.groupingSize = 3
        f.maximumFractionDigits = 0
        return f
    }()
}

public struct HevyCSVSet: Sendable, Equatable {
    public var exercise: String
    public var weightKg: Double?
    public var reps: Int?
    public var rpe: Double?
    public var isWarmup: Bool

    public var setType: String
    public var note: String?

    public var exerciseId: String? = nil
}

public struct HevyCSVWorkout: Sendable, Equatable {
    public var title: String?
    public var start: Date
    public var end: Date
    public var sets: [HevyCSVSet]
}

extension LiftingImporter {

    public static func hevyWorkouts(data: Data, zone: TimeZone = .current) -> [HevyCSVWorkout] {
        let table = CSVTable(data: data)
        var order: [String] = []
        var byKey: [String: HevyCSVWorkout] = [:]
        for row in table.rows {
            guard let startRaw = row.cell("start_time", "start", "date"),
                  let start = parseDate(startRaw, zone: zone) else { continue }
            let title = row.cell("title", "workout_name", "name")
            let key = "\(title ?? "")|\(startRaw)"
            if byKey[key] == nil {
                byKey[key] = HevyCSVWorkout(title: title, start: start, end: start, sets: [])
                order.append(key)
            }
            if let endRaw = row.cell("end_time", "end"), let end = parseDate(endRaw, zone: zone), end > start {
                byKey[key]?.end = end
            }
            let exercise = (row.cell("exercise_title", "exercise_name", "exercise") ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !exercise.isEmpty else { continue }
            let setType = (row.cell("set_type", "type") ?? "").lowercased()
            let weightKg: Double? = (row.double("weight_kg", "weight", "weight_kgs")
                ?? row.double("weight_lb", "weight_lbs", "weight_lbf").map { $0 * lbToKg })
                .flatMap { $0.isFinite ? $0 : nil }
            let rpe = row.double("rpe").flatMap { $0.isFinite && $0 > 0 && $0 <= 10 ? $0 : nil }
            let note = row.cell("exercise_notes").flatMap { $0.isEmpty ? nil : $0 }
            byKey[key]?.sets.append(HevyCSVSet(exercise: exercise, weightKg: weightKg,
                                               reps: boundedReps(row.double("reps", "rep_count")), rpe: rpe,
                                               isWarmup: setType == "warmup", setType: setType, note: note))
        }
        return order.compactMap { byKey[$0] }.filter { !$0.sets.isEmpty }.sorted { $0.start < $1.start }
    }
}
