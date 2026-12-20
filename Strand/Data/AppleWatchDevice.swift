import Foundation
import WhoopStore

enum AppleWatchDevice {

    static let deviceId = Repository.appleHealthSource

    static let recentWindowDays = 14

    static let candidateCapabilities: Set<Metric> = [.hr, .hrv, .sleep, .steps, .spo2, .skinTemp]

    static func capabilities(daily: [DailyMetric], apple: [AppleDaily]) -> Set<Metric> {
        var caps: Set<Metric> = []
        if daily.contains(where: { $0.restingHr != nil })
            || apple.contains(where: { $0.avgHr != nil || $0.maxHr != nil }) { caps.insert(.hr) }
        if daily.contains(where: { $0.avgHrv != nil }) { caps.insert(.hrv) }
        if daily.contains(where: { ($0.totalSleepMin ?? 0) > 0 }) { caps.insert(.sleep) }
        if daily.contains(where: { ($0.steps ?? 0) > 0 })
            || apple.contains(where: { ($0.steps ?? 0) > 0 }) { caps.insert(.steps) }
        if daily.contains(where: { $0.spo2Pct != nil }) { caps.insert(.spo2) }
        if daily.contains(where: { $0.skinTempDevC != nil }) { caps.insert(.skinTemp) }

        return caps.intersection(candidateCapabilities)
    }

    static func device(daily: [DailyMetric], apple: [AppleDaily], authorized: Bool,
                       existing: PairedDevice? = nil, now: Date = Date()) -> PairedDevice? {
        guard authorized else { return nil }
        let caps = capabilities(daily: daily, apple: apple)

        guard !caps.isEmpty else { return nil }

        let ts = Int(now.timeIntervalSince1970)
        return PairedDevice(
            id: deviceId,
            brand: "Apple",
            model: "Apple Watch",

            nickname: existing?.nickname,
            peripheralId: nil,
            sourceKind: .liveAppleWatch,
            capabilities: caps,

            status: existing?.status ?? .paired,
            addedAt: existing?.addedAt ?? ts,
            lastSeenAt: ts)
    }

    static func shouldAutoActivate(current: PairedDevice?, currentHasRecentData: Bool) -> Bool {
        guard let current else { return true }
        return current.id == Repository.whoopSource
            && current.status == .active
            && current.sourceKind == .liveBLE
            && current.brand.caseInsensitiveCompare("WHOOP") == .orderedSame
            && current.model.caseInsensitiveCompare("WHOOP") == .orderedSame
            && current.peripheralId == nil
            && !currentHasRecentData
    }

    static func recentDayRange(now: Date = Date()) -> (from: String, to: String) {
        let fromDate = Calendar.current.date(byAdding: .day, value: -recentWindowDays, to: now) ?? now
        return (dayString(fromDate), dayString(now))
    }

    @MainActor
    static func registerIfAuthorized(registry: DeviceRegistry, store: WhoopStore,
                                     authorized: Bool, now: Date = Date()) async {
        guard authorized else { return }
        let range = recentDayRange(now: now)

        let daily = (try? await store.dailyMetrics(deviceId: deviceId, from: range.from, to: range.to)) ?? []
        let apple = (try? await store.appleDaily(deviceId: deviceId, from: range.from, to: range.to)) ?? []

        let existing = registry.devices.first(where: { $0.id == deviceId })
        guard let device = device(daily: daily, apple: apple, authorized: authorized,
                                  existing: existing, now: now) else { return }
        registry.add(device)
    }

    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"; f.timeZone = TimeZone.current; return f
    }()
    private static func dayString(_ date: Date) -> String { dayFormatter.string(from: date) }
}
