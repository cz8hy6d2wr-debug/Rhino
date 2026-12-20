import Foundation

enum DaySky {

    enum Condition: String, Codable, CaseIterable {
        case clear, partly, cloudy, fog, drizzle, rain, downpour, snow, storm

        static func from(wmo code: Int) -> Condition {
            switch code {
            case 0: .clear
            case 1, 2: .partly
            case 3: .cloudy
            case 45, 48: .fog
            case 51...57: .drizzle
            case 65, 67, 82: .downpour
            case 61...67, 80, 81: .rain
            case 71...77, 85, 86: .snow
            case 95...99: .storm
            default: .cloudy
            }
        }

        var isWet: Bool { [.drizzle, .rain, .downpour, .storm].contains(self) }

        var symbol: String {
            switch self {
            case .clear: "sun.max.fill"
            case .partly: "cloud.sun.fill"
            case .cloudy: "cloud.fill"
            case .fog: "cloud.fog.fill"
            case .drizzle: "cloud.drizzle.fill"
            case .rain: "cloud.rain.fill"
            case .downpour: "cloud.heavyrain.fill"
            case .snow: "cloud.snow.fill"
            case .storm: "cloud.bolt.rain.fill"
            }
        }
    }

    enum Light: String, Codable, CaseIterable {
        case dawn, morning, noon, evening, golden, blue, night

        var typicalSun: (altitude: Double, azimuth: Double) {
            switch self {
            case .dawn: (3, 115)
            case .morning: (18, 135)
            case .noon: (32, 180)
            case .evening: (14, 228)
            case .golden: (4, 242)
            case .blue: (-4, 250)
            case .night: (-25, 300)
            }
        }

        static func at(_ date: Date, isDay: Bool, sunrise: Date?, sunset: Date?) -> Light {
            if let sunrise, let sunset {
                let fromRise = date.timeIntervalSince(sunrise), toSet = sunset.timeIntervalSince(date)
                if fromRise >= 0 && fromRise < 45 * 60 { return .dawn }
                if toSet > 0 && toSet <= 60 * 60 { return .golden }
                if toSet <= 0 && toSet > -40 * 60 { return .blue }
                if fromRise < 0 || toSet <= 0 { return .night }
            } else if !isDay { return .night }
            switch Calendar.current.component(.hour, from: date) {
            case ..<10: return .morning
            case 10..<16: return .noon
            default: return .evening
            }
        }
    }

    struct Now: Codable, Equatable {
        let condition: Condition
        let tempC: Double
        let isDay: Bool
        let at: Date
        let place: String

        var windKmh: Double?
        var sunrise: Date?
        var sunset: Date?

        var cloudLow: Double?
        var cloudMid: Double?
        var cloudHigh: Double?
        var windFrom: Double?
        var visibilityM: Double?
        var lat: Double?
        var lon: Double?

        var precipMm: Double?

        var rainPerHour: Double? { precipMm.map { $0 * 4 } }

        var snowCm: Double?

        var snowPerHour: Double? { snowCm.map { $0 * 4 } }

        var windy: Bool { (windKmh ?? 0) >= 30 }
        var hot: Bool { tempC >= 30 }

        var layers: Clouds {
            #if DEBUG

            if let i = CommandLine.arguments.firstIndex(of: "--noop-clouds"), i + 1 < CommandLine.arguments.count {
                let v = CommandLine.arguments[i + 1].split(separator: ",").compactMap { Double($0) }.map { $0 / 100 }
                if v.count == 3 { return Clouds(low: v[0], mid: v[1], high: v[2]) }
            }
            #endif
            if let cloudLow, let cloudMid, let cloudHigh { return Clouds(low: cloudLow, mid: cloudMid, high: cloudHigh) }
            return Clouds.typical(condition)
        }

        func sun(at date: Date = Date()) -> (altitude: Double, azimuth: Double) {
            #if DEBUG
            if let i = CommandLine.arguments.firstIndex(of: "--noop-sun"), i + 1 < CommandLine.arguments.count {
                let v = CommandLine.arguments[i + 1].split(separator: ",").compactMap { Double($0) }
                if v.count == 2 { return (v[0], v[1]) }
            }
            #endif
            if let lat, let lon { return DaySky.sunPosition(at: date, lat: lat, lon: lon) }
            return light(at: date).typicalSun
        }

        func moon(at date: Date = Date()) -> DaySky.Moon {
            #if DEBUG

            if let i = CommandLine.arguments.firstIndex(of: "--noop-moon"), i + 1 < CommandLine.arguments.count {
                let v = CommandLine.arguments[i + 1].split(separator: ",").compactMap { Double($0) }
                if v.count == 3 {
                    let turn = (v[2] / 29.53).truncatingRemainder(dividingBy: 1) * 360
                    let e = turn <= 180 ? turn : 360 - turn
                    return DaySky.Moon(altitude: v[0], azimuth: v[1], illumination: (1 - cos(e * .pi / 180)) / 2,
                                       elongation: e, waxing: turn < 180)
                }
            }
            #endif
            return DaySky.moon(at: date, lat: lat ?? 37.98, lon: lon ?? 23.73)
        }

        func light(at date: Date = Date()) -> Light {
            #if DEBUG
            if let i = CommandLine.arguments.firstIndex(of: "--noop-sky"), i + 1 < CommandLine.arguments.count {
                let parts = CommandLine.arguments[i + 1].split(separator: "-").map(String.init)
                if parts.count > 1, let forced = Light(rawValue: parts[1]) { return forced }
            }
            #endif
            return .at(date, isDay: isDay, sunrise: sunrise, sunset: sunset)
        }
    }

    static let lunarEclipses: [(greatest: Date, magnitude: Double, partialMinutes: Double)] = [
        ("2026-03-03T11:34:52Z", 1.151, 207), ("2026-08-28T04:14:04Z", 0.930, 198),
        ("2028-01-12T04:14:13Z", 0.066, 56), ("2028-07-06T18:20:57Z", 0.389, 140),
        ("2028-12-31T16:53:15Z", 1.246, 209), ("2029-06-26T03:23:22Z", 1.844, 220),
        ("2029-12-20T22:43:12Z", 1.117, 213), ("2030-06-15T18:34:34Z", 0.502, 144),
    ].compactMap { raw in ISO8601DateFormatter().date(from: raw.0).map { ($0, raw.1, raw.2) } }

    static func eclipseShadow(at date: Date) -> Double {
        #if DEBUG

        if let i = CommandLine.arguments.firstIndex(of: "--noop-eclipse"), i + 1 < CommandLine.arguments.count,
           let v = Double(CommandLine.arguments[i + 1]) { return min(1, max(0, v)) }
        #endif
        for e in lunarEclipses {
            let half = e.partialMinutes * 30
            let off = abs(date.timeIntervalSince(e.greatest))
            guard off < half else { continue }

            return min(1, e.magnitude * (1 - off / half) * 1.15)
        }
        return 0
    }

    struct Clouds: Equatable {
        var low: Double
        var mid: Double
        var high: Double

        static func typical(_ c: Condition) -> Clouds {
            switch c {
            case .clear: Clouds(low: 0, mid: 0, high: 0.1)
            case .partly: Clouds(low: 0.35, mid: 0.1, high: 0.3)

            case .cloudy: Clouds(low: 0.7, mid: 0.97, high: 0.3)
            case .fog: Clouds(low: 0.9, mid: 0.3, high: 0)
            case .drizzle: Clouds(low: 0.8, mid: 0.8, high: 0.2)
            case .rain, .snow: Clouds(low: 0.9, mid: 0.9, high: 0.3)
            case .downpour, .storm: Clouds(low: 1, mid: 1, high: 0.5)
            }
        }
    }

    static func sunPosition(at date: Date, lat: Double, lon: Double) -> (altitude: Double, azimuth: Double) {
        let n = daysFromJ2000(date)
        let (long, lat0) = (sunLongitude(n), 0.0)
        return horizontal(eclipticLong: long, eclipticLat: lat0, n: n, lat: lat, lon: lon)
    }

    struct Moon: Equatable {
        var altitude: Double
        var azimuth: Double

        var illumination: Double

        var elongation: Double
        var waxing: Bool
    }

    static func moon(at date: Date, lat: Double, lon: Double) -> Moon {
        let rad = Double.pi / 180
        let n = daysFromJ2000(date)
        let l = 218.316 + 13.176396 * n
        let m = (134.963 + 13.064993 * n) * rad
        let f = (93.272 + 13.229350 * n) * rad
        let d = (297.850 + 12.190749 * n) * rad
        let ms = (357.529 + 0.98560028 * n) * rad
        let long = wrap(l + 6.289 * sin(m) + 1.274 * sin(2 * d - m) + 0.658 * sin(2 * d)
                        + 0.214 * sin(2 * m) - 0.186 * sin(ms) - 0.114 * sin(2 * f))
        let latE = 5.128 * sin(f)
        var pos = horizontal(eclipticLong: long, eclipticLat: latE, n: n, lat: lat, lon: lon)
        pos.altitude -= 0.95 * cos(pos.altitude * rad)
        let gap = wrap(long - sunLongitude(n))
        let elong = acos(cos(latE * rad) * cos(gap * rad)) / rad
        return Moon(altitude: pos.altitude, azimuth: pos.azimuth, illumination: (1 - cos(elong * rad)) / 2,
                    elongation: elong, waxing: gap < 180)
    }

    private static func wrap(_ x: Double) -> Double { let r = x.truncatingRemainder(dividingBy: 360); return r < 0 ? r + 360 : r }
    private static func daysFromJ2000(_ date: Date) -> Double { date.timeIntervalSince1970 / 86_400 + 2_440_587.5 - 2_451_545.0 }

    private static func sunLongitude(_ n: Double) -> Double {
        let anomaly = wrap(357.528 + 0.9856003 * n) * Double.pi / 180
        return wrap(280.460 + 0.9856474 * n + 1.915 * sin(anomaly) + 0.020 * sin(2 * anomaly))
    }

    static func horizontal(ra: Double, dec: Double, at date: Date, lat: Double, lon: Double) -> (altitude: Double, azimuth: Double) {
        let rad = Double.pi / 180
        let n = daysFromJ2000(date)
        let hour = (wrap(280.46061837 + 360.98564736629 * n + lon) - ra) * rad
        let d = dec * rad, phi = lat * rad
        let alt = asin(sin(phi) * sin(d) + cos(phi) * cos(d) * cos(hour))
        let az = atan2(-cos(d) * sin(hour), sin(d) * cos(phi) - cos(d) * sin(phi) * cos(hour))
        return (alt / rad, wrap(az / rad))
    }

    static func equatorial(galacticL l: Double, b: Double) -> (ra: Double, dec: Double) {
        let rad = Double.pi / 180
        let poleRA = 192.85948 * rad, poleDec = 27.12825 * rad, ncp = 122.93192 * rad
        let lr = l * rad, br = b * rad
        let dec = asin(sin(br) * sin(poleDec) + cos(br) * cos(poleDec) * cos(ncp - lr))
        let ra = poleRA + atan2(cos(br) * sin(ncp - lr), sin(br) * cos(poleDec) - cos(br) * sin(poleDec) * cos(ncp - lr))
        return (wrap(ra / rad), dec / rad)
    }

    struct Shower {
        let name: String
        let month: Int
        let day: Int
        let ra: Double
        let dec: Double

        let rate: Double
    }

    static let showers: [Shower] = [
        Shower(name: "Quadrantids", month: 1, day: 3, ra: 229.5, dec: 49.5, rate: 110),
        Shower(name: "Lyrids", month: 4, day: 22, ra: 271, dec: 34, rate: 18),
        Shower(name: "Eta Aquariids", month: 5, day: 6, ra: 338, dec: -1, rate: 50),
        Shower(name: "Perseids", month: 8, day: 12, ra: 48, dec: 57.6, rate: 100),
        Shower(name: "Orionids", month: 10, day: 21, ra: 95, dec: 15.5, rate: 20),
        Shower(name: "Leonids", month: 11, day: 17, ra: 152, dec: 21.8, rate: 15),
        Shower(name: "Geminids", month: 12, day: 14, ra: 112, dec: 32, rate: 150),
        Shower(name: "Ursids", month: 12, day: 22, ra: 217, dec: 75, rate: 10),
    ]

    static func shower(on date: Date, calendar: Calendar = .current) -> Shower? {
        #if DEBUG
        if let i = CommandLine.arguments.firstIndex(of: "--noop-shower"), i + 1 < CommandLine.arguments.count {
            return showers.first { $0.name == CommandLine.arguments[i + 1] }
        }
        #endif

        let evening = calendar.component(.hour, from: date) < 12 ? calendar.date(byAdding: .day, value: -1, to: date) ?? date : date
        let year = calendar.component(.year, from: evening)
        return showers.first { s in
            guard let peak = calendar.date(from: DateComponents(year: year, month: s.month, day: s.day)) else { return false }
            let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: peak), to: calendar.startOfDay(for: evening)).day ?? 99
            return abs(days) <= 1
        }
    }

    static func magneticLatitude(lat: Double, lon: Double) -> Double {
        let rad = Double.pi / 180
        let poleLat = 80.8 * rad, poleLon = -72.8 * rad
        let s = sin(lat * rad) * sin(poleLat) + cos(lat * rad) * cos(poleLat) * cos(lon * rad - poleLon)
        return asin(s) / rad
    }

    static func auroraReach(kp: Double, lat: Double, lon: Double) -> Double {
        abs(magneticLatitude(lat: lat, lon: lon)) - (66 - 3 * kp)
    }

    private static let kpKey = "noop.today.sky.kp"

    static var kp: Double? {
        #if DEBUG
        if let i = CommandLine.arguments.firstIndex(of: "--noop-kp"), i + 1 < CommandLine.arguments.count {
            return Double(CommandLine.arguments[i + 1])
        }
        #endif
        let v = (UserDefaults.standard.string(forKey: kpKey) ?? "").split(separator: "|").compactMap { Double($0) }
        guard v.count == 2, Date().timeIntervalSince1970 - v[1] < 3 * 3600 else { return nil }
        return v[0]
    }

    static func refreshKp(now date: Date = Date()) async {
        guard kp == nil, let url = URL(string: "https://services.swpc.noaa.gov/products/noaa-planetary-k-index-forecast.json")
        else { return }
        var req = URLRequest(url: url)
        req.timeoutInterval = 15
        guard let (data, response) = try? await URLSession.shared.data(for: req),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let rows = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
        let current = rows.last { row in
            guard let tag = row["time_tag"] as? String, let start = f.date(from: tag) else { return false }
            return start <= date
        }
        guard let value = (current?["kp"] as? NSNumber)?.doubleValue else { return }
        UserDefaults.standard.setIfChanged("\(value)|\(date.timeIntervalSince1970)", forKey: kpKey)
    }

    private static func horizontal(eclipticLong: Double, eclipticLat: Double, n: Double, lat: Double, lon: Double)
        -> (altitude: Double, azimuth: Double) {
        let rad = Double.pi / 180
        let lam = eclipticLong * rad, beta = eclipticLat * rad
        let eps = (23.439 - 0.0000004 * n) * rad
        let ra = atan2(sin(lam) * cos(eps) - tan(beta) * sin(eps), cos(lam))
        let dec = asin(sin(beta) * cos(eps) + cos(beta) * sin(eps) * sin(lam))
        let hour = wrap(280.46061837 + 360.98564736629 * n + lon) * rad - ra
        let phi = lat * rad
        let alt = asin(sin(phi) * sin(dec) + cos(phi) * cos(dec) * cos(hour))
        let az = atan2(-cos(dec) * sin(hour), sin(dec) * cos(phi) - cos(dec) * sin(phi) * cos(hour))
        return (alt / rad, wrap(az / rad))
    }

    enum Land: String, CaseIterable {
        case none, daily, mountains, hills, sea, city, forest

        static let scenes: [Land] = [.mountains, .sea, .forest, .hills, .city]

        var title: String {
            switch self {
            case .none: String(localized: "Off")
            case .daily: String(localized: "A new one each day")
            case .mountains: String(localized: "Mountains")
            case .hills: String(localized: "Hills")
            case .sea: String(localized: "Sea")
            case .city: String(localized: "City")
            case .forest: String(localized: "Forest")
            }
        }

        func scene(on date: Date = Date()) -> Land {
            guard self == .daily else { return self }
            let day = Calendar.current.ordinality(of: .day, in: .era, for: date) ?? 0
            return Self.scenes[day % Self.scenes.count]
        }
    }

    static let landKey = "noop.today.sky.land"

    static var land: Land {
        #if DEBUG
        if let i = CommandLine.arguments.firstIndex(of: "--noop-land"), i + 1 < CommandLine.arguments.count,
           let forced = Land(rawValue: CommandLine.arguments[i + 1]) { return forced }
        #endif
        return Land(rawValue: UserDefaults.standard.string(forKey: landKey) ?? "") ?? .none
    }

    static let enabledKey = "noop.today.sky"
    private static let nowKey = "noop.today.sky.now"

    static var enabled: Bool { UserDefaults.standard.bool(forKey: enabledKey) }

    static var now: Now? {
        #if DEBUG

        if let i = CommandLine.arguments.firstIndex(of: "--noop-sky"), i + 1 < CommandLine.arguments.count {
            let parts = CommandLine.arguments[i + 1].split(separator: "-").map(String.init)
            let light = parts.count > 1 ? Light(rawValue: parts[1]) ?? .noon : .noon
            var forced = Now(condition: Condition(rawValue: parts.first ?? "") ?? .clear, tempC: parts.contains("hot") ? 34 : parts.contains("cold") ? -6 : 14,
                             isDay: light != .night && light != .blue, at: Date(), place: "Athens",
                             windKmh: parts.contains("windy") ? 40 : 8)
            if let mm = parts.first(where: { $0.hasPrefix("mm") }).flatMap({ Double($0.dropFirst(2)) }) {
                forced.precipMm = mm / 4
            }

            if let cm = parts.first(where: { $0.hasPrefix("cm") }).flatMap({ Double($0.dropFirst(2)) }) {
                forced.snowCm = cm / 4
            }

            if let j = CommandLine.arguments.firstIndex(of: "--noop-place"), j + 1 < CommandLine.arguments.count {
                let v = CommandLine.arguments[j + 1].split(separator: ",").compactMap { Double($0) }
                if v.count == 2 { forced.lat = v[0]; forced.lon = v[1] }
            }
            return forced
        }
        #endif
        guard enabled, DayWeather.source != .off else { return nil }
        return UserDefaults.standard.data(forKey: nowKey).flatMap { try? JSONDecoder().decode(Now.self, from: $0) }
    }

    @MainActor
    static func refresh(now date: Date = Date()) async -> Bool {
        guard enabled, DayWeather.source != .off else { return false }

        if let last = now, last.place == DayWeather.place?.name, date.timeIntervalSince(last.at) < 30 * 60 { return false }
        _ = await DayWeather.refresh(now: date)
        await refreshKp(now: date)
        guard let place = DayWeather.place, let read = await fetch(place) else { return false }
        let kept = Now(condition: read.condition, tempC: read.tempC, isDay: read.isDay, at: date, place: place.name,
                       windKmh: read.windKmh, sunrise: read.sunrise, sunset: read.sunset,
                       cloudLow: read.low, cloudMid: read.mid, cloudHigh: read.high, windFrom: read.windFrom,
                       visibilityM: read.visibility, lat: place.lat, lon: place.lon, precipMm: read.precipitation,
                       snowCm: read.snowfall)
        UserDefaults.standard.setIfChanged(try? JSONEncoder().encode(kept), forKey: nowKey)
        return true
    }

    private struct Read {
        let condition: Condition
        let tempC: Double
        let isDay: Bool
        let windKmh: Double?
        let sunrise: Date?
        let sunset: Date?
        let low: Double?, mid: Double?, high: Double?
        let windFrom: Double?
        let visibility: Double?
        let precipitation: Double?
        let snowfall: Double?
    }

    struct ModelRead: Equatable {
        let code: Int

        let total: Double, low: Double, mid: Double, high: Double

        let precipitation: Double

        let leading: Bool
    }

    static let blendModels = ["ecmwf_ifs025", "icon_seamless", "gfs_seamless", "meteofrance_seamless", "ukmo_seamless"]

    static func blend(best: Condition, bestPrecipitation: Double?, models: [ModelRead])
        -> (condition: Condition, low: Double, mid: Double, high: Double, precipitation: Double?)? {
        guard !models.isEmpty else { return nil }
        let n = Double(models.count)
        let low = models.map(\.low).reduce(0, +) / n, mid = models.map(\.mid).reduce(0, +) / n
        let high = models.map(\.high).reduce(0, +) / n, total = models.map(\.total).reduce(0, +) / n
        func isSnow(_ c: Int) -> Bool { (71...77).contains(c) || (85...86).contains(c) }
        func isStorm(_ c: Int) -> Bool { (95...99).contains(c) }
        func isRainCode(_ c: Int) -> Bool { (51...67).contains(c) || (80...82).contains(c) }
        func votes(_ reads: [ModelRead]) -> Int { reads.reduce(0) { $0 + ($1.leading ? 2 : 1) } }
        let storm = models.filter { isStorm($0.code) }
        let snow = models.filter { isSnow($0.code) }
        let wet = models.filter { !isSnow($0.code) && !isStorm($0.code) && (isRainCode($0.code) || $0.precipitation >= 0.05) }
        let fog = models.filter { $0.code == 45 || $0.code == 48 }
        let wetPrecip = wet.isEmpty ? 0 : wet.map(\.precipitation).reduce(0, +) / Double(wet.count)
        var condition: Condition
        if best == .storm || votes(storm) >= 2 {
            condition = .storm
        } else if best == .snow || (votes(snow) >= 2 && votes(snow) >= votes(wet)) {
            condition = .snow
        } else if best == .fog {
            condition = .fog
        } else if votes(wet) >= 2 {

            let code = { (r: ModelRead) in isRainCode(r.code) ? r.code : 51 }
            let pick = wet.first(where: \.leading).map(code)
                ?? Dictionary(grouping: wet.map(code), by: { $0 }).max { $0.value.count < $1.value.count }?.key ?? 51
            condition = Condition.from(wmo: pick)
        } else if best.isWet {
            condition = best
        } else if votes(fog) >= 2 {
            condition = .fog
        } else {
            condition = total < 0.15 ? .clear : total < 0.65 ? .partly : .cloudy
        }
        let precip = condition.isWet ? max(bestPrecipitation ?? 0, wetPrecip) : bestPrecipitation
        return (condition, low, mid, high, precip)
    }

    private static func fetchModels(_ place: DayWeather.Place) async -> [ModelRead]? {
        guard var url = URLComponents(string: "https://api.open-meteo.com/v1/forecast") else { return nil }
        url.queryItems = [
            .init(name: "latitude", value: String(format: "%.2f", place.lat)),
            .init(name: "longitude", value: String(format: "%.2f", place.lon)),
            .init(name: "minutely_15", value: "weather_code,cloud_cover,cloud_cover_low,cloud_cover_mid,cloud_cover_high,precipitation"),
            .init(name: "models", value: blendModels.joined(separator: ",")),
            .init(name: "past_minutely_15", value: "1"),
            .init(name: "forecast_minutely_15", value: "1"),
            .init(name: "timezone", value: "auto"),
        ]
        guard let u = url.url else { return nil }
        var req = URLRequest(url: u)
        req.timeoutInterval = 15
        guard let (data, response) = try? await URLSession.shared.data(for: req),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rows = obj["minutely_15"] as? [String: Any] else { return nil }

        func value(_ key: String, _ model: String) -> Double? {
            ((rows["\(key)_\(model)"] as? [Any])?.first as? NSNumber)?.doubleValue
        }
        let reads = blendModels.compactMap { m -> ModelRead? in
            guard let code = value("weather_code", m) else { return nil }
            return ModelRead(code: Int(code), total: (value("cloud_cover", m) ?? 0) / 100, low: (value("cloud_cover_low", m) ?? 0) / 100,
                             mid: (value("cloud_cover_mid", m) ?? 0) / 100, high: (value("cloud_cover_high", m) ?? 0) / 100,
                             precipitation: value("precipitation", m) ?? 0, leading: m == "ecmwf_ifs025")
        }
        return reads.isEmpty ? nil : reads
    }

    private static func fetch(_ place: DayWeather.Place) async -> Read? {
        async let models = fetchModels(place)
        guard let best = await fetchBest(place) else { return nil }
        guard let reads = await models,
              let b = blend(best: best.condition, bestPrecipitation: best.precipitation, models: reads) else { return best }
        return Read(condition: b.condition, tempC: best.tempC, isDay: best.isDay, windKmh: best.windKmh,
                    sunrise: best.sunrise, sunset: best.sunset, low: b.low, mid: b.mid, high: b.high,
                    windFrom: best.windFrom, visibility: best.visibility, precipitation: b.precipitation,
                    snowfall: best.snowfall)
    }

    private static func fetchBest(_ place: DayWeather.Place) async -> Read? {
        guard var url = URLComponents(string: "https://api.open-meteo.com/v1/forecast") else { return nil }
        url.queryItems = [
            .init(name: "latitude", value: String(format: "%.2f", place.lat)),
            .init(name: "longitude", value: String(format: "%.2f", place.lon)),
            .init(name: "current", value: "temperature_2m,weather_code,is_day,wind_speed_10m,wind_direction_10m,"
                  + "cloud_cover_low,cloud_cover_mid,cloud_cover_high,visibility,precipitation,snowfall"),
            .init(name: "daily", value: "sunrise,sunset"),
            .init(name: "forecast_days", value: "1"),
            .init(name: "timezone", value: "auto"),
        ]
        guard let u = url.url else { return nil }
        var req = URLRequest(url: u)
        req.timeoutInterval = 15
        guard let (data, response) = try? await URLSession.shared.data(for: req),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let current = obj["current"] as? [String: Any],
              let temp = (current["temperature_2m"] as? NSNumber)?.doubleValue,
              let code = (current["weather_code"] as? NSNumber)?.intValue else { return nil }
        let isDay = ((current["is_day"] as? NSNumber)?.intValue ?? 1) == 1
        let wind = (current["wind_speed_10m"] as? NSNumber)?.doubleValue

        let daily = obj["daily"] as? [String: Any]
        let offset = (obj["utc_offset_seconds"] as? NSNumber)?.intValue ?? 0
        func local(_ key: String) -> Date? {
            guard let raw = (daily?[key] as? [String])?.first else { return nil }
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.dateFormat = "yyyy-MM-dd'T'HH:mm"
            f.timeZone = TimeZone(secondsFromGMT: offset)
            return f.date(from: raw)
        }
        func number(_ key: String) -> Double? { (current[key] as? NSNumber)?.doubleValue }
        return Read(condition: Condition.from(wmo: code), tempC: temp, isDay: isDay, windKmh: wind,
                    sunrise: local("sunrise"), sunset: local("sunset"),
                    low: number("cloud_cover_low").map { $0 / 100 }, mid: number("cloud_cover_mid").map { $0 / 100 },
                    high: number("cloud_cover_high").map { $0 / 100 },
                    windFrom: number("wind_direction_10m"), visibility: number("visibility"),
                    precipitation: number("precipitation"), snowfall: number("snowfall"))
    }
}
