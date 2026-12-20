import Foundation
import ZIPFoundation
import WhoopStore

public enum WhoopCsvExporter {

    static func field(_ raw: String?) -> String {
        guard let raw, !raw.isEmpty else { return "" }
        var safe = raw
        if let first = safe.unicodeScalars.first, "=+-@\t\r".unicodeScalars.contains(first) {
            safe = "'" + safe
        }
        guard safe.contains(",") || safe.contains("\"") || safe.contains("\n") || safe.contains("\r") else {
            return safe
        }
        return "\"" + safe.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    static func num(_ v: Double?) -> String {
        guard let v else { return "" }
        return v == v.rounded() && abs(v) < 1e12 ? String(Int64(v)) : String(v)
    }

    static func num(_ v: Int?) -> String { v.map(String.init) ?? "" }

    private static let utcFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(secondsFromGMT: 0)
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return f
    }()

    static func utc(_ ts: Int) -> String {
        utcFormatter.string(from: Date(timeIntervalSince1970: TimeInterval(ts)))
    }

    struct StageMinutes {
        var light: Double?, deep: Double?, rem: Double?, awake: Double?

        var asleep: Double? {
            if light == nil && deep == nil && rem == nil { return nil }
            return (light ?? 0) + (deep ?? 0) + (rem ?? 0)
        }
    }

    static func stageMinutes(_ stagesJSON: String?) -> StageMinutes {
        let none = StageMinutes(light: nil, deep: nil, rem: nil, awake: nil)
        guard let stagesJSON, let data = stagesJSON.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) else { return none }

        if let dict = obj as? [String: Any] {
            func g(_ k: String) -> Double? { (dict[k] as? NSNumber)?.doubleValue }
            return StageMinutes(light: g("light"), deep: g("deep"), rem: g("rem"),
                                awake: g("awake") ?? g("wake"))
        }

        guard let arr = obj as? [[String: Any]] else { return none }
        var l = 0.0, d = 0.0, r = 0.0, a = 0.0
        var any = false
        for seg in arr {
            let stage = (seg["stage"] as? String)?.lowercased() ?? ""
            let minutes: Double
            if let m = (seg["min"] as? NSNumber)?.doubleValue {
                minutes = m
            } else if let s = (seg["start"] as? NSNumber)?.doubleValue,
                      let e = (seg["end"] as? NSNumber)?.doubleValue {
                minutes = (e - s) / 60.0
            } else {
                continue
            }
            any = true
            switch stage {
            case "light":         l += minutes
            case "deep", "sws":   d += minutes
            case "rem":           r += minutes
            case "awake", "wake": a += minutes
            default:              break
            }
        }
        return any ? StageMinutes(light: l, deep: d, rem: r, awake: a) : none
    }

    static func zonePercents(_ zonesJSON: String?) -> [Double]? {
        guard let zonesJSON, let data = zonesJSON.data(using: .utf8),
              let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        else { return nil }
        let p = (1...5).map { i -> Double in
            ((obj["z\(i)"] ?? obj["zone\(i)"]) as? NSNumber)?.doubleValue ?? 0
        }
        return p.contains(where: { $0 > 0 }) ? p : nil
    }

    public static func cyclesCSV(days: [DailyMetric],
                                 series: [String: [String: Double]],
                                 sourceByDay: [String: String] = [:]) -> String {
        var out = "Cycle start time,Cycle end time,Cycle timezone,Recovery score %,"
            + "Resting heart rate (bpm),Heart rate variability (ms),Skin temp (celsius),"
            + "Blood oxygen %,Day Strain,Energy burned (cal),Max HR (bpm),Average HR (bpm),"
            + "Sleep onset,Wake onset,Sleep performance %,Respiratory rate (rpm),"
            + "Asleep duration (min),In bed duration (min),Light sleep duration (min),"
            + "Deep (SWS) duration (min),REM duration (min),Awake duration (min),"
            + "Sleep efficiency %,Sleep consistency %,Sleep need (min),Sleep debt (min),Source\r\n"
        for d in days.sorted(by: { $0.day < $1.day }) {
            let s = series[d.day] ?? [:]
            let cols: [String] = [
                d.day + " 00:00:00", "", "UTC+00:00",

                num(d.recovery), num(d.restingHr), num(d.avgHrv),
                num(d.skinTempC ?? d.skinTempDevC.flatMap { $0 >= 20 ? $0 : nil }), num(d.spo2Pct),

                num(WhoopExportImporter.whoopDayStrainFromEffort(d.strain)), num(s["energy_kcal"]), num(s["max_hr"]), num(s["avg_hr"]),
                "", "",
                num(s["sleep_performance"]), num(d.respRateBpm), num(d.totalSleepMin), num(s["in_bed_min"]),
                num(d.lightMin), num(d.deepMin), num(d.remMin),

                num(s["awake_min"]),

                num(WhoopExportImporter.whoopEfficiencyPctFromFraction(d.efficiency)), num(s["sleep_consistency"]), num(s["sleep_need_min"]),
                num(s["sleep_debt_min"]),
                field(sourceByDay[d.day]),
            ]
            out += cols.joined(separator: ",") + "\r\n"
        }
        return out
    }

    public static func sleepsCSV(_ sessions: [CachedSleepSession],
                                 cycleStart: (CachedSleepSession) -> String,
                                 sourceBySession: (CachedSleepSession) -> String = { _ in "" }) -> String {
        var out = "Cycle start time,Sleep onset,Wake onset,Cycle timezone,Nap,Sleep performance %,"
            + "Respiratory rate (rpm),Asleep duration (min),In bed duration (min),"
            + "Light sleep duration (min),Deep (SWS) duration (min),REM duration (min),"
            + "Awake duration (min),Sleep efficiency %,Sleep consistency %,"
            + "Sleep need (min),Sleep debt (min),Source\r\n"
        for s in sessions.sorted(by: { $0.startTs < $1.startTs }) {
            let stages = stageMinutes(s.stagesJSON)
            let inBedMin: Double? = s.endTs > s.startTs ? Double(s.endTs - s.startTs) / 60.0 : nil
            let cols: [String] = [
                cycleStart(s), utc(s.startTs), utc(s.endTs), "UTC+00:00",

                "false", "", "",
                num(stages.asleep), num(inBedMin),
                num(stages.light), num(stages.deep), num(stages.rem), num(stages.awake),
                num(WhoopExportImporter.whoopEfficiencyPctFromFraction(s.efficiency)), "", "", "",
                field(sourceBySession(s)),
            ]
            out += cols.joined(separator: ",") + "\r\n"
        }
        return out
    }

    public static func workoutsCSV(_ rows: [WorkoutRow],
                                   sourceLabel: (WorkoutRow) -> String = { _ in "" }) -> String {
        var out = "Cycle start time,Workout start time,Workout end time,Cycle timezone,"
            + "Activity name,Activity Strain,Energy burned (cal),Max HR (bpm),"
            + "Average HR (bpm),HR Zone 1 %,HR Zone 2 %,HR Zone 3 %,HR Zone 4 %,"
            + "HR Zone 5 %,Distance (meters),Source\r\n"
        for w in rows.sorted(by: { $0.startTs < $1.startTs }) {
            let zones = zonePercents(w.zonesJSON)
            let cols: [String] = [
                utc(w.startTs), utc(w.startTs), utc(w.endTs), "UTC+00:00",
                field(w.sport), num(WhoopExportImporter.whoopDayStrainFromEffort(w.strain)), num(w.energyKcal), num(w.maxHr), num(w.avgHr),
                num(zones?[0]), num(zones?[1]), num(zones?[2]), num(zones?[3]), num(zones?[4]),
                num(w.distanceM),
                field(sourceLabel(w)),
            ]
            out += cols.joined(separator: ",") + "\r\n"
        }
        return out
    }

    public static func journalCSV(_ rows: [JournalEntry]) -> String {
        var out = "Cycle start time,Cycle timezone,Question text,Answered yes/no,Notes\r\n"
        for e in rows.sorted(by: { ($0.day, $0.question) < ($1.day, $1.question) }) {
            let cols: [String] = [
                e.day + " 00:00:00", "UTC+00:00", field(e.question),
                e.answeredYes ? "true" : "false",
                field(e.notes),
            ]
            out += cols.joined(separator: ",") + "\r\n"
        }
        return out
    }

    public static func metricSeriesJSON(_ points: [String: [MetricPoint]]) -> Data {
        var rows: [[String: Any]] = []
        for deviceId in points.keys.sorted() {
            for p in (points[deviceId] ?? []).sorted(by: { ($0.day, $0.key) < ($1.day, $1.key) }) {
                rows.append(["deviceId": deviceId, "day": p.day, "key": p.key, "value": p.value])
            }
        }
        return (try? JSONSerialization.data(withJSONObject: rows,
                                            options: [.prettyPrinted, .sortedKeys])) ?? Data("[]".utf8)
    }

    public static func writeArchive(entries: [(name: String, data: Data)], to url: URL) throws {
        let archive = try Archive(url: url, accessMode: .create)
        for e in entries {
            try archive.addEntry(with: e.name, type: .file,
                                 uncompressedSize: Int64(e.data.count),
                                 provider: { position, size in
                                     e.data.subdata(in: Int(position)..<(Int(position) + size))
                                 })
        }
    }
}
