import Foundation

public enum RoutePrivacy {
    public struct Place: Sendable, Equatable, Codable, Identifiable {
        public var id: UUID
        public var name: String
        public var lat: Double
        public var lon: Double
        public var radiusM: Double
        public init(id: UUID = UUID(), name: String, lat: Double, lon: Double, radiusM: Double) {
            self.id = id
            self.name = name
            self.lat = lat
            self.lon = lon
            self.radiusM = radiusM
        }
    }

    public static let variation = 0.2

    public static func varied(_ radiusM: Double, seed: Int) -> Double {
        var x = UInt64(bitPattern: Int64(seed)) &+ 0x9E37_79B9_7F4A_7C15
        x = (x ^ (x >> 30)) &* 0xBF58_476D_1CE4_E5B9
        x = (x ^ (x >> 27)) &* 0x94D0_49BB_1331_11EB
        x ^= x >> 31
        let unit = Double(x >> 11) / Double(1 << 53)
        return radiusM * (1 + variation * (unit * 2 - 1))
    }

    public static func visible(lats: [Double], lons: [Double], endsRadiusM: Double, places: [Place],
                               hideAll: Bool = false) -> [Bool] {
        let n = min(lats.count, lons.count)
        guard n > 0 else { return [] }
        if hideAll { return Array(repeating: false, count: n) }
        let start = RoutePoint(lat: lats[0], lon: lons[0])
        let finish = RoutePoint(lat: lats[n - 1], lon: lons[n - 1])
        return (0..<n).map { i in
            let p = RoutePoint(lat: lats[i], lon: lons[i])
            if endsRadiusM > 0 && (ActivityFileImporter.haversineMeters(p, start) <= endsRadiusM
                                   || ActivityFileImporter.haversineMeters(p, finish) <= endsRadiusM) { return false }
            return !places.contains { ActivityFileImporter.haversineMeters(p, RoutePoint(lat: $0.lat, lon: $0.lon)) <= $0.radiusM }
        }
    }

    public static func filter(_ route: [TCXExporter.RouteSample], endsRadiusM: Double, places: [Place],
                              hideAll: Bool = false) -> [TCXExporter.RouteSample] {
        let keep = visible(lats: route.map(\.lat), lons: route.map(\.lon), endsRadiusM: endsRadiusM, places: places,
                           hideAll: hideAll)
        return zip(route, keep).compactMap { $1 ? $0 : nil }
    }
}
