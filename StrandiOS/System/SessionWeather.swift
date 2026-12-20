import Foundation
import WhoopStore

enum SessionWeather {
    struct Reading: Codable, Equatable {
        var tempC: Double
        var feelsC: Double?
        var windKmh: Double?

        var code: Int?
    }

    static let enabledKey = "noop.weather.on"
    private static let cacheKey = "noop.weather.cache"

    static func rounded(_ degrees: Double) -> Double { (degrees * 100).rounded() / 100 }

    static var enabled: Bool { UserDefaults.standard.bool(forKey: enabledKey) }

    static func cached(_ row: WorkoutRow) -> Reading? {
        cache[RouteStore.key(startTs: row.startTs, sport: row.sport)]
    }

    static func reading(for row: WorkoutRow) async -> Reading? {

        guard enabled else { return nil }
        if let hit = cached(row) { return hit }
        guard !RoutePrivacyStore.rule().hideAll,
              let route = RouteStore.load(startTs: row.startTs, sport: row.sport),
              let start = RouteMath.decode(route.polyline).first else { return nil }
        let mid = row.startTs + max(0, row.endTs - row.startTs) / 2
        guard let reading = await fetch(lat: rounded(start.lat), lon: rounded(start.lon), at: mid) else { return nil }
        var map = cache
        map[RouteStore.key(startTs: row.startTs, sport: row.sport)] = reading
        if map.count > 400 { map = Dictionary(uniqueKeysWithValues: map.sorted { $0.key > $1.key }.prefix(400).map { ($0.key, $0.value) }) }
        if let data = try? JSONEncoder().encode(map) { UserDefaults.standard.set(data, forKey: cacheKey) }
        return reading
    }

    private static var cache: [String: Reading] {
        UserDefaults.standard.data(forKey: cacheKey).flatMap { try? JSONDecoder().decode([String: Reading].self, from: $0) } ?? [:]
    }

    private static func fetch(lat: Double, lon: Double, at ts: Int) async -> Reading? {
        let day = Date(timeIntervalSince1970: TimeInterval(ts)).formatted(.iso8601.year().month().day())
        let recent = Date().timeIntervalSince1970 - Double(ts) < 80 * 86_400
        let host = recent ? "https://api.open-meteo.com/v1/forecast" : "https://archive-api.open-meteo.com/v1/archive"
        guard var url = URLComponents(string: host) else { return nil }
        url.queryItems = [
            .init(name: "latitude", value: String(format: "%.2f", lat)),
            .init(name: "longitude", value: String(format: "%.2f", lon)),
            .init(name: "hourly", value: "temperature_2m,apparent_temperature,wind_speed_10m,weather_code"),
            .init(name: "start_date", value: day), .init(name: "end_date", value: day),
            .init(name: "timezone", value: "GMT"),
        ]
        guard let u = url.url else { return nil }
        var req = URLRequest(url: u)
        req.timeoutInterval = 15
        guard let (data, response) = try? await URLSession.shared.data(for: req),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let hourly = obj["hourly"] as? [String: Any],
              let times = hourly["time"] as? [String] else { return nil }

        let hour = Calendar(identifier: .gregorian).dateComponents(in: TimeZone(identifier: "GMT")!, from: Date(timeIntervalSince1970: TimeInterval(ts)))
        let i = min(times.count - 1, max(0, (hour.hour ?? 0) + ((hour.minute ?? 0) >= 30 ? 1 : 0)))
        func value(_ key: String) -> Double? { (hourly[key] as? [Any]).flatMap { i < $0.count ? $0[i] as? Double : nil } }
        guard let temp = value("temperature_2m") else { return nil }
        return Reading(tempC: temp, feelsC: value("apparent_temperature"), windKmh: value("wind_speed_10m"),
                       code: value("weather_code").map { Int($0) })
    }

    static func sky(_ code: Int?) -> (symbol: String, word: String) {
        switch code ?? -1 {
        case 0: ("sun.max.fill", "Clear")
        case 1, 2: ("cloud.sun.fill", "Partly cloudy")
        case 3: ("cloud.fill", "Cloudy")
        case 45, 48: ("cloud.fog.fill", "Fog")
        case 51...57: ("cloud.drizzle.fill", "Drizzle")
        case 61...67, 80...82: ("cloud.rain.fill", "Rain")
        case 71...77, 85, 86: ("cloud.snow.fill", "Snow")
        case 95...99: ("cloud.bolt.rain.fill", "Thunder")
        default: ("thermometer.medium", "Weather")
        }
    }
}
