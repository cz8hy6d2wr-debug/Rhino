#if os(iOS)
import Foundation
import AuthenticationServices
import CryptoKit
import Security
import UIKit
import WhoopProtocol
import WhoopStore
import StrandImport
import StrandAnalytics

@MainActor
final class GoogleHealthLink: NSObject, ObservableObject, ASWebAuthenticationPresentationContextProviding {
    static let shared = GoogleHealthLink()

    enum State: Equatable {
        case signedOut
        case connected

        case needsSignIn
    }

    @Published private(set) var state: State
    @Published private(set) var isBusy = false
    @Published private(set) var lastSync: Date?
    @Published private(set) var lastError: String?

    @Published private(set) var needsMoreAccess = false

    static var scopes: String { GoogleHealthSync.Scope.allCases.map(\.rawValue).joined(separator: " ") }
    private static let lastSyncKey = "noop.googleHealth.lastSync"
    private static let backfilledKey = "noop.googleHealth.backfilled"
    private static let needsSignInKey = "noop.googleHealth.needsSignIn"
    private static let carriesFitbitKey = "noop.googleHealth.carriesFitbit"
    private static let trackerBatteryKey = "noop.googleHealth.trackerBattery"
    private static let trackerBatteryStatusKey = "noop.googleHealth.trackerBatteryStatus"
    private static let trackerLastSyncKey = "noop.googleHealth.trackerLastSync"

    nonisolated static var carriesFitbit: Bool { UserDefaults.standard.bool(forKey: carriesFitbitKey) }

    var trackerBattery: Int? { UserDefaults.standard.object(forKey: Self.trackerBatteryKey) as? Int }

    var trackerBatteryStatus: String? { UserDefaults.standard.string(forKey: Self.trackerBatteryStatusKey) }

    var trackerLastSync: Date? { UserDefaults.standard.object(forKey: Self.trackerLastSyncKey) as? Date }

    private static let backfillDays = 180
    private static let syncInterval: TimeInterval = 30 * 60

    static var clientId: String? { ownClientId ?? buildClientId }
    static var isConfigured: Bool { clientId != nil }

    static var buildClientId: String? {
        #if DEBUG

        if CommandLine.arguments.contains("--noop-no-google-client") { return nil }
        #endif
        guard let raw = Bundle.main.object(forInfoDictionaryKey: "GoogleHealthClientId") as? String else { return nil }
        let id = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return id.isEmpty || id.hasPrefix("$(") ? nil : id
    }

    static let ownClientIdKey = "noop.googleHealth.clientId"

    static var ownClientId: String? {
        UserDefaults.standard.string(forKey: ownClientIdKey).flatMap { isValidClientId($0) ? $0 : nil }
    }

    static func isValidClientId(_ id: String) -> Bool {
        let parts = id.split(separator: "-", maxSplits: 1)
        return id.hasSuffix(".apps.googleusercontent.com") && parts.count == 2
            && parts[0].allSatisfy(\.isNumber) && !id.contains(where: \.isWhitespace)
    }

    func setOwnClientId(_ id: String?) {
        let clean = id?.trimmingCharacters(in: .whitespacesAndNewlines)
        if state != .signedOut, clean != Self.clientId { disconnect() }
        if let clean, Self.isValidClientId(clean) {
            UserDefaults.standard.set(clean, forKey: Self.ownClientIdKey)
        } else {
            UserDefaults.standard.removeObject(forKey: Self.ownClientIdKey)
        }
        objectWillChange.send()
    }

    static func redirectScheme(clientId: String) -> String {
        clientId.split(separator: ".").reversed().joined(separator: ".")
    }

    private var anchor: ASPresentationAnchor?

    override init() {
        let stored = Tokens.load() != nil
        state = !stored ? .signedOut : UserDefaults.standard.bool(forKey: Self.needsSignInKey) ? .needsSignIn : .connected
        lastSync = UserDefaults.standard.object(forKey: Self.lastSyncKey) as? Date
        super.init()
        updateAccess()
    }

    private func updateAccess() {
        let granted = state == .connected ? (Tokens.load()?.granted ?? []) : []
        let whole = granted.contains(.sleep) && granted.contains(.activity)
        needsMoreAccess = state == .connected && !whole
        UserDefaults.standard.set(whole, forKey: Self.carriesFitbitKey)
    }

    func connect(repo: Repository) async {
        guard let clientId = Self.clientId, !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        lastError = nil
        do {
            anchor = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
                .flatMap(\.windows).first { $0.isKeyWindow }
            let verifier = Self.randomURLSafe(bytes: 32)
            let challenge = Data(SHA256.hash(data: Data(verifier.utf8))).base64URLEncoded
            let state = UUID().uuidString
            let scheme = Self.redirectScheme(clientId: clientId)
            let redirect = "\(scheme):/oauth2redirect"
            var comps = URLComponents(string: "https://accounts.google.com/o/oauth2/v2/auth")!
            comps.queryItems = [
                .init(name: "client_id", value: clientId),
                .init(name: "redirect_uri", value: redirect),
                .init(name: "response_type", value: "code"),
                .init(name: "scope", value: Self.scopes),
                .init(name: "code_challenge", value: challenge),
                .init(name: "code_challenge_method", value: "S256"),
                .init(name: "state", value: state),
                .init(name: "prompt", value: "consent"),
            ]
            let callback: URL = try await withCheckedThrowingContinuation { cont in
                let session = ASWebAuthenticationSession(url: comps.url!, callbackURLScheme: scheme) { url, error in
                    if let url { cont.resume(returning: url) } else { cont.resume(throwing: error ?? LinkError.cancelled) }
                }
                session.presentationContextProvider = self
                if !session.start() { cont.resume(throwing: LinkError.cancelled) }
            }
            let items = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? []
            func item(_ name: String) -> String? { items.first { $0.name == name }?.value }
            guard item("state") == state, let code = item("code"), !code.isEmpty else {
                throw LinkError.google(item("error") ?? "no code")
            }
            let tokens = try await Self.tokenRequest([
                "grant_type": "authorization_code", "code": code, "client_id": clientId,
                "redirect_uri": redirect, "code_verifier": verifier,
            ], keepingRefresh: nil)
            guard tokens.save() else { throw LinkError.google("Keychain write failed") }
            UserDefaults.standard.set(false, forKey: Self.needsSignInKey)
            UserDefaults.standard.set(false, forKey: Self.backfilledKey)
            self.state = .connected
            updateAccess()
            await sync(repo: repo, force: true)
        } catch LinkError.cancelled {
            return
        } catch let error as ASWebAuthenticationSessionError where error.code == .canceledLogin {
            return
        } catch {
            lastError = error.localizedDescription
        }
    }

    func disconnect() {
        Tokens.clear()
        for key in [Self.lastSyncKey, Self.trackerBatteryKey, Self.trackerBatteryStatusKey, Self.trackerLastSyncKey] {
            UserDefaults.standard.removeObject(forKey: key)
        }
        UserDefaults.standard.set(false, forKey: Self.needsSignInKey)
        state = .signedOut
        updateAccess()
        lastSync = nil
        lastError = nil
    }

    nonisolated func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        MainActor.assumeIsolated { anchor ?? ASPresentationAnchor() }
    }

    nonisolated private static func parsed<T: Sendable>(_ parse: @escaping @Sendable () throws -> T) async throws -> T {
        try await Task.detached(priority: .utility) { try parse() }.value
    }

    static let enabledKey = "noop.google.enabled"

    static var enabled: Bool {
        get { UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: enabledKey) }
    }

    @Published private(set) var enabledSwitch = GoogleHealthLink.enabled

    func setEnabled(_ on: Bool) {
        Self.enabled = on
        enabledSwitch = on
    }

    func sync(repo: Repository, force: Bool = false) async {
        guard Self.enabled, state == .connected, !isBusy || force else { return }
        if !force, let lastSync, Date().timeIntervalSince(lastSync) < Self.syncInterval { return }
        guard let store = await repo.storeHandle() else { return }
        isBusy = true
        defer { isBusy = false }
        let granted = Tokens.load()?.granted ?? []
        let whole = granted.contains(.sleep) && granted.contains(.activity)
        let backfilled = UserDefaults.standard.bool(forKey: Self.backfilledKey)
        let now = Date()
        let from = now.addingTimeInterval(-Double(backfilled ? 14 : Self.backfillDays) * 86_400)
        let fromDay = Repository.localDayKey(from)
        do {
            var days: [String: GoogleHealthDay] = [:]
            let kinds: [GoogleHealthDaily.Kind] = whole
                ? GoogleHealthDaily.Kind.allCases : [.heartRateVariability, .restingHeartRate, .skinTemperature]
            for kind in kinds {
                var page: String?
                repeat {
                    let data = try await authorizedGet(GoogleHealthDaily.listURL(kind, fromDay: fromDay, pageToken: page))
                    let current = days
                    (days, page) = try await Self.parsed {
                        var folded = current
                        let next = try GoogleHealthDaily.fold(data, kind: kind, into: &folded)
                        return (folded, next)
                    }
                } while page != nil
            }
            if whole {
                try await syncWholeRecord(days: days, from: from, fromDay: fromDay, now: now, firstRead: !backfilled,
                                          store: store)
            } else {
                let existing = try await store.dailyMetrics(deviceId: Repository.fitbitHealthSource, from: fromDay,
                                                            to: "9999-12-31")
                let rows = Self.merged(days, into: existing)
                if !rows.isEmpty { _ = try await store.upsertDailyMetrics(rows, deviceId: Repository.fitbitHealthSource) }
            }

            if granted.contains(.settings) { try? await syncTracker() }

            IntelligenceEngine.forgetAnalyzeWatermark()
            UserDefaults.standard.set(true, forKey: Self.backfilledKey)
            lastSync = Date()
            UserDefaults.standard.set(lastSync, forKey: Self.lastSyncKey)
            lastError = nil
        } catch LinkError.signInEnded {
            UserDefaults.standard.set(true, forKey: Self.needsSignInKey)
            state = .needsSignIn
            updateAccess()
        } catch {
            lastError = error.localizedDescription
        }
    }

    nonisolated static func merged(_ days: [String: GoogleHealthDay], into existing: [DailyMetric]) -> [DailyMetric] {
        let byDay = Dictionary(existing.map { ($0.day, $0) }, uniquingKeysWith: { _, last in last })
        return days.keys.sorted().compactMap { day in
            guard let g = days[day] else { return nil }
            let r = byDay[day]
            guard g.hrvMs != nil || g.restingHr != nil || g.nightlySkinC != nil || g.spo2Pct != nil
                    || g.respRateBpm != nil else { return nil }
            return DailyMetric(
                day: day, totalSleepMin: r?.totalSleepMin, efficiency: r?.efficiency, deepMin: r?.deepMin,
                remMin: r?.remMin, lightMin: r?.lightMin, disturbances: r?.disturbances,
                restingHr: r?.restingHr ?? g.restingHr, avgHrv: g.hrvMs ?? r?.avgHrv, recovery: r?.recovery,
                strain: r?.strain, exerciseCount: r?.exerciseCount, spo2Pct: r?.spo2Pct ?? g.spo2Pct,
                skinTempDevC: g.skinDeviationC ?? r?.skinTempDevC, respRateBpm: r?.respRateBpm ?? g.respRateBpm,
                steps: r?.steps, activeKcalEst: r?.activeKcalEst, spo2Red: r?.spo2Red, spo2Ir: r?.spo2Ir,
                avgSdnn: r?.avgSdnn, skinTempC: g.nightlySkinC ?? r?.skinTempC, sleepHrOnly: r?.sleepHrOnly)
        }
    }

    private func syncWholeRecord(days: [String: GoogleHealthDay], from: Date, fromDay: String, now: Date,
                                 firstRead: Bool, store: WhoopStore) async throws {
        var days = days
        var nights: [GoogleHealthSync.Night] = []
        var page: String?
        repeat {
            let data = try await authorizedGet(GoogleHealthSync.sleepURL(fromDay: fromDay, pageToken: page))
            let read = try await Self.parsed { try GoogleHealthSync.nights(data) }
            nights += read.nights
            page = read.next
        } while page != nil
        for type in GoogleHealthSync.dayTotalTypes {
            var windowStart = from
            while windowStart < now {
                let windowEnd = min(now, windowStart.addingTimeInterval(Double(GoogleHealthSync.dayTotalWindowDays - 1) * 86_400))
                var next: String?
                repeat {
                    let body = GoogleHealthSync.dayTotalBody(fromDay: Repository.localDayKey(windowStart),
                                                             toDay: Repository.localDayKey(windowEnd), pageToken: next)
                    let data = try await authorizedPost(GoogleHealthSync.dayTotalURL(type), body: body)
                    let current = days
                    (days, next) = try await Self.parsed {
                        var folded = current
                        let next = try GoogleHealthSync.dayTotals(data, type: type, into: &folded)
                        return (folded, next)
                    }
                } while next != nil
                windowStart = windowEnd.addingTimeInterval(86_400)
            }
        }

        var main: [String: WearableSleepSession] = [:]
        for night in nights where night.isMain {
            let day = Repository.localDayKey(night.session.end)
            if (main[day]?.totalSleepMin ?? -1) < (night.session.totalSleepMin ?? 0) { main[day] = night.session }
        }
        for (day, night) in HealthSleepNights.mainNights(nights.map(\.session)) where main[day] == nil { main[day] = night }
        let fitbitDays = days.mapValues { g in
            FitbitStore.Day(restingHr: g.restingHr.map(Double.init), spo2: g.spo2Pct, respRate: g.respRateBpm,
                            steps: g.steps.map(Double.init), activeKcal: g.activeKcal, hrv: g.hrvMs,
                            skinTempDevC: g.skinDeviationC, skinTempC: g.nightlySkinC)
        }

        let windowStart = min(from, nights.map(\.session.start).min() ?? from)
        try await FitbitStore.store(days: fitbitDays, mainNights: main, nights: nights.map(\.session),
                                    start: windowStart, end: now, store: store)

        let besideStrap = !NoopStraps.paired((try? DeviceRegistryStore(dbQueue: store.registryWriter).all()) ?? []).isEmpty
        var hrStart = besideStrap ? now : firstRead ? from : max(from, now.addingTimeInterval(-2 * 86_400))

        var history: [WearableHeartPoint] = []
        while hrStart < now {
            let hrEnd = min(now, hrStart.addingTimeInterval(Double(GoogleHealthSync.heartRateWindowDays) * 86_400))
            var points: [WearableHeartPoint] = []
            var next: String?
            repeat {
                let data = try await authorizedPost(
                    GoogleHealthSync.heartRateURL, body: GoogleHealthSync.heartRateBody(from: hrStart, to: hrEnd, pageToken: next))
                let read = try await Self.parsed { try GoogleHealthSync.heartRate(data) }
                points += read.points
                next = read.next
            } while next != nil
            if !points.isEmpty {
                try await store.deleteHrSamples(deviceId: Repository.fitbitHealthSource,
                                                from: Int(hrStart.timeIntervalSince1970), to: Int(hrEnd.timeIntervalSince1970))
                _ = try await store.insert(Streams(hr: points.map { HRSample(ts: $0.ts, bpm: $0.bpm) }),
                                           deviceId: Repository.fitbitHealthSource)
                if firstRead { history += points }
            }
            hrStart = hrEnd
        }

        if firstRead {
            let profile = ProfileStore.persistedUserProfile
            let measured = UserDefaults.standard.string(forKey: MaxHeartRate.measuredLevelKey).flatMap { MaxHeartRate.Level(stored: $0) }
            let maxHR = MaxHeartRate.resolve(override: nil, age: profile.age, measured: measured?.bpm).bpm
            try await WearableImporter.scoreStoredHistory(store: store, deviceId: Repository.fitbitHealthSource,
                                                          heartRate: history, maxHR: maxHR, sex: profile.sex)
        }
    }

    private func syncTracker() async throws {
        let devices = try GoogleHealthSync.devices(try await authorizedGet(GoogleHealthSync.pairedDevicesURL))
        guard let tracker = devices.first(where: \.isTracker) else { return }
        let defaults = UserDefaults.standard
        defaults.set(tracker.batteryLevel, forKey: Self.trackerBatteryKey)
        defaults.set(tracker.batteryStatus, forKey: Self.trackerBatteryStatusKey)
        defaults.set(tracker.lastSync, forKey: Self.trackerLastSyncKey)
        if let model = tracker.model { defaults.set(model, forKey: Repository.fitbitModelKey) }
    }

    private func authorizedGet(_ url: URL) async throws -> Data {
        try await authorized(URLRequest(url: url))
    }

    private func authorizedPost(_ url: URL, body: Data) async throws -> Data {
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = body
        return try await authorized(request)
    }

    private func authorized(_ base: URLRequest) async throws -> Data {
        var token = try await accessToken(forceRefresh: false)
        for attempt in 0..<2 {
            var request = base
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            let (data, response) = try await URLSession.shared.data(for: request)
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            if code == 401, attempt == 0 {
                token = try await accessToken(forceRefresh: true)
                continue
            }
            guard (200..<300).contains(code) else {
                throw LinkError.google("HTTP \(code): \(String(data: data.prefix(300), encoding: .utf8) ?? "")")
            }
            return data
        }
        throw LinkError.signInEnded
    }

    private func accessToken(forceRefresh: Bool) async throws -> String {
        guard let tokens = Tokens.load() else { throw LinkError.signInEnded }
        if !forceRefresh, Date() < tokens.expiresAt.addingTimeInterval(-60) { return tokens.accessToken }
        guard let refresh = tokens.refreshToken, let clientId = Self.clientId else { throw LinkError.signInEnded }
        let fresh = try await Self.tokenRequest(["grant_type": "refresh_token", "refresh_token": refresh,
                                                 "client_id": clientId], keepingRefresh: refresh,
                                                keepingScope: tokens.scope)
        guard fresh.save() else { throw LinkError.google("Keychain write failed") }
        return fresh.accessToken
    }

    private static func tokenRequest(_ fields: [String: String], keepingRefresh: String?,
                                     keepingScope: String? = nil) async throws -> Tokens {
        var request = URLRequest(url: URL(string: "https://oauth2.googleapis.com/token")!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        request.httpBody = fields.map { "\($0.key)=\($0.value.addingPercentEncoding(withAllowedCharacters: allowed) ?? $0.value)" }
            .joined(separator: "&").data(using: .utf8)
        let (data, response) = try await URLSession.shared.data(for: request)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        let body = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        guard (200..<300).contains(code), let access = body["access_token"] as? String else {
            if body["error"] as? String == "invalid_grant" { throw LinkError.signInEnded }
            throw LinkError.google("token HTTP \(code): \(body["error"] as? String ?? "")")
        }
        let expiresIn = (body["expires_in"] as? NSNumber)?.doubleValue ?? 3_600
        return Tokens(accessToken: access, refreshToken: body["refresh_token"] as? String ?? keepingRefresh,
                      expiresAt: Date().addingTimeInterval(expiresIn),
                      scope: body["scope"] as? String ?? keepingScope)
    }

    private static func randomURLSafe(bytes count: Int) -> String {
        var bytes = [UInt8](repeating: 0, count: count)
        _ = SecRandomCopyBytes(kSecRandomDefault, count, &bytes)
        return Data(bytes).base64URLEncoded
    }

    enum LinkError: LocalizedError {
        case cancelled
        case signInEnded
        case google(String)
        var errorDescription: String? {
            switch self {
            case .cancelled: return String(localized: "Sign-in cancelled")
            case .signInEnded: return String(localized: "Sign in to Google Health again")
            case .google(let detail): return detail
            }
        }
    }

    struct Tokens: Codable {
        let accessToken: String
        let refreshToken: String?
        let expiresAt: Date

        var scope: String?

        var granted: Set<GoogleHealthSync.Scope> {
            guard let scope else { return [.metrics] }
            return Set(scope.split(separator: " ").compactMap { GoogleHealthSync.Scope(rawValue: String($0)) })
        }

        private static var query: [String: Any] {
            [kSecClass as String: kSecClassGenericPassword,
             kSecAttrService as String: "com.noop.googlehealth",
             kSecAttrAccount as String: "oauth-tokens"]
        }

        func save() -> Bool {
            guard let data = try? JSONEncoder().encode(self) else { return false }
            SecItemDelete(Self.query as CFDictionary)
            var attrs = Self.query
            attrs[kSecValueData as String] = data
            attrs[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            return SecItemAdd(attrs as CFDictionary, nil) == errSecSuccess
        }

        static func load() -> Tokens? {
            var q = query
            q[kSecReturnData as String] = kCFBooleanTrue
            q[kSecMatchLimit as String] = kSecMatchLimitOne
            var item: CFTypeRef?
            guard SecItemCopyMatching(q as CFDictionary, &item) == errSecSuccess, let data = item as? Data else { return nil }
            return try? JSONDecoder().decode(Tokens.self, from: data)
        }

        static func clear() { SecItemDelete(query as CFDictionary) }
    }
}

private extension Data {
    var base64URLEncoded: String {
        base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}
#endif
