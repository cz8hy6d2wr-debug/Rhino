import Foundation

private func activityDistanceText(_ distanceM: Double) -> String {
    let km = distanceM / 1000.0
    return km >= 10
        ? String(format: "%.0f km", km.rounded(.toNearestOrAwayFromZero))
        : String(format: "%.2f km", km)
}

public struct ActivityFile: Sendable, Equatable {

    public enum Kind: String, Sendable, Equatable { case gpx, tcx, fit }

    public var kind: Kind

    public var start: Date

    public var end: Date

    public var sport: String?

    public var distanceM: Double?

    public var energyKcal: Double?

    public var steps: Int?

    public var avgHr: Int?

    public var maxHr: Int?

    public var ascentM: Double?

    public var gpsPointCount: Int

    public var hrSampleCount: Int

    public var route: [RoutePoint]

    public var hrSamples: [ActivityHRSample]

    public init(
        kind: Kind,
        start: Date,
        end: Date,
        sport: String? = nil,
        distanceM: Double? = nil,
        energyKcal: Double? = nil,
        steps: Int? = nil,
        avgHr: Int? = nil,
        maxHr: Int? = nil,
        ascentM: Double? = nil,
        gpsPointCount: Int = 0,
        hrSampleCount: Int = 0,
        route: [RoutePoint] = [],
        hrSamples: [ActivityHRSample] = []
    ) {
        self.kind = kind
        self.start = start
        self.end = end
        self.sport = sport
        self.distanceM = distanceM
        self.energyKcal = energyKcal
        self.steps = steps
        self.avgHr = avgHr
        self.maxHr = maxHr
        self.ascentM = ascentM
        self.gpsPointCount = gpsPointCount
        self.hrSampleCount = hrSampleCount
        self.route = route
        self.hrSamples = hrSamples
    }

    public var durationS: Double? {
        let d = end.timeIntervalSince(start)
        return d > 0 ? d : nil
    }

    public func importNote() -> String {
        var parts: [String] = ["Imported \(kind.rawValue.uppercased())"]
        if let d = distanceM, d > 0 {
            parts.append(activityDistanceText(d))
        }
        if gpsPointCount > 0 { parts.append("\(gpsPointCount) GPS points") }
        if hrSampleCount > 0 { parts.append("\(hrSampleCount) HR samples") }
        if let steps, steps > 0 { parts.append("\(steps) steps") }
        return parts.joined(separator: " · ")
    }
}

public struct RoutePoint: Sendable, Equatable {
    public var lat: Double
    public var lon: Double
    public init(lat: Double, lon: Double) {
        self.lat = lat
        self.lon = lon
    }
}

public struct ActivityHRSample: Sendable, Equatable {

    public var ts: Int

    public var bpm: Int
    public init(ts: Int, bpm: Int) {
        self.ts = ts
        self.bpm = bpm
    }
}

public struct ActivityFileImportResult: Sendable, Equatable {

    public var activity: ActivityFile?

    public var kind: ActivityFile.Kind

    public var skipped: Int

    public init(activity: ActivityFile?, kind: ActivityFile.Kind, skipped: Int) {
        self.activity = activity
        self.kind = kind
        self.skipped = skipped
    }

    public var hasActivity: Bool { activity != nil }
}

public enum ActivityFileImporter {

    public static let sourceId = "activity-file"

    public static let maxBytes = 128 << 20

    static let maxPoints = 1_000_000

    public enum Format: Sendable, Equatable { case gpx, tcx, fit, unknown }

    public static func detectFormat(filename: String?, data: Data) -> Format {

        if let filename, let dot = filename.lastIndex(of: ".") {
            let ext = filename[filename.index(after: dot)...].lowercased()
            switch ext {
            case "gpx": return .gpx
            case "tcx": return .tcx
            case "fit": return .fit
            default: break
            }
        }
        return detectFormat(data: data)
    }

    public static func detectFormat(data: Data) -> Format {

        if data.count >= 12 {
            let sigStart = data.startIndex + 8
            if data[sigStart] == UInt8(ascii: ".") ,
               data[sigStart + 1] == UInt8(ascii: "F"),
               data[sigStart + 2] == UInt8(ascii: "I"),
               data[sigStart + 3] == UInt8(ascii: "T") {
                return .fit
            }
        }

        let head = BOM.stripUTF8(data).prefix(512)
        if let s = String(data: head, encoding: .utf8) ?? String(data: head, encoding: .isoLatin1) {
            let lower = s.lowercased()
            if lower.contains("<gpx") { return .gpx }
            if lower.contains("<trainingcenterdatabase") || lower.contains("<tcx") { return .tcx }
        }
        return .unknown
    }

    public static func parse(data: Data, filename: String? = nil) -> ActivityFileImportResult {

        if data.count > maxBytes {
            return ActivityFileImportResult(activity: nil, kind: .gpx, skipped: 0)
        }
        switch detectFormat(filename: filename, data: data) {
        case .gpx:     return GpxParser.parse(data: data)
        case .tcx:     return TcxParser.parse(data: data)
        case .fit:     return FitParser.parse(data: data)
        case .unknown:

            let g = GpxParser.parse(data: data); if g.hasActivity { return g }
            let t = TcxParser.parse(data: data); if t.hasActivity { return t }
            return FitParser.parse(data: data)
        }
    }

    static func build(
        kind: ActivityFile.Kind,
        samples: [TrackSample],
        sportHint: String?,
        summaryDistanceM: Double?,
        summaryEnergyKcal: Double?,
        summaryAvgHr: Int?,
        summaryMaxHr: Int?,
        summaryAscentM: Double?,
        skipped: Int
    ) -> ActivityFileImportResult {
        guard !samples.isEmpty else {
            return ActivityFileImportResult(activity: nil, kind: kind, skipped: skipped)
        }

        let times = samples.compactMap { $0.time }
        guard let start = times.min(), let end = times.max() else {

            let route = samples.compactMap { $0.point }
            guard !route.isEmpty else {
                return ActivityFileImportResult(activity: nil, kind: kind, skipped: skipped)
            }
            let dist = summaryDistanceM ?? (route.count >= 2 ? routeDistanceM(route) : nil)
            let now = Date(timeIntervalSince1970: 0)
            let a = ActivityFile(
                kind: kind, start: now, end: now, sport: sportHint,
                distanceM: dist, energyKcal: summaryEnergyKcal,
                steps: nil, avgHr: summaryAvgHr, maxHr: summaryMaxHr,
                ascentM: summaryAscentM, gpsPointCount: route.count,
                hrSampleCount: 0, route: cappedRoute(route)
            )
            return ActivityFileImportResult(activity: a, kind: kind, skipped: skipped)
        }

        let route = samples.compactMap { $0.point }
        let hrs = samples.compactMap { $0.hr }

        let distance = summaryDistanceM ?? (route.count >= 2 ? routeDistanceM(route) : nil)
        let ascent = summaryAscentM ?? ascentM(from: samples)
        let avg = summaryAvgHr ?? (hrs.isEmpty ? nil : Int((Double(hrs.reduce(0, +)) / Double(hrs.count)).rounded()))
        let mx = summaryMaxHr ?? hrs.max()

        let a = ActivityFile(
            kind: kind,
            start: start,
            end: max(end, start),
            sport: sportHint,
            distanceM: distance,
            energyKcal: summaryEnergyKcal,
            steps: nil,
            avgHr: avg,
            maxHr: mx,
            ascentM: ascent,
            gpsPointCount: route.count,
            hrSampleCount: hrs.count,
            route: cappedRoute(route),

            hrSamples: hrSamples(from: samples)
        )
        return ActivityFileImportResult(activity: a, kind: kind, skipped: skipped)
    }

    struct TrackSample: Equatable {
        var time: Date?
        var point: RoutePoint?
        var elevationM: Double?
        var hr: Int?
    }

    static func hrSamples(from samples: [TrackSample]) -> [ActivityHRSample] {
        samples.compactMap { s in
            guard let time = s.time, let hr = s.hr else { return nil }
            let secs = time.timeIntervalSince1970
            guard secs.isFinite, secs > 0, secs < 4_102_444_800 else { return nil }
            return ActivityHRSample(ts: Int(secs), bpm: hr)
        }
    }

    static func routeDistanceM(_ points: [RoutePoint]) -> Double {
        guard points.count >= 2 else { return 0 }
        var sum = 0.0
        for i in 1..<points.count { sum += haversineMeters(points[i - 1], points[i]) }
        return sum
    }

    static func haversineMeters(_ a: RoutePoint, _ b: RoutePoint) -> Double {
        let earthR = 6_371_000.0
        let dLat = (b.lat - a.lat) * .pi / 180
        let dLon = (b.lon - a.lon) * .pi / 180
        let la1 = a.lat * .pi / 180, la2 = b.lat * .pi / 180
        let h = sin(dLat / 2) * sin(dLat / 2) + cos(la1) * cos(la2) * sin(dLon / 2) * sin(dLon / 2)
        return earthR * 2 * atan2(h.squareRoot(), (1 - h).squareRoot())
    }

    static func ascentM(from samples: [TrackSample]) -> Double? {
        let elevs = samples.compactMap { $0.elevationM }
        guard var ref = elevs.first, elevs.count >= 2 else { return nil }
        var gain = 0.0
        for e in elevs.dropFirst() {
            if e - ref > 1.0 {
                gain += e - ref
                ref = e
            } else if ref - e > 1.0 {
                ref = e
            }
        }
        return gain
    }

    static func cappedRoute(_ route: [RoutePoint]) -> [RoutePoint] {
        route.count <= maxPoints ? route : Array(route.prefix(maxPoints))
    }

    static func validCoordinate(lat: Double?, lon: Double?) -> RoutePoint? {
        guard let lat, let lon, lat.isFinite, lon.isFinite,
              lat >= -90, lat <= 90, lon >= -180, lon <= 180 else { return nil }
        if lat == 0 && lon == 0 { return nil }
        return RoutePoint(lat: lat, lon: lon)
    }

    static func validHr(_ v: Double?) -> Int? {
        guard let v, v.isFinite, v >= 1, v <= 300 else { return nil }
        return Int(v.rounded())
    }

    public static func workoutSport(from raw: String?) -> String {
        guard let raw = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return "Activity"
        }
        let lower = raw.lowercased()
        switch lower {
        case "run", "running", "treadmill_running", "trail_running": return "Running"
        case "ride", "bike", "biking", "cycling", "road_biking", "mountain_biking", "virtual_cycling", "indoor_cycling":
            return "Cycling"
        case "swim", "swimming", "lap_swimming", "open_water_swimming": return "Swimming"
        case "walk", "walking": return "Walking"
        case "hike", "hiking": return "Hiking"
        case "strength_training", "strength", "weight_training": return "Strength Training"
        case "cardio": return "Cardio"
        case "rowing", "row": return "Rowing"
        case "generic", "other", "fitness_equipment", "training": return "Activity"
        default:

            return raw.contains(" ") ? raw : raw.prefix(1).uppercased() + raw.dropFirst()
        }
    }

    public static func summaryText(_ a: ActivityFile) -> String {
        var head = "Imported"
        if let d = a.distanceM, d > 0 {
            head += " a \(activityDistanceText(d))"
        } else {
            head += " an"
        }
        let sport = workoutSport(from: a.sport)
        head += " \(sport) activity"

        var parts: [String] = [head]
        if a.gpsPointCount > 0 { parts.append("\(a.gpsPointCount) GPS points") }
        if a.hrSampleCount > 0 { parts.append("\(a.hrSampleCount) HR samples") }
        if let avg = a.avgHr { parts.append("avg \(avg) bpm") }
        if let steps = a.steps, steps > 0 { parts.append("\(steps) steps") }
        return parts.joined(separator: " · ")
    }
}
