import Foundation

public enum StrongFitNotesExport {
    public enum Format: Sendable, Equatable { case strong, fitNotes }

    public static func detect(_ data: Data) -> Format? {
        let keys = Set(CSVTable(data: data).normalizedHeaders)
        if keys.contains("set_order"), keys.contains("exercise_name"), keys.contains("workout_name") { return .strong }
        if keys.contains("exercise"), keys.contains("category"), keys.contains("date"),
           keys.contains("weight_kgs") || keys.contains("weight_lbs") || keys.contains("weight") { return .fitNotes }
        return nil
    }

    public static func workouts(data: Data, strongWeightsInPounds: Bool = false,
                                zone: TimeZone = .current) -> (workouts: [HevyCSVWorkout], skipped: Int) {
        switch detect(data) {
        case .strong: return strong(CSVTable(data: data), pounds: strongWeightsInPounds, zone: zone)
        case .fitNotes: return fitNotes(CSVTable(data: data), zone: zone)
        case nil: return ([], 0)
        }
    }

    public static func parse(data: Data, strongWeightsInPounds: Bool = false,
                             zone: TimeZone = .current) -> LiftingImportResult {
        let read = workouts(data: data, strongWeightsInPounds: strongWeightsInPounds, zone: zone)
        let sessions = read.workouts.map { w -> LiftingSession in
            let acc = LiftingImporter.HevyAccumulator(start: w.start, title: w.title, zone: zone)
            for s in w.sets {
                acc.add(exercise: s.exercise, setType: s.isWarmup ? "warmup" : s.setType, weightKg: s.weightKg, reps: s.reps)
            }
            var session = acc.session ?? LiftingSession(start: w.start, end: w.end, volumeLoadKg: 0, setCount: 0,
                                                        exerciseCount: 0, totalReps: 0, topSetKg: nil, title: w.title)
            session.end = w.end
            return session
        }.filter { $0.setCount > 0 }
        return LiftingImportResult(sessions: sessions, skipped: read.skipped,
                                   earliest: sessions.first?.start, latest: sessions.last?.start)
    }

    private static func strong(_ table: CSVTable, pounds: Bool, zone: TimeZone) -> ([HevyCSVWorkout], Int) {
        var order: [String] = []
        var byKey: [String: HevyCSVWorkout] = [:]
        var skipped = 0
        for row in table.rows {
            guard let startRaw = row.cell("date"), let start = LiftingImporter.parseDate(startRaw, zone: zone),
                  let exercise = row.cell("exercise_name") else { skipped += 1; continue }
            let title = row.cell("workout_name")
            let key = "\(title ?? "")|\(startRaw)"
            if byKey[key] == nil {
                let minutes = row.cell("duration").map(durationMinutes) ?? 0
                byKey[key] = HevyCSVWorkout(title: title, start: start,
                                            end: start.addingTimeInterval(Double(max(0, minutes)) * 60), sets: [])
                order.append(key)
            }
            let reps = LiftingImporter.boundedReps(number(row["reps"]))
            let weight = number(row["weight"]).flatMap { $0.isFinite && $0 >= 0 ? $0 : nil }
            guard (reps ?? 0) > 0 || (weight ?? 0) > 0 || (number(row["seconds"]) ?? 0) > 0,
                  !((number(row["distance"]) ?? 0) > 0 && (reps ?? 0) == 0) else { skipped += 1; continue }
            let marker = (row.cell("set_order") ?? "").uppercased()
            byKey[key]?.sets.append(HevyCSVSet(
                exercise: exercise,
                weightKg: weight.map { pounds ? $0 * LiftingImporter.lbToKg : $0 },
                reps: (reps ?? 0) > 0 ? reps : nil,
                rpe: number(row["rpe"]).flatMap { $0.isFinite && $0 > 0 && $0 <= 10 ? $0 : nil },
                isWarmup: marker == "W",
                setType: marker == "W" ? "warmup" : marker == "D" ? "dropset" : marker == "F" ? "failure" : "normal",
                note: row.cell("notes"),
                exerciseId: nil))
        }
        return finish(order, byKey, skipped)
    }

    static func durationMinutes(_ raw: String) -> Int {
        var minutes = 0.0
        for part in raw.lowercased().split(separator: " ") {
            let value = Double(part.filter { $0.isNumber || $0 == "." }) ?? 0
            if part.hasSuffix("h") { minutes += value * 60 } else if part.hasSuffix("m") { minutes += value }
            else if part.hasSuffix("s") { minutes += value / 60 }
        }
        return Int(minutes.rounded())
    }

    private static func fitNotes(_ table: CSVTable, zone: TimeZone) -> ([HevyCSVWorkout], Int) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let day = DateFormatter()
        day.locale = Locale(identifier: "en_US_POSIX")
        day.calendar = calendar
        day.timeZone = zone
        let pounds = table.normalizedHeaders.contains("weight_lbs")
        var order: [String] = []
        var byKey: [String: HevyCSVWorkout] = [:]
        var skipped = 0
        for row in table.rows {
            guard let dayRaw = row.cell("date"), let exercise = row.cell("exercise"),
                  let date = ["yyyy-MM-dd", "dd/MM/yyyy", "MM/dd/yyyy"].lazy.compactMap({ format -> Date? in
                      day.dateFormat = format; return day.date(from: dayRaw)
                  }).first,
                  let start = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: date) else { skipped += 1; continue }
            if byKey[dayRaw] == nil {
                byKey[dayRaw] = HevyCSVWorkout(title: nil, start: start, end: start, sets: [])
                order.append(dayRaw)
            }
            let reps = LiftingImporter.boundedReps(number(row["reps"]))
            let weight = number(row["weight_kgs"] ?? row["weight_lbs"] ?? row["weight"]).flatMap { $0.isFinite && $0 >= 0 ? $0 : nil }
            guard (reps ?? 0) > 0 || (weight ?? 0) > 0 else { skipped += 1; continue }
            byKey[dayRaw]?.sets.append(HevyCSVSet(
                exercise: exercise,
                weightKg: weight.map { pounds ? $0 * LiftingImporter.lbToKg : $0 },
                reps: (reps ?? 0) > 0 ? reps : nil,
                rpe: nil, isWarmup: false, setType: "normal",
                note: row.cell("comment"), exerciseId: nil))

            if let w = byKey[dayRaw] { byKey[dayRaw]?.end = w.start.addingTimeInterval(Double(w.sets.count) * 90) }
        }
        return finish(order, byKey, skipped)
    }

    private static func finish(_ order: [String], _ byKey: [String: HevyCSVWorkout], _ skipped: Int) -> ([HevyCSVWorkout], Int) {
        let out = order.compactMap { byKey[$0] }.filter { !$0.sets.isEmpty }.map { w -> HevyCSVWorkout in
            var w = w
            if w.end <= w.start { w.end = w.start.addingTimeInterval(Double(w.sets.count) * 90) }
            return w
        }
        return (out.sorted { $0.start < $1.start }, skipped)
    }

    static func number(_ raw: String?) -> Double? {
        guard var t = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty else { return nil }
        if t.contains(".") { t = t.replacingOccurrences(of: ",", with: "") } else { t = t.replacingOccurrences(of: ",", with: ".") }
        return Double(t)
    }
}
