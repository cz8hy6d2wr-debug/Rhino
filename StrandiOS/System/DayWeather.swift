import Foundation
import CoreLocation
import StrandAnalytics

enum DayWeather {
    enum Source: String, CaseIterable { case off, city, location }

    struct Place: Codable, Equatable, Hashable {
        var name: String
        var lat: Double
        var lon: Double
    }

    private static let sourceKey = "noop.water.heat.source"
    private static let placeKey = "noop.water.heat.place"
    private static let highsKey = "noop.water.heat.highs"
    private static let fetchedKey = "noop.water.heat.fetched"

    private static let conditionsKey = "noop.water.heat.conditions"

    static var source: Source {
        get { Source(rawValue: UserDefaults.standard.string(forKey: sourceKey) ?? "") ?? .off }
        set {
            UserDefaults.standard.set(newValue.rawValue, forKey: sourceKey)
            if newValue == .off { UserDefaults.standard.removeObject(forKey: fetchedKey) }
        }
    }

    static var place: Place? {
        get { UserDefaults.standard.data(forKey: placeKey).flatMap { try? JSONDecoder().decode(Place.self, from: $0) } }
        set {
            UserDefaults.standard.set(newValue.flatMap { try? JSONEncoder().encode($0) }, forKey: placeKey)
            UserDefaults.standard.removeObject(forKey: fetchedKey)
        }
    }

    static func high(day: String) -> Double? {
        guard source != .off else { return nil }
        return highs[day]
    }

    private static var highs: [String: Double] {
        (UserDefaults.standard.dictionary(forKey: highsKey) as? [String: Double]) ?? [:]
    }

    static func conditions(day: String) -> HydrationEngine.Weather? {
        guard source != .off, let v = conditionsMap[day], v.count == 3 else { return nil }
        return HydrationEngine.Weather(meanC: v[0], humidity: v[1], altitudeM: v[2])
    }

    private static var conditionsMap: [String: [Double]] {
        (UserDefaults.standard.dictionary(forKey: conditionsKey) as? [String: [Double]]) ?? [:]
    }

    @MainActor
    static func refresh(now: Date = Date()) async -> Bool {
        guard source != .off else { return false }
        if source == .location {
            guard let c = await RoughLocation.current() else { return false }
            let rounded = Place(name: "", lat: (c.latitude * 10).rounded() / 10, lon: (c.longitude * 10).rounded() / 10)
            if place != rounded { place = rounded }
        }
        guard let place else { return false }
        let day = Repository.localDayKey(now)

        let stamp = "2|\(day)|\(place.lat)|\(place.lon)"
        guard UserDefaults.standard.string(forKey: fetchedKey) != stamp,
              let read = await fetch(place) else { return false }

        func kept<V>(_ map: [String: V]) -> [String: V] {
            map.count > 70 ? Dictionary(uniqueKeysWithValues: map.sorted { $0.key > $1.key }.prefix(70).map { ($0.key, $0.value) }) : map
        }
        var map = highs
        map[day] = read.high
        UserDefaults.standard.set(kept(map), forKey: highsKey)
        if let weather = read.weather {
            var c = conditionsMap
            c[day] = [weather.meanC, weather.humidity, weather.altitudeM]
            UserDefaults.standard.set(kept(c), forKey: conditionsKey)
        }
        UserDefaults.standard.set(stamp, forKey: fetchedKey)
        return true
    }

    private static func fetch(_ place: Place) async -> (high: Double, weather: HydrationEngine.Weather?)? {
        guard var url = URLComponents(string: "https://api.open-meteo.com/v1/forecast") else { return nil }
        url.queryItems = [
            .init(name: "latitude", value: String(format: "%.2f", place.lat)),
            .init(name: "longitude", value: String(format: "%.2f", place.lon)),
            .init(name: "daily", value: "temperature_2m_max,temperature_2m_mean,relative_humidity_2m_mean"),
            .init(name: "forecast_days", value: "1"),
            .init(name: "timezone", value: "auto"),
        ]
        guard let obj = await json(url.url),
              let daily = obj["daily"] as? [String: Any],
              let high = (daily["temperature_2m_max"] as? [Any])?.first as? Double else { return nil }
        let mean = (daily["temperature_2m_mean"] as? [Any])?.first as? Double
        let humidity = ((daily["relative_humidity_2m_mean"] as? [Any])?.first as? NSNumber)?.doubleValue
        let altitude = (obj["elevation"] as? NSNumber)?.doubleValue ?? 0
        guard let mean, let humidity else { return (high, nil) }
        return (high, HydrationEngine.Weather(meanC: mean, humidity: humidity, altitudeM: max(0, altitude)))
    }

    private static func json(_ url: URL?) async -> [String: Any]? {
        guard let url else { return nil }
        var req = URLRequest(url: url)
        req.timeoutInterval = 15
        guard let (data, response) = try? await URLSession.shared.data(for: req),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    }
}

@MainActor
final class RoughLocation: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private var done: CheckedContinuation<CLLocationCoordinate2D?, Never>?

    private static var active: RoughLocation?

    static func current() async -> CLLocationCoordinate2D? {
        let r = RoughLocation()
        active = r
        return await withCheckedContinuation { c in
            r.done = c
            r.start()
        }
    }

    private func start() {
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyReduced
        switch manager.authorizationStatus {
        case .notDetermined: manager.requestWhenInUseAuthorization()
        case .denied, .restricted: finish(nil)
        default: manager.requestLocation()
        }
    }

    private func finish(_ c: CLLocationCoordinate2D?) {
        done?.resume(returning: c)
        done = nil
        manager.delegate = nil
        Self.active = nil
    }

    nonisolated func locationManagerDidChangeAuthorization(_ m: CLLocationManager) {
        let status = m.authorizationStatus
        Task { @MainActor in
            switch status {
            case .denied, .restricted: finish(nil)
            case .authorizedWhenInUse, .authorizedAlways: manager.requestLocation()
            default: break
            }
        }
    }

    nonisolated func locationManager(_ m: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let c = locations.last?.coordinate
        Task { @MainActor in finish(c) }
    }

    nonisolated func locationManager(_ m: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in finish(nil) }
    }
}
