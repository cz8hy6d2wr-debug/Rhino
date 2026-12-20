import Foundation
import StrandImport

enum WorkoutLegStore {
    static let defaultsKey = "noop.workoutLegs"

    static let maxEntries = 400

    static func load(startTs: Int, sport: String,
                     from defaults: UserDefaults = .standard) -> [RouteExporter.Leg] {
        loadMap(from: defaults)[RouteStore.key(startTs: startTs, sport: sport)] ?? []
    }

    static func storeAll(_ entries: [(legs: [RouteExporter.Leg], startTs: Int, sport: String)],
                         to defaults: UserDefaults = .standard) {
        let multi = entries.filter { $0.legs.count >= 2 }
        guard !multi.isEmpty else { return }
        var map = loadMap(from: defaults)
        for e in multi { map[RouteStore.key(startTs: e.startTs, sport: e.sport)] = e.legs }

        let byAge = map.keys.sorted { (Int($0.split(separator: "|").first ?? "") ?? 0) < (Int($1.split(separator: "|").first ?? "") ?? 0) }
        for key in byAge.prefix(max(0, map.count - maxEntries)) { map[key] = nil }
        if let data = try? JSONEncoder().encode(map) { defaults.set(data, forKey: defaultsKey) }
    }

    private static func loadMap(from defaults: UserDefaults) -> [String: [RouteExporter.Leg]] {
        guard let data = defaults.data(forKey: defaultsKey),
              let map = try? JSONDecoder().decode([String: [RouteExporter.Leg]].self, from: data) else { return [:] }
        return map
    }
}
