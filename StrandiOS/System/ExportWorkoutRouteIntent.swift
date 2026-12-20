#if os(iOS)
import Foundation
import AppIntents
import StrandImport
import UniformTypeIdentifiers

enum RouteExportIntentError: Swift.Error, CustomLocalizedStringResourceConvertible {
    case noExportableRoute

    var localizedStringResource: LocalizedStringResource {
        "NOOP has no recorded route with GPS measurements to export yet."
    }
}

enum RouteExportFormatChoice: String, AppEnum, CaseIterable {
    case gpx
    case fit

    static var typeDisplayRepresentation = TypeDisplayRepresentation(name: "Route Format")

    static var caseDisplayRepresentations: [RouteExportFormatChoice: DisplayRepresentation] = [
        .gpx: DisplayRepresentation(title: "GPX"),
        .fit: DisplayRepresentation(title: "FIT", subtitle: "Route and GPS distance, without the heart-rate and calorie summary"),
    ]

    var exporterFormat: RouteExporter.Format { self == .gpx ? .gpx : .fit }
}

struct ExportWorkoutRouteIntent: AppIntent {
    static var title: LocalizedStringResource = "Export Workout Route"
    static var description = IntentDescription(
        "Get the most recent recorded GPS route as a GPX or FIT file, ready to hand to Strava, Garmin Connect, or any other app.")

    static var openAppWhenRun = false

    @Parameter(title: "Format", default: .gpx)
    var format: RouteExportFormatChoice

    func perform() async throws -> some IntentResult & ReturnsValue<IntentFile> & ProvidesDialog {
        guard let newest = Self.newestExportableRoute() else {

            throw RouteExportIntentError.noExportableRoute
        }

        let data = RouteExporter.render(
            format.exporterFormat,
            route: RoutePrivacyStore.shareable(newest.points.map { RouteMath.LatLng($0.lat, $0.lon) },
                                               sessionStart: newest.startTs)
                .map { RoutePoint(lat: $0.lat, lon: $0.lon) },
            startTs: newest.startTs,
            endTs: newest.endTs,
            sport: newest.sport,
            distanceM: newest.distanceM,
            timed: RoutePrivacyStore.shareable(newest.points.map {
                TCXExporter.RouteSample(ts: Int($0.tMs / 1000), lat: $0.lat, lon: $0.lon, altM: $0.altM)
            }, sessionStart: newest.startTs))

        let name = "noop-route-\(newest.startTs).\(format.rawValue)"

        return .result(value: IntentFile(data: data, filename: name, type: .data),
                       dialog: "Exported your most recent route.")
    }

    struct Resolved {
        let startTs: Int
        let endTs: Int
        let sport: String
        let distanceM: Double
        let points: [WorkoutRoutePoint]
    }

    static func newestExportableRoute(from map: [String: WorkoutRoute]? = nil) -> Resolved? {
        let routes = map ?? RouteStore.loadMap()
        var best: Resolved?
        for (key, route) in routes where route.hasExportableMeasurements {
            guard let points = route.points, let last = points.last,
                  let parsed = Self.parseKey(key) else { continue }
            let endTs = Int(last.tMs / 1_000)
            guard endTs > parsed.startTs else { continue }
            let candidate = Resolved(startTs: parsed.startTs, endTs: endTs, sport: parsed.sport,
                                     distanceM: route.distanceM, points: points)
            if best == nil || candidate.startTs > best!.startTs { best = candidate }
        }
        return best
    }

    static func parseKey(_ key: String) -> (startTs: Int, sport: String)? {
        let parts = key.split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false)
        guard parts.count == 2, let startTs = Int(parts[0]), !parts[1].isEmpty else { return nil }
        return (startTs, String(parts[1]))
    }
}
#endif
