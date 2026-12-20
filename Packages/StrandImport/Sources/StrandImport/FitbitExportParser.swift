import Foundation

enum FitbitExportParser {

    static func parse(_ files: [String: Data]) -> (days: [WearableDailyRow], sleeps: [WearableSleepSession]) {
        var byDay: [String: WearableDailyRow] = [:]
        var sleeps: [WearableSleepSession] = []
        func day(_ key: String) -> WearableDailyRow { byDay[key] ?? WearableDailyRow(day: key) }

        for (name, data) in files {
            let base = (name as NSString).lastPathComponent
            if base.hasPrefix("sleep") || base.contains("sleep") {
                for log in WearableJSON.array(data)?.compactMap({ $0 as? [String: Any] }) ?? [] {
                    guard let session = sleepSession(log) else { continue }
                    sleeps.append(session)
                    let key = WearableJSON.str(log, "dateOfSleep") ?? WearableExportImporter.dayString(session.end)
                    var row = day(key)
                    row.totalSleepMin = row.totalSleepMin ?? session.totalSleepMin
                    row.deepMin = row.deepMin ?? session.deepMin
                    row.lightMin = row.lightMin ?? session.lightMin
                    row.remMin = row.remMin ?? session.remMin
                    row.awakeMin = row.awakeMin ?? session.awakeMin
                    row.efficiencyPct = row.efficiencyPct ?? session.efficiencyPct
                    byDay[key] = row
                }
            } else if base.hasPrefix("resting_heart_rate") || base.contains("resting_heart_rate") {
                for e in WearableJSON.array(data)?.compactMap({ $0 as? [String: Any] }) ?? [] {
                    guard let key = dayKey(WearableJSON.str(e, "dateTime")) else { continue }

                    let rhr: Int?
                    if let v = e["value"] as? [String: Any] { rhr = WearableJSON.posInt(v, "value") }
                    else { rhr = WearableJSON.posInt(e, "value") }
                    guard let rhr else { continue }
                    var row = day(key); row.restingHr = rhr; byDay[key] = row
                }
            } else if base.hasPrefix("steps") || base.contains("steps") {

                var totals: [String: Int] = [:]
                for e in WearableJSON.array(data)?.compactMap({ $0 as? [String: Any] }) ?? [] {
                    guard let key = dayKey(WearableJSON.str(e, "dateTime")),
                          let v = WearableJSON.int(e, "value"), v >= 0 else { continue }
                    totals[key, default: 0] += v
                }
                for (key, total) in totals where total > 0 {
                    var row = day(key)
                    row.steps = (row.steps ?? 0) + total
                    byDay[key] = row
                }
            }
        }
        return (Array(byDay.values), sleeps)
    }

    private static func sleepSession(_ log: [String: Any]) -> WearableSleepSession? {
        guard let start = fitbitTime(WearableJSON.str(log, "startTime")),
              let end = fitbitTime(WearableJSON.str(log, "endTime")),
              end > start else { return nil }

        var deep: Double?, light: Double?, rem: Double?, wake: Double?
        var stages: [WearableSleepStageInterval] = []
        if let levels = log["levels"] as? [String: Any] {
            if let summary = levels["summary"] as? [String: Any] {
                deep = stageMinutes(summary, "deep")
                light = stageMinutes(summary, "light")
                rem = stageMinutes(summary, "rem")
                wake = stageMinutes(summary, "wake")
            }

            if let segs = levels["data"] as? [[String: Any]] {
                for seg in segs.prefix(100_000) {
                    guard let s = fitbitTime(WearableJSON.str(seg, "dateTime")),
                          let secs = WearableJSON.posDbl(seg, "seconds"),
                          let lvl = WearableJSON.str(seg, "level") else { continue }
                    let e = s.addingTimeInterval(secs)
                    if e > s { stages.append(WearableSleepStageInterval(stage: stageName(lvl), start: s, end: e)) }
                }
            }
        }

        let asleep = WearableJSON.posDbl(log, "minutesAsleep")
        let awakeMin = wake ?? WearableJSON.posDbl(log, "minutesAwake")

        return WearableSleepSession(
            start: start,
            end: end,
            deepMin: deep,
            lightMin: light,
            remMin: rem,
            awakeMin: awakeMin,
            totalSleepMin: asleep,
            efficiencyPct: WearableJSON.posDbl(log, "efficiency"),
            avgHr: nil,
            lowestHr: nil,
            avgHrvMs: nil,
            respRateBpm: nil,
            sleepScore: nil,
            stages: stages.sorted { $0.start < $1.start })
    }

    private static func stageMinutes(_ summary: [String: Any], _ key: String) -> Double? {
        guard let obj = summary[key] as? [String: Any] else { return nil }
        return WearableJSON.posDbl(obj, "minutes")
    }

    private static func stageName(_ raw: String) -> String {
        switch raw.lowercased() {
        case "deep": return "deep"
        case "rem": return "rem"
        case "light", "asleep": return "light"
        default: return "wake"
        }
    }

    static func fitbitTime(_ raw: String?) -> Date? {
        guard let t = raw?.trimmingCharacters(in: .whitespaces), !t.isEmpty else { return nil }
        if let d = WhoopTime.parse(t, offsetMinutes: 0) { return d }
        let normalized = t.replacingOccurrences(of: "T", with: " ")
        for pattern in ["yyyy-MM-dd HH:mm:ss.SSS", "yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd HH:mm"] {
            altFormatter.dateFormat = pattern
            if let d = altFormatter.date(from: normalized) { return d }
        }
        return nil
    }

    private static func dayKey(_ raw: String?) -> String? {
        guard let t = raw?.trimmingCharacters(in: .whitespaces), !t.isEmpty else { return nil }
        if let d = fitbitTime(t) { return WearableExportImporter.dayString(d) }

        for pattern in ["MM/dd/yy HH:mm:ss", "MM/dd/yy", "yyyy-MM-dd"] {
            altFormatter.dateFormat = pattern
            if let d = altFormatter.date(from: t) { return WearableExportImporter.dayString(d) }
        }

        if t.count >= 10 { return String(t.prefix(10)) }
        return nil
    }

    private static let altFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Calendar(identifier: .gregorian)
        f.timeZone = TimeZone(identifier: "UTC")
        return f
    }()
}
