import Foundation

public enum GoogleHealthSync {
    public static let base = GoogleHealthDaily.base

    public static let wearables = "users/me/dataSourceFamilies/google-wearables"
    public static let pairedDevicesURL = URL(string: "https://health.googleapis.com/v4/users/me/pairedDevices")!

    public static let heartRateWindowDays = 14

    public static let dayTotalWindowDays = 90

    public enum Scope: String, CaseIterable, Sendable {
        case metrics = "https://www.googleapis.com/auth/googlehealth.health_metrics_and_measurements.readonly"
        case sleep = "https://www.googleapis.com/auth/googlehealth.sleep.readonly"
        case activity = "https://www.googleapis.com/auth/googlehealth.activity_and_fitness.readonly"

        case settings = "https://www.googleapis.com/auth/googlehealth.settings.readonly"
    }

    public static let dayTotalTypes = ["steps", "active-energy-burned"]

    public static func sleepURL(fromDay: String, pageToken: String? = nil) -> URL {
        var query = [("filter", "sleep.interval.civil_end_time >= \"\(fromDay)\""), ("pageSize", "25"),
                     ("dataSourceFamily", wearables)]
        if let pageToken { query.append(("pageToken", pageToken)) }
        return URL(string: "\(base)/sleep/dataPoints:reconcile?" + encoded(query))!
    }

    public static let heartRateURL = URL(string: "\(base)/heart-rate/dataPoints:rollUp")!

    public static func heartRateBody(from: Date, to: Date, pageToken: String? = nil) -> Data {
        var body: [String: Any] = ["range": ["startTime": rfc3339(from), "endTime": rfc3339(to)],
                                   "windowSize": "60s", "pageSize": 10_000, "dataSourceFamily": wearables]
        if let pageToken { body["pageToken"] = pageToken }
        return (try? JSONSerialization.data(withJSONObject: body, options: [.sortedKeys])) ?? Data()
    }

    public static func dayTotalURL(_ type: String) -> URL {
        URL(string: "\(base)/\(type)/dataPoints:dailyRollUp")!
    }

    public static func dayTotalBody(fromDay: String, toDay: String, pageToken: String? = nil) -> Data {
        guard let start = civil(fromDay), let lastDay = date(day: toDay),
              let end = civil(dayString(lastDay.addingTimeInterval(36 * 3_600))) else { return Data() }
        var body: [String: Any] = ["range": ["start": start, "end": end], "windowSizeDays": 1, "pageSize": 1_000,
                                   "dataSourceFamily": wearables]
        if let pageToken { body["pageToken"] = pageToken }
        return (try? JSONSerialization.data(withJSONObject: body, options: [.sortedKeys])) ?? Data()
    }

    public struct Night: Equatable, Sendable {
        public var session: WearableSleepSession

        public var isMain: Bool
    }

    public static func nights(_ data: Data) throws -> (nights: [Night], next: String?) {
        let root = try object(data)
        var out: [Night] = []
        for point in root["dataPoints"] as? [[String: Any]] ?? [] {
            guard let sleep = point["sleep"] as? [String: Any],
                  let interval = sleep["interval"] as? [String: Any],
                  let start = date(rfc: interval["startTime"]), let end = date(rfc: interval["endTime"]),
                  end > start else { continue }
            let stages: [WearableSleepStageInterval] = (sleep["stages"] as? [[String: Any]] ?? []).compactMap { s -> WearableSleepStageInterval? in
                guard let name = stageName(s["type"]), let a = date(rfc: s["startTime"]), let b = date(rfc: s["endTime"]),
                      b > a else { return nil }
                return WearableSleepStageInterval(stage: name, start: a, end: b)
            }.sorted { $0.start < $1.start }
            let summary = sleep["summary"] as? [String: Any] ?? [:]
            func minutes(_ names: Set<String>) -> Double? {
                let total = stages.filter { names.contains($0.stage) }.reduce(0.0) { $0 + $1.end.timeIntervalSince($1.start) }
                return stages.isEmpty ? nil : total / 60
            }
            let asleep = GoogleHealthDaily.number(summary["minutesAsleep"]) ?? minutes(["light", "deep", "rem"])
            let inPeriod = GoogleHealthDaily.number(summary["minutesInSleepPeriod"]) ?? end.timeIntervalSince(start) / 60
            let meta = sleep["metadata"] as? [String: Any] ?? [:]
            let session = WearableSleepSession(
                start: start, end: end, deepMin: minutes(["deep"]), lightMin: minutes(["light"]), remMin: minutes(["rem"]),
                awakeMin: GoogleHealthDaily.number(summary["minutesAwake"]) ?? minutes(["wake"]),
                totalSleepMin: asleep,
                efficiencyPct: asleep.flatMap { inPeriod > 0 ? min(100, $0 / inPeriod * 100) : nil },
                stages: stages)
            out.append(Night(session: session, isMain: meta["mainSleep"] as? Bool ?? false))
        }
        return (out.sorted { $0.session.start < $1.session.start }, nextToken(root))
    }

    public static func heartRate(_ data: Data) throws -> (points: [WearableHeartPoint], next: String?) {
        let root = try object(data)
        let points: [WearableHeartPoint] = (root["rollupDataPoints"] as? [[String: Any]] ?? []).compactMap { p -> WearableHeartPoint? in
            guard let start = date(rfc: p["startTime"]), let hr = p["heartRate"] as? [String: Any],
                  let bpm = GoogleHealthDaily.number(hr["beatsPerMinuteAvg"]), bpm > 0 else { return nil }
            return WearableHeartPoint(ts: Int(start.timeIntervalSince1970), bpm: Int(bpm.rounded()))
        }
        return (points.sorted { $0.ts < $1.ts }, nextToken(root))
    }

    public static func dayTotals(_ data: Data, type: String, into days: inout [String: GoogleHealthDay]) throws -> String? {
        let root = try object(data)
        for p in root["rollupDataPoints"] as? [[String: Any]] ?? [] {
            guard let civil = p["civilStartTime"] as? [String: Any], let day = GoogleHealthDaily.dayKey(civil["date"])
            else { continue }
            var entry = days[day] ?? GoogleHealthDay()
            switch type {
            case "steps":
                entry.steps = (p["steps"] as? [String: Any]).flatMap { GoogleHealthDaily.number($0["countSum"]) }
                    .map { Int($0.rounded()) }
            case "active-energy-burned":
                entry.activeKcal = (p["activeEnergyBurned"] as? [String: Any]).flatMap { GoogleHealthDaily.number($0["kcalSum"]) }
            default:
                continue
            }
            days[day] = entry
        }
        return nextToken(root)
    }

    public struct Device: Equatable, Sendable {
        public var model: String?

        public var batteryLevel: Int?

        public var batteryStatus: String?

        public var lastSync: Date?
        public var isTracker: Bool
    }

    public static func devices(_ data: Data) throws -> [Device] {
        let root = try object(data)
        return (root["pairedDevices"] as? [[String: Any]] ?? []).map { d -> Device in
            Device(model: (d["deviceVersion"] as? String).flatMap { $0.isEmpty ? nil : $0 },
                   batteryLevel: GoogleHealthDaily.number(d["batteryLevel"]).map { Int($0.rounded()) },
                   batteryStatus: (d["batteryStatus"] as? String).flatMap { $0.isEmpty ? nil : $0 },
                   lastSync: date(rfc: d["lastSyncTime"]), isTracker: d["deviceType"] as? String == "TRACKER")
        }
    }

    static func stageName(_ any: Any?) -> String? {
        switch (any as? String)?.uppercased() {
        case "LIGHT", "ASLEEP": return "light"
        case "DEEP": return "deep"
        case "REM": return "rem"
        case "AWAKE", "RESTLESS": return "wake"
        default: return nil
        }
    }

    private static func object(_ data: Data) throws -> [String: Any] {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw CocoaError(.coderReadCorrupt)
        }
        return root
    }

    private static func nextToken(_ root: [String: Any]) -> String? {
        let next = root["nextPageToken"] as? String
        return next?.isEmpty == false ? next : nil
    }

    private static func encoded(_ query: [(String, String)]) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return query.map { "\($0.0)=\($0.1.addingPercentEncoding(withAllowedCharacters: allowed) ?? $0.1)" }
            .joined(separator: "&")
    }

    static func rfc3339(_ date: Date) -> String {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f.string(from: date)
    }

    private final class RFCFormatters: @unchecked Sendable {
        let fractional: ISO8601DateFormatter = {
            let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]; return f
        }()
        let whole: ISO8601DateFormatter = {
            let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime]; return f
        }()
    }
    private static let rfc = RFCFormatters()

    static func date(rfc any: Any?) -> Date? {
        guard let s = any as? String else { return nil }
        return rfc.fractional.date(from: s) ?? rfc.whole.date(from: s)
    }

    static func dayString(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"; f.timeZone = .current
        return f.string(from: date)
    }

    static func date(day: String) -> Date? {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"; f.timeZone = .current
        return f.date(from: day)
    }

    static func civil(_ day: String) -> [String: Any]? {
        let parts = day.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return ["date": ["year": parts[0], "month": parts[1], "day": parts[2]], "time": ["hours": 0]]
    }
}
