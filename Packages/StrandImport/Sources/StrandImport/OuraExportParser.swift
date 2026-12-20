import Foundation

enum OuraExportParser {

    static func looksLikeOura(_ dict: [String: Any]) -> Bool {
        for key in ["sleep", "daily_readiness", "daily_activity", "daily_sleep", "readiness", "activity"] {
            guard let arr = categoryArray(dict, key), let first = arr.first else { continue }
            if first["bedtime_start"] != nil || first["total_sleep_duration"] != nil
                || first["contributors"] != nil || first["temperature_deviation"] != nil
                || (first["day"] != nil && (first["score"] != nil || first["steps"] != nil)) {
                return true
            }
        }
        return false
    }

    static func parse(_ files: [String: Data]) -> (days: [WearableDailyRow], sleeps: [WearableSleepSession]) {
        var byDay: [String: WearableDailyRow] = [:]
        var sleeps: [WearableSleepSession] = []

        var sleepDayWinner: [String: (rank: Int, totalMin: Double)] = [:]

        func day(_ key: String) -> WearableDailyRow { byDay[key] ?? WearableDailyRow(day: key) }

        for data in files.values {
            guard let root = WearableJSON.object(data) else { continue }

            for s in categoryArray(root, "sleep") ?? [] {
                guard let session = sleepSession(s) else { continue }
                sleeps.append(session)

                let key = WearableJSON.str(s, "day") ?? WearableExportImporter.dayString(session.end)
                let isLongSleep = WearableJSON.str(s, "type")?.lowercased() == "long_sleep"
                let candidate = (rank: isLongSleep ? 1 : 0, totalMin: session.totalSleepMin ?? 0)
                let incumbent = sleepDayWinner[key]
                let winsDay = incumbent.map {
                    candidate.rank > $0.rank || (candidate.rank == $0.rank && candidate.totalMin > $0.totalMin)
                } ?? true
                if winsDay {
                    sleepDayWinner[key] = candidate
                    var row = day(key)
                    row.totalSleepMin = session.totalSleepMin
                    row.deepMin = session.deepMin
                    row.lightMin = session.lightMin
                    row.remMin = session.remMin
                    row.awakeMin = session.awakeMin
                    row.efficiencyPct = session.efficiencyPct
                    row.avgHrvMs = session.avgHrvMs
                    row.respRateBpm = session.respRateBpm

                    row.restingHr = session.lowestHr
                    byDay[key] = row
                }
            }

            for r in categoryArray(root, "daily_readiness") ?? categoryArray(root, "readiness") ?? [] {
                guard let key = WearableJSON.str(r, "day") else { continue }
                var row = day(key)
                row.skinTempDevC = WearableJSON.dbl(r, "temperature_deviation") ?? row.skinTempDevC
                row.readinessScore = WearableJSON.posInt(r, "score") ?? row.readinessScore
                byDay[key] = row
            }

            for d in categoryArray(root, "daily_sleep") ?? [] {
                guard let key = WearableJSON.str(d, "day") else { continue }
                var row = day(key)
                row.sleepScore = WearableJSON.posInt(d, "score") ?? row.sleepScore
                byDay[key] = row
            }

            for a in categoryArray(root, "daily_activity") ?? categoryArray(root, "activity") ?? [] {
                guard let key = WearableJSON.str(a, "day") else { continue }
                var row = day(key)
                row.steps = WearableJSON.posInt(a, "steps") ?? row.steps
                row.activeKcal = WearableJSON.posDbl(a, "active_calories") ?? row.activeKcal
                row.totalKcal = WearableJSON.posDbl(a, "total_calories") ?? row.totalKcal

                row.distanceM = WearableJSON.posDbl(a, "equivalent_walking_distance") ?? row.distanceM
                byDay[key] = row
            }

            for o in categoryArray(root, "daily_spo2") ?? categoryArray(root, "spo2") ?? [] {
                guard let key = WearableJSON.str(o, "day") else { continue }
                var row = day(key)
                if let pct = o["spo2_percentage"] as? [String: Any], let avg = WearableJSON.posDbl(pct, "average") {
                    row.spo2Pct = row.spo2Pct ?? avg
                } else if let avg = WearableJSON.posDbl(o, "spo2_percentage") ?? WearableJSON.posDbl(o, "average") {
                    row.spo2Pct = row.spo2Pct ?? avg
                }
                byDay[key] = row
            }

            for v in categoryArray(root, "vo2max") ?? categoryArray(root, "vo2_max") ?? [] {
                guard let key = WearableJSON.str(v, "day") else { continue }
                var row = day(key)
                row.vo2max = WearableJSON.posDbl(v, "vo2_max") ?? WearableJSON.posDbl(v, "vo2max") ?? row.vo2max
                byDay[key] = row
            }
        }

        let csv = parseCSV(files)
        for d in csv.days {
            var row = byDay[d.day] ?? WearableDailyRow(day: d.day)
            row.totalSleepMin = row.totalSleepMin ?? d.totalSleepMin
            row.deepMin = row.deepMin ?? d.deepMin
            row.lightMin = row.lightMin ?? d.lightMin
            row.remMin = row.remMin ?? d.remMin
            row.awakeMin = row.awakeMin ?? d.awakeMin
            row.efficiencyPct = row.efficiencyPct ?? d.efficiencyPct
            row.restingHr = row.restingHr ?? d.restingHr
            row.avgHrvMs = row.avgHrvMs ?? d.avgHrvMs
            row.respRateBpm = row.respRateBpm ?? d.respRateBpm
            row.skinTempDevC = row.skinTempDevC ?? d.skinTempDevC
            row.spo2Pct = row.spo2Pct ?? d.spo2Pct
            row.vo2max = row.vo2max ?? d.vo2max
            row.steps = row.steps ?? d.steps
            row.distanceM = row.distanceM ?? d.distanceM
            row.activeKcal = row.activeKcal ?? d.activeKcal
            row.totalKcal = row.totalKcal ?? d.totalKcal
            row.readinessScore = row.readinessScore ?? d.readinessScore
            row.sleepScore = row.sleepScore ?? d.sleepScore
            byDay[d.day] = row
        }
        sleeps.append(contentsOf: csv.sleeps)

        return (Array(byDay.values), sleeps)
    }

    static func looksLikeOuraCSV(_ normalizedHeaders: [String]) -> Bool {
        let set = Set(normalizedHeaders)
        guard set.contains(where: { dateKeys.contains($0) }) else { return false }
        return set.contains(where: { ouraCSVSignalColumns.contains($0) })
    }

    private static let dateKeys: Set<String> = ["date", "day", "summary_date", "calendar_date"]

    private static let ouraCSVSignalColumns: Set<String> = [

        "total_sleep_duration", "rem_sleep_duration", "deep_sleep_duration", "light_sleep_duration",
        "sleep_efficiency", "efficiency", "average_hrv", "average_breath",
        "average_resting_heart_rate", "lowest_resting_heart_rate", "lowest_heart_rate",

        "readiness_score", "sleep_score", "respiratory_rate", "temperature_deviation",
        "active_calories", "total_calories", "equivalent_walking_distance",
        "vo2_max", "spo2_percentage", "breathing_disturbance_index", "contributors",
    ]

    static func parseCSV(_ files: [String: Data]) -> (days: [WearableDailyRow], sleeps: [WearableSleepSession]) {
        var byDay: [String: WearableDailyRow] = [:]
        var sleeps: [WearableSleepSession] = []

        var sleepDayWinner: [String: (rank: Int, totalMin: Double)] = [:]

        for data in files.values {
            let table = CSVTable(data: data)
            guard looksLikeOuraCSV(table.normalizedHeaders) else { continue }
            for cells in table.rows {
                guard let key = cells.cell("date", "day", "summary_date", "calendar_date")
                    .map(normalizeDayKey) else { continue }

                if cells.cell("type")?.lowercased() == "deleted" { continue }

                var row = byDay[key] ?? WearableDailyRow(day: key)

                func minutes(_ keys: String...) -> Double? {
                    for k in keys { if let v = cells.double(k), v > 0 { return v / 60.0 } }
                    return nil
                }
                let total = minutes("total_sleep_duration", "total_sleep")
                let deep = minutes("deep_sleep_duration", "deep_sleep")
                let light = minutes("light_sleep_duration", "light_sleep")
                let rem = minutes("rem_sleep_duration", "rem_sleep")
                let awake = minutes("awake_time", "awake_duration", "time_awake")
                let efficiency = cells.double("sleep_efficiency", "efficiency").flatMap { $0 > 0 ? $0 : nil }
                let restingHr = cells.double("average_resting_heart_rate", "resting_heart_rate")
                    ?? cells.double("lowest_resting_heart_rate", "lowest_heart_rate")
                let hrv = cells.double("average_hrv", "hrv").flatMap { $0 > 0 ? $0 : nil }

                let resp = cells.double("respiratory_rate", "average_breath").flatMap { $0 > 0 ? $0 : nil }

                let hasSleepFields = total != nil || deep != nil || light != nil || rem != nil
                    || awake != nil || efficiency != nil || (restingHr.map { $0 > 0 } ?? false)
                    || hrv != nil || resp != nil
                if hasSleepFields {

                    let isLongSleep = cells.cell("type")?.lowercased() == "long_sleep"
                    let candidate = (rank: isLongSleep ? 1 : 0, totalMin: total ?? 0)
                    let incumbent = sleepDayWinner[key]
                    let winsDay = incumbent.map {
                        candidate.rank > $0.rank || (candidate.rank == $0.rank && candidate.totalMin > $0.totalMin)
                    } ?? true
                    if winsDay {
                        sleepDayWinner[key] = candidate
                        row.totalSleepMin = total
                        row.deepMin = deep
                        row.lightMin = light
                        row.remMin = rem
                        row.awakeMin = awake
                        row.efficiencyPct = efficiency
                        row.avgHrvMs = hrv
                        row.respRateBpm = resp
                        row.restingHr = restingHr.flatMap { $0 > 0 ? Int($0) : nil }
                    }
                }
                if let temp = cells.double("temperature_deviation", "skin_temperature_deviation") {
                    row.skinTempDevC = row.skinTempDevC ?? temp
                }

                if let spo2 = cells.double("spo2_percentage", "spo2", "blood_oxygen", "average_spo2"), spo2 > 0 {
                    row.spo2Pct = row.spo2Pct ?? spo2
                }

                if let v = cells.double("vo2_max", "vo2max"), v > 0 { row.vo2max = row.vo2max ?? v }
                if let steps = cells.double("steps"), steps >= 0 { row.steps = row.steps ?? Int(steps) }
                if let kcal = cells.double("active_calories", "activity_burn", "active_burn"), kcal > 0 {
                    row.activeKcal = row.activeKcal ?? kcal
                }
                if let total = cells.double("total_calories", "total_burn"), total > 0 {
                    row.totalKcal = row.totalKcal ?? total
                }

                if let dist = cells.double("equivalent_walking_distance", "distance_m"), dist > 0 {
                    row.distanceM = row.distanceM ?? dist
                }

                if let r = cells.double("readiness_score", "readiness"), r > 0 {
                    row.readinessScore = row.readinessScore ?? Int(r)
                }
                if let s = cells.double("sleep_score"), s > 0 { row.sleepScore = row.sleepScore ?? Int(s) }
                if let bare = cells.double("score"), bare > 0 {
                    let isReadiness = cells.cell("temperature_deviation") != nil
                    let isSleepScore = !isReadiness && total == nil
                        && cells.cell("steps") == nil && cells.cell("contributors") != nil
                    if isReadiness {
                        row.readinessScore = row.readinessScore ?? Int(bare)
                    } else if isSleepScore {
                        row.sleepScore = row.sleepScore ?? Int(bare)
                    }
                }

                byDay[key] = row

                if let start = WhoopTime.parseISOWithOffset(cells.cell("bedtime_start", "sleep_start")),
                   let end = WhoopTime.parseISOWithOffset(cells.cell("bedtime_end", "sleep_end")),
                   end > start {
                    sleeps.append(WearableSleepSession(
                        start: start, end: end,
                        deepMin: deep, lightMin: light, remMin: rem, awakeMin: awake,
                        totalSleepMin: total, efficiencyPct: efficiency,
                        avgHr: nil,
                        lowestHr: restingHr.flatMap { $0 > 0 ? Int($0) : nil },
                        avgHrvMs: hrv,
                        respRateBpm: resp,
                        sleepScore: nil, stages: []))
                }
            }
        }

        return (Array(byDay.values), sleeps)
    }

    private static func normalizeDayKey(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespaces)

        if trimmed.count >= 10 {
            let head = String(trimmed.prefix(10))
            if head.count == 10, head[head.index(head.startIndex, offsetBy: 4)] == "-" { return head }
        }
        return trimmed
    }

    private static func categoryArray(_ root: [String: Any], _ key: String) -> [[String: Any]]? {
        if let arr = root[key] as? [[String: Any]] { return arr }
        if let wrap = root[key] as? [String: Any], let arr = wrap["data"] as? [[String: Any]] { return arr }
        return nil
    }

    private static func sleepSession(_ s: [String: Any]) -> WearableSleepSession? {

        if let type = WearableJSON.str(s, "type")?.lowercased(), type == "deleted" { return nil }
        guard let start = WhoopTime.parse(WearableJSON.str(s, "bedtime_start"), offsetMinutes: 0),
              let end = WhoopTime.parse(WearableJSON.str(s, "bedtime_end"), offsetMinutes: 0),
              end > start else { return nil }

        func min(_ k: String) -> Double? { WearableJSON.posDbl(s, k).map { $0 / 60.0 } }

        return WearableSleepSession(
            start: start,
            end: end,
            deepMin: min("deep_sleep_duration"),
            lightMin: min("light_sleep_duration"),
            remMin: min("rem_sleep_duration"),
            awakeMin: min("awake_time"),
            totalSleepMin: min("total_sleep_duration"),
            efficiencyPct: WearableJSON.posDbl(s, "efficiency"),
            avgHr: WearableJSON.posInt(s, "average_heart_rate"),
            lowestHr: WearableJSON.posInt(s, "lowest_heart_rate"),
            avgHrvMs: WearableJSON.posDbl(s, "average_hrv"),
            respRateBpm: WearableJSON.posDbl(s, "average_breath"),
            sleepScore: nil,
            stages: [])
    }
}
