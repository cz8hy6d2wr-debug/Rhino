import Foundation

public struct GoogleHealthDay: Equatable, Sendable {

    public var hrvMs: Double?
    public var restingHr: Int?

    public var nightlySkinC: Double?

    public var baselineSkinC: Double?

    public var spo2Pct: Double?

    public var respRateBpm: Double?
    public var steps: Int?
    public var activeKcal: Double?

    public init(hrvMs: Double? = nil, restingHr: Int? = nil, nightlySkinC: Double? = nil, baselineSkinC: Double? = nil,
                spo2Pct: Double? = nil, respRateBpm: Double? = nil, steps: Int? = nil, activeKcal: Double? = nil) {
        self.hrvMs = hrvMs; self.restingHr = restingHr
        self.nightlySkinC = nightlySkinC; self.baselineSkinC = baselineSkinC
        self.spo2Pct = spo2Pct; self.respRateBpm = respRateBpm
        self.steps = steps; self.activeKcal = activeKcal
    }

    public var skinDeviationC: Double? {
        guard let nightlySkinC, let baselineSkinC else { return nil }
        return nightlySkinC - baselineSkinC
    }
}

public enum GoogleHealthDaily {
    public static let base = "https://health.googleapis.com/v4/users/me/dataTypes"

    public enum Kind: String, CaseIterable, Sendable {
        case heartRateVariability = "daily-heart-rate-variability"
        case restingHeartRate = "daily-resting-heart-rate"
        case skinTemperature = "daily-sleep-temperature-derivations"
        case oxygenSaturation = "daily-oxygen-saturation"
        case respiratoryRate = "daily-respiratory-rate"

        var member: String {
            switch self {
            case .heartRateVariability: return "dailyHeartRateVariability"
            case .restingHeartRate: return "dailyRestingHeartRate"
            case .skinTemperature: return "dailySleepTemperatureDerivations"
            case .oxygenSaturation: return "dailyOxygenSaturation"
            case .respiratoryRate: return "dailyRespiratoryRate"
            }
        }
    }

    public static func listURL(_ kind: Kind, fromDay: String, pageToken: String? = nil) -> URL {
        let field = kind.rawValue.replacingOccurrences(of: "-", with: "_") + ".date"
        var query = [("filter", "\(field) >= \"\(fromDay)\""), ("pageSize", "1000")]
        if let pageToken { query.append(("pageToken", pageToken)) }
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        let encoded = query.map { "\($0.0)=\($0.1.addingPercentEncoding(withAllowedCharacters: allowed) ?? $0.1)" }
        return URL(string: "\(base)/\(kind.rawValue)/dataPoints?" + encoded.joined(separator: "&"))!
    }

    public static func fold(_ data: Data, kind: Kind, into days: inout [String: GoogleHealthDay]) throws -> String? {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw CocoaError(.coderReadCorrupt)
        }
        for point in root["dataPoints"] as? [[String: Any]] ?? [] {
            guard let value = point[kind.member] as? [String: Any],
                  let day = dayKey(value["date"]) else { continue }
            var entry = days[day] ?? GoogleHealthDay()
            switch kind {
            case .heartRateVariability:
                entry.hrvMs = number(value["averageHeartRateVariabilityMilliseconds"]).flatMap { $0 > 0 ? $0 : nil }
            case .restingHeartRate:
                entry.restingHr = number(value["beatsPerMinute"]).flatMap { $0 > 0 ? Int($0.rounded()) : nil }
            case .skinTemperature:
                entry.nightlySkinC = number(value["nightlyTemperatureCelsius"])
                entry.baselineSkinC = number(value["baselineTemperatureCelsius"])
            case .oxygenSaturation:
                entry.spo2Pct = number(value["averagePercentage"]).flatMap { $0 > 0 ? $0 : nil }
            case .respiratoryRate:
                entry.respRateBpm = number(value["breathsPerMinute"]).flatMap { $0 > 0 ? $0 : nil }
            }
            days[day] = entry
        }
        let next = root["nextPageToken"] as? String
        return next?.isEmpty == false ? next : nil
    }

    static func dayKey(_ any: Any?) -> String? {
        guard let d = any as? [String: Any], let y = number(d["year"]), let m = number(d["month"]),
              let dd = number(d["day"]) else { return nil }
        return String(format: "%04d-%02d-%02d", Int(y), Int(m), Int(dd))
    }

    static func number(_ any: Any?) -> Double? {
        let value: Double?
        switch any {
        case let n as NSNumber: value = n.doubleValue
        case let s as String: value = Double(s)
        default: value = nil
        }
        return value.flatMap { $0.isFinite ? $0 : nil }
    }
}
