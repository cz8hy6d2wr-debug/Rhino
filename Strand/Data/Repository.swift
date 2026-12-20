import Foundation
import Combine
import Observation
import WhoopStore
import WhoopProtocol
import StrandAnalytics
import StrandDesign

struct ImportedSleepFigures: Equatable, Codable {
    var performancePct: Double?
    var consistencyPct: Double?
    var needMin: Double?
    var debtMin: Double?
}

struct ResolvedMetricPoint: Equatable, Sendable {
    let day: String
    let value: Double
    let source: String
    let sourceKey: String
}

struct MetricSourceCandidate: Equatable, Hashable, Sendable {
    let source: String
    let key: String
}

struct MetricSeriesResolution: Equatable, Sendable {
    let requestedSource: String
    let candidates: [MetricSourceCandidate]
    let points: [ResolvedMetricPoint]

    var readFailed = false

    var values: [(day: String, value: Double)] { points.map { ($0.day, $0.value) } }

    var usedSources: [String] {
        var seen = Set<String>()
        var ordered: [String] = []
        for point in points where !seen.contains(point.source) {
            seen.insert(point.source)
            ordered.append(point.source)
        }
        return ordered
    }
}

struct ScoreInputProvider: Equatable, Sendable {
    let sourceId: String
    let brand: String?
}

enum DailyMetricSource: Equatable {
    case whoopImport
    case noopComputed
    case appleHealth
    case localCache

    var vitalPriority: Int {
        switch self {
        case .whoopImport:  return 0
        case .noopComputed: return 1
        case .appleHealth:  return 2
        case .localCache:   return 3
        }
    }
}

struct SourcedDailyMetric: Equatable {
    let metric: DailyMetric
    let source: DailyMetricSource
}

struct RepositoryFreshness: Equatable, Sendable {
    var importedDays: Int = 0
    var computedDays: Int = 0
    var appleDays: Int = 0
    var importedSleeps: Int = 0
    var computedSleeps: Int = 0
    var earliestDay: String?
    var latestDay: String?

    static let empty = RepositoryFreshness()
}

struct SleepDeletionSnapshot: Equatable {
    let session: CachedSleepSession
    let ownerDeviceId: String

    let endTs: Int

    var motion: [Double]?

    var sleepState: [Int]?
}

@MainActor
@Observable
final class Repository {

    @ObservationIgnored private(set) var deviceId: String

    var computedDeviceId: String { deviceId + "-noop" }

    private var canonicalDeviceId: String { Self.whoopSource }
    private var canonicalComputedId: String { Self.whoopSource + "-noop" }

    var importedReadIds: [String] {
        deviceId == canonicalDeviceId ? [deviceId] : [deviceId, canonicalDeviceId]
    }

    var computedReadIds: [String] {
        computedDeviceId == canonicalComputedId ? [computedDeviceId] : [computedDeviceId, canonicalComputedId]
    }

    private var sleepOwnerIds: [String] { computedReadIds + importedReadIds }

    var activeDeviceIsOura: Bool { DeviceBrandCatalog.isOura(deviceId) }
    @ObservationIgnored private var store: WhoopStore?

    @ObservationIgnored private var keptFingerprints: [String: (seq: Int, value: String)] = [:]

    var days: [DailyMetric] = [] { didSet { daysSubject.send(days) } }

    @ObservationIgnored private(set) var measureOwnersByDay: [SourceOrder.Measure: [String: String]] = [:]

    @ObservationIgnored private(set) var dayOwnersByDay: [String: String] = [:]

    @ObservationIgnored private let daysSubject = CurrentValueSubject<[DailyMetric], Never>([])
    var daysPublisher: AnyPublisher<[DailyMetric], Never> { daysSubject.eraseToAnyPublisher() }

    private(set) var activeKcalDays: Set<String> = []

    private(set) var strapWornSecondsByDay: [String: Double] = [:]

    private(set) var chargeBaselines: ChargeBaselines.Resolved?

    var sleeps: [CachedSleepSession] = [] {
        didSet { NoopCycleDay.hold(sleeps); Task { await refileIntakeAfterNights() } }
    }

    var importedSleep: [String: ImportedSleepFigures] = [:]
    var loaded = false { didSet { loadedSubject.send(loaded) } }
    @ObservationIgnored private let loadedSubject = CurrentValueSubject<Bool, Never>(false)
    var loadedPublisher: AnyPublisher<Bool, Never> { loadedSubject.eraseToAnyPublisher() }

    private(set) var freshness: RepositoryFreshness = .empty

    private(set) var vitalRows: [SourcedDailyMetric] = []

    private(set) var refreshSeq = 0 { didSet { refreshSeqSubject.send(refreshSeq) } }
    @ObservationIgnored private let refreshSeqSubject = CurrentValueSubject<Int, Never>(0)
    var refreshSeqPublisher: AnyPublisher<Int, Never> { refreshSeqSubject.eraseToAnyPublisher() }

    private(set) var hydrationSeq = 0 { didSet { hydrationSeqSubject.send(hydrationSeq) } }
    @ObservationIgnored private let hydrationSeqSubject = CurrentValueSubject<Int, Never>(0)
    var hydrationSeqPublisher: AnyPublisher<Int, Never> { hydrationSeqSubject.eraseToAnyPublisher() }
    func noteHydrationChanged() { hydrationSeq += 1 }

    private(set) var cycleTrackingSeq = 0
    func noteCycleTrackingChanged() { cycleTrackingSeq += 1 }

    @ObservationIgnored var workoutsLog: ((String) -> Void)?

    struct StrainProfile: Sendable { let hrMax: Double; let sex: String }
    @ObservationIgnored var strainProfile: StrainProfile?

    private func emitWorkouts(_ build: @autoclosure () -> String) {
        guard TestCentre.active(.workouts), let workoutsLog else { return }
        workoutsLog(build())
    }

    init(deviceId: String) {
        self.deviceId = deviceId
        restoreSavedCaches()
    }

    private struct SavedCaches: Codable {
        let days: [DailyMetric]
        let sleeps: [CachedSleepSession]
        let importedSleep: [String: ImportedSleepFigures]
    }

    nonisolated private static var savedCachesURL: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("com.noopapp.noop/recent-caches.json")
    }

    nonisolated static func clearSavedCaches() {
        if let url = savedCachesURL { try? FileManager.default.removeItem(at: url) }
    }

    private func restoreSavedCaches() {
        guard let url = Self.savedCachesURL, let data = try? Data(contentsOf: url),
              let saved = try? JSONDecoder().decode(SavedCaches.self, from: data), !saved.days.isEmpty else { return }
        days = saved.days
        sleeps = Self.shownSleeps(saved.sleeps)
        importedSleep = saved.importedSleep
        loaded = true
    }

    private func saveCaches() {
        guard let url = Self.savedCachesURL else { return }
        let saved = SavedCaches(days: days, sleeps: sleeps, importedSleep: importedSleep)
        Task.detached(priority: .utility) {
            guard let data = try? JSONEncoder().encode(saved) else { return }
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        }
    }

    @discardableResult
    func adoptActiveDeviceId(_ id: String) -> Bool {
        let trimmed = id.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, trimmed != deviceId else { return false }
        deviceId = trimmed
        return true
    }

    #if DEBUG

    func setStoreForTesting(_ s: WhoopStore) { self.store = s }
    #endif

    private func rawPhysiologyReadIds(store: WhoopStore) -> [String] {
        let paired = (try? DeviceRegistryStore(dbQueue: store.registryWriter).all()) ?? []
        let registeredWhoops = paired.filter {
            $0.brand.caseInsensitiveCompare("WHOOP") == .orderedSame
        }.map(\.id)
        return Self.rawWhoopSourceIds(activeDeviceId: deviceId, registeredWhoopIds: registeredWhoops)
    }

    nonisolated static func workoutNamespaces(rawIds: [String]) -> [String] {
        deletableWorkoutNamespaces(rawIds: rawIds)
            + [WorkoutSource.appleHealthSource, "lifting", "activity-file", WorkoutSource.stravaSource]
            + ["google-health-import", "samsung-import", "withings-import", "zepp-import", "polar-import", "strava-import", xiaomiBandSource]
    }

    nonisolated static func deletableWorkoutNamespaces(rawIds: [String]) -> [String] {
        (rawIds + rawIds.map { $0.hasSuffix("-noop") ? $0 : $0 + "-noop" })
            .reduce(into: [String]()) { acc, id in
                if !acc.contains(id) { acc.append(id) }
            }
    }

    nonisolated static func rawWhoopSourceIds(activeDeviceId: String,
                                             registeredWhoopIds: [String]) -> [String] {
        let canonical = Self.whoopSource
        let middle = registeredWhoopIds.filter { $0 != activeDeviceId && $0 != canonical }
        return ([activeDeviceId] + middle + [canonical]).reduce(into: [String]()) {
            if !$0.contains($1) { $0.append($1) }
        }
    }

    private func rawComputedReadIds(store: WhoopStore) -> [String] {
        rawPhysiologyReadIds(store: store).map { $0.hasSuffix("-noop") ? $0 : $0 + "-noop" }
    }

    func restingHeartRateByDay(from: String, to: String) async -> [String: Double] {
        guard let store = await ensureStore() else { return [:] }
        var out: [String: Double] = [:]
        for d in await unionComputedDailyMetrics(store: store, from: from, to: to) {
            if let r = d.restingHr { out[d.day] = Double(r) }
        }
        for d in await unionDailyMetrics(store: store, from: from, to: to) {
            if let r = d.restingHr { out[d.day] = Double(r) }
        }
        return out
    }

    private func unionDailyMetrics(store: WhoopStore, from: String, to: String) async -> [DailyMetric] {
        var byDay: [String: DailyMetric] = [:]
        for id in importedReadIds {
            for m in (try? await store.dailyMetrics(deviceId: id, from: from, to: to)) ?? [] {
                byDay[m.day] = byDay[m.day].map { Self.coalesceDay($0, m) } ?? m
            }
        }
        return byDay.values.sorted { $0.day < $1.day }
    }

    func gravitySamplesUnion(from: Int, to: Int, limit: Int = 200_000) async -> [GravitySample] {
        guard let store = await storeHandle() else { return [] }
        var lists: [[GravitySample]] = []
        for id in rawPhysiologyReadIds(store: store) {
            lists.append((try? await store.gravitySamples(deviceId: id, from: from, to: to, limit: limit)) ?? [])
        }
        return Self.mergeGravityByTs(lists)
    }

    nonisolated static func mergeGravityByTs(_ lists: [[GravitySample]]) -> [GravitySample] {
        if lists.count == 1 { return lists[0] }
        var byTs: [Int: GravitySample] = [:]
        for list in lists {
            for s in list where byTs[s.ts] == nil { byTs[s.ts] = s }
        }
        return byTs.values.sorted { $0.ts < $1.ts }
    }

    nonisolated static func mergeRRByIdentity(_ lists: [[RRInterval]]) -> [RRInterval] {
        if lists.count == 1 { return lists[0] }
        struct BeatKey: Hashable { let ts: Int; let rrMs: Int; let seq: Int }
        var seen = Set<BeatKey>()
        var out: [RRInterval] = []
        for list in lists {
            for beat in list where seen.insert(BeatKey(ts: beat.ts, rrMs: beat.rrMs, seq: beat.seq)).inserted {
                out.append(beat)
            }
        }
        if out.contains(where: { $0.srcChannel?.isWhoop5Transport == true || $0.srcChannel == .whoop4Historical }) {

            return out.enumerated().sorted {
                $0.element.ts != $1.element.ts ? $0.element.ts < $1.element.ts : $0.offset < $1.offset
            }.map(\.element)
        }
        return out.sorted {
            if $0.ts != $1.ts { return $0.ts < $1.ts }
            if $0.seq != $1.seq { return $0.seq < $1.seq }
            if $0.rrMs != $1.rrMs { return $0.rrMs < $1.rrMs }
            return ($0.ord ?? Int.min) < ($1.ord ?? Int.min)
        }
    }

    nonisolated static func coalesceDay(_ winner: DailyMetric, _ filler: DailyMetric) -> DailyMetric {
        let sleepFromFiller = winner.totalSleepMin == nil && winner.efficiency == nil &&
            winner.deepMin == nil && winner.remMin == nil && winner.lightMin == nil &&
            winner.disturbances == nil
        let rawSpo2FromFiller = winner.spo2Red == nil && winner.spo2Ir == nil
        return DailyMetric(
            day: winner.day,
            totalSleepMin: sleepFromFiller ? filler.totalSleepMin : winner.totalSleepMin,
            efficiency: sleepFromFiller ? filler.efficiency : winner.efficiency,
            deepMin: sleepFromFiller ? filler.deepMin : winner.deepMin,
            remMin: sleepFromFiller ? filler.remMin : winner.remMin,
            lightMin: sleepFromFiller ? filler.lightMin : winner.lightMin,
            disturbances: sleepFromFiller ? filler.disturbances : winner.disturbances,
            restingHr: winner.restingHr ?? filler.restingHr,
            avgHrv: winner.avgHrv ?? filler.avgHrv,
            recovery: winner.recovery ?? filler.recovery,
            strain: winner.strain ?? filler.strain,
            exerciseCount: winner.exerciseCount ?? filler.exerciseCount,
            spo2Pct: winner.spo2Pct ?? filler.spo2Pct,
            skinTempDevC: winner.skinTempDevC ?? filler.skinTempDevC,
            respRateBpm: winner.respRateBpm ?? filler.respRateBpm,
            steps: winner.steps ?? filler.steps,
            activeKcalEst: winner.activeKcalEst ?? filler.activeKcalEst,
            spo2Red: rawSpo2FromFiller ? filler.spo2Red : winner.spo2Red,
            spo2Ir: rawSpo2FromFiller ? filler.spo2Ir : winner.spo2Ir,

            skinTempC: winner.skinTempC ?? filler.skinTempC,

            sleepHrOnly: sleepFromFiller ? filler.sleepHrOnly : winner.sleepHrOnly
        )
    }

    private func unionMetricSeries(store: WhoopStore, key: String, from: String, to: String) async -> [MetricPoint] {
        var byDay: [String: MetricPoint] = [:]
        for id in importedReadIds {
            for p in (try? await store.metricSeries(deviceId: id, key: key, from: from, to: to)) ?? [] where byDay[p.day] == nil {
                byDay[p.day] = p
            }
        }
        return byDay.values.sorted { $0.day < $1.day }
    }

    private func unionSleepSessions(store: WhoopStore, from: Int, to: Int, limit: Int = 4000) async -> [CachedSleepSession] {
        Self.dedupBlocks(await unionRawSleepBlocks(store: store, ids: rawPhysiologyReadIds(store: store), from: from, to: to, limit: limit))
    }

    private func unionComputedDailyMetrics(store: WhoopStore, from: String, to: String) async -> [DailyMetric] {
        var byDay: [String: DailyMetric] = [:]
        for id in computedReadIds {
            for m in (try? await store.dailyMetrics(deviceId: id, from: from, to: to)) ?? [] {
                byDay[m.day] = byDay[m.day].map { Self.coalesceDay($0, m) } ?? m
            }
        }
        return byDay.values.sorted { $0.day < $1.day }
    }

    private func unionComputedSleepSessions(store: WhoopStore, from: Int, to: Int, limit: Int = 4000) async -> [CachedSleepSession] {
        Self.dedupBlocks(await unionRawSleepBlocks(store: store, ids: rawComputedReadIds(store: store), from: from, to: to, limit: limit))
    }

    private func unionRawSleepBlocks(store: WhoopStore, ids: [String], from: Int, to: Int, limit: Int = 4000) async -> [CachedSleepSession] {
        var blocks: [CachedSleepSession] = []
        for id in ids {
            blocks += (try? await store.sleepSessions(deviceId: id, from: from, to: to, limit: limit)) ?? []
        }
        return blocks
    }

    nonisolated static func dedupBlocks(_ blocks: [CachedSleepSession]) -> [CachedSleepSession] {
        var seen = Set<[Int]>()
        var out: [CachedSleepSession] = []
        for b in blocks {
            let key = [b.startTs, b.endTs]
            guard seen.insert(key).inserted else { continue }
            let overlapsOtherSource = out.contains { kept in
                guard let source = b.deviceId, let keptSource = kept.deviceId,
                      source != keptSource else { return false }
                let start = max(b.effectiveStartTs, kept.effectiveStartTs)
                let end = min(b.endTs, kept.endTs)
                let bDuration = b.endTs - b.effectiveStartTs
                let keptDuration = kept.endTs - kept.effectiveStartTs
                let overlap = end - start
                return bDuration > 0 && keptDuration > 0 &&
                    overlap > bDuration / 2 && overlap > keptDuration / 2
            }
            if !overlapsOtherSource { out.append(b) }
        }
        return out
    }

    nonisolated private static func dedupWorkoutsByNaturalKey(_ rows: [WorkoutRow]) -> [WorkoutRow] {
        var seen = Set<String>()
        var out: [WorkoutRow] = []
        for r in rows {
            let key = "\(r.startTs)-\(r.endTs)-\(r.sport)-\(r.source)"
            if seen.insert(key).inserted { out.append(r) }
        }
        return out
    }

    func unionLatestHRSampleTs(store: WhoopStore) async -> Int? {
        var latest: Int?
        for id in importedReadIds {
            if let ts = (try? await store.latestHRSampleTs(deviceId: id)) ?? nil {
                latest = max(latest ?? ts, ts)
            }
        }
        return latest
    }

    var today: DailyMetric? {
        let now = Date()
        return Repository.resolveToday(days: days,
                                       logicalKey: Repository.logicalDayKey(now),
                                       localKey: Repository.localDayKey(now))
    }

    nonisolated static func resolveToday(days: [DailyMetric], logicalKey: String, localKey: String) -> DailyMetric? {
        if localKey != logicalKey,
           let localRow = days.last(where: { $0.day == localKey && $0.totalSleepMin != nil }) {
            return localRow
        }
        return days.last(where: { $0.day == logicalKey })
    }

    nonisolated static func widgetAnchor(days: [DailyMetric], logicalKey: String, localKey: String) -> DailyMetric? {
        let todayRow = resolveToday(days: days, logicalKey: logicalKey, localKey: localKey)
        if todayRow?.recovery != nil { return todayRow }
        let carriedKey = todayRow?.day ?? logicalKey
        return days.last(where: { $0.recovery != nil && $0.day < carriedKey })
    }

    static func widgetAnchor(days: [DailyMetric], now: Date = Date()) -> DailyMetric? {
        widgetAnchor(days: days, logicalKey: logicalDayKey(now), localKey: localDayKey(now))
    }

    @ObservationIgnored private var widgetAnchorMemo = WidgetAnchorMemo()

    func cachedWidgetAnchor(now: Date = Date()) -> DailyMetric? {
        widgetAnchorMemo.resolve(
            days: days,
            seq: refreshSeq,
            logicalKey: Self.logicalDayKey(now),
            localKey: Self.localDayKey(now)
        ) { Repository.widgetAnchor(days: $0, logicalKey: $1, localKey: $2) }
    }

    static func lastVitalsDay(days: [DailyMetric], now: Date = Date()) -> DailyMetric? {
        lastVitalsDay(days: days, todayKey: max(logicalDayKey(now), localDayKey(now)))
    }

    nonisolated static func lastVitalsDay(days: [DailyMetric], todayKey: String) -> DailyMetric? {
        DailyMetric.lastVitalsDay(days: days, todayKey: todayKey)
    }

    nonisolated static func lastSpo2Day(days: [DailyMetric], todayKey: String) -> DailyMetric? {
        DailyMetric.lastSpo2Day(days: days, todayKey: todayKey)
    }

    nonisolated static func lastSkinTempDay(days: [DailyMetric], todayKey: String) -> DailyMetric? {
        DailyMetric.lastSkinTempDay(days: days, todayKey: todayKey)
    }

    nonisolated static func lastSkinTempReadingDay(days: [DailyMetric], todayKey: String) -> DailyMetric? {
        DailyMetric.lastSkinTempReadingDay(days: days, todayKey: todayKey)
    }

    nonisolated static func lastHrvDay(days: [DailyMetric], todayKey: String) -> DailyMetric? {
        DailyMetric.lastHrvDay(days: days, todayKey: todayKey)
    }

    nonisolated static func lastRestingHrDay(days: [DailyMetric], todayKey: String) -> DailyMetric? {
        DailyMetric.lastRestingHrDay(days: days, todayKey: todayKey)
    }

    nonisolated static func lastRespDay(days: [DailyMetric], todayKey: String) -> DailyMetric? {
        guard let newest = days.last(where: { $0.respRateBpm != nil && $0.day < todayKey }) else { return nil }
        return newest.day >= Baselines.cutoffKey(todayKey: todayKey) ? newest : nil
    }

    var week: [DailyMetric] {
        let cutoff = Repository.localDayKey(Calendar.current.date(byAdding: .day, value: -6, to: Date()) ?? Date())
        return days.filter { $0.day >= cutoff }
    }

    var vitalMetricRows: [SourcedDailyMetric] {
        vitalRows.isEmpty ? days.map { SourcedDailyMetric(metric: $0, source: .localCache) } : vitalRows
    }

    nonisolated static func applyingEditedSleepSessions(_ sessions: [CachedSleepSession],
                                                        to days: [DailyMetric]) -> [DailyMetric] {
        guard sessions.contains(where: \.userEdited) else { return days }
        let offsetSec = TimeZone.current.secondsFromGMT()
        let habitualBlocks = sessions.compactMap { session -> SleepStageTotals.HistoryBlock? in
            let start = session.effectiveStartTs, end = session.endTs
            guard end > start else { return nil }
            let midpoint = start + (end - start) / 2
            return SleepStageTotals.HistoryBlock(
                start: start,
                end: end,
                dayKey: AnalyticsEngine.dayString(midpoint, offsetSec: offsetSec)
            )
        }
        let habitualMidsleepSec = SleepStageTotals.habitualMidsleepSec(habitualBlocks, offsetSec: offsetSec)
        let sessionsByDay = Dictionary(grouping: sessions) { session in
            AnalyticsEngine.dayString(session.endTs, offsetSec: offsetSec)
        }

        return days.map { daily in
            guard let daySessions = sessionsByDay[daily.day], daySessions.contains(where: \.userEdited) else {
                return daily
            }
            let editedStages = Dictionary(
                daySessions.filter(\.userEdited).map { ($0.startTs, $0.stagesJSON) },
                uniquingKeysWith: { first, _ in first }
            )
            let onsets = Dictionary(
                daySessions.map { ($0.startTs, $0.effectiveStartTs) },
                uniquingKeysWith: { first, _ in first }
            )
            guard let aggregate = SleepStageTotals.dailyAggregateHonoringEdits(
                detected: daySessions.map { (startTs: $0.startTs, stagesJSON: $0.stagesJSON) },
                edited: editedStages,
                onsetByStart: onsets,
                offsetSec: offsetSec,
                habitualMidsleepSec: habitualMidsleepSec
            ), aggregate.editApplied else {
                return daily
            }
            return daily.takingEditedSleepFields(from: aggregate.sleep)
        }
    }

    nonisolated static func activeKcalDays(strap: [DailyMetric], merged: [DailyMetric],
                                           imports: [(String, [DailyMetric])] = [],
                                           dayOwners: [String: String] = [:]) -> Set<String> {
        let strapKcalDays = Set(strap.filter { $0.activeKcalEst != nil }.map(\.day))
        let wearableKcalDays = Dictionary(imports.map { ($0.0, Set($0.1.filter { $0.activeKcalEst != nil }.map(\.day))) },
                                          uniquingKeysWith: { first, _ in first })
        return Set(merged.filter { row in
            guard row.activeKcalEst != nil else { return false }
            if let owner = dayOwners[row.day], owner != SourceOrder.strap,
               wearableKcalDays[owner]?.contains(row.day) == true { return true }
            return !strapKcalDays.contains(row.day)
        }.map(\.day))
    }

    nonisolated static func mergeXiaomi(into base: [DailyMetric], _ xiaomi: [DailyMetric]) -> [DailyMetric] {
        guard !xiaomi.isEmpty else { return base }

        var byDay = Dictionary(base.map { ($0.day, $0) }, uniquingKeysWith: { _, last in last })
        for row in xiaomi {
            if let existing = byDay[row.day] {

                byDay[row.day] = existing.hasNight
                    ? existing.fillingNilFields(from: row.withoutNightCore())
                    : existing.fillingNilFields(from: row)
            } else {
                byDay[row.day] = row
            }
        }
        return byDay.values.sorted { $0.day < $1.day }
    }

    nonisolated static func stamped(_ sessions: [CachedSleepSession], deviceId: String) -> [CachedSleepSession] {
        sessions.map {
            CachedSleepSession(startTs: $0.startTs, endTs: $0.endTs, efficiency: $0.efficiency,
                               restingHr: $0.restingHr, avgHrv: $0.avgHrv, stagesJSON: $0.stagesJSON,
                               userEdited: $0.userEdited, startTsAdjusted: $0.startTsAdjusted,
                               stagingSparse: $0.stagingSparse, deviceId: deviceId)
        }
    }

    nonisolated static func nightSourceName(_ deviceId: String) -> String? {
        switch deviceId {
        case fitbitHealthSource: return fitbitHealthName
        case "fitbit-import", "google-health-import": return "Fitbit"
        case "oura-import", "oura-api": return "Oura"
        case "garmin-import": return "Garmin"
        case xiaomiBandSource: return "Mi Band"
        default: return nil
        }
    }

    nonisolated static func matched(_ rows: [DailyMetric], to strap: [DailyMetric]) -> [DailyMetric] {
        guard !rows.isEmpty, !strap.isEmpty else { return rows }
        func values(_ list: [DailyMetric], _ value: (DailyMetric) -> Double?) -> [String: Double] {
            Dictionary(list.compactMap { row in value(row).map { (row.day, $0) } }, uniquingKeysWith: { _, last in last })
        }
        let hrv = DeviceMatch.fit(main: values(strap, \.avgHrv), other: values(rows, \.avgHrv), kind: .ratio)
        let rhr = DeviceMatch.fit(main: values(strap) { $0.restingHr.map(Double.init) },
                                  other: values(rows) { $0.restingHr.map(Double.init) }, kind: .offset)
        guard hrv != nil || rhr != nil else { return rows }
        return rows.map { row in
            DailyMetric(day: row.day, totalSleepMin: row.totalSleepMin, efficiency: row.efficiency, deepMin: row.deepMin,
                        remMin: row.remMin, lightMin: row.lightMin, disturbances: row.disturbances,
                        restingHr: row.restingHr.map { r in rhr.map { Int($0.apply(Double(r)).rounded()) } ?? r },
                        avgHrv: row.avgHrv.map { h in hrv?.apply(h) ?? h }, recovery: row.recovery, strain: row.strain,
                        exerciseCount: row.exerciseCount, spo2Pct: row.spo2Pct, skinTempDevC: row.skinTempDevC,
                        respRateBpm: row.respRateBpm, steps: row.steps, activeKcalEst: row.activeKcalEst,
                        spo2Red: row.spo2Red, spo2Ir: row.spo2Ir, avgSdnn: row.avgSdnn, skinTempC: row.skinTempC,
                        sleepHrOnly: row.sleepHrOnly)
        }
    }

    nonisolated static func wakeDay(_ s: CachedSleepSession) -> Date {
        Calendar.current.startOfDay(for: Date(timeIntervalSince1970: TimeInterval(s.endTs)))
    }

    nonisolated static func nightOwners(strap: [CachedSleepSession], history: [(String, [CachedSleepSession])],
                                        order: [String], known: [String: String] = [:]) -> [Date: String] {
        var days: [String: Set<Date>] = [SourceOrder.strap: Set(strap.map(wakeDay))]
        for (source, sessions) in history { days[source, default: []].formUnion(sessions.map(wakeDay)) }
        var owners: [Date: String] = [:]
        for day in days.values.reduce(into: Set<Date>(), { $0.formUnion($1) }) {
            let today = known[localDayKey(day)].flatMap { days[$0]?.contains(day) == true ? $0 : nil }
            owners[day] = today ?? order.first { days[$0]?.contains(day) == true }
        }
        return owners
    }

    nonisolated static func orderedSleeps(imported: [CachedSleepSession], computed: [CachedSleepSession],
                                          history: [(String, [CachedSleepSession])], order: [String],
                                          known: [String: String] = [:]) -> [CachedSleepSession] {
        let owners = nightOwners(strap: imported + computed, history: history, order: order, known: known)
        func strapOwns(_ s: CachedSleepSession) -> Bool { owners[wakeDay(s)] == SourceOrder.strap }
        let fromWearables = history.flatMap { source, sessions in sessions.filter { owners[wakeDay($0)] == source } }
        return mergeSleep(imported: imported.filter(strapOwns) + fromWearables, computed: computed.filter(strapOwns))
    }

    nonisolated static func mergeBySourceOrder(strap: [DailyMetric], imports: [(String, [DailyMetric])],
                                               nights: [String], spo2: [String], breathing: [String],
                                               owners known: [SourceOrder.Measure: [String: String]]? = nil,
                                               dayOwners: [String: String] = [:]) -> [DailyMetric] {
        let owners = known ?? measureOwners(strap: strap, imports: imports, nights: nights, spo2: spo2, breathing: breathing)
        let groups = [(SourceOrder.strap, strap)] + imports
        let main = nights.first { group in
            groups.first { $0.0 == group }?.1.contains { $0.avgHrv != nil } == true
        } ?? SourceOrder.strap
        let mainRows = groups.first { $0.0 == main }?.1 ?? []
        let matchedGroups = groups.map { ($0.0, $0.0 == main ? $0.1 : matched($0.1, to: mainRows)) }
        let byGroup = Dictionary(matchedGroups.map { group in
            (group.0, Dictionary(group.1.map { ($0.day, $0) }, uniquingKeysWith: { _, last in last }))
        }, uniquingKeysWith: { first, _ in first })
        let filled = matchedGroups.dropFirst().reduce(matchedGroups[0].1) { mergeXiaomi(into: $0, $1.1) }
        return filled.map { row in
            var out = row
            if let owner = owners[.nights]?[row.day], let night = byGroup[owner]?[row.day] {
                out = out.takingNightCore(from: night)
            }
            if let owner = dayOwners[row.day], let day = byGroup[owner]?[row.day] {
                out = out.takingDayFigures(from: day)
            }
            func value(_ measure: SourceOrder.Measure, _ read: (DailyMetric) -> Double?) -> Double? {
                owners[measure]?[row.day].flatMap { byGroup[$0]?[row.day] }.flatMap(read)
            }
            return out.with(spo2Pct: value(.spo2, \.spo2Pct), respRateBpm: value(.breathing, \.respRateBpm))
        }
    }

    nonisolated static func measureOwners(strap: [DailyMetric], imports: [(String, [DailyMetric])],
                                          nights: [String], spo2: [String], breathing: [String])
        -> [SourceOrder.Measure: [String: String]] {
        let groups = [(SourceOrder.strap, strap)] + imports
        let byGroup = Dictionary(groups.map { group in
            (group.0, Dictionary(group.1.map { ($0.day, $0) }, uniquingKeysWith: { _, last in last }))
        }, uniquingKeysWith: { first, _ in first })
        let days = Set(groups.flatMap { $0.1.map(\.day) })
        var longest: [String: Double] = [:]
        for (_, rows) in groups {
            for row in rows { if let asleep = row.totalSleepMin { longest[row.day] = max(longest[row.day] ?? 0, asleep) } }
        }
        func partial(_ group: String, _ day: String) -> Bool {
            guard let asleep = byGroup[group]?[day]?.totalSleepMin, asleep > 0, let most = longest[day] else { return false }
            return asleep < most * SourceOrder.completeNightShare
        }
        func owners(_ order: [String], _ holds: (DailyMetric) -> Bool) -> [String: String] {
            var out: [String: String] = [:]
            for day in days {
                let recorded = order.filter { byGroup[$0]?[day].map(holds) == true }
                if let group = recorded.first(where: { !partial($0, day) }) ?? recorded.first { out[day] = group }
            }
            return out
        }
        return [.nights: owners(nights) { $0.hasNight },
                .spo2: owners(spo2) { $0.spo2Pct != nil },
                .breathing: owners(breathing) { $0.respRateBpm != nil }]
    }

    nonisolated static func hasDayFigures(_ row: DailyMetric) -> Bool {
        (row.steps ?? 0) > 0 || row.activeKcalEst != nil || row.strain != nil
    }

    nonisolated static let dayWornMarginS = 3_600.0

    nonisolated static func dayOwners(strap: [DailyMetric], imports: [(String, [DailyMetric])], order: [String],
                                      worn: [String: [String: Double]]) -> [String: String] {
        let groups = [(SourceOrder.strap, strap)] + imports
        let byGroup = Dictionary(groups.map { group in
            (group.0, Dictionary(group.1.map { ($0.day, $0) }, uniquingKeysWith: { _, last in last }))
        }, uniquingKeysWith: { first, _ in first })
        var out: [String: String] = [:]
        for day in Set(groups.flatMap { $0.1.map(\.day) }) {
            let recorded = order.filter { byGroup[$0]?[day].map(hasDayFigures) == true }
            guard var owner = recorded.first else { continue }
            for group in recorded.dropFirst() {
                if let leader = worn[owner]?[day], let other = worn[group]?[day], other >= leader + dayWornMarginS {
                    owner = group
                }
            }
            out[day] = owner
        }
        return out
    }

    nonisolated static let dayFigureKeys: Set<String> = ["steps", "steps_est", "strain", "active_kcal", "energy_kcal"]

    nonisolated static func daysOwnedElsewhere(key: String, owners: [SourceOrder.Measure: [String: String]]) -> Set<String> {
        guard let measure = SourceOrder.measure(forKey: key) else { return [] }
        return Set((owners[measure] ?? [:]).filter { $0.value != SourceOrder.strap }.keys)
    }

    nonisolated static func resolveWeightKg(latestAppleWeightKg: Double?, seriesFallbackKg: Double?,
                                            profileWeightKg: Double) -> (kg: Double, isFromProfile: Bool) {
        if let kg = latestAppleWeightKg, kg > 10 { return (kg, false) }
        if let kg = seriesFallbackKg, kg > 10 { return (kg, false) }
        return (profileWeightKg, true)
    }

    nonisolated static let whoopSource = "my-whoop"

    nonisolated static let xiaomiBandSource = "xiaomi-band"
    nonisolated static let appleHealthSource = "apple-health"
    nonisolated static let healthConnectSource = "health-connect"
    static let activityFileSource = "activity-file"

    nonisolated static let wearableImportSources = ["oura-import", "fitbit-import", "garmin-import", "google-health-import", "samsung-import", "withings-import", "zepp-import", xiaomiBandSource, "oura-api", healthConnectSource, fitbitHealthSource]

    nonisolated static var wearableDevices: [[String]] {
        [fitbitSources] + wearableImportSources.filter { !fitbitSources.contains($0) }.map { [$0] }
    }

    nonisolated static let fitbitSources = [fitbitHealthSource, "google-health-import", "fitbit-import"]

    nonisolated static let fitbitHealthSource = "fitbit-health"

    nonisolated static let fitbitModelKey = "noop.health.fitbitModel"

    nonisolated static var fitbitHealthName: String {
        UserDefaults.standard.string(forKey: fitbitModelKey).flatMap { $0.isEmpty ? nil : $0 } ?? "Fitbit"
    }

    nonisolated static let historyFillSources = fitbitSources + ["oura-import", "garmin-import",
                                                                 "oura-api", "health-connect", "samsung-import", "withings-import",
                                                                 "zepp-import", xiaomiBandSource]

    private nonisolated static let dayKeyFormatter: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; f.locale = Locale(identifier: "en_US_POSIX"); return f
    }()
    nonisolated static func localDayKey(_ date: Date) -> String { dayKeyFormatter.string(from: date) }

    nonisolated static func dayKeyDate(_ key: String) -> Date? { dayKeyFormatter.date(from: key) }

    nonisolated static let logicalDayRolloverHour = 4

    static func logicalDay(_ now: Date, rolloverHour: Int = logicalDayRolloverHour) -> Date {
        now.addingTimeInterval(-Double(rolloverHour) * 3_600)
    }

    static func logicalDayKey(_ now: Date, rolloverHour: Int = logicalDayRolloverHour) -> String {
        localDayKey(logicalDay(now, rolloverHour: rolloverHour))
    }

    static func logicalDayStart(_ now: Date, calendar: Calendar = .current,
                                rolloverHour: Int = logicalDayRolloverHour) -> Date {
        calendar.startOfDay(for: logicalDay(now, rolloverHour: rolloverHour))
    }

    @ObservationIgnored private var storeOpenTask: Task<WhoopStore?, Never>?

    private func ensureStore() async -> WhoopStore? {
        if let store { return store }

        if let storeOpenTask { return await storeOpenTask.value }
        let task = Task { [deviceId] () -> WhoopStore? in

            let path: String
            do {
                path = try StorePaths.defaultDatabasePath()
            } catch {
                NSLog("WhoopStore: ensureStore FAILED resolving DB path: \(error)")
                return nil
            }
            let s: WhoopStore
            do {
                s = try await WhoopStore(path: path)
            } catch {
                let ns = error as NSError
                NSLog("WhoopStore: ensureStore FAILED opening store: \(ns.domain) code=\(ns.code): \(ns.localizedDescription)")
                return nil
            }
            try? await s.upsertDevice(id: deviceId, mac: nil, name: "WHOOP")
            return s
        }
        storeOpenTask = task
        let opened = await task.value
        if let opened { store = opened }
        storeOpenTask = nil
        return opened
    }

    func storeHandle() async -> WhoopStore? { await ensureStore() }

    func dataVolumeSnapshot() async -> DataVolume? {
        guard let store = await ensureStore() else { return nil }
        let dbRows = (try? await store.storageStats().decodedRows) ?? 0

        let imported = await unionDailyMetrics(store: store, from: "0000-01-01", to: "9999-12-31")

        var workouts: [WorkoutRow] = []
        for id in importedReadIds { workouts += (try? await store.workouts(deviceId: id, from: 0, to: 4_102_444_800, limit: 1_000_000)) ?? [] }
        workouts = Self.dedupWorkoutsByNaturalKey(workouts)

        let computed = await unionComputedDailyMetrics(store: store, from: "0000-01-01", to: "9999-12-31")
        let apple = (try? await store.dailyMetrics(deviceId: Self.appleHealthSource, from: "0000-01-01", to: "9999-12-31")) ?? []
        var renderDays = Set<String>()
        for m in imported { renderDays.insert(m.day) }
        for m in computed { renderDays.insert(m.day) }
        for m in apple { renderDays.insert(m.day) }
        return DataVolume(dbRows: dbRows, importedDays: imported.count,
                          workouts: workouts.count, lastRenderRows: renderDays.count)
    }

    func checkpointForBackup() async -> Bool {
        guard let store else { return false }
        do { try await store.checkpointWAL(); return true } catch { return false }
    }

    private struct MergedCaches {
        let importedSleep: [String: ImportedSleepFigures]
        let days: [DailyMetric]
        let measureOwners: [SourceOrder.Measure: [String: String]]
        let dayOwners: [String: String]
        let activeKcalDays: Set<String>
        let strapWornSecondsByDay: [String: Double]
        let chargeBaselines: ChargeBaselines.Resolved
        let sleeps: [CachedSleepSession]
        let vitalRows: [SourcedDailyMetric]
        let freshness: RepositoryFreshness
    }

    @ObservationIgnored private var refreshGen = 0

    @ObservationIgnored var appleHealthLoadedSeq = -1

    @ObservationIgnored var appleHealthLoadedDayKey = ""

    @ObservationIgnored var appleHealthCache: AppleHealthLoadCache?

    #if DEBUG

    @ObservationIgnored var loadFireCounts: [String: Int] = [:]
    #endif

    func refresh(days nDays: Int = 4000) async {
        guard let store = await ensureStore() else { return }
        refreshGen &+= 1
        let myGen = refreshGen
        let now = Date()
        let fromDay = Self.dayString(now.addingTimeInterval(-Double(nDays) * 86_400))
        let toDay = Self.dayString(now.addingTimeInterval(86_400))
        let nowTs = Int(now.timeIntervalSince1970)
        let lo = nowTs - nDays * 86_400, hi = nowTs + 86_400

        let imported = await unionDailyMetrics(store: store, from: fromDay, to: toDay)
        let computed = await unionComputedDailyMetrics(store: store, from: fromDay, to: toDay)
        let apple = (try? await store.dailyMetrics(deviceId: Self.appleHealthSource, from: fromDay, to: toDay)) ?? []
        let stepsSource = StepsSource.current

        let dayOrder = SourceOrder.global
        let dayByWear = SourceOrder.dayFigures == .wornLongest
        let nightOrder = SourceOrder.order(for: .nights)
        let spo2Order = SourceOrder.order(for: .spo2)
        let breathingOrder = SourceOrder.order(for: .breathing)
        let activityFile = (try? await store.dailyMetrics(deviceId: Self.activityFileSource, from: fromDay, to: toDay)) ?? []
        let impSleep = await unionSleepSessions(store: store, from: lo, to: hi)
        let compSleep = await unionComputedSleepSessions(store: store, from: lo, to: hi)
        var historyDays: [[DailyMetric]] = []
        var historySleep: [[CachedSleepSession]] = []
        for source in Self.historyFillSources {
            historyDays.append((try? await store.dailyMetrics(deviceId: source, from: fromDay, to: toDay)) ?? [])
            historySleep.append(Self.stamped((try? await store.sleepSessions(deviceId: source, from: lo, to: hi,
                                                                              limit: 20_000)) ?? [], deviceId: source))
        }

        let chargeScoredDay = AnalyticsEngine.dayString(nowTs, offsetSec: TimeZone.current.secondsFromGMT(for: now))
        let hrvEpoch = Baselines.hrvBaselineEpoch()
        let recoveryEpoch = Baselines.recoveryBaselineEpoch()

        let perf = await unionMetricSeries(store: store, key: "sleep_performance", from: fromDay, to: toDay)
        let cons = await unionMetricSeries(store: store, key: "sleep_consistency", from: fromDay, to: toDay)
        let need = await unionMetricSeries(store: store, key: "sleep_need_min", from: fromDay, to: toDay)
        let debt = await unionMetricSeries(store: store, key: "sleep_debt_min", from: fromDay, to: toDay)

        var worn: [String: Double] = [:]
        for id in computedReadIds {
            for p in (try? await store.metricSeries(deviceId: id, key: DayEnergy.wornSecondsKey,
                                                    from: fromDay, to: toDay)) ?? [] where worn[p.day] == nil {
                worn[p.day] = p.value
            }
        }

        var dayWorn: [String: [String: Double]] = [:]
        for id in computedReadIds + Self.historyFillSources {
            let group = Self.deviceGroup(id)
            for p in (try? await store.metricSeries(deviceId: id, key: DayEnergy.dayWornSecondsKey,
                                                    from: fromDay, to: toDay)) ?? [] where dayWorn[group]?[p.day] == nil {
                dayWorn[group, default: [:]][p.day] = p.value
            }
        }

        let merged: MergedCaches = await Task.detached(priority: loaded ? .utility : .userInitiated) {
            var fig: [String: ImportedSleepFigures] = [:]
            for p in perf { fig[p.day, default: ImportedSleepFigures()].performancePct = p.value }
            for p in cons { fig[p.day, default: ImportedSleepFigures()].consistencyPct = p.value }
            for p in need { fig[p.day, default: ImportedSleepFigures()].needMin = p.value }
            for p in debt { fig[p.day, default: ImportedSleepFigures()].debtMin = p.value }

            let editedDays = Self.userEditedDays(compSleep)
            let strapDays = Self.mergeActivityFileSteps(
                into: Self.mergeDaily(imported: imported, computed: computed, userEditedDays: editedDays),
                activityFile)

            let wearableDays = Self.wearableDeviceDays(Array(zip(Self.historyFillSources, historyDays)))
            let owners = Self.measureOwners(strap: strapDays, imports: wearableDays,
                                            nights: nightOrder, spo2: spo2Order, breathing: breathingOrder)

            let dayOwners = Self.dayOwners(strap: strapDays, imports: wearableDays, order: dayOrder,
                                           worn: dayByWear ? dayWorn : [:])
            let mergedDays = StepsSource.apply(stepsSource, to: Self.mergeBySourceOrder(
                strap: strapDays, imports: wearableDays,
                nights: nightOrder, spo2: spo2Order, breathing: breathingOrder, owners: owners,
                dayOwners: dayOwners), phone: apple)
            return MergedCaches(
                importedSleep: fig,
                days: mergedDays,
                measureOwners: owners,
                dayOwners: dayOwners,
                activeKcalDays: Self.activeKcalDays(strap: strapDays, merged: mergedDays, imports: wearableDays,
                                                    dayOwners: dayOwners),
                strapWornSecondsByDay: worn,

                chargeBaselines: ChargeBaselines.resolve(imported: imported, own: computed,
                                                         scoredDay: chargeScoredDay,
                                                         hrvEpoch: hrvEpoch, recoveryEpoch: recoveryEpoch),
                sleeps: Self.orderedSleeps(imported: impSleep, computed: compSleep,
                                           history: Self.wearableDeviceSleeps(Array(zip(Self.historyFillSources, historySleep))),
                                           order: nightOrder,
                                           known: owners[.nights] ?? [:]),
                vitalRows: Self.sourceRows(imported: imported, computed: computed, apple: apple),
                freshness: Self.computeFreshness(imported: imported, computed: computed, apple: apple,
                                                 importedSleeps: impSleep, computedSleeps: compSleep))
        }.value

        guard myGen == refreshGen else { return }

        let shownSleeps = Self.shownSleeps(merged.sleeps)
        let unchanged = loaded
            && merged.days == days
            && merged.measureOwners == measureOwnersByDay
            && merged.dayOwners == dayOwnersByDay
            && merged.activeKcalDays == activeKcalDays
            && merged.strapWornSecondsByDay == strapWornSecondsByDay
            && merged.chargeBaselines == chargeBaselines
            && shownSleeps == sleeps
            && merged.importedSleep == importedSleep
            && merged.vitalRows == vitalRows
            && merged.freshness == freshness
        guard !unchanged else { return }

        self.importedSleep = merged.importedSleep
        self.measureOwnersByDay = merged.measureOwners
        self.dayOwnersByDay = merged.dayOwners
        self.days = merged.days
        self.activeKcalDays = merged.activeKcalDays
        self.strapWornSecondsByDay = merged.strapWornSecondsByDay
        self.chargeBaselines = merged.chargeBaselines
        self.sleeps = shownSleeps
        self.vitalRows = merged.vitalRows
        self.freshness = merged.freshness
        self.loaded = true
        if nDays <= 120 { saveCaches() }

        self.exploreAllCache = nil
        self.refreshSeq += 1
    }

    nonisolated private static func computeFreshness(imported: [DailyMetric], computed: [DailyMetric],
                                         apple: [DailyMetric], importedSleeps: [CachedSleepSession],
                                         computedSleeps: [CachedSleepSession]) -> RepositoryFreshness {
        let days = (imported + computed + apple).map(\.day)
        return RepositoryFreshness(
            importedDays: imported.count,
            computedDays: computed.count,
            appleDays: apple.count,
            importedSleeps: importedSleeps.count,
            computedSleeps: computedSleeps.count,
            earliestDay: days.min(),
            latestDay: days.max()
        )
    }

    nonisolated static func mergeDaily(imported: [DailyMetric], computed: [DailyMetric],
                                       userEditedDays: Set<String> = []) -> [DailyMetric] {
        var byDay: [String: DailyMetric] = [:]
        for d in computed { byDay[d.day] = d }
        for d in imported {
            if let existing = byDay[d.day] {
                let merged = d.fillingNilFields(from: existing)
                byDay[d.day] = userEditedDays.contains(d.day)
                    ? merged.takingSleepFields(from: existing)
                    : merged
            } else {
                byDay[d.day] = d
            }
        }
        return byDay.values.sorted { $0.day < $1.day }
    }

    nonisolated static func mergeActivityFileSteps(into base: [DailyMetric],
                                                   _ activityFile: [DailyMetric]) -> [DailyMetric] {
        guard !activityFile.isEmpty else { return base }

        var byDay = Dictionary(base.map { ($0.day, $0) }, uniquingKeysWith: { _, last in last })
        for row in activityFile {
            guard let steps = row.steps, steps > 0 else { continue }
            if let existing = byDay[row.day] {
                if existing.steps == nil {
                    byDay[row.day] = DailyMetric(
                        day: existing.day,
                        totalSleepMin: existing.totalSleepMin,
                        efficiency: existing.efficiency,
                        deepMin: existing.deepMin,
                        remMin: existing.remMin,
                        lightMin: existing.lightMin,
                        disturbances: existing.disturbances,
                        restingHr: existing.restingHr,
                        avgHrv: existing.avgHrv,
                        recovery: existing.recovery,
                        strain: existing.strain,
                        exerciseCount: existing.exerciseCount,
                        spo2Pct: existing.spo2Pct,
                        skinTempDevC: existing.skinTempDevC,
                        respRateBpm: existing.respRateBpm,
                        steps: steps,
                        activeKcalEst: existing.activeKcalEst,
                        spo2Red: existing.spo2Red,
                        spo2Ir: existing.spo2Ir,
                        skinTempC: existing.skinTempC
                    )
                }
            } else {
                byDay[row.day] = row
            }
        }
        return byDay.values.sorted { $0.day < $1.day }
    }

    nonisolated static func userEditedDays(_ sessions: [CachedSleepSession]) -> Set<String> {
        var days = Set<String>()
        for s in sessions where s.userEdited {
            let offsetSec = TimeZone.current.secondsFromGMT(for: Date(timeIntervalSince1970: TimeInterval(s.endTs)))
            days.insert(AnalyticsEngine.dayString(s.endTs, offsetSec: offsetSec))
        }
        return days
    }

    nonisolated private static func sourceRows(imported: [DailyMetric], computed: [DailyMetric],
                                   apple: [DailyMetric]) -> [SourcedDailyMetric] {
        (imported.map { SourcedDailyMetric(metric: $0, source: .whoopImport) }
            + computed.map { SourcedDailyMetric(metric: $0, source: .noopComputed) }
            + apple.map { SourcedDailyMetric(metric: $0, source: .appleHealth) })
            .sorted { lhs, rhs in
                if lhs.metric.day == rhs.metric.day {
                    return lhs.source.vitalPriority < rhs.source.vitalPriority
                }
                return lhs.metric.day < rhs.metric.day
            }
    }

    nonisolated private static func mergeSleep(imported: [CachedSleepSession], computed: [CachedSleepSession]) -> [CachedSleepSession] {
        func endDay(_ s: CachedSleepSession) -> String {
            let offsetSec = TimeZone.current.secondsFromGMT(for: Date(timeIntervalSince1970: TimeInterval(s.endTs)))
            return AnalyticsEngine.dayString(s.endTs, offsetSec: offsetSec)
        }

        return SleepMerge.merge(imported: imported, computed: computed, endDay: endDay)
    }

    func dailyMetrics(fromDay: String, toDay: String) async -> [DailyMetric] {
        guard let store = await ensureStore() else { return [] }
        return await unionDailyMetrics(store: store, from: fromDay, to: toDay)
    }

    func hrSamples(deviceIds: [String], from: Int, to: Int, limit: Int = 8000) async -> [HRSample] {
        guard let store = await ensureStore(), !deviceIds.isEmpty else { return [] }

        if deviceIds.count > 1, deviceIds.last == Self.fitbitHealthSource {
            let strap = await hrSamples(deviceIds: Array(deviceIds.dropLast()), from: from, to: to, limit: limit)
            let fitbit = (try? await store.hrSamples(deviceId: Self.fitbitHealthSource, from: from, to: to, limit: limit)) ?? []
            return Self.fillingMinutes(strap, with: fitbit)
        }
        guard deviceIds.count > 1 else {
            return (try? await store.hrSamples(deviceId: deviceIds[0], from: from, to: to,
                                               limit: limit)) ?? []
        }
        var byTs: [Int: HRSample] = [:]
        for id in deviceIds {
            for s in (try? await store.hrSamples(deviceId: id, from: from, to: to,
                                                 limit: limit)) ?? [] where byTs[s.ts] == nil {
                byTs[s.ts] = s
            }
        }
        return byTs.values.sorted { $0.ts < $1.ts }
    }

    func latestBattery() async -> (ts: Int, soc: Double?, charging: Bool?)? {
        guard let store = await ensureStore() else { return nil }
        return try? await store.latestBattery(deviceId: deviceId)
    }

    func chargeEdges(since: Int) async -> [(ts: Int, kind: String)] {
        guard let store = await ensureStore() else { return [] }
        let kinds = ["CHARGING_ON", "CHARGING_OFF", "BATTERY_PACK_CONNECTED", "BATTERY_PACK_REMOVED"]
        let events = (try? await store.events(deviceId: deviceId, from: since,
                                              to: Int(Date().timeIntervalSince1970), limit: 5_000)) ?? []
        return events.filter { e in kinds.contains { e.kind.hasPrefix($0) } }.map { ($0.ts, $0.kind) }
    }

    func chargeAndWristEdges(from: Int, to: Int) async -> [(ts: Int, kind: String)] {
        guard let store = await ensureStore() else { return [] }
        let kinds = ["CHARGING_ON", "CHARGING_OFF", "BATTERY_PACK_CONNECTED", "BATTERY_PACK_REMOVED", "WRIST_OFF", "WRIST_ON"]
        let events = (try? await store.events(deviceId: deviceId, from: from, to: to, limit: 20_000)) ?? []
        return events.filter { e in kinds.contains { e.kind.hasPrefix($0) } }.map { ($0.ts, $0.kind) }
    }

    func wearStreak(now: Date = Date()) async -> WearStreak.Reading {
        let to = Int(now.timeIntervalSince1970)
        var reading = WearStreak.Reading.noTakeOffSince(to)
        for days in [3, 14, 30] {
            let from = to - days * 86_400
            let edges = await chargeAndWristEdges(from: from, to: to)
            var hr: [HRSample] = []
            if let lastOff = edges.last(where: { $0.kind.hasPrefix("WRIST_OFF") })?.ts,
               !edges.contains(where: { $0.kind.hasPrefix("WRIST_ON") && $0.ts > lastOff }) {
                hr = await hrSamples(from: lastOff, to: to, limit: 20_000)
            }
            reading = WearStreak.reading(events: edges, hr: hr, readFrom: from, now: to)
            if case .noTakeOffSince = reading { continue }
            return reading
        }
        return reading
    }

    func hrFingerprintUnion(from: Int, to: Int) async -> String {
        await keptFingerprint("hr", from: from, to: to) { store, ids in
            var parts: [String] = []
            for id in ids {
                let fp = (try? await store.hrFingerprint(deviceId: id, from: from, to: to)) ?? (count: 0, maxTs: 0)
                parts.append("\(id):\(fp.count):\(fp.maxTs)")
            }
            return parts.joined(separator: "|")
        }
    }

    func dayStreamFingerprintUnion(from: Int, to: Int) async -> String {
        await keptFingerprint("streams", from: from, to: to) { store, ids in
            var parts: [String] = []
            for id in ids {
                let hr = (try? await store.hrFingerprint(deviceId: id, from: from, to: to)) ?? (count: 0, maxTs: 0)
                let rest = (try? await store.dayStreamFingerprint(deviceId: id, from: from, to: to)) ?? ""
                parts.append("\(id):\(hr.count):\(hr.maxTs):\(rest)")
            }
            return parts.joined(separator: "|")
        }
    }

    func rawChangeSeq() async -> Int? {
        guard let store = await ensureStore() else { return nil }
        return try? await store.rawChangeSeq()
    }

    func rawChanged(from: Int, to: Int, since: Int) -> Bool {
        store?.rawChanged(from: from, to: to, since: since) ?? true
    }

    private func keptFingerprint(_ kind: String, from: Int, to: Int,
                                 read: (WhoopStore, [String]) async -> String) async -> String {
        guard let store = await ensureStore() else { return "" }
        let ids = rawPhysiologyReadIds(store: store)
        let key = "\(kind)|\(from)|\(to)|\(ids.joined(separator: ","))"

        let seq = try? await store.rawChangeSeq()
        if let kept = keptFingerprints[key], !store.rawChanged(from: from, to: to, since: kept.seq) { return kept.value }
        let value = await read(store, ids)
        if let seq {
            if keptFingerprints.count > 600 { keptFingerprints.removeAll() }
            keptFingerprints[key] = (seq, value)
        }
        return value
    }

    func motionMinuteMeans(from: Int, to: Int) async -> [(minute: Int, mean: Double)] {
        guard let store = await ensureStore() else { return [] }
        return (try? await store.dynAccelMinuteMeans(deviceIds: rawPhysiologyReadIds(store: store),
                                                     from: from, to: to)) ?? []
    }

    func hrSamples(from: Int, to: Int, limit: Int = 8000) async -> [HRSample] {
        guard let store = await ensureStore() else { return [] }

        let ids = rawPhysiologyReadIds(store: store)
        guard ids.count != 1 else {
            return (try? await store.hrSamples(deviceId: deviceId, from: from, to: to, limit: limit)) ?? []
        }
        var byTs: [Int: HRSample] = [:]
        for id in ids {
            for s in (try? await store.hrSamples(deviceId: id, from: from, to: to, limit: limit)) ?? [] where byTs[s.ts] == nil {
                byTs[s.ts] = s
            }
        }
        return byTs.values.sorted { $0.ts < $1.ts }
    }

    func wornHrSamples(from: Int, to: Int, limit: Int = 8000) async -> [HRSample] {
        let strap = await hrSamples(from: from, to: to, limit: limit)
        return Self.fillingMinutes(strap, with: await fitbitHrSamples(from: from, to: to, limit: limit))
    }

    func fitbitHrSamples(from: Int, to: Int, limit: Int = 8000) async -> [HRSample] {
        guard let store = await ensureStore() else { return [] }
        return (try? await store.hrSamples(deviceId: Self.fitbitHealthSource, from: from, to: to, limit: limit)) ?? []
    }

    func wornHrBuckets(from: Int, to: Int, bucketSeconds: Int = 300) async -> [HRBucket] {
        guard let store = await ensureStore() else { return [] }
        return await hrBuckets(deviceIds: rawPhysiologyReadIds(store: store) + [Self.fitbitHealthSource],
                               from: from, to: to, bucketSeconds: bucketSeconds)
    }

    nonisolated static func fillingMinutes(_ strap: [HRSample], with other: [HRSample]) -> [HRSample] {
        guard !other.isEmpty else { return strap }
        return (strap + uncoveredMinutes(other, by: strap)).sorted { $0.ts < $1.ts }
    }

    nonisolated static func uncoveredMinutes(_ other: [HRSample], by strap: [HRSample]) -> [HRSample] {
        let covered = Set(strap.map { $0.ts / 60 })
        return other.filter { !covered.contains($0.ts / 60) }
    }

    nonisolated static func workoutHrReadIds(source: String, activeStrapId: String, importedIds: [String]) -> [String] {
        let ids = workoutHrDeviceIds(source: source, activeStrapId: activeStrapId, importedIds: importedIds)
        let cls = WorkoutSource.classify(source)
        return cls == .detected || cls == .manual ? ids + [fitbitHealthSource] : ids
    }

    func hrFingerprint(from: Int, to: Int) async -> (count: Int, maxTs: Int)? {
        guard let store = await ensureStore() else { return nil }
        var count = 0
        var maxTs = 0
        for id in rawPhysiologyReadIds(store: store) {
            guard let fp = try? await store.hrFingerprint(deviceId: id, from: from, to: to) else { continue }
            count += fp.count
            maxTs = max(maxTs, fp.maxTs)
        }
        return (count, maxTs)
    }

    func rrIntervals(from: Int, to: Int, limit: Int = 8000) async -> [RRInterval] {
        guard let store = await ensureStore() else { return [] }

        let activeWhoop5 = (try? await store.isWhoop5RRSource(deviceId: deviceId)) == true
        let ids = rawPhysiologyReadIds(store: store)
        guard ids.count != 1 else {
            return (try? await store.rrIntervals(deviceId: deviceId, from: from, to: to, limit: limit)) ?? []
        }
        var lists: [[RRInterval]] = []
        for id in ids {
            lists.append((try? await store.rrIntervals(deviceId: id, from: from, to: to, limit: limit,
                unlabelledAliasOfWhoop5: activeWhoop5 && id == Self.whoopSource)) ?? [])
        }
        return Self.mergeRRByIdentity(lists)
    }

    func latestDataDayStart() async -> Date? {
        guard let store = await ensureStore() else { return nil }
        guard let ts = await unionLatestHRSampleTs(store: store) else { return nil }
        return Self.logicalDayStart(Date(timeIntervalSince1970: TimeInterval(ts)))
    }

    func hrBuckets(deviceIds: [String], from: Int, to: Int, bucketSeconds: Int = 300) async -> [HRBucket] {
        guard let store = await ensureStore(), !deviceIds.isEmpty else { return [] }
        guard deviceIds.count > 1 else {
            return (try? await store.hrBuckets(deviceId: deviceIds[0], from: from, to: to,
                                               bucketSeconds: bucketSeconds)) ?? []
        }
        var byStart: [Int: HRBucket] = [:]
        for id in deviceIds {
            for b in (try? await store.hrBuckets(deviceId: id, from: from, to: to,
                                                 bucketSeconds: bucketSeconds)) ?? [] where byStart[b.ts] == nil {
                byStart[b.ts] = b
            }
        }
        return byStart.values.sorted { $0.ts < $1.ts }
    }

    func hrBuckets(from: Int, to: Int, bucketSeconds: Int = 300) async -> [HRBucket] {
        guard let store = await ensureStore() else { return [] }

        return await hrBuckets(deviceIds: rawPhysiologyReadIds(store: store), from: from, to: to,
                               bucketSeconds: bucketSeconds)
    }

    func stepActivityClassLatest(from: Int, to: Int) async -> Int? {
        guard let store = await ensureStore() else { return nil }
        var perId: [[StepSample]] = []
        for id in importedReadIds {
            perId.append((try? await store.stepSamples(deviceId: id, from: from, to: to, limit: 200_000)) ?? [])
        }
        return Self.latestActivityClass(perId)
    }

    func strapStepTicks(from: Int, to: Int) async -> Int? {
        guard let store = await ensureStore() else { return nil }
        for id in importedReadIds {
            let samples = (try? await store.stepSamples(deviceId: id, from: from, to: to, limit: 200_000)) ?? []
            if let ticks = StepsCounter.stepsInWindow(samples) { return ticks }
        }
        return nil
    }

    nonisolated static func latestActivityClass(_ perId: [[StepSample]]) -> Int? {
        var bestTs = Int.min
        var bestClass: Int? = nil
        for list in perId {
            for s in list where s.activityClass != nil {

                if s.ts > bestTs { bestTs = s.ts; bestClass = s.activityClass }
            }
        }
        return bestClass
    }

    func sleepSessions(from: Int, to: Int, limit: Int = 100) async -> [CachedSleepSession] {
        guard let store = await ensureStore() else { return [] }
        return await unionSleepSessions(store: store, from: from, to: to, limit: limit)
    }

    func computedSleepSessions(from: Int, to: Int, limit: Int = 100) async -> [CachedSleepSession] {
        guard let store = await ensureStore() else { return [] }
        return (await unionComputedSleepSessions(store: store, from: from, to: to, limit: limit))
            .sorted { $0.startTs < $1.startTs }
    }

    func allSleepSessions(days: Int = 4000) async -> [CachedSleepSession] {
        guard let store = await ensureStore() else { return [] }
        let now = Int(Date().timeIntervalSince1970)
        let lo = now - days * 86_400, hi = now + 86_400
        let rawIds = rawPhysiologyReadIds(store: store)
        let rawComputedIds = rawComputedReadIds(store: store)

        let imported = Self.dedupBlocks(await unionRawSleepBlocks(store: store, ids: rawIds, from: lo, to: hi))
        let computed = Self.dedupBlocks(await unionRawSleepBlocks(store: store, ids: rawComputedIds, from: lo, to: hi))
        let cal = Calendar.current
        func endDay(_ s: CachedSleepSession) -> Date {
            cal.startOfDay(for: Date(timeIntervalSince1970: TimeInterval(s.endTs)))
        }
        var importedDays = Set<Date>()
        for s in imported { importedDays.insert(endDay(s)) }
        let computedKept = computed.filter { !importedDays.contains(endDay($0)) }
        var history: [[CachedSleepSession]] = []
        for source in Self.historyFillSources {
            history.append(Self.stamped((try? await store.sleepSessions(deviceId: source, from: lo, to: hi,
                                                                         limit: 20_000)) ?? [], deviceId: source))
        }

        let wearables = Self.wearableDeviceSleeps(Array(zip(Self.historyFillSources, history)))
        let owners = Self.nightOwners(strap: imported + computedKept, history: wearables, order: SourceOrder.order(for: .nights),
                                      known: measureOwnersByDay[.nights] ?? [:])
        let strapKept = (imported + computedKept).filter { owners[Self.wakeDay($0)] == SourceOrder.strap }
        let fromWearables = wearables.flatMap { source, sessions in sessions.filter { owners[Self.wakeDay($0)] == source } }
        return Self.shownSleeps(strapKept + fromWearables)
            .sorted { $0.effectiveStartTs < $1.effectiveStartTs }
    }

    func sessionMotions(sessions: [CachedSleepSession]) async -> [Int: [Double]] {
        guard !sessions.isEmpty, let store = await ensureStore() else { return [:] }
        let rawIds = rawPhysiologyReadIds(store: store)
        let computedIds = rawComputedReadIds(store: store)
        let starts = sessions.map(\.startTs)
        let lo = starts.min() ?? 0
        let hi = starts.max() ?? 0

        var boundsByDevice: [String: [Int: Int]] = [:]
        if sessions.contains(where: { $0.deviceId == nil }) {
            for id in rawIds + computedIds {
                boundsByDevice[id] = (try? await store.sleepSessionBounds(deviceId: id,
                                                                          from: lo, to: hi)) ?? [:]
            }
        }

        var sourcesByStart: [Int: [String]] = [:]
        for session in sessions where sourcesByStart[session.startTs] == nil {
            var owner: String? = session.deviceId
            if owner == nil {
                for id in rawIds + computedIds {
                    if boundsByDevice[id]?[session.startTs] == session.endTs {
                        owner = id
                        break
                    }
                }
            }
            let ownerComputed = owner.map { $0.hasSuffix("-noop") ? $0 : $0 + "-noop" }
            sourcesByStart[session.startTs] = ([ownerComputed].compactMap { $0 } + computedIds)
                .reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
        }

        var out: [Int: [Double]] = [:]
        var round = 0
        let maxRounds = sourcesByStart.values.map(\.count).max() ?? 0
        while round < maxRounds {
            var wantedByDevice: [String: [Int]] = [:]
            for (start, sources) in sourcesByStart where out[start] == nil && round < sources.count {
                wantedByDevice[sources[round], default: []].append(start)
            }
            if wantedByDevice.isEmpty { break }
            for (id, wanted) in wantedByDevice {
                let motions = (try? await store.sessionMotions(deviceId: id, sessionStarts: wanted)) ?? [:]
                for (start, motion) in motions where out[start] == nil && !motion.isEmpty {
                    out[start] = motion
                }
            }
            round += 1
        }
        return out
    }

    func habitualMidsleepSec(days: Int = 4000) async -> Int? {
        guard let store = await ensureStore() else { return nil }
        let now = Int(Date().timeIntervalSince1970)
        let lo = now - days * 86_400, hi = now + 86_400

        let rawIds = rawPhysiologyReadIds(store: store)
        let rawComputedIds = rawComputedReadIds(store: store)
        let imported = Self.dedupBlocks(await unionRawSleepBlocks(store: store, ids: rawIds, from: lo, to: hi))
        let computed = Self.dedupBlocks(await unionRawSleepBlocks(store: store, ids: rawComputedIds, from: lo, to: hi))
        let offsetSec = TimeZone.current.secondsFromGMT()
        let blocks = (imported + computed).compactMap { s -> SleepStageTotals.HistoryBlock? in
            let start = s.effectiveStartTs, end = s.endTs
            guard end > start else { return nil }
            let mid = start + (end - start) / 2
            let dayKey = AnalyticsEngine.dayString(mid, offsetSec: offsetSec)
            return SleepStageTotals.HistoryBlock(start: start, end: end, dayKey: dayKey)
        }
        return SleepStageTotals.habitualMidsleepSec(blocks, offsetSec: offsetSec)
    }

    private func sleepHistoryBlocks(days: Int, offsetSec: Int) async -> [SleepStageTotals.HistoryBlock]? {
        guard let store = await ensureStore() else { return nil }
        let now = Int(Date().timeIntervalSince1970)
        let lo = now - days * 86_400, hi = now + 86_400
        let rawIds = rawPhysiologyReadIds(store: store)
        let rawComputedIds = rawComputedReadIds(store: store)
        let imported = Self.dedupBlocks(await unionRawSleepBlocks(store: store, ids: rawIds, from: lo, to: hi))
        let computed = Self.dedupBlocks(await unionRawSleepBlocks(store: store, ids: rawComputedIds, from: lo, to: hi))
        return (imported + computed).compactMap { s -> SleepStageTotals.HistoryBlock? in
            let start = s.effectiveStartTs, end = s.endTs
            guard end > start else { return nil }
            let mid = start + (end - start) / 2
            let dayKey = AnalyticsEngine.dayString(mid, offsetSec: offsetSec)
            return SleepStageTotals.HistoryBlock(start: start, end: end, dayKey: dayKey)
        }
    }

    func habitualWakeSec(days: Int = 4000) async -> Int? {
        let offsetSec = TimeZone.current.secondsFromGMT()
        guard let blocks = await sleepHistoryBlocks(days: days, offsetSec: offsetSec) else { return nil }
        return SleepStageTotals.habitualWakeSec(blocks, offsetSec: offsetSec)
    }

    func latestHRSampleTs() async -> Int? {
        guard let store = await ensureStore() else { return nil }
        return await unionLatestHRSampleTs(store: store)
    }

    func metricSources(key: String) async -> [String] {
        guard let store = await ensureStore() else { return [] }
        return (try? await store.metricSources(key: key)) ?? []
    }

    func metricCatalog() async -> [MetricCatalogEntry] {
        guard let store = await ensureStore() else { return [] }
        return (try? await store.metricCatalog()) ?? []
    }

    func editSleepTimes(detectedStartTs: Int, oldEndTs: Int, storedStagesJSON: String?,
                        newStartTs: Int, newEndTs: Int) async {
        guard let store = await ensureStore() else { return }

        guard let window = SleepEditGuard.clampedEditWindow(
            start: newStartTs, end: newEndTs, now: Int(Date().timeIntervalSince1970)) else { return }
        let (safeStartTs, safeEndTs) = window

        let stagesJSON = await restageFromRaw(start: safeStartTs, end: safeEndTs)
            ?? SleepWindowReclip.reclip(stagesJSON: storedStagesJSON, sessionStart: detectedStartTs,
                                        oldEnd: oldEndTs, newStart: safeStartTs, newEnd: safeEndTs)

        for ownerDeviceId in sleepOwnerIds {
            let changed = (try? await store.applySleepEdit(
                deviceId: ownerDeviceId, detectedStartTs: detectedStartTs,
                newStartTs: safeStartTs, newEndTs: safeEndTs, stagesJSON: stagesJSON)) ?? 0
            if changed > 0 { break }
        }
        await refresh()
    }

    @discardableResult
    func deleteSleepSession(detectedStartTs: Int, endTs: Int) async -> SleepDeletionSnapshot? {
        guard let store = await ensureStore() else { return nil }

        let snapshot = await ownedSleepRowSnapshot(store: store, detectedStartTs: detectedStartTs)

        if DismissedSleepSpans.writesTombstoneOnDelete(userEdited: snapshot?.session.userEdited ?? false) {
            dismissedSleepSpans = DismissedSleepSpans.adding(startTs: detectedStartTs, endTs: endTs,
                                                             to: dismissedSleepSpans)
        }

        for ownerDeviceId in sleepOwnerIds {
            let deleted = (try? await store.deleteSleepSession(
                deviceId: ownerDeviceId, startTs: detectedStartTs)) ?? 0
            if deleted > 0 { break }
        }
        await refresh()
        return snapshot
    }

    func undoDeleteSleepSession(_ snapshot: SleepDeletionSnapshot) async {
        guard let store = await ensureStore() else { return }

        dismissedSleepSpans = DismissedSleepSpans.removing(startTs: snapshot.session.startTs,
                                                           endTs: snapshot.endTs, from: dismissedSleepSpans)

        _ = try? await store.upsertSleepSessions([snapshot.session], deviceId: snapshot.ownerDeviceId)

        _ = try? await store.persistSessionMotion(deviceId: snapshot.ownerDeviceId,
                                                  sessionStart: snapshot.session.startTs,
                                                  motionEpochs: snapshot.motion ?? [])
        _ = try? await store.persistSessionSleepState(deviceId: snapshot.ownerDeviceId,
                                                     sessionStart: snapshot.session.startTs,
                                                     states: snapshot.sleepState ?? [])
        await refresh()
    }

    private func ownedSleepRowSnapshot(store: WhoopStore, detectedStartTs: Int) async -> SleepDeletionSnapshot? {
        func row(_ deviceId: String) async -> CachedSleepSession? {
            let rows = (try? await store.sleepSessions(deviceId: deviceId,
                                                       from: detectedStartTs, to: detectedStartTs,
                                                       limit: 4)) ?? []
            return rows.first { $0.startTs == detectedStartTs }
        }

        func snapshot(_ session: CachedSleepSession, owner: String) async -> SleepDeletionSnapshot {
            let motion = try? await store.sessionMotion(deviceId: owner, sessionStart: detectedStartTs)
            let sleepState = try? await store.sessionSleepState(deviceId: owner, sessionStart: detectedStartTs)
            return SleepDeletionSnapshot(session: session, ownerDeviceId: owner, endTs: session.endTs,
                                         motion: motion ?? nil, sleepState: sleepState ?? nil)
        }

        for ownerDeviceId in sleepOwnerIds {
            if let session = await row(ownerDeviceId) {
                return await snapshot(session, owner: ownerDeviceId)
            }
        }
        return nil
    }

    private var dismissedSleepSpans: [String] {
        get { UserDefaults.standard.stringArray(forKey: Repository.dismissedSleepDefaultsKey) ?? [] }
        set { UserDefaults.standard.set(newValue, forKey: Repository.dismissedSleepDefaultsKey) }
    }

    static let dismissedSleepDefaultsKey = "sleep.dismissedSessions"

    func dismissedSleepWindows() -> [(start: Int, end: Int)] {
        DismissedSleepSpans.windows(from: dismissedSleepSpans)
    }

    func sleepSkipWindows() -> [(start: Int, end: Int)] {
        dismissedSleepWindows() + NotSleepMarks.windows
    }

    func markNotSleep(start: Int, end: Int, source: String) async {
        NotSleepMarks.add(start: start, end: end, source: source)
        await refresh()
    }

    func unmarkNotSleep(start: Int, end: Int) async {
        NotSleepMarks.remove(start: start, end: end)
        await refresh()
    }

    static func shownSleeps(_ sleeps: [CachedSleepSession]) -> [CachedSleepSession] {
        let marks = NotSleepMarks.windows
        guard !marks.isEmpty else { return sleeps }
        return sleeps.filter { !NotSleepMarks.covers(start: $0.startTs, end: $0.endTs, marks: marks) }
    }

    func dismissedSleepManagementWindows() -> [(start: Int, end: Int)] {
        dismissedSleepWindows().sorted { $0.end > $1.end }
    }

    func allowSleepReDetection(startTs: Int, endTs: Int) async {
        dismissedSleepSpans = DismissedSleepSpans.removing(startTs: startTs, endTs: endTs,
                                                           from: dismissedSleepSpans)
    }

    func addManualNap(startTs: Int, endTs: Int) async {

        guard let store = await ensureStore(),
              let window = SleepEditGuard.clampedEditWindow(
                  start: startTs, end: endTs, now: Int(Date().timeIntervalSince1970)) else { return }
        let (safeStartTs, safeEndTs) = window

        let stagesJSON = await restageFromRaw(start: safeStartTs, end: safeEndTs)
            ?? AnalyticsEngine.encodeStages([StageSegment(start: safeStartTs, end: safeEndTs, stage: "wake")])
        let efficiency = sleepEfficiency(fromStagesJSON: stagesJSON)
        _ = try? await store.insertManualSleepSession(
            deviceId: computedDeviceId, startTs: safeStartTs, endTs: safeEndTs,
            efficiency: efficiency, stagesJSON: stagesJSON)
        await refresh()
    }

    private func sleepEfficiency(fromStagesJSON json: String?) -> Double? {
        guard let json, let data = json.data(using: .utf8),
              let arr = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]] else { return nil }
        var asleep = 0.0, total = 0.0
        for seg in arr {
            guard let s = (seg["start"] as? NSNumber)?.intValue,
                  let e = (seg["end"] as? NSNumber)?.intValue,
                  let stage = seg["stage"] as? String, e > s else { continue }
            let dur = Double(e - s)
            total += dur
            if stage != "wake" && stage != "awake" { asleep += dur }
        }
        return total > 0 && asleep > 0 ? asleep / total : nil
    }

    private func restageFromRaw(start: Int, end: Int) async -> String? {
        guard let store = await ensureStore() else { return nil }
        let lo = start - 3_600, hi = end + 3_600
        let grav = (try? await store.gravitySamples(deviceId: deviceId, from: lo, to: hi, limit: 200_000)) ?? []
        let inWindowGravity = grav.lazy.filter { $0.ts >= start && $0.ts <= end }.count
        let windowSeconds = max(1, end - start)
        guard inWindowGravity >= max(20, windowSeconds / 120) else { return nil }
        let hr = (try? await store.hrSamples(deviceId: deviceId, from: lo, to: hi, limit: 200_000)) ?? []
        let rr = (try? await store.rrIntervals(deviceId: deviceId, from: lo, to: hi, limit: 200_000)) ?? []

        let resp = OuraRespScale.forScoring(
            (try? await store.respSamples(deviceId: deviceId, from: lo, to: hi, limit: 200_000)) ?? [],
            deviceId: deviceId)

        let useMotionAwareWake = PuffinExperiment.motionAwareWakeEnabled
        let steps = useMotionAwareWake
            ? ((try? await store.stepSamples(deviceId: deviceId, from: lo, to: hi, limit: 200_000)) ?? [])
            : []

        let useV2 = PuffinExperiment.experimentalSleepV2Enabled

        let bandSleepState = ((try? await store.sleepStateSamples(deviceId: deviceId, from: lo, to: hi)) ?? [])
            .map { (ts: $0.ts, state: $0.state) }
        let alarmRings = await AlarmRings.heard(store: store, deviceId: deviceId, from: lo, to: hi)
        let segs = await Task.detached(priority: .utility) {
            let staged = useV2
                ? SleepStagerV2.stageSession(start: start, end: end, grav: grav, hr: hr, rr: rr, resp: resp)
                : SleepStager.stageSession(start: start, end: end, grav: grav, hr: hr, rr: rr, resp: resp)

            let refined = WakeMotionRefinement.apply(staged, grav: grav, steps: steps, enabled: useMotionAwareWake)
            return SleepStager.applyStrapEvidence(refined, start: start, end: end, hr: hr, grav: grav,
                                                  bandSleepState: bandSleepState, alarmRings: alarmRings)
        }.value
        return AnalyticsEngine.encodeStages(segs)
    }

    func selfHealEditedStages(from windowStart: Int, to windowEnd: Int) async -> [CachedSleepSession] {
        guard let store = await ensureStore() else { return [] }
        func editedRows() async -> [CachedSleepSession] {
            ((try? await store.sleepSessions(deviceId: computedDeviceId, from: windowStart,
                                             to: windowEnd, limit: 100_000)) ?? [])
                .filter { $0.userEdited }
        }
        let edited = await editedRows()
        guard !edited.isEmpty else { return [] }
        var healed = false
        for row in edited {

            guard let newJSON = await restageFromRaw(start: row.effectiveStartTs, end: row.endTs),
                  newJSON != row.stagesJSON else { continue }
            let n = (try? await store.updateSleepStages(deviceId: computedDeviceId,
                                                        detectedStartTs: row.startTs,
                                                        stagesJSON: newJSON)) ?? 0
            if n > 0 { healed = true }
        }
        return healed ? await editedRows() : edited
    }

    func series(key: String, source: String, days: Int = 4000, fullHistory: Bool = false) async -> [(day: String, value: Double)] {
        guard let store = await ensureStore() else { return [] }
        let now = Date()
        let from = fullHistory ? "0000-01-01" : Self.dayString(now.addingTimeInterval(-Double(days) * 86_400))
        let to = fullHistory ? "9999-12-31" : Self.dayString(now.addingTimeInterval(86_400))
        let pts: [MetricPoint]
        if source == canonicalDeviceId {
            pts = await unionMetricSeries(store: store, key: key, from: from, to: to)
        } else {
            pts = (try? await store.metricSeries(deviceId: source, key: key, from: from, to: to)) ?? []
        }
        return pts.map { ($0.day, $0.value) }
    }

    enum TimelineMetric: String, CaseIterable, Identifiable, Sendable {
        case hr, hrv, spo2, skinTemp, respiration, motion, bandSleepState, ouraMovement
        var id: String { rawValue }

        var title: String {
            switch self {
            case .hr: return String(localized: "Heart Rate")

            case .hrv: return String(localized: "Windowed rMSSD")
            case .spo2: return "SpO₂"
            case .skinTemp: return String(localized: "Skin Temp")
            case .respiration: return String(localized: "Respiration")
            case .motion: return String(localized: "Motion")

            case .bandSleepState: return String(localized: "Band Sleep State")

            case .ouraMovement: return String(localized: "Movement")
            }
        }
    }

    struct TimelineSeries: Sendable {
        var points: [TrendPoint]
        var isRaw: Bool
        var bucketSeconds: Int
        static let empty = TimelineSeries(points: [], isRaw: false, bucketSeconds: 0)
    }

    nonisolated static func timelineBucketSeconds(spanSeconds: Int, targetPoints: Int) -> Int {
        let span = max(1, spanSeconds)
        let target = max(1, targetPoints)
        let ideal = span / target
        guard ideal > 1 else { return 1 }

        let steps = [2, 5, 10, 15, 30, 60, 120, 300, 600, 1800, 3600]
        for s in steps where s >= ideal { return s }
        return steps.last!
    }

    nonisolated static func hrvRollingWindowSec(spanSeconds: Int) -> Int {
        let span = max(1, spanSeconds)
        return min(600, max(120, span / 30))
    }

    nonisolated static let spo2SingleChannelPlausible = Double(AnalyticsEngine.spo2SingleChannelPlausible.lowerBound)...Double(AnalyticsEngine.spo2SingleChannelPlausible.upperBound)

    nonisolated static func spo2TimelineValue(red: Int, ir: Int) -> Double? {
        guard ir <= 0 else { return Double(red) / Double(ir) }
        let v = Double(red)
        return spo2SingleChannelPlausible.contains(v) ? v : nil
    }

    func timelineSeries(metric: TimelineMetric, from: Int, to: Int,
                        targetPoints: Int = 600, source: String? = nil) async -> TimelineSeries {
        guard to > from, let store = await ensureStore() else { return .empty }

        let unionIds: [String] = source.map { [$0] } ?? rawPhysiologyReadIds(store: store)
        let bucket = Self.timelineBucketSeconds(spanSeconds: to - from, targetPoints: targetPoints)
        let isRaw = bucket <= 1

        if metric == .hr {

            let fitbit = source == nil ? [Self.fitbitHealthSource] : []

            if isRaw {

                var perId: [[HRSample]] = []
                for id in unionIds {
                    perId.append((try? await store.hrSamples(deviceId: id, from: from, to: to, limit: 200_000)) ?? [])
                }
                var minuteFill: [HRSample] = []
                for id in fitbit {
                    minuteFill += (try? await store.hrSamples(deviceId: id, from: from, to: to, limit: 200_000)) ?? []
                }
                let points = await Task.detached(priority: .utility) { [perId, minuteFill] in
                    Self.dedupSortRawHr(perId + [Self.uncoveredMinutes(minuteFill, by: perId.flatMap { $0 })])
                }.value
                return TimelineSeries(points: points, isRaw: true, bucketSeconds: 1)
            }
            var byStart: [Int: HRBucket] = [:]
            for id in unionIds + fitbit {
                for b in (try? await store.hrBuckets(deviceId: id, from: from, to: to, bucketSeconds: bucket)) ?? [] where byStart[b.ts] == nil { byStart[b.ts] = b }
            }
            return TimelineSeries(points: byStart.values.sorted { $0.ts < $1.ts }.map {
                TrendPoint(date: Date(timeIntervalSince1970: TimeInterval($0.ts)), value: $0.bpm)
            }, isRaw: false, bucketSeconds: bucket)
        }

        let familyById = Self.skinTempFamilies(store: store, ids: unionIds)
        var perId: [[TrendPoint]] = []
        for id in unionIds {
            perId.append(await timelineRawMetric(metric: metric, store: store, source: id,
                                                 family: familyById[id] ?? .whoop5, from: from, to: to))
        }
        let points = await Task.detached(priority: .utility) {
            Self.dedupSortDownsampleRaw(perId, isRaw: isRaw, bucketSeconds: bucket)
        }.value
        guard !points.isEmpty else { return TimelineSeries(points: [], isRaw: isRaw, bucketSeconds: bucket) }
        return TimelineSeries(points: points, isRaw: isRaw, bucketSeconds: isRaw ? 1 : bucket)
    }

    private static func skinTempFamilies(store: WhoopStore, ids: [String]) -> [String: DeviceFamily] {
        let devices = (try? DeviceRegistryStore(dbQueue: store.registryWriter).all()) ?? []
        var out: [String: DeviceFamily] = [:]
        for id in ids {
            let d = devices.first(where: { $0.id == id })

            out[id] = DeviceFamily.forRegistryDevice(model: d?.model, brand: d?.brand) ?? .whoop5
        }
        return out
    }

    func activeStrapIsWhoop5() -> Bool {
        guard let store else { return false }
        let devices = (try? DeviceRegistryStore(dbQueue: store.registryWriter).all()) ?? []
        let d = devices.first(where: { $0.id == deviceId })
        return DeviceFamily.isWhoop5Registry(model: d?.model, brand: d?.brand)
    }

    func activeDeviceDisplayName() -> String? {
        guard let store else { return nil }
        let devices = (try? DeviceRegistryStore(dbQueue: store.registryWriter).all()) ?? []
        return devices.first(where: { $0.id == deviceId })?.displayName
    }

    func strapHasEverProduced(_ metric: TimelineMetric) async -> Bool {
        guard let store else { return true }
        let now = Int(Date().timeIntervalSince1970)
        switch metric {
        case .spo2:
            return !(((try? await store.spo2Samples(deviceId: deviceId, from: 0, to: now, limit: 1)) ?? []).isEmpty)
        case .respiration:
            return !(((try? await store.respSamples(deviceId: deviceId, from: 0, to: now, limit: 1)) ?? []).isEmpty)
        default:
            return true
        }
    }

    private func timelineRawMetric(metric: TimelineMetric, store: WhoopStore, source: String,
                                   family: DeviceFamily, from: Int, to: Int) async -> [TrendPoint] {
        switch metric {
        case .hr:
            return []
        case .hrv:

            let activeWhoop5 = (try? await store.isWhoop5RRSource(deviceId: deviceId)) ?? true
            let rr = (try? await store.rrIntervals(deviceId: source, from: from, to: to, limit: 200_000,
                unlabelledAliasOfWhoop5: activeWhoop5 && source == Self.whoopSource)) ?? []
            let window = Self.hrvRollingWindowSec(spanSeconds: to - from)

            return await Task.detached(priority: .utility) {
                HRVAnalyzer.rollingRmssd(rr: rr, windowSec: window, stepSec: max(1, window / 8))
                    .map { Self.timelinePoint($0.ts, $0.rmssd) }
            }.value
        case .spo2:

            let s = (try? await store.spo2Samples(deviceId: source, from: from, to: to, limit: 200_000)) ?? []

            return await Task.detached(priority: .utility) {
                s.compactMap { row in
                    Self.spo2TimelineValue(red: row.red, ir: row.ir).map { Self.timelinePoint(row.ts, $0) }
                }
            }.value
        case .skinTemp:
            let s = (try? await store.skinTempSamples(deviceId: source, from: from, to: to, limit: 200_000)) ?? []
            return await Task.detached(priority: .utility) {

                s.map { Self.timelinePoint($0.ts, skinTempCelsius(raw: $0.raw, family: family)) }
            }.value
        case .respiration:

            guard OuraRespScale.isRingRateStream(deviceId: source) else { return [] }
            let s = (try? await store.respSamples(deviceId: source, from: from, to: to, limit: 200_000)) ?? []
            return await Task.detached(priority: .utility) {
                s.map { Self.timelinePoint($0.ts, OuraRespScale.displayValue(raw: $0.raw, deviceId: source)) }
            }.value
        case .motion:

            let s = (try? await store.gravitySamples(deviceId: source, from: from, to: to, limit: 200_000)) ?? []

            return await Task.detached(priority: .utility) {
                s.map { Self.timelinePoint($0.ts, ($0.x * $0.x + $0.y * $0.y + $0.z * $0.z).squareRoot()) }
            }.value
        case .bandSleepState:

            let s = (try? await store.sleepStateSamples(deviceId: source, from: from, to: to)) ?? []
            return await Task.detached(priority: .utility) {
                s.map { Self.timelinePoint($0.ts, Double($0.state)) }
            }.value
        case .ouraMovement:

            let evs = (try? await store.events(deviceId: source, from: from, to: to, limit: 200_000)) ?? []
            return await Task.detached(priority: .utility) {
                evs.compactMap { e -> TrendPoint? in
                    guard e.kind == OuraStreamMapping.motionEventKind,
                          let ms = e.payload["motion_seconds"]?.intValue else { return nil }
                    return Self.timelinePoint(e.ts, Double(ms))
                }
            }.value
        }
    }

    nonisolated static func timelinePoint(_ ts: Int, _ v: Double) -> TrendPoint {
        TrendPoint(date: Date(timeIntervalSince1970: TimeInterval(ts)), value: v)
    }

    nonisolated static func downsampleToBuckets(_ points: [TrendPoint], bucketSeconds: Int) -> [TrendPoint] {
        let bucket = max(1, bucketSeconds)
        guard !points.isEmpty else { return [] }
        var sums: [Int: (sum: Double, n: Int)] = [:]
        for p in points {
            let key = (Int(p.date.timeIntervalSince1970) / bucket) * bucket
            let acc = sums[key] ?? (0, 0)
            sums[key] = (acc.sum + p.value, acc.n + 1)
        }
        return sums.keys.sorted().map { key in
            let acc = sums[key]!
            return TrendPoint(date: Date(timeIntervalSince1970: TimeInterval(key)),
                              value: acc.sum / Double(acc.n))
        }
    }

    nonisolated static func dedupSortRawHr(_ perId: [[HRSample]]) -> [TrendPoint] {
        var byTs: [Int: HRSample] = [:]
        for samples in perId {
            for s in samples where byTs[s.ts] == nil { byTs[s.ts] = s }
        }
        return byTs.values.sorted { $0.ts < $1.ts }.map {
            TrendPoint(date: Date(timeIntervalSince1970: TimeInterval($0.ts)), value: Double($0.bpm))
        }
    }

    nonisolated static func dedupSortDownsampleRaw(_ perId: [[TrendPoint]], isRaw: Bool,
                                                   bucketSeconds: Int) -> [TrendPoint] {
        var raw: [TrendPoint] = []
        var seenTs = Set<Int>()
        for points in perId {
            for p in points {
                let ts = Int(p.date.timeIntervalSince1970)
                if seenTs.insert(ts).inserted { raw.append(p) }
            }
        }
        raw.sort { $0.date < $1.date }
        if isRaw { return raw }
        return downsampleToBuckets(raw, bucketSeconds: bucketSeconds)
    }

    func resolvedSeries(key: String, source preferredSource: String, days: Int = 4000, fullHistory: Bool = false,
                        followOwners: Bool = true) async -> MetricSeriesResolution {
        let now = Date()
        let from = fullHistory ? "0000-01-01" : Self.dayString(now.addingTimeInterval(-Double(days) * 86_400))
        let to = fullHistory ? "9999-12-31" : Self.dayString(now.addingTimeInterval(86_400))
        return await resolvedSeries(key: key, source: preferredSource, from: from, to: to, followOwners: followOwners)
    }

    func resolvedSeries(
        key: String,
        source preferredSource: String,
        from: String,
        to: String,
        followOwners: Bool = true
    ) async -> MetricSeriesResolution {
        let candidates = Self.sourceCandidates(forKey: key, preferredSource: preferredSource,
                                               actualWhoopSource: deviceId)
        guard let store = await ensureStore() else {
            return MetricSeriesResolution(requestedSource: preferredSource, candidates: candidates, points: [], readFailed: true)
        }

        var byDay: [String: ResolvedMetricPoint] = [:]

        var byGroupDay: [String: [String: ResolvedMetricPoint]] = [:]
        var readFailed = false

        var nightOwner: [String: String] = [:]
        let computedSources: Set<String> = [deviceId + "-noop", Self.whoopSource + "-noop"]
        for candidate in candidates {
            let read = await resolvedRows(store: store, candidate: candidate, from: from, to: to)
            readFailed = readFailed || read.failed
            let group = Self.deviceGroup(candidate.source)
            for row in read.rows {
                let point = ResolvedMetricPoint(day: row.day, value: row.value,
                                                source: candidate.source, sourceKey: candidate.key)
                if Self.takesDay(point, from: byDay[row.day], key: key, computedSources: computedSources) { byDay[row.day] = point }
                if byGroupDay[group]?[row.day] == nil { byGroupDay[group, default: [:]][row.day] = point }
            }
            for day in read.nightDays where nightOwner[day] == nil {
                nightOwner[day] = group
            }
        }

        let dayOwned = Self.dayFigureKeys.contains(key) ? dayOwnersByDay : [:]
        let owned = followOwners ? SourceOrder.measure(forKey: key).flatMap({ measureOwnersByDay[$0] }) ?? dayOwned : [:]
        for (day, group) in owned {
            if let own = byGroupDay[group]?[day] { byDay[day] = own }
            if nightOwner[day] != nil { nightOwner[day] = group }
        }
        let points = byDay.values
            .filter { point in nightOwner[point.day].map { $0 == Self.deviceGroup(point.source) } ?? true }
            .sorted { $0.day < $1.day }
        return MetricSeriesResolution(requestedSource: preferredSource, candidates: candidates, points: points, readFailed: readFailed)
    }

    struct CombinedPoint: Equatable {
        let day: String
        let value: Double
        let source: String
        var measured: Double? = nil

        var ownScale = false
    }

    func combinedSeries(key: String, days: Int = 4000, fullHistory: Bool = false,
                        dropUnmatched: Bool = false) async -> (points: [CombinedPoint], readFailed: Bool) {
        let combined = await resolvedSeries(key: key, source: Self.whoopSource, days: days, fullHistory: fullHistory)
        let all = combined.points.map { CombinedPoint(day: $0.day, value: $0.value, source: $0.source) }
        guard let kind = DeviceMatch.kind(forKey: key) else { return (all, combined.readFailed) }
        let groups = Set(all.map { Self.deviceGroup($0.source) })
        guard let main = SourceOrder.order(for: .nights).first(where: groups.contains) else { return (all, combined.readFailed) }
        let mainValues = Dictionary(all.filter { Self.deviceGroup($0.source) == main }.map { ($0.day, $0.value) },
                                    uniquingKeysWith: { _, last in last })
        var readFailed = combined.readFailed
        var matches: [String: DeviceMatch] = [:]
        for group in groups where group != main {

            let own = await resolvedSeries(key: key, source: group, days: days, fullHistory: fullHistory,
                                           followOwners: false)
            readFailed = readFailed || own.readFailed
            let values = Dictionary(own.points.map { ($0.day, $0.value) }, uniquingKeysWith: { _, last in last })
            matches[group] = DeviceMatch.fit(main: mainValues, other: values, kind: kind)
        }
        let mainDays = mainValues.keys.sorted()
        let points = all.compactMap { point -> CombinedPoint? in
            let group = Self.deviceGroup(point.source)
            guard group != main else { return point }
            guard let match = matches[group] else {
                if dropUnmatched, let first = mainDays.first, let last = mainDays.last,
                   point.day >= first, point.day <= last { return nil }
                var own = point
                own.ownScale = true
                return own
            }
            return CombinedPoint(day: point.day, value: match.apply(point.value), source: point.source,
                                 measured: point.value)
        }
        return (points, readFailed)
    }

    func devicesWithData() async -> [String] {
        guard let store = await ensureStore() else { return [] }
        let paired = ((try? DeviceRegistryStore(dbQueue: store.registryWriter).all()) ?? []).contains { $0.id == deviceId }
        var strapHasDays = paired
        if !strapHasDays { strapHasDays = !(await unionDailyMetrics(store: store, from: "0000-01-01", to: "9999-12-31")).isEmpty }
        if !strapHasDays { strapHasDays = !(await unionComputedDailyMetrics(store: store, from: "0000-01-01", to: "9999-12-31")).isEmpty }
        var out = strapHasDays ? [SourceOrder.strap] : []
        for source in Self.historyFillSources where !out.contains(Self.deviceGroup(source)) {
            if let rows = try? await store.dailyMetrics(deviceId: source, from: "0000-01-01", to: "9999-12-31"),
               !rows.isEmpty { out.append(Self.deviceGroup(source)) }
        }
        return out
    }

    func latestMeasureSources() async -> [SourceOrder.Measure: String] {
        guard let store = await ensureStore() else { return [:] }
        let now = Date()
        let from = Self.dayString(now.addingTimeInterval(-14 * 86_400)), to = Self.dayString(now.addingTimeInterval(86_400))
        let strap = Self.mergeDaily(imported: await unionDailyMetrics(store: store, from: from, to: to),
                                    computed: await unionComputedDailyMetrics(store: store, from: from, to: to))
        var imports: [(String, [DailyMetric])] = []
        for source in Self.historyFillSources {
            let rows = (try? await store.dailyMetrics(deviceId: source, from: from, to: to)) ?? []
            if !rows.isEmpty { imports.append((source, rows)) }
        }
        let owners = Self.measureOwners(strap: strap, imports: Self.wearableDeviceDays(imports), nights: SourceOrder.order(for: .nights),
                                        spo2: SourceOrder.order(for: .spo2), breathing: SourceOrder.order(for: .breathing))
        return owners.compactMapValues { byDay in byDay.max { $0.key < $1.key }?.value }
    }

    func activeDeviceBrand() async -> String? {
        guard let store = await ensureStore() else { return nil }
        let devices = (try? DeviceRegistryStore(dbQueue: store.registryWriter).all()) ?? []
        return devices.first(where: { $0.id == deviceId })?.brand
    }

    func scoreInputProvider(
        resolvedSource: String,
        day: String,
        metricKey: String
    ) async -> ScoreInputProvider? {
        guard let store = await ensureStore() else { return nil }
        let registry = DeviceRegistryStore(dbQueue: store.registryWriter)
        let sourceId: String
        if resolvedSource.hasSuffix("-noop") {
            guard let cached = try? await store.scoreInputSource(
                deviceId: resolvedSource,
                day: day,
                key: metricKey
            ) else { return nil }
            sourceId = cached
        } else {
            sourceId = resolvedSource
        }
        let brand = (try? registry.all())?.first(where: { $0.id == sourceId })?.brand
        return ScoreInputProvider(sourceId: sourceId, brand: brand)
    }

    func scoreProvenanceTag(resolvedSource: String, day: String, metricKey: String) async -> String? {
        guard resolvedSource.hasSuffix("-noop"), let store = await ensureStore() else { return nil }
        return try? await store.scoreInputSource(deviceId: resolvedSource, day: day, key: metricKey)
    }

    nonisolated static func takesDay(_ point: ResolvedMetricPoint, from held: ResolvedMetricPoint?, key: String,
                                     computedSources: Set<String>) -> Bool {
        guard let held else { return true }
        return (key == "steps" || key == "steps_est") && computedSources.contains(held.source)
            && held.value <= 0 && point.value > 0
    }

    func resolvedRows(store: WhoopStore, candidate: MetricSourceCandidate,
                             from: String, to: String) async -> (rows: [(day: String, value: Double)], failed: Bool,
                                                                 nightDays: Set<String>) {
        let metricRows = try? await store.metricSeries(deviceId: candidate.source, key: candidate.key,
                                                        from: from, to: to)
        var byDay = Dictionary((metricRows ?? []).map { ($0.day, $0.value) }, uniquingKeysWith: { _, last in last })

        let dailyRead = try? await store.dailyMetrics(deviceId: candidate.source, from: from, to: to)
        if let dailyRows = dailyRead {

            let energySources = Self.historyFillSources.contains(candidate.source)
                ? DayEnergy.Sources(activeKcalDays: Set(dailyRows.map(\.day)))
                : DayEnergy.Sources(wornSecondsByDay: strapWornSecondsByDay)
            for row in dailyRows where byDay[row.day] == nil {
                if let value = Self.dailyColumn(key: candidate.key, day: row, energySources: energySources) {
                    byDay[row.day] = value
                }
            }
        }

        let nightDays = Self.oneDeviceNightKeys.contains(candidate.key)
            || Self.oneDeviceNightKeys.contains(Self.strapKey(candidate.key))
            ? Set((metricRows ?? []).map(\.day)).union((dailyRead ?? []).filter(\.hasNight).map(\.day))
            : []
        return (byDay.keys.sorted().compactMap { day in byDay[day].map { (day, $0) } }, metricRows == nil || dailyRead == nil,
                nightDays)
    }

    static func sourceCandidates(forKey key: String, preferredSource: String,
                                 actualWhoopSource: String, stepsSource: StepsSource = .current,
                                 order: [String]? = nil) -> [MetricSourceCandidate] {

        if (key == "steps" || key == "steps_est"), stepsSource == .phone {
            return [MetricSourceCandidate(source: appleHealthSource, key: "steps")]
        }
        let computedSource = actualWhoopSource + "-noop"
        func uniqued(_ cs: [MetricSourceCandidate]) -> [MetricSourceCandidate] {
            var seen = Set<MetricSourceCandidate>(); var out: [MetricSourceCandidate] = []
            for c in cs where !seen.contains(c) { seen.insert(c); out.append(c) }
            return out
        }

        if preferredSource == whoopSource || preferredSource == actualWhoopSource {

            var candidates = [
                MetricSourceCandidate(source: actualWhoopSource, key: key),
                MetricSourceCandidate(source: whoopSource, key: key),
                MetricSourceCandidate(source: computedSource, key: key),
                MetricSourceCandidate(source: whoopSource + "-noop", key: key),
            ]
            let apple = appleCompatibleKey(forWhoopKey: key).flatMap {
                key == "steps" && stepsSource == .strap ? nil : MetricSourceCandidate(source: appleHealthSource, key: $0)
            }

            if let measure = SourceOrder.measure(forKey: key) {
                let strap = candidates
                candidates = []
                for group in order ?? SourceOrder.order(for: measure) {
                    switch group {
                    case SourceOrder.strap: candidates += strap
                    case SourceOrder.fitbit: candidates += fitbitSources.map { MetricSourceCandidate(source: $0, key: key) }
                    case appleHealthSource: if let apple { candidates.append(apple) }
                    default: if historyFillSources.contains(group) { candidates.append(MetricSourceCandidate(source: group, key: key)) }
                    }
                }
                return uniqued(candidates)
            }

            let imports = historyFillSources.map { MetricSourceCandidate(source: $0, key: key) }
            let phone = apple.map { [$0] } ?? []
            candidates += key == "steps" || key == "steps_est" ? imports + phone : phone + imports
            return uniqued(candidates)
        }
        if preferredSource == appleHealthSource {
            var candidates = [MetricSourceCandidate(source: appleHealthSource, key: key)]

            candidates.append(MetricSourceCandidate(source: healthConnectSource, key: key))
            if noopComputedCanFillAppleMetric(key) {
                candidates.append(MetricSourceCandidate(source: computedSource, key: key))
            }
            return uniqued(candidates)
        }

        if preferredSource == SourceOrder.fitbit { return fitbitSources.map { MetricSourceCandidate(source: $0, key: key) } }

        if preferredSource == SourceOrder.strap {
            return uniqued([actualWhoopSource, whoopSource, computedSource, whoopSource + "-noop"]
                .map { MetricSourceCandidate(source: $0, key: key) })
        }
        return [MetricSourceCandidate(source: preferredSource, key: key)]
    }

    nonisolated static func deviceGroup(_ source: String) -> String {
        if source == SourceOrder.fitbit || fitbitSources.contains(source) { return SourceOrder.fitbit }
        return source == appleHealthSource || historyFillSources.contains(source) ? source : "strap"
    }

    nonisolated static func deviceDays(_ device: [String], _ bySource: [String: [String: DailyMetric]]) -> [DailyMetric] {
        let days = Set(bySource.values.flatMap(\.keys)).sorted()
        return days.compactMap { day in
            device.compactMap { bySource[$0]?[day] }.reduce(nil) { (merged: DailyMetric?, row: DailyMetric) in
                merged.map { $0.fillingNilFields(from: row) } ?? row
            }
        }
    }

    nonisolated static func wearableDeviceDays(_ bySource: [(String, [DailyMetric])]) -> [(String, [DailyMetric])] {
        asDevices(bySource) { lists in
            deviceDays(fitbitSources, Dictionary(lists.map { source, rows in
                (source, Dictionary(rows.map { ($0.day, $0) }, uniquingKeysWith: { a, _ in a }))
            }, uniquingKeysWith: { a, _ in a }))
        }
    }

    nonisolated static func wearableDeviceSleeps(_ bySource: [(String, [CachedSleepSession])]) -> [(String, [CachedSleepSession])] {
        asDevices(bySource) { lists in
            var taken = Set<Date>()
            var out: [CachedSleepSession] = []
            for source in fitbitSources {
                let sessions = lists.first { $0.0 == source }?.1 ?? []
                let days = Set(sessions.map(wakeDay)).subtracting(taken)
                out += sessions.filter { days.contains(wakeDay($0)) }
                taken.formUnion(days)
            }
            return out
        }
    }

    private nonisolated static func asDevices<T>(_ bySource: [(String, [T])], fitbit: ([(String, [T])]) -> [T]) -> [(String, [T])] {
        let fitbitLists = bySource.filter { fitbitSources.contains($0.0) }
        var out: [(String, [T])] = []
        for (source, rows) in bySource {
            if !fitbitSources.contains(source) { out.append((source, rows)) }
            else if source == fitbitLists.first?.0 { out.append((SourceOrder.fitbit, fitbit(fitbitLists))) }
        }
        return out
    }

    nonisolated static func strapKey(_ key: String) -> String {
        switch key {
        case "resting_hr": return "rhr"
        case "asleep_min": return "sleep_total_min"
        case "deep_min": return "sleep_deep_min"
        case "rem_min": return "sleep_rem_min"
        case "core_min": return "sleep_light_min"
        default: return key
        }
    }

    nonisolated static let oneDeviceNightKeys: Set<String> = ["rhr", "hrv", "skin_temp", "in_bed_min", "sleep_total_min",
                                                              "sleep_deep_min", "sleep_rem_min", "sleep_light_min",
                                                              "sleep_efficiency", "restorative_pct",
                                                              "recovery", "sleep_performance"]

    static func appleCompatibleKey(forWhoopKey key: String) -> String? {
        switch key {
        case "rhr":              return "resting_hr"
        case "hrv", "spo2", "resp_rate", "avg_hr", "max_hr", "in_bed_min", "active_kcal", "steps":
            return key
        case "sleep_total_min":  return "asleep_min"
        case "sleep_deep_min":   return "deep_min"
        case "sleep_rem_min":    return "rem_min"
        case "sleep_light_min":  return "core_min"
        default:                 return nil
        }
    }

    private static func noopComputedCanFillAppleMetric(_ key: String) -> Bool {
        switch key {
        case "steps", "active_kcal": return true
        default:                     return false
        }
    }

    func exploreSeries(key: String, source: String, days: Int = 4000, fullHistory: Bool = false) async -> [(day: String, value: Double)] {
        guard source == "my-whoop" else {
            return Self.oneSkinTempScale(key: key, await series(key: key, source: source, days: days, fullHistory: fullHistory))
        }
        guard let store = await ensureStore() else { return [] }
        let now = Date()
        let from = fullHistory ? "0000-01-01" : Self.dayString(now.addingTimeInterval(-Double(days) * 86_400))
        let to = fullHistory ? "9999-12-31" : Self.dayString(now.addingTimeInterval(86_400))

        var byDay: [String: Double] = [:]

        for d in self.days where byDay[d.day] == nil {
            if let v = Self.dailyColumn(key: key, day: d, energySources: energySources) { byDay[d.day] = v }
        }

        let elsewhere = Self.daysOwnedElsewhere(key: key, owners: measureOwnersByDay)

        for id in computedReadIds.reversed() {
            for p in (try? await store.metricSeries(deviceId: id, key: key, from: from, to: to)) ?? []
            where !elsewhere.contains(p.day) { byDay[p.day] = p.value }
        }

        for id in importedReadIds.reversed() {
            for p in (try? await store.metricSeries(deviceId: id, key: key, from: from, to: to)) ?? []
            where !elsewhere.contains(p.day) { byDay[p.day] = p.value }
        }

        return Self.oneSkinTempScale(key: key, byDay.sorted { $0.key < $1.key }.map { (day: $0.key, value: $0.value) })
    }

    private static func oneSkinTempScale(
        key: String,
        _ series: [(day: String, value: Double)]
    ) -> [(day: String, value: Double)] {
        guard key == "skin_temp",
              let keep = SkinTempDisplay.dominantKind(valuesAscendingByDay: series.map(\.value))
        else { return series }
        return series.filter { SkinTempDisplay.kind(of: $0.value) == keep }
    }

    func exploreAllSeries() async -> [String: [(day: String, value: Double)]]? {
        let key = "\(deviceId)|\(refreshSeq)"
        if let cached = exploreAllCache, cached.key == key { return cached.byMetricID }
        var byMetricID: [String: [(day: String, value: Double)]] = [:]
        for descriptor in MetricCatalog.all {
            if Task.isCancelled { return nil }
            byMetricID[descriptor.id] = await exploreSeries(key: descriptor.key, source: descriptor.source)
        }
        exploreAllCache = (key, byMetricID)
        return byMetricID
    }

    @ObservationIgnored private var exploreAllCache: (key: String, byMetricID: [String: [(day: String, value: Double)]])?

    nonisolated static func dailyColumn(key: String, day d: DailyMetric,
                                        energySources: DayEnergy.Sources = .init()) -> Double? {
        switch key {
        case "recovery":         return d.recovery
        case "hrv":              return d.avgHrv
        case "rhr", "resting_hr": return d.restingHr.map(Double.init)
        case "strain":           return d.strain
        case "resp_rate":        return d.respRateBpm
        case "spo2":             return d.spo2Pct
        case "skin_temp":        return d.skinTempDevC
        case "sleep_total_min", "asleep_min": return d.totalSleepMin
        case "sleep_efficiency": return d.efficiency
        case "sleep_deep_min", "deep_min": return d.deepMin
        case "sleep_rem_min", "rem_min":   return d.remMin
        case "sleep_light_min", "core_min": return d.lightMin
        case "sleep_performance": return AnalyticsEngine.Rest.shownComposite(daily: d)

        case "restorative_pct":
            guard let total = d.totalSleepMin, total > 0, let deep = d.deepMin, let rem = d.remMin else { return nil }
            return 100 * (deep + rem) / total
        case "steps":            return d.steps.map(Double.init)

        case "active_kcal": return DayEnergy.activeKcal(d, sources: energySources, profile: ProfileStore.persistedUserProfile)
        case "energy_kcal": return DayEnergy.totalKcal(d, sources: energySources, profile: ProfileStore.persistedUserProfile)
        default:                 return nil
        }
    }

    func nonEmptyMetricIDs(_ catalog: [MetricDescriptor]) async -> Set<String> {
        guard let store = await ensureStore() else { return Set(catalog.map(\.id)) }

        var keysBySource: [String: Set<String>] = [:]
        for source in Set(catalog.map(\.source)) {
            var keys = Set<String>()
            if source == canonicalDeviceId {
                for id in importedReadIds + computedReadIds {
                    keys.formUnion((try? await store.metricKeys(deviceId: id)) ?? [])
                }
            } else {
                keys.formUnion((try? await store.metricKeys(deviceId: source)) ?? [])
            }
            keysBySource[source] = keys
        }

        return Self.nonEmptyMetricIDs(catalog, keysBySource: keysBySource, days: days,
                                      whoopSource: canonicalDeviceId)
    }

    nonisolated static func nonEmptyMetricIDs(_ catalog: [MetricDescriptor],
                                              keysBySource: [String: Set<String>],
                                              days: [DailyMetric],
                                              whoopSource: String = Repository.whoopSource) -> Set<String> {
        Set(catalog.lazy.filter { metric in
            if keysBySource[metric.source]?.contains(metric.key) == true { return true }

            guard metric.source == whoopSource else { return false }
            return days.contains { dailyColumn(key: metric.key, day: $0) != nil }
        }.map(\.id))
    }

    func availableKeys(source: String) async -> [String] {
        guard let store = await ensureStore() else { return [] }

        guard source == canonicalDeviceId, deviceId != canonicalDeviceId else {
            return (try? await store.metricKeys(deviceId: source)) ?? []
        }
        var keys = Set<String>()
        for id in importedReadIds { keys.formUnion((try? await store.metricKeys(deviceId: id)) ?? []) }
        return keys.sorted()
    }

    static let journalDeviceId = "noop-journal"

    @ObservationIgnored private var journalAliasCache: (map: [String: String], order: [String: Int])?

    private func journalAliases() -> (map: [String: String], order: [String: Int]) {
        if let journalAliasCache { return journalAliasCache }
        let items = JournalCatalogStore.persistedItems()
        let fresh = (JournalCatalogStore.aliasMap(items), JournalCatalogStore.aliasOrder(items))
        journalAliasCache = fresh
        return fresh
    }

    func journalAliasesChanged() {
        journalAliasCache = nil
    }

    func journalQuestionCounts() async -> [String: Int] {
        guard let store = await ensureStore() else { return [:] }
        return (try? await store.journalQuestionCounts(
            deviceIds: importedReadIds + [Self.journalDeviceId])) ?? [:]
    }

    func journalEntries(days: Int = 4000) async -> [JournalEntry] {
        guard let store = await ensureStore() else { return [] }
        let now = Date()
        let from = Self.dayString(now.addingTimeInterval(-Double(days) * 86_400))
        let to = Self.dayString(now.addingTimeInterval(86_400))
        var imported: [JournalEntry] = []
        for id in importedReadIds { imported += (try? await store.journalEntries(deviceId: id, from: from, to: to)) ?? [] }
        let native = (try? await store.journalEntries(deviceId: Self.journalDeviceId,
                                                      from: from, to: to)) ?? []

        let aliases = journalAliases()
        return JournalMerge.fold(imported: imported, native: native,
                                 aliases: aliases.map, aliasOrder: aliases.order)
    }

    func importedJournalEntries(days: Int = 4000) async -> [JournalEntry] {
        guard let store = await ensureStore() else { return [] }
        let now = Date()
        let from = Self.dayString(now.addingTimeInterval(-Double(days) * 86_400))
        let to = Self.dayString(now.addingTimeInterval(86_400))
        var rows: [JournalEntry] = []
        for id in importedReadIds { rows += (try? await store.journalEntries(deviceId: id, from: from, to: to)) ?? [] }
        return rows
    }

    func nativeJournalAnswers(day: String) async -> [String: Bool] {
        guard let store = await ensureStore() else { return [:] }
        let rows = (try? await store.journalEntries(deviceId: Self.journalDeviceId,
                                                    from: day, to: day)) ?? []
        return Dictionary(rows.map { ($0.question, $0.answeredYes) },
                          uniquingKeysWith: { _, last in last })
    }

    func nativeJournalNumeric(day: String) async -> [String: Double] {
        guard let store = await ensureStore() else { return [:] }
        let rows = (try? await store.journalEntries(deviceId: Self.journalDeviceId,
                                                    from: day, to: day)) ?? []
        var out: [String: Double] = [:]
        for r in rows { if let v = r.numericValue { out[r.question] = v } }
        return out
    }

    func nativeJournalDays(from: String, to: String) async -> Set<String> {
        guard let store = await ensureStore() else { return [] }
        let rows = (try? await store.journalEntries(deviceId: Self.journalDeviceId,
                                                    from: from, to: to)) ?? []
        return Set(rows.map { $0.day })
    }

    nonisolated static func mergeJournal(imported: [JournalEntry], native: [JournalEntry]) -> [JournalEntry] {
        var byKey: [String: JournalEntry] = [:]
        for e in imported { byKey[e.day + "\u{1F}" + e.question] = e }
        for e in native { byKey[e.day + "\u{1F}" + e.question] = e }
        return byKey.values.sorted { ($0.day, $0.question) < ($1.day, $1.question) }
    }

    func saveJournalAnswer(day: String, question: String, answeredYes: Bool, notes: String? = nil) async {
        guard let store = await ensureStore() else { return }
        _ = try? await store.upsertJournal(
            [JournalEntry(day: day, question: question, answeredYes: answeredYes, notes: notes)],
            deviceId: Self.journalDeviceId)
        await mirrorJournal(day: day, question: question, answeredYes: answeredYes, value: nil, notes: notes)
    }

    func saveJournalNumeric(day: String, question: String, value: Double, notes: String? = nil) async {
        guard let store = await ensureStore() else { return }
        _ = try? await store.upsertJournal(
            [JournalEntry(day: day, question: question, answeredYes: true, notes: notes,
                          numericValue: value)],
            deviceId: Self.journalDeviceId)
        await mirrorJournal(day: day, question: question, answeredYes: true, value: value, notes: notes)
    }

    func numericJournalSeries() async -> [String: [String: Double]] {
        let entries = await journalEntries()
        var out: [String: [String: Double]] = [:]
        for e in entries {
            if let v = e.numericValue { out[e.question, default: [:]][e.day] = v }
        }
        return out
    }

    func clearJournalAnswer(day: String, question: String) async {
        guard let store = await ensureStore() else { return }
        _ = try? await store.deleteJournal(deviceId: Self.journalDeviceId, day: day, question: question)
        await mirrorJournalCleared(day: day, question: question)
    }

    static let removedImportsKey = "noop.workouts.removedImports.v1"
    static func removalToken(_ row: WorkoutRow) -> String { "\(row.source)|\(row.startTs)" }

    func removeImported(_ row: WorkoutRow) {
        var list = UserDefaults.standard.stringArray(forKey: Self.removedImportsKey) ?? []
        let token = Self.removalToken(row)
        guard !list.contains(token) else { return }
        list.append(token)
        UserDefaults.standard.set(list, forKey: Self.removedImportsKey)
    }

    func workoutRows(days: Int = 4000, reconcileHrCap: Int? = nil) async -> [WorkoutRow] {
        guard let store = await ensureStore() else { return [] }
        let now = Int(Date().timeIntervalSince1970)
        let lo = now - days * 86_400, hi = now + 86_400

        var rows: [WorkoutRow] = []

        for id in Self.workoutNamespaces(rawIds: rawPhysiologyReadIds(store: store)) {
            rows += (try? await store.workouts(deviceId: id, from: lo, to: hi, limit: 5000)) ?? []
        }
        rows = Self.dedupWorkoutsByNaturalKey(rows)
        let spans = WorkoutSource.parseDismissedSpans(dismissedDetectedSpans)

        let removed = Set(UserDefaults.standard.stringArray(forKey: Self.removedImportsKey) ?? [])
        let filtered = rows.filter { !WorkoutSource.isDismissed($0, spans: spans) && !removed.contains(Self.removalToken($0)) }

        let deduped: [WorkoutRow]
        if TestCentre.active(.workouts), workoutsLog != nil {
            let (kept, trace) = WorkoutSource.dedupCrossSourceTrace(filtered)
            for line in trace { emitWorkouts(line) }
            deduped = kept
        } else {
            deduped = WorkoutSource.dedupCrossSource(filtered)
        }
        let visible = deduped.sorted { $0.startTs > $1.startTs }
        if let reconcileHrCap {
            return await reconcileWorkoutHrWithTrace(visible, store: store, cap: reconcileHrCap)
        }
        return await reconcileWorkoutHrWithTrace(visible, store: store)
    }

    private func reconcileWorkoutHrWithTrace(_ rows: [WorkoutRow], store: WhoopStore,
                                             minSamples: Int = 60, cap: Int = 300) async -> [WorkoutRow] {

        guard cap > 0 else { return rows }

        let readChunk = 8

        var budget = cap
        var eligibleIndices: [Int] = []
        for (i, row) in rows.enumerated() {
            let cls = WorkoutSource.classify(row.source)
            let strapNative = cls == .manual || cls == .detected

            let needsStrainFill = row.strain == nil && strainProfile != nil
            guard row.endTs > row.startTs, budget > 0,
                  strapNative || row.avgHr == nil || needsStrainFill else { continue }
            budget -= 1
            eligibleIndices.append(i)
        }

        let strainProfile = self.strainProfile
        var reduced: [Int: (avg: Int, peak: Int, strain: Double?, covered: Bool)] = [:]

        let restingByDay = Dictionary(days.compactMap { d in d.restingHr.map { (d.day, Double($0)) } },
                                      uniquingKeysWith: { _, last in last })
        for chunkStart in stride(from: 0, to: eligibleIndices.count, by: readChunk) {
            let chunk = eligibleIndices[chunkStart..<min(chunkStart + readChunk, eligibleIndices.count)]
            await withTaskGroup(of: (index: Int, avg: Int, peak: Int, strain: Double?, covered: Bool)?.self) { group in
                for idx in chunk {
                    let startTs = rows[idx].startTs
                    let endTs = rows[idx].endTs

                    let cls = WorkoutSource.classify(rows[idx].source)
                    let strapNative = cls == .manual || cls == .detected
                    let wantStrain = rows[idx].strain == nil

                    let hrIds = Self.workoutHrDeviceIds(source: rows[idx].source, activeStrapId: deviceId,
                                                        importedIds: importedReadIds)
                    let resting = WorkoutHeartRate.restingRate(
                        day: Self.localDayKey(Date(timeIntervalSince1970: TimeInterval(startTs))), byDay: restingByDay)
                    group.addTask { [hrIds, strapNative, resting] in

                        guard let stats = try? await store.hrWindowStats(
                                  primaryId: hrIds[0],
                                  secondaryId: hrIds.count > 1 ? hrIds[1] : hrIds[0],
                                  from: startTs, to: endTs),
                              stats.n >= minSamples,
                              let mean = stats.avg, let peak = stats.max else { return nil }
                        let avg = Int(mean.rounded())

                        let strain: Double?

                        let covered = strapNative
                            || Double(stats.n) >= Self.importedEffortCoverage * Double(endTs - startTs)

                        if wantStrain, covered, let p = strainProfile, let resting {
                            let samples = (try? await store.hrSamples(deviceId: hrIds[0],
                                                                      from: startTs, to: endTs,
                                                                      limit: 8000)) ?? []
                            strain = StrainScorer.strain(samples, maxHR: p.hrMax, restingHR: resting,
                                                method: PuffinExperiment.effortMethod.forWorkout, sex: p.sex)
                        } else {
                            strain = nil
                        }
                        return (index: idx, avg: avg, peak: peak, strain: strain, covered: covered)
                    }
                }
                for await result in group {
                    if let r = result { reduced[r.index] = (avg: r.avg, peak: r.peak, strain: r.strain, covered: r.covered) }
                }
            }
        }

        return zip(rows.indices, rows).map { i, row in
            guard let r = reduced[i] else { return row }
            let cls = WorkoutSource.classify(row.source)
            let strapNative = cls == .manual || cls == .detected

            guard strapNative || r.covered else { return row }
            let newMax = r.peak

            let newStrain = row.strain ?? r.strain
            return WorkoutRow(startTs: row.startTs, endTs: row.endTs, sport: row.sport,
                              source: row.source, durationS: row.durationS, energyKcal: row.energyKcal,
                              avgHr: r.avg, maxHr: newMax, strain: newStrain, distanceM: row.distanceM,
                              zonesJSON: row.zonesJSON, notes: row.notes, steps: row.steps)
        }
    }

    nonisolated static let importedEffortCoverage = 0.8

    nonisolated static func workoutHrDeviceIds(source: String, activeStrapId: String,
                                               importedIds: [String]) -> [String] {
        guard WorkoutSource.classify(source) == .detected else { return importedIds }
        return [source.hasSuffix("-noop") ? String(source.dropLast(5)) : source]
    }

    private var dismissedDetectedSpans: [String] {
        get { UserDefaults.standard.stringArray(forKey: WorkoutSource.dismissedDefaultsKey) ?? [] }
        set { UserDefaults.standard.set(newValue, forKey: WorkoutSource.dismissedDefaultsKey) }
    }

    func saveManualWorkout(_ row: WorkoutRow, replacing old: WorkoutRow? = nil) async {
        guard let store = await ensureStore() else { return }
        if let old, WorkoutSource.classify(old.source) == .detected {

            do { _ = try await store.upsertWorkouts([row], deviceId: deviceId) }
            catch { return }
            await dismissDetected(old)
            return
        } else if let old, old.startTs != row.startTs || old.sport != row.sport {

            do { _ = try await store.upsertWorkouts([row], deviceId: deviceId) }
            catch { return }

            let oldRoute = RouteStore.loadWithPoints(startTs: old.startTs, sport: old.sport)
            if let route = oldRoute {
                RouteStore.store(route, startTs: row.startTs, sport: row.sport)
            }
            do {
                _ = try await store.deleteWorkouts(deviceId: deviceId, sport: old.sport,
                                                   from: old.startTs, to: old.startTs)
                if oldRoute != nil {
                    RouteStore.remove(startTs: old.startTs, sport: old.sport)
                }
            } catch {

            }
            return
        }
        _ = try? await store.upsertWorkouts([row], deviceId: deviceId)
    }

    var dismissedWorkoutWindows: [(start: Int, end: Int)] { WorkoutSource.parseDismissedSpans(dismissedDetectedSpans) }

    func workoutsForDayEffort(_ rows: [WorkoutRow]) async -> [WorkoutRow] {
        guard PuffinExperiment.effortStrengthBonusEnabled, let store = await ensureStore(),
              let lo = rows.map(\.startTs).min(), let hi = rows.map(\.endTs).max() else { return rows }
        let sessions = (try? await store.liftSessions(deviceId: deviceId, fromTs: lo, toTs: hi)) ?? []
        let rated = Dictionary(sessions.compactMap { s in s.sessionRpe.map { (s.startTs, $0) } }, uniquingKeysWith: { _, new in new })
        return rows.map { row in
            guard let rpe = rated[row.startTs] else { return row }
            let load = StrainScorer.strengthLoad(rpe: rpe, minutes: Double(row.endTs - row.startTs) / 60)
            return WorkoutRow(startTs: row.startTs, endTs: row.endTs, sport: row.sport, source: row.source,
                              durationS: row.durationS, energyKcal: row.energyKcal, avgHr: row.avgHr, maxHr: row.maxHr,
                              strain: StrainScorer.effortValue(row.strain ?? 0, addingStrengthLoad: load),
                              distanceM: row.distanceM, zonesJSON: row.zonesJSON, notes: row.notes, steps: row.steps)
        }
    }

    func relabelDetected(_ row: WorkoutRow, sport: String) async {
        guard let store = await ensureStore() else { return }
        guard WorkoutSource.classify(row.source) == .detected else { return }
        let trimmed = sport.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }

        var strain = row.strain
        if strain == nil {
            let hr = await hrSamples(from: row.startTs, to: row.endTs, limit: 40_000)

            let day = Self.localDayKey(Date(timeIntervalSince1970: TimeInterval(row.startTs)))
            if let resting = WorkoutHeartRate.restingRate(day: day, byDay: await restingHeartRateByDay(
                   from: ChargeBaselines.dayKey(day, plus: -WorkoutHeartRate.restingWindowDays) ?? day,
                   to: ChargeBaselines.dayKey(day, plus: WorkoutHeartRate.restingWindowDays) ?? day)) {
                strain = StrainScorer.strain(hr, maxHR: strainProfile?.hrMax, restingHR: resting,
                                             method: PuffinExperiment.effortMethod.forWorkout,
                                             sex: strainProfile?.sex ?? "male")
            }
        }
        let manual = WorkoutRow(startTs: row.startTs, endTs: row.endTs, sport: trimmed, source: "manual",
                                durationS: row.durationS, energyKcal: row.energyKcal,
                                avgHr: row.avgHr, maxHr: row.maxHr, strain: strain,
                                distanceM: row.distanceM, zonesJSON: row.zonesJSON, notes: row.notes,
                                steps: row.steps)
        do { _ = try await store.upsertWorkouts([manual], deviceId: deviceId) }
        catch { return }

        await dismissDetected(row)
    }

    func dismissDetected(_ row: WorkoutRow) async {
        guard WorkoutSource.classify(row.source) == .detected else { return }
        let token = WorkoutSource.dismissedToken(for: row)
        var spans = dismissedDetectedSpans
        if !spans.contains(token) { spans.append(token); dismissedDetectedSpans = spans }
        guard let store = await ensureStore() else { return }

        _ = try? await store.deleteWorkouts(deviceId: row.source, sport: row.sport,
                                            from: row.startTs, to: row.startTs)
    }

    func deleteWorkout(_ row: WorkoutRow) async {
        if WorkoutSource.classify(row.source) == .detected { await dismissDetected(row); return }
        guard let store = await ensureStore() else { return }

        for id in Self.deletableWorkoutNamespaces(rawIds: rawPhysiologyReadIds(store: store)) {
            _ = try? await store.deleteWorkouts(deviceId: id, sport: row.sport,
                                                from: row.startTs, to: row.startTs)
        }
    }

    func mergeWorkouts(_ rows: [WorkoutRow], into merged: WorkoutRow) async {
        guard rows.count >= 2 else { return }

        var bestRoute: (route: WorkoutRoute, startTs: Int, sport: String)?
        for r in rows {

            guard let route = RouteStore.loadWithPoints(startTs: r.startTs, sport: r.sport) else { continue }
            if bestRoute == nil || route.polyline.count > bestRoute!.route.polyline.count {
                bestRoute = (route, r.startTs, r.sport)
            }
        }

        guard let store = await ensureStore() else { return }
        do { _ = try await store.upsertWorkouts([merged], deviceId: deviceId) }
        catch { return }

        for r in rows where !(r.startTs == merged.startTs && r.sport == merged.sport) {
            switch WorkoutSource.classify(r.source) {
            case .detected: await dismissDetected(r)
            case .manual:   await deleteWorkout(r)
            case .whoop, .apple, .lifting, .activityFile:

                continue
            }

            if !(bestRoute?.startTs == r.startTs && bestRoute?.sport == r.sport) {
                RouteStore.remove(startTs: r.startTs, sport: r.sport)
            }
        }

        if let best = bestRoute, !(best.startTs == merged.startTs && best.sport == merged.sport) {
            RouteStore.store(best.route, startTs: merged.startTs, sport: merged.sport)
            RouteStore.remove(startTs: best.startTs, sport: best.sport)
        }
    }

    func bulkDeleteWorkouts(_ rows: [WorkoutRow]) async {
        for r in rows {
            switch WorkoutSource.classify(r.source) {
            case .detected: await dismissDetected(r)
            case .manual:   await deleteWorkout(r)
            case .whoop, .apple, .lifting, .activityFile: continue
            }
        }
    }

    private static let autoDetectDismissedKey = "workouts.autoDetectDismissed"
    var autoDetectDismissedSpans: [String] {
        get { UserDefaults.standard.stringArray(forKey: Self.autoDetectDismissedKey) ?? [] }
        set { UserDefaults.standard.set(newValue, forKey: Self.autoDetectDismissedKey) }
    }

    @discardableResult
    func saveDetectedWorkout(_ w: DetectedWorkout) async -> Bool {
        let durationMin = max(1, w.durationMin)
        let start = Date(timeIntervalSince1970: TimeInterval(w.startSec))
        guard let row = WorkoutSource.buildManualRow(start: start, durationMin: durationMin,
                                                     sport: "Workout", avgHr: w.avgBpm,
                                                     energyKcal: nil) else { return false }
        await saveManualWorkout(row)
        return true
    }

    nonisolated static func workoutHrBucketSeconds(span: Int) -> Int { max(15, min(300, span / 120)) }

    func workoutHrBuckets(from: Int, to: Int, source: String = "") async -> [HRBucket] {
        guard to > from else { return [] }
        let span = to - from
        let bucket = Self.workoutHrBucketSeconds(span: span)
        let ids = Self.workoutHrReadIds(source: source, activeStrapId: deviceId,
                                        importedIds: importedReadIds)
        return await hrBuckets(deviceIds: ids, from: from, to: to, bucketSeconds: bucket)
    }

    func workoutZoneMinutes(from: Int, to: Int, zoneSet: HRZoneSet, source: String = "") async -> [Double]? {
        guard to > from else { return nil }
        let ids = Self.workoutHrReadIds(source: source, activeStrapId: deviceId,
                                        importedIds: importedReadIds)
        let samples = await hrSamples(deviceIds: ids, from: from, to: to)
        guard !samples.isEmpty else { return nil }
        let tiz = HRZones.timeInZone(samples, zoneSet: zoneSet)
        let minutes = tiz.seconds.map { $0 / 60.0 }
        return minutes.contains(where: { $0 > 0 }) ? minutes : nil
    }

    func workoutHeartRateRecovery(from: Int, to: Int, maxHR: Double,
                                  source: String = "") async -> HeartRateRecovery.Result? {
        guard to > from, maxHR > 0 else { return nil }
        let readFrom = max(from, to - HeartRateRecovery.eligibilityLookbackSeconds)
        let readTo = to + 5 * 60 + HeartRateRecovery.measurementToleranceSeconds
        let ids = Self.workoutHrReadIds(source: source, activeStrapId: deviceId,
                                        importedIds: importedReadIds)
        let samples = await hrSamples(deviceIds: ids, from: readFrom, to: readTo, limit: 2_000)
        return HeartRateRecovery.calculate(samples: samples, workoutStart: from, workoutEnd: to,
                                           maxHR: maxHR)
    }

    func appleDailyRows(days: Int = 4000) async -> [AppleDaily] {
        guard let store = await ensureStore() else { return [] }
        let now = Date()
        return (try? await store.appleDaily(
            deviceId: "apple-health",
            from: Self.dayString(now.addingTimeInterval(-Double(days) * 86_400)),
            to: Self.dayString(now.addingTimeInterval(86_400)))) ?? []
    }

    func performAppleHealthLoad(seriesKeys: [String], allowCache: Bool) async -> AppleHealthLoadCache {

        if allowCache,
           appleHealthLoadedSeq == refreshSeq,
           appleHealthLoadedDayKey == Repository.localDayKey(Date()),
           let cached = appleHealthCache {
            return cached
        }

        #if DEBUG

        loadFireCounts["appleHealth", default: 0] += 1
        #endif

        async let rows = appleDailyRows()
        async let workouts = workoutRows()

        var fetched: [String: [(day: String, value: Double)]] = [:]
        for key in seriesKeys {
            fetched[key] = await series(key: key, source: "apple-health", days: 4000, fullHistory: true)
        }

        let loadedRows = await rows
        let appleWorkouts = await workouts.filter { WorkoutSource.isAppleHealth($0.source) }

        let snapshot = AppleHealthLoadCache(appleRows: loadedRows.sorted { $0.day < $1.day },
                                            workoutCount: appleWorkouts.count,
                                            series: fetched)

        appleHealthCache = snapshot
        appleHealthLoadedSeq = refreshSeq
        appleHealthLoadedDayKey = Repository.localDayKey(Date())
        return snapshot
    }

    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    static func dayString(_ d: Date) -> String { dayFormatter.string(from: d) }

    static func dayAfter(_ day: String) -> String {
        guard let d = dayFormatter.date(from: day),
              let next = Calendar(identifier: .gregorian).date(byAdding: .day, value: 1, to: d)
        else { return day }
        return dayFormatter.string(from: next)
    }
}

extension DailyMetric {

    func withSteps(_ steps: Int?) -> DailyMetric {
        DailyMetric(
            day: day, totalSleepMin: totalSleepMin, efficiency: efficiency, deepMin: deepMin, remMin: remMin,
            lightMin: lightMin, disturbances: disturbances, restingHr: restingHr, avgHrv: avgHrv,
            recovery: recovery, strain: strain, exerciseCount: exerciseCount, spo2Pct: spo2Pct,
            skinTempDevC: skinTempDevC, respRateBpm: respRateBpm, steps: steps, activeKcalEst: activeKcalEst,
            spo2Red: spo2Red, spo2Ir: spo2Ir, avgSdnn: avgSdnn, skinTempC: skinTempC, sleepHrOnly: sleepHrOnly)
    }

    func fillingNilFields(from fallback: DailyMetric) -> DailyMetric {
        DailyMetric(
            day: day,
            totalSleepMin: totalSleepMin ?? fallback.totalSleepMin,
            efficiency: efficiency ?? fallback.efficiency,
            deepMin: deepMin ?? fallback.deepMin,
            remMin: remMin ?? fallback.remMin,
            lightMin: lightMin ?? fallback.lightMin,
            disturbances: disturbances ?? fallback.disturbances,
            restingHr: restingHr ?? fallback.restingHr,
            avgHrv: avgHrv ?? fallback.avgHrv,
            recovery: recovery ?? fallback.recovery,
            strain: strain ?? fallback.strain,
            exerciseCount: exerciseCount ?? fallback.exerciseCount,
            spo2Pct: spo2Pct ?? fallback.spo2Pct,
            skinTempDevC: skinTempDevC ?? fallback.skinTempDevC,
            respRateBpm: respRateBpm ?? fallback.respRateBpm,
            steps: steps ?? fallback.steps,
            activeKcalEst: activeKcalEst ?? fallback.activeKcalEst,

            spo2Red: spo2Red ?? fallback.spo2Red,
            spo2Ir: spo2Ir ?? fallback.spo2Ir,
            avgSdnn: avgSdnn ?? fallback.avgSdnn,

            skinTempC: skinTempC ?? fallback.skinTempC,

            sleepHrOnly: sleepHrOnly ?? fallback.sleepHrOnly
        )
    }

    var hasNight: Bool {
        totalSleepMin != nil || efficiency != nil || deepMin != nil || remMin != nil || lightMin != nil
            || disturbances != nil || restingHr != nil || avgHrv != nil || skinTempDevC != nil
            || avgSdnn != nil || skinTempC != nil || spo2Red != nil || spo2Ir != nil
    }

    func takingNightCore(from night: DailyMetric) -> DailyMetric {
        DailyMetric(day: day, totalSleepMin: night.totalSleepMin, efficiency: night.efficiency, deepMin: night.deepMin,
                    remMin: night.remMin, lightMin: night.lightMin, disturbances: night.disturbances,
                    restingHr: night.restingHr, avgHrv: night.avgHrv, recovery: night.recovery, strain: strain,
                    exerciseCount: exerciseCount, spo2Pct: spo2Pct, skinTempDevC: night.skinTempDevC,
                    respRateBpm: respRateBpm, steps: steps, activeKcalEst: activeKcalEst, spo2Red: night.spo2Red,
                    spo2Ir: night.spo2Ir, avgSdnn: night.avgSdnn, skinTempC: night.skinTempC,
                    sleepHrOnly: night.sleepHrOnly)
    }

    func takingDayFigures(from day: DailyMetric) -> DailyMetric {
        DailyMetric(day: self.day, totalSleepMin: totalSleepMin, efficiency: efficiency, deepMin: deepMin, remMin: remMin,
                    lightMin: lightMin, disturbances: disturbances, restingHr: restingHr, avgHrv: avgHrv,
                    recovery: recovery, strain: day.strain ?? strain, exerciseCount: exerciseCount, spo2Pct: spo2Pct,
                    skinTempDevC: skinTempDevC, respRateBpm: respRateBpm,
                    steps: (day.steps ?? 0) > 0 ? day.steps : steps, activeKcalEst: day.activeKcalEst ?? activeKcalEst,
                    spo2Red: spo2Red, spo2Ir: spo2Ir, avgSdnn: avgSdnn, skinTempC: skinTempC, sleepHrOnly: sleepHrOnly)
    }

    func with(spo2Pct spo2: Double?, respRateBpm resp: Double?) -> DailyMetric {
        DailyMetric(day: day, totalSleepMin: totalSleepMin, efficiency: efficiency, deepMin: deepMin, remMin: remMin,
                    lightMin: lightMin, disturbances: disturbances, restingHr: restingHr, avgHrv: avgHrv,
                    recovery: recovery, strain: strain, exerciseCount: exerciseCount, spo2Pct: spo2,
                    skinTempDevC: skinTempDevC, respRateBpm: resp, steps: steps, activeKcalEst: activeKcalEst,
                    spo2Red: spo2Red, spo2Ir: spo2Ir, avgSdnn: avgSdnn, skinTempC: skinTempC, sleepHrOnly: sleepHrOnly)
    }

    func withoutNightCore() -> DailyMetric {
        DailyMetric(day: day, totalSleepMin: nil, efficiency: nil, deepMin: nil, remMin: nil, lightMin: nil,
                    disturbances: nil, restingHr: nil, avgHrv: nil, recovery: recovery, strain: strain,
                    exerciseCount: exerciseCount, spo2Pct: spo2Pct, skinTempDevC: nil, respRateBpm: respRateBpm,
                    steps: steps, activeKcalEst: activeKcalEst, spo2Red: nil, spo2Ir: nil, avgSdnn: nil,
                    skinTempC: nil, sleepHrOnly: nil)
    }

    func takingSleepFields(from source: DailyMetric) -> DailyMetric {
        DailyMetric(
            day: day,
            totalSleepMin: source.totalSleepMin,
            efficiency: source.efficiency,
            deepMin: source.deepMin,
            remMin: source.remMin,
            lightMin: source.lightMin,
            disturbances: source.disturbances,
            restingHr: restingHr,
            avgHrv: avgHrv,
            recovery: recovery,
            strain: strain,
            exerciseCount: exerciseCount,
            spo2Pct: spo2Pct,
            skinTempDevC: skinTempDevC,
            respRateBpm: respRateBpm,
            steps: steps,
            activeKcalEst: activeKcalEst,
            spo2Red: spo2Red,
            spo2Ir: spo2Ir,
            avgSdnn: avgSdnn,
            skinTempC: skinTempC,

            sleepHrOnly: source.sleepHrOnly
        )
    }
}

extension DailyMetric {

    func takingEditedSleepFields(from source: SleepStageTotals.DailySleep) -> DailyMetric {
        DailyMetric(
            day: day,
            totalSleepMin: source.totalSleepMin,
            efficiency: source.efficiency,
            deepMin: source.deepMin,
            remMin: source.remMin,
            lightMin: source.lightMin,
            disturbances: disturbances,
            restingHr: restingHr,
            avgHrv: avgHrv,
            recovery: recovery,
            strain: strain,
            exerciseCount: exerciseCount,
            spo2Pct: spo2Pct,
            skinTempDevC: skinTempDevC,
            respRateBpm: respRateBpm,
            steps: steps,
            activeKcalEst: activeKcalEst,
            spo2Red: spo2Red,
            spo2Ir: spo2Ir,
            avgSdnn: avgSdnn,
            skinTempC: skinTempC,
            sleepHrOnly: sleepHrOnly
        )
    }
}
