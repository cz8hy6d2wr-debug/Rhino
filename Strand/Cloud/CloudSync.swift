#if AURA_CLOUD_CONNECT
import Foundation
import StrandImport
import WhoopStore

enum CloudSync {

    static let firstWindow: TimeInterval = 365 * 86_400
    static let overlap: TimeInterval = 2 * 86_400

    static func lastSync(_ service: CloudService) -> Date? {
        let t = UserDefaults.standard.double(forKey: "cloud.lastSync.\(service.rawValue)")
        return t > 0 ? Date(timeIntervalSince1970: t) : nil
    }

    @MainActor
    static func sync(_ service: CloudService, model: AppModel) async throws -> ImportLog.Batch? {
        guard let store = await model.repo.storeHandle() else { throw CloudError.failed(String(localized: "The record could not be opened.")) }
        let now = Date()
        let since = lastSync(service).map { $0.addingTimeInterval(-overlap) } ?? now.addingTimeInterval(-firstWindow)
        let token = try await CloudConnector.shared.accessToken(service)
        let result: WearableImportResult
        switch service {
        case .strava: result = StravaReader.result(try await stravaActivities(token: token, since: since))
        case .withings: result = try await withings(token: token, since: since, until: now)
        }
        let before = (try? await store.importWatermarks()) ?? [:]
        try await WearableImporter.write(result, into: store, maxHR: model.profile.effortHRmax, sex: model.profile.sex)
        let span = result.summary.earliest.flatMap { from in result.summary.latest.map { from...max(from, $0) } }
        let batch = try? await store.recordImport(kind: .file, source: String(localized: "\(service.name), connected"),
                                                  fileName: nil, before: before, deviceIds: [result.brand.sourceId],
                                                  fileSpan: span)
        try? await store.checkpointWAL()
        UserDefaults.standard.set(now.timeIntervalSince1970, forKey: "cloud.lastSync.\(service.rawValue)")
        await model.intelligence.analyzeRecent()
        await model.repo.refresh()
        return batch
    }

    static func stravaActivities(token: String, since: Date) async throws -> [WearableWorkout] {
        var all: [WearableWorkout] = []
        for page in 1...50 {
            var comps = URLComponents(string: "https://www.strava.com/api/v3/athlete/activities")!
            comps.queryItems = [.init(name: "after", value: String(Int(since.timeIntervalSince1970))),
                                .init(name: "per_page", value: "100"), .init(name: "page", value: String(page))]
            var request = URLRequest(url: comps.url!)
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            let data = try await fetch(request, service: .strava)
            let batch = try StravaReader.workouts(from: data)
            all += batch
            if (try JSONSerialization.jsonObject(with: data) as? [Any])?.count ?? 0 < 100 { break }
        }
        return all
    }

    static func withings(token: String, since: Date, until: Date) async throws -> WearableImportResult {
        let ymd = DateFormatter()
        ymd.locale = Locale(identifier: "en_US_POSIX"); ymd.dateFormat = "yyyy-MM-dd"
        let measures = try WithingsReader.body(try await withingsCall(token, "https://wbsapi.withings.net/measure", [
            "action": "getmeas", "meastypes": "1",
            "startdate": String(Int(since.timeIntervalSince1970)), "enddate": String(Int(until.timeIntervalSince1970)),
        ]))
        var sleeps: [WearableSleepSession] = []
        var activity: [WearableDailyRow] = []

        for (endpoint, action, fields) in [
            ("https://wbsapi.withings.net/v2/sleep", "getsummary",
             "deepsleepduration,lightsleepduration,remsleepduration,wakeupduration,total_sleep_time,sleep_efficiency,hr_average,hr_min,rr_average,sleep_score"),
            ("https://wbsapi.withings.net/v2/measure", "getactivity", "steps,distance,calories,totalcalories,hr_average,hr_max"),
        ] {
            var offset = 0
            for _ in 0..<50 {
                var params = ["action": action, "startdateymd": ymd.string(from: since), "enddateymd": ymd.string(from: until),
                              "data_fields": fields]
                if offset > 0 { params["offset"] = String(offset) }
                let body = try WithingsReader.body(try await withingsCall(token, endpoint, params))
                if action == "getsummary" { sleeps += WithingsReader.sleeps(body) } else { activity += WithingsReader.activity(body) }
                guard (body["more"] as? NSNumber)?.boolValue == true || (body["more"] as? Bool) == true,
                      let next = (body["offset"] as? NSNumber)?.intValue else { break }
                offset = next
            }
        }
        return WithingsReader.result(weights: WithingsReader.weights(measures), sleeps: sleeps, activity: activity)
    }

    private static func withingsCall(_ token: String, _ endpoint: String, _ params: [String: String]) async throws -> Data {
        var request = CloudOAuth.form(URL(string: endpoint)!, params)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        return try await fetch(request, service: .withings)
    }

    private static func fetch(_ request: URLRequest, service: CloudService) async throws -> Data {
        let (data, response) = try await URLSession.shared.data(for: request)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        if code == 401 { throw CloudError.failed(String(localized: "\(service.name) asked to sign in again.")) }
        if code == 429 { throw CloudError.failed(String(localized: "\(service.name) asked Aura to slow down. Try again in 15 minutes.")) }
        guard (200..<300).contains(code) else { throw CloudError.failed(String(localized: "\(service.name) answered with an error (\(code)).")) }
        return data
    }
}
#endif
