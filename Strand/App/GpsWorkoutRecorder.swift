import Foundation
import CoreLocation
#if os(iOS)
import CoreMotion
#endif
import StrandAnalytics

enum RouteMath {

    struct LatLng: Equatable {
        let lat: Double
        let lon: Double
        init(_ lat: Double, _ lon: Double) { self.lat = lat; self.lon = lon }
    }

    private static let earthR = 6_371_000.0

    static func haversineMeters(_ a: LatLng, _ b: LatLng) -> Double {
        let dLat = (b.lat - a.lat) * .pi / 180
        let dLon = (b.lon - a.lon) * .pi / 180
        let s = sin(dLat / 2) * sin(dLat / 2)
            + cos(a.lat * .pi / 180) * cos(b.lat * .pi / 180) * sin(dLon / 2) * sin(dLon / 2)
        return earthR * 2 * atan2(sqrt(s), sqrt(1 - s))
    }

    static func totalMeters(_ points: [LatLng]) -> Double {
        guard points.count > 1 else { return 0 }
        var sum = 0.0
        for i in 1..<points.count { sum += haversineMeters(points[i - 1], points[i]) }
        return sum
    }

    static func paceSecPerKm(meters: Double, seconds: Double) -> Double? {
        meters <= 0 ? nil : seconds / (meters / 1000.0)
    }

    static func activeElapsedSeconds(startMs: Int64, nowMs: Int64, pausedDurationMs: Int64) -> Double {
        Double(nowMs - startMs - pausedDurationMs) / 1000.0
    }

    static func encode(_ points: [LatLng]) -> String {
        var out = ""
        var prevLat = 0, prevLon = 0
        for p in points {
            let lat = Int((p.lat * 1e5).rounded())
            let lon = Int((p.lon * 1e5).rounded())
            encodeSigned(lat - prevLat, into: &out)
            encodeSigned(lon - prevLon, into: &out)
            prevLat = lat
            prevLon = lon
        }
        return out
    }

    static func decode(_ encoded: String) -> [LatLng] {
        var out: [LatLng] = []
        let chars = Array(encoded.unicodeScalars)
        var i = 0
        var lat = 0, lon = 0
        while i < chars.count {
            guard let dLat = decodeSigned(chars, &i) else { break }
            guard let dLon = decodeSigned(chars, &i) else { break }
            lat += dLat
            lon += dLon
            let p = LatLng(Double(lat) / 1e5, Double(lon) / 1e5)

            if (-90...90).contains(p.lat) && (-180...180).contains(p.lon) { out.append(p) }
        }
        return out
    }

    private static func encodeSigned(_ v: Int, into out: inout String) {
        var value = v < 0 ? ~(v << 1) : (v << 1)
        while value >= 0x20 {
            out.unicodeScalars.append(Unicode.Scalar((0x20 | (value & 0x1f)) + 63)!)
            value >>= 5
        }
        out.unicodeScalars.append(Unicode.Scalar(value + 63)!)
    }

    private static func decodeSigned(_ chars: [Unicode.Scalar], _ i: inout Int) -> Int? {
        var result = 0, shift = 0, b = 0
        repeat {
            guard i < chars.count else { return nil }
            b = Int(chars[i].value) - 63

            guard b >= 0 else { return nil }
            i += 1
            result |= (b & 0x1f) << shift
            shift += 5

            if shift > 35 { return nil }
        } while b >= 0x20
        return (result & 1) != 0 ? ~(result >> 1) : (result >> 1)
    }
}

struct RawFix: Equatable {
    let lat: Double
    let lon: Double
    let accuracyM: Double
    let tMs: Int64

    var altM: Double? = nil
}

final class TrackFilter {

    private let maxAccuracyM: Double
    private let maxSpeedMps: Double
    private var last: RawFix?

    init(maxAccuracyM: Double = 50, maxSpeedMps: Double = 12) {
        self.maxAccuracyM = maxAccuracyM
        self.maxSpeedMps = maxSpeedMps
    }

    func accept(_ fix: RawFix) -> RouteMath.LatLng? {

        if fix.accuracyM < 0 || fix.accuracyM > maxAccuracyM { return nil }
        guard (-90...90).contains(fix.lat), (-180...180).contains(fix.lon) else { return nil }
        if let prev = last {
            let dt = Double(fix.tMs - prev.tMs) / 1000.0
            if dt > 0 {
                let d = RouteMath.haversineMeters(RouteMath.LatLng(prev.lat, prev.lon),
                                                  RouteMath.LatLng(fix.lat, fix.lon))
                if d / dt > maxSpeedMps { return nil }
            }
        }
        last = fix
        return RouteMath.LatLng(fix.lat, fix.lon)
    }

    func couldFollow(_ fix: RawFix, from lat: Double, _ lon: Double, at fromMs: Int64) -> Bool {
        let dt = Double(fix.tMs - fromMs) / 1000.0
        guard dt > 0 else { return false }
        let d = RouteMath.haversineMeters(RouteMath.LatLng(lat, lon), RouteMath.LatLng(fix.lat, fix.lon))
        return d / dt <= maxSpeedMps
    }
}

struct WorkoutRoutePoint: Equatable, Codable {
    var lat: Double
    var lon: Double
    var accuracyM: Double
    var tMs: Int64

    var altM: Double? = nil

    var baroM: Double? = nil
}

struct WorkoutRoute: Equatable, Codable {

    var polyline: String

    var distanceM: Double

    var points: [WorkoutRoutePoint]? = nil

    var hasExportableMeasurements: Bool {
        guard let points, points.count >= 2 else { return false }
        var previousTimestamp: Int64?
        for point in points {
            guard point.lat.isFinite, (-90...90).contains(point.lat),
                  point.lon.isFinite, (-180...180).contains(point.lon),
                  point.accuracyM.isFinite, point.accuracyM >= 0, point.tMs > 0 else { return false }
            if let previousTimestamp, point.tMs <= previousTimestamp { return false }
            previousTimestamp = point.tMs
        }
        return true
    }
}

enum ActiveRouteStore {

    static let defaultsKey = "noop.activeWorkoutRoute"

    static let pointsPerWrite = 25

    static func encode(_ points: [WorkoutRoutePoint]) -> Data? { try? JSONEncoder().encode(points) }

    static func decode(_ data: Data?) -> [WorkoutRoutePoint]? {
        guard let data, !data.isEmpty,
              let points = try? JSONDecoder().decode([WorkoutRoutePoint].self, from: data),
              !points.isEmpty else { return nil }
        return points
    }

    static func store(_ points: [WorkoutRoutePoint], into defaults: UserDefaults = .standard) {
        guard !points.isEmpty, let data = encode(points) else { return }
        defaults.set(data, forKey: defaultsKey)
    }

    static func load(from defaults: UserDefaults = .standard) -> [WorkoutRoutePoint]? {
        decode(defaults.data(forKey: defaultsKey))
    }

    static func clear(from defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: defaultsKey)
    }
}

enum RoutePointStore {

    static func defaultsKey(for mapKey: String) -> String { "noop.workoutRoutePoints." + mapKey }

    static func encode(_ points: [WorkoutRoutePoint]) -> Data? { try? JSONEncoder().encode(points) }

    static func decode(_ data: Data?) -> [WorkoutRoutePoint]? {
        guard let data, !data.isEmpty,
              let points = try? JSONDecoder().decode([WorkoutRoutePoint].self, from: data),
              !points.isEmpty else { return nil }
        return points
    }

    static func load(for mapKey: String, from defaults: UserDefaults = .standard) -> [WorkoutRoutePoint]? {
        decode(defaults.data(forKey: defaultsKey(for: mapKey)))
    }

    static func store(_ points: [WorkoutRoutePoint]?, for mapKey: String,
                      into defaults: UserDefaults = .standard) {
        guard let points, !points.isEmpty, let data = encode(points) else {
            defaults.removeObject(forKey: defaultsKey(for: mapKey))
            return
        }
        defaults.set(data, forKey: defaultsKey(for: mapKey))
    }

    static func remove(for mapKey: String, from defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: defaultsKey(for: mapKey))
    }
}

enum RouteStore {

    static let defaultsKey = "noop.workoutRoutes"

    static let maxRoutes = 400

    static func key(startTs: Int, sport: String) -> String { "\(startTs)|\(sport)" }

    static func encodeMap(_ map: [String: WorkoutRoute]) -> Data? {
        let clean = map.filter { $0.value.distanceM.isFinite && $0.value.distanceM >= 0 }
        return try? JSONEncoder().encode(clean)
    }

    static func decodeMap(_ data: Data?) -> [String: WorkoutRoute] {
        guard let data, !data.isEmpty,
              let raw = try? JSONDecoder().decode([String: WorkoutRoute].self, from: data) else { return [:] }
        return raw.filter { $0.value.distanceM.isFinite && $0.value.distanceM >= 0 }
    }

    static func loadMap(from defaults: UserDefaults = .standard) -> [String: WorkoutRoute] {
        decodeMap(defaults.data(forKey: defaultsKey))
    }

    static func hasRoute(startTs: Int, sport: String, in defaults: UserDefaults = .standard) -> Bool {
        let k = key(startTs: startTs, sport: sport)
        guard defaults === UserDefaults.standard else { return loadMap(from: defaults)[k] != nil }
        return keyCache.keys { Set(loadMap(from: defaults).keys) }.contains(k)
    }

    private static let keyCache = RouteKeyCache()

    static func resetKeyCache() { keyCache.reset() }

    static func load(startTs: Int, sport: String, from defaults: UserDefaults = .standard) -> WorkoutRoute? {
        loadMap(from: defaults)[key(startTs: startTs, sport: sport)]
    }

    static func store(_ route: WorkoutRoute, startTs: Int, sport: String,
                      into defaults: UserDefaults = .standard) {
        storeAll([(route, startTs, sport)], into: defaults)
    }

    static func storeAll(_ entries: [(route: WorkoutRoute, startTs: Int, sport: String)],
                         into defaults: UserDefaults = .standard, keepExisting: Bool = false) {
        let usable = entries.filter { !$0.route.polyline.isEmpty }
        guard !usable.isEmpty else { return }
        var map = loadMap(from: defaults)
        defer { keyCache.reset() }
        for e in usable {
            let k = key(startTs: e.startTs, sport: e.sport)
            if keepExisting, map[k] != nil { continue }

            var light = e.route
            light.points = nil
            map[k] = light
            RoutePointStore.store(e.route.points, for: k, into: defaults)
        }
        if map.count > maxRoutes {

            let ordered = map.keys.sorted { lhs, rhs in
                (Int(lhs.split(separator: "|").first ?? "") ?? 0)
                    < (Int(rhs.split(separator: "|").first ?? "") ?? 0)
            }
            for k in ordered.prefix(map.count - maxRoutes) {
                map.removeValue(forKey: k)

                RoutePointStore.remove(for: k, from: defaults)
            }
        }
        guard let data = encodeMap(map) else { return }
        defaults.set(data, forKey: defaultsKey)
    }

    static func remove(startTs: Int, sport: String, from defaults: UserDefaults = .standard) {
        defer { keyCache.reset() }
        var map = loadMap(from: defaults)
        RoutePointStore.remove(for: key(startTs: startTs, sport: sport), from: defaults)
        guard map.removeValue(forKey: key(startTs: startTs, sport: sport)) != nil,
              let data = encodeMap(map) else { return }
        defaults.set(data, forKey: defaultsKey)
    }

    static func loadWithPoints(startTs: Int, sport: String,
                               from defaults: UserDefaults = .standard) -> WorkoutRoute? {
        let k = key(startTs: startTs, sport: sport)
        guard var route = loadMap(from: defaults)[k] else { return nil }
        route.points = RoutePointStore.load(for: k, from: defaults)
        return route
    }
}

final class RouteKeyCache: @unchecked Sendable {
    private let lock = NSLock()
    private var cached: Set<String>?

    func keys(_ load: () -> Set<String>) -> Set<String> {
        lock.lock(); defer { lock.unlock() }
        if let cached { return cached }
        let loaded = load()
        cached = loaded
        return loaded
    }

    func reset() {
        lock.lock(); cached = nil; lock.unlock()
    }
}

@MainActor
final class GpsWorkoutRecorder: NSObject, ObservableObject {

    @Published private(set) var isRecording = false

    @Published private(set) var distanceM: Double = 0

    @Published private(set) var paceSecPerKm: Double?

    @Published private(set) var pointCount = 0

    private let manager = CLLocationManager()
    #if os(iOS)

    private let altimeter = CMAltimeter()
    #endif

    private var baroM: Double?
    private var baroOffset = 0.0
    private var absoluteAltM: Double?
    private var filter = TrackFilter()
    private var track: [RouteMath.LatLng] = []
    private var routePoints: [WorkoutRoutePoint] = []

    private var persistedPointCount = 0

    private var restoredSeam: WorkoutRoutePoint?
    private var startMs: Int64 = 0
    private var pausedAtMs: Int64?
    private var pausedDurationMs: Int64 = 0

    var workoutsLog: ((String) -> Void)?

    var onSpeed: ((Double, Double) -> Void)?

    var onFix: ((CLLocation) -> Void)?

    private(set) var holding = false
    private var rawFixCount = 0

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest

        manager.distanceFilter = 5
        #if os(iOS)

        manager.allowsBackgroundLocationUpdates = true
        manager.pausesLocationUpdatesAutomatically = false
        manager.activityType = .fitness
        #endif
    }

    func start(startMs: Int64) {
        track.removeAll()
        routePoints.removeAll()

        persistedPointCount = 0
        restoredSeam = nil
        ActiveRouteStore.clear()
        filter = TrackFilter()
        self.startMs = startMs
        pausedAtMs = nil
        pausedDurationMs = 0
        distanceM = 0
        paceSecPerKm = nil
        pointCount = 0
        rawFixCount = 0
        baroM = nil
        baroOffset = 0
        absoluteAltM = nil
        isRecording = true

        switch manager.authorizationStatus {
        case .notDetermined:

            break
        case .authorizedWhenInUse, .authorizedAlways:
            beginUpdates()
        default:

            break
        }
    }

    func restore(startMs: Int64, pausedAtMs: Int64?, pausedDurationMs: Int64) {

        let banked = ActiveRouteStore.load()
        start(startMs: startMs)
        if let banked {
            routePoints = banked
            track = banked.map { RouteMath.LatLng($0.lat, $0.lon) }
            persistedPointCount = banked.count
            restoredSeam = banked.last
            pointCount = track.count
            distanceM = RouteMath.totalMeters(track)
            ActiveRouteStore.store(banked)
        }
        self.pausedDurationMs = max(0, pausedDurationMs)
        if let pausedAtMs {
            self.pausedAtMs = pausedAtMs
            manager.stopUpdatingLocation()
            isRecording = false
        }
    }

    @discardableResult
    func stop() -> [RouteMath.LatLng] {
        manager.stopUpdatingLocation()
        stopAltimeter()
        pausedAtMs = nil
        holding = false
        isRecording = false

        ActiveRouteStore.clear()
        persistedPointCount = 0
        let final = track
        return final
    }

    var isPaused: Bool { pausedAtMs != nil && startMs > 0 }

    var awaitsPermission: Bool { (isRecording || isPaused) && manager.authorizationStatus == .notDetermined }

    private var permissionAnswered: (() -> Void)?

    func requestPermission(answered: @escaping () -> Void) {
        permissionAnswered = answered
        manager.requestWhenInUseAuthorization()
    }

    func pause() {
        guard isRecording else { return }
        pausedAtMs = Int64(Date().timeIntervalSince1970 * 1000)
        manager.stopUpdatingLocation()
        stopAltimeter()
        isRecording = false
    }

    func hold() {
        guard isRecording, !holding, pausedAtMs == nil else { return }
        pausedAtMs = Int64(Date().timeIntervalSince1970 * 1000)
        holding = true
    }

    func release() {
        guard holding else { return }
        if let pausedAtMs {
            pausedDurationMs += Int64(Date().timeIntervalSince1970 * 1000) - pausedAtMs
            self.pausedAtMs = nil
        }
        holding = false
    }

    func resume() {
        guard startMs > 0 else { return }
        holding = false
        if let pausedAtMs {
            pausedDurationMs += Int64(Date().timeIntervalSince1970 * 1000) - pausedAtMs
            self.pausedAtMs = nil
        }
        isRecording = true
        switch manager.authorizationStatus {
        case .authorizedWhenInUse, .authorizedAlways:
            beginUpdates()
        default:
            break
        }
    }

    func capturedRoute() -> WorkoutRoute? {
        guard track.count >= 2 else { return nil }
        return WorkoutRoute(polyline: RouteMath.encode(track),
                            distanceM: RouteMath.totalMeters(track),
                            points: routePoints)
    }

    fileprivate func beginUpdates() {

        guard CLLocationManager.locationServicesEnabled() else { return }
        manager.startUpdatingLocation()
        startAltimeter()
    }

    private func startAltimeter() {
        #if os(iOS)
        guard CMAltimeter.isRelativeAltitudeAvailable() else { return }
        baroOffset = baroM ?? 0
        altimeter.startRelativeAltitudeUpdates(to: .main) { [weak self] data, _ in
            guard let self, let data else { return }
            MainActor.assumeIsolated { self.baroM = self.baroOffset + data.relativeAltitude.doubleValue }
        }
        if CMAltimeter.isAbsoluteAltitudeAvailable() {
            altimeter.startAbsoluteAltitudeUpdates(to: .main) { [weak self] data, _ in
                guard let self, let data, data.accuracy > 0, data.accuracy <= 30 else { return }
                MainActor.assumeIsolated { self.absoluteAltM = data.altitude }
            }
        }
        #endif
    }

    private func stopAltimeter() {
        #if os(iOS)
        altimeter.stopRelativeAltitudeUpdates()
        altimeter.stopAbsoluteAltitudeUpdates()
        #endif
    }

    fileprivate func ingest(_ fixes: [RawFix]) {
        guard isRecording, !holding else { return }
        rawFixCount += fixes.count
        var changed = false
        for fix in fixes {
            if let pt = filter.accept(fix) {
                if let seam = restoredSeam {
                    restoredSeam = nil
                    if !filter.couldFollow(fix, from: seam.lat, seam.lon, at: seam.tMs) {

                        workoutsLog?("gps route: dropped the banked prefix, the first fix after restore "
                                     + "is further from it than running speed allows")
                        track.removeAll()
                        routePoints.removeAll()
                        distanceM = 0
                        pointCount = 0
                        persistedPointCount = 0
                        ActiveRouteStore.clear()
                    }
                }
                track.append(pt)
                routePoints.append(WorkoutRoutePoint(lat: fix.lat, lon: fix.lon,
                                                     accuracyM: fix.accuracyM, tMs: fix.tMs,
                                                     altM: absoluteAltM ?? fix.altM, baroM: baroM))
                changed = true
            }
        }
        if routePoints.count - persistedPointCount >= ActiveRouteStore.pointsPerWrite {
            ActiveRouteStore.store(routePoints)
            persistedPointCount = routePoints.count
        }
        guard changed else { return }
        pointCount = track.count
        distanceM = RouteMath.totalMeters(track)
        let elapsed = RouteMath.activeElapsedSeconds(
            startMs: startMs,
            nowMs: Int64(Date().timeIntervalSince1970 * 1000),
            pausedDurationMs: pausedDurationMs
        )
        paceSecPerKm = RouteMath.paceSecPerKm(meters: distanceM, seconds: elapsed)

        if TestCentre.active(.workouts), let workoutsLog {
            workoutsLog(WorkoutsTrace.gpsLine(rawFixes: rawFixCount, acceptedPoints: pointCount,
                                              distanceM: distanceM))
        }
    }
}

extension GpsWorkoutRecorder: @preconcurrency CLLocationManagerDelegate {

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        if manager.authorizationStatus != .notDetermined, let answered = permissionAnswered {
            permissionAnswered = nil
            answered()
        }
        guard isRecording else { return }
        switch manager.authorizationStatus {
        case .authorizedWhenInUse, .authorizedAlways:
            beginUpdates()
        case .denied, .restricted:

            manager.stopUpdatingLocation()
        default:
            break
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {

        for l in locations {
            onSpeed?(l.speed, l.timestamp.timeIntervalSince1970)
            onFix?(l)
        }
        let fixes: [RawFix] = locations.map {
            RawFix(lat: $0.coordinate.latitude,
                   lon: $0.coordinate.longitude,
                   accuracyM: $0.horizontalAccuracy,
                   tMs: Int64($0.timestamp.timeIntervalSince1970 * 1000),
                   altM: $0.verticalAccuracy > 0 && $0.verticalAccuracy <= 30 ? $0.altitude : nil)
        }
        ingest(fixes)
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {

    }
}
