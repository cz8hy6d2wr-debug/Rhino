import Foundation

public enum OuraApiParser {

    public static func parseSleep(_ docs: [[String: Any]]) -> (periods: [OuraSleepPeriod], days: [WearableDailyRow]) {
        var periods: [OuraSleepPeriod] = []
        var byDay: [String: WearableDailyRow] = [:]

        var dayWinner: [String: (rank: Int, totalMin: Double)] = [:]

        for s in docs {
            guard let start = WhoopTime.parseISOWithOffset(WearableJSON.str(s, "bedtime_start")),
                  let end = WhoopTime.parseISOWithOffset(WearableJSON.str(s, "bedtime_end")),
                  end > start else { continue }

            if WearableJSON.str(s, "type")?.lowercased() == "deleted" { continue }

            func minutes(_ k: String) -> Double? { WearableJSON.posDbl(s, k).map { $0 / 60.0 } }

            let stages: [WearableSleepStageInterval]
            if let p30 = WearableJSON.str(s, "sleep_phase_30_sec"), !p30.isEmpty {
                stages = OuraHypnogram.decode(p30, start: start, epochSeconds: 30)
            } else if let p5 = WearableJSON.str(s, "sleep_phase_5_min"), !p5.isEmpty {
                stages = OuraHypnogram.decode(p5, start: start, epochSeconds: 300)
            } else {
                stages = []
            }

            let session = WearableSleepSession(
                start: start, end: end,
                deepMin: minutes("deep_sleep_duration"),
                lightMin: minutes("light_sleep_duration"),
                remMin: minutes("rem_sleep_duration"),
                awakeMin: minutes("awake_time"),
                totalSleepMin: minutes("total_sleep_duration"),

                efficiencyPct: WearableJSON.posDbl(s, "efficiency").map { $0 / 100.0 },
                avgHr: WearableJSON.posInt(s, "average_heart_rate"),
                lowestHr: WearableJSON.posInt(s, "lowest_heart_rate"),
                avgHrvMs: WearableJSON.posDbl(s, "average_hrv"),
                respRateBpm: WearableJSON.posDbl(s, "average_breath"),
                sleepScore: nil,
                stages: stages)

            let movement = WearableJSON.str(s, "movement_30_sec").map(OuraHypnogram.movement) ?? []
            let hr = sampleSeries(s["heart_rate"])
            periods.append(OuraSleepPeriod(session: session, movement30s: movement, hr: hr))

            let key = WearableJSON.str(s, "day") ?? WearableExportImporter.dayString(end)
            let isLongSleep = WearableJSON.str(s, "type")?.lowercased() == "long_sleep"
            let candidate = (rank: isLongSleep ? 1 : 0, totalMin: session.totalSleepMin ?? 0)
            let incumbent = dayWinner[key]
            let winsDay = incumbent.map {
                candidate.rank > $0.rank || (candidate.rank == $0.rank && candidate.totalMin > $0.totalMin)
            } ?? true
            if winsDay {
                dayWinner[key] = candidate
                var row = byDay[key] ?? WearableDailyRow(day: key)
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
        return (periods, Array(byDay.values))
    }

    static func sampleSeries(_ any: Any?) -> [OuraHRPoint] {
        guard let obj = any as? [String: Any],
              let interval = WearableJSON.dbl(obj, "interval"), interval > 0,
              let items = obj["items"] as? [Any],
              let t0 = WhoopTime.parseISOWithOffset(WearableJSON.str(obj, "timestamp")) else { return [] }
        var out: [OuraHRPoint] = []
        for (i, item) in items.enumerated() {
            guard let v = (item as? Double) ?? (item as? NSNumber)?.doubleValue, v.isFinite, v > 0 else { continue }

            let ts = t0.timeIntervalSince1970 + Double(i) * interval
            guard ts.isFinite, ts >= -9e18, ts <= 9e18, v <= 9e18 else { continue }
            out.append(OuraHRPoint(ts: Int(ts), bpm: Int(v)))
        }
        return out
    }
}
