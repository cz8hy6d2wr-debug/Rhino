import Foundation
import StrandImport

@MainActor
final class RoutePrivacyStore: ObservableObject {
    static let shared = RoutePrivacyStore()

    static let endsRange: ClosedRange<Double> = 200...1600
    static let endsStep = 100.0
    static let defaultEndsM = 400.0

    @Published var hideEnds: Bool { didSet { d.set(hideEnds, forKey: K.hideEnds) } }
    @Published var endsM: Double { didSet { d.set(endsM, forKey: K.endsM) } }
    @Published var hideAll: Bool { didSet { d.set(hideAll, forKey: K.hideAll) } }
    @Published private(set) var places: [RoutePrivacy.Place]

    private let d = UserDefaults.standard
    private enum K {
        static let hideEnds = "routePrivacy.hideEnds"
        static let endsM = "routePrivacy.endsM"
        static let places = "routePrivacy.places"
        static let hideAll = "routePrivacy.hideAll"
    }

    private init() {
        let rule = Self.rule()
        hideEnds = rule.hideEndsM > 0
        endsM = d.object(forKey: K.endsM) as? Double ?? Self.defaultEndsM
        hideAll = rule.hideAll
        places = rule.places
    }

    func save(_ place: RoutePrivacy.Place) {
        if let i = places.firstIndex(where: { $0.id == place.id }) { places[i] = place } else { places.append(place) }
        persistPlaces()
    }

    func remove(_ place: RoutePrivacy.Place) {
        places.removeAll { $0.id == place.id }
        persistPlaces()
    }

    private func persistPlaces() {
        if let data = try? JSONEncoder().encode(places) { d.set(data, forKey: K.places) }
    }

    nonisolated static func rule(_ d: UserDefaults = .standard)
        -> (hideEndsM: Double, places: [RoutePrivacy.Place], hideAll: Bool) {
        let on = d.object(forKey: K.hideEnds) as? Bool ?? true
        let ends = d.object(forKey: K.endsM) as? Double ?? defaultEndsM
        let places = d.data(forKey: K.places).flatMap { try? JSONDecoder().decode([RoutePrivacy.Place].self, from: $0) } ?? []
        return (on ? ends : 0, places, d.bool(forKey: K.hideAll))
    }

    nonisolated static func shareable(_ points: [RouteMath.LatLng], sessionStart: Int) -> [RouteMath.LatLng] {
        let r = rule()
        let keep = RoutePrivacy.visible(lats: points.map(\.lat), lons: points.map(\.lon),
                                        endsRadiusM: RoutePrivacy.varied(r.hideEndsM, seed: sessionStart),
                                        places: r.places, hideAll: r.hideAll)
        return zip(points, keep).compactMap { $1 ? $0 : nil }
    }

    nonisolated static func shareable(_ route: [TCXExporter.RouteSample], sessionStart: Int) -> [TCXExporter.RouteSample] {
        let r = rule()
        return RoutePrivacy.filter(route, endsRadiusM: RoutePrivacy.varied(r.hideEndsM, seed: sessionStart),
                                   places: r.places, hideAll: r.hideAll)
    }
}
