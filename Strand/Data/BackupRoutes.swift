import Foundation

enum BackupRoutes {
    static let entryName = "routes.plist"

    static let maxBytes: Int64 = 256 * 1024 * 1024

    private static let mapKey = "map"
    private static let pointsKey = "points"
    private static let plannedKey = "planned"

    static let plannedDefaultsKey = "noop.plannedRoutes.v1"

    static func encode(from defaults: UserDefaults = .standard) -> Data? {
        var plist: [String: Any] = [:]
        if let map = defaults.data(forKey: RouteStore.defaultsKey), !map.isEmpty {
            var points: [String: Data] = [:]
            for key in RouteStore.decodeMap(map).keys {
                if let data = defaults.data(forKey: RoutePointStore.defaultsKey(for: key)), !data.isEmpty { points[key] = data }
            }
            plist[mapKey] = map
            plist[pointsKey] = points
        }
        if let planned = defaults.data(forKey: plannedDefaultsKey), !planned.isEmpty { plist[plannedKey] = planned }
        guard !plist.isEmpty else { return nil }
        return try? PropertyListSerialization.data(fromPropertyList: plist, format: .binary, options: 0)
    }

    static func apply(_ data: Data, to defaults: UserDefaults = .standard) {
        guard let plist = (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: Any] else { return }
        if let planned = plist[plannedKey] as? Data { applyPlanned(planned, to: defaults) }
        guard let mapData = plist[mapKey] as? Data else { return }
        let theirs = RouteStore.decodeMap(mapData)
        guard !theirs.isEmpty else { return }
        var ours = RouteStore.decodeMap(defaults.data(forKey: RouteStore.defaultsKey))
        let points = plist[pointsKey] as? [String: Data] ?? [:]
        for (key, route) in theirs where ours[key] == nil {
            ours[key] = route
            let slot = RoutePointStore.defaultsKey(for: key)
            if defaults.data(forKey: slot) == nil, let p = points[key] { defaults.set(p, forKey: slot) }
        }
        if ours.count > RouteStore.maxRoutes {

            let ordered = ours.keys.sorted { (Int($0.split(separator: "|").first ?? "") ?? 0) < (Int($1.split(separator: "|").first ?? "") ?? 0) }
            for key in ordered.prefix(ours.count - RouteStore.maxRoutes) {
                ours.removeValue(forKey: key)
                RoutePointStore.remove(for: key, from: defaults)
            }
        }
        if let merged = RouteStore.encodeMap(ours) { defaults.set(merged, forKey: RouteStore.defaultsKey) }
        RouteStore.resetKeyCache()
    }

    private static func applyPlanned(_ data: Data, to defaults: UserDefaults) {
        guard let theirs = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return }
        var ours = defaults.data(forKey: plannedDefaultsKey)
            .flatMap { try? JSONSerialization.jsonObject(with: $0) as? [[String: Any]] } ?? []
        let have = Set(ours.compactMap { $0["id"] as? String })
        ours += theirs.filter { ($0["id"] as? String).map { !have.contains($0) } ?? false }
        if let merged = try? JSONSerialization.data(withJSONObject: ours) { defaults.set(merged, forKey: plannedDefaultsKey) }
    }
}
