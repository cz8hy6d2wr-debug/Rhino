#if os(iOS)
import Foundation
import HealthKit
import WhoopProtocol
import CoreLocation
import UIKit
import WhoopStore
import StrandAnalytics
import StrandImport

@MainActor
final class HealthKitBridge: ObservableObject {

    enum AuthState: Equatable {
        case unknown, unavailable, denied, authorized

        case entitlementMissing
    }

    @Published private(set) var auth: AuthState = .unknown

    @Published private(set) var lastAuthProblem: String?
    @Published private(set) var lastSync: Date?

    enum Job: Equatable {
        case idle

        case syncing

        case writingBack

        case importingHistory(progress: Double)

        case retiringExperiment
    }
    @Published private(set) var job: Job = .idle
    var isBusy: Bool { job != .idle }

    private var writeBackPending = false

    private var writeBackFollowsFailedRead = false

    private var tallyWrite: Task<Void, Never>?
    private var tallyObserver: NSObjectProtocol?

    private var lastSyncDays = 0

    private static let observerCoalesceWindow: TimeInterval = 15 * 60

    @Published private(set) var lastError: String?

    @Published private(set) var latestImportedWeightKg: Double?

    @Published private(set) var lastFullHistoryImport: Date? =
        UserDefaults.standard.object(forKey: HealthKitBridge.lastFullHistoryImportKey) as? Date
    private static let lastFullHistoryImportKey = "noop.health.lastFullHistoryImport.v1"
    @Published private(set) var lastWritebackReport: HealthWritebackReport?

    private var heartRateExperiment: HealthHeartRateExperiment?
    private var fullHistoryTask: Task<Void, Never>?

    let store = HKHealthStore()
    private let repo: Repository

    private let appleDeviceId: String

    private let noopDeviceId: String

    private var strapDevice: HKDevice?

    private var computedDeviceId: String { noopDeviceId + "-noop" }

    private static let heartRateEncodingKey = "noop.health.hrSampleEncoding.v1"
    private static let heartRateExperimentKey = "noop.health.hrGraphExperiment.v1"
    private static let heartRateMigrationEndKey = "noop.health.hrEncodingMigrationEnd.v1"
    private static let heartRateMigrationFloorKey = "noop.health.hrEncodingMigrationFloor.v1"

    nonisolated static let originMetadataKey = "com.noop.health.origin"
    nonisolated static let originMetadataValue = "noop"
    var heartRateEncoding: HealthWriteback.HeartRateSampleEncoding {
        let raw = UserDefaults.standard.string(forKey: Self.heartRateEncodingKey)
        return HealthWriteback.HeartRateSampleEncoding(rawValue: raw ?? "") ?? .interval60Seconds
    }

    init(repo: Repository, appleDeviceId: String, noopDeviceId: String) {
        self.repo = repo
        self.appleDeviceId = appleDeviceId
        self.noopDeviceId = noopDeviceId

        if !HKHealthStore.isHealthDataAvailable() {
            auth = .unavailable
        } else if !HealthKitBridge.hasHealthKitEntitlement {
            auth = .entitlementMissing
        }
        if let data = UserDefaults.standard.data(forKey: Self.heartRateExperimentKey),
           let saved = try? JSONDecoder().decode(HealthHeartRateExperiment.self, from: data) {
            heartRateExperiment = saved
        }
        #if DEBUG

        if CommandLine.arguments.contains("--noop-health-no-entitlement") { auth = .entitlementMissing }
        #endif
        HealthSourceSurvey.runIfAsked(store: store)
        tallyObserver = NotificationCenter.default.addObserver(forName: .noopTallyChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.tallyChanged() }
        }
    }

    private var readTypes: Set<HKObjectType> {
        var s = Set<HKObjectType>()
        for id in HealthKitBridge.quantityReadIds { if let t = HKObjectType.quantityType(forIdentifier: id) { s.insert(t) } }
        if let sleep = HKObjectType.categoryType(forIdentifier: .sleepAnalysis) { s.insert(sleep) }
        s.insert(HKObjectType.workoutType())

        s.insert(HKSeriesType.workoutRoute())

        if let cadence = HKObjectType.quantityType(forIdentifier: .cyclingCadence) { s.insert(cadence) }

        return s
    }

    private static let bodyCompositionLookbackDays = 3650

    private var writeTypes: Set<HKSampleType> {
        var s = Set<HKSampleType>()
        for id in HealthKitBridge.quantityWriteIds + HealthKitBridge.highResQuantityWriteIds
            + HealthKitBridge.bodyMassWriteIds
            where !HealthKitBridge.writeDenied.contains(id) {
            if let t = HKObjectType.quantityType(forIdentifier: id) { s.insert(t) }
        }
        if let sleep = HKObjectType.categoryType(forIdentifier: .sleepAnalysis) { s.insert(sleep) }
        s.insert(HKObjectType.workoutType())
        s.insert(HKSeriesType.workoutRoute())

        for (_, id, _) in Self.foodTypes {
            if let t = HKObjectType.quantityType(forIdentifier: id) { s.insert(t) }
        }

        if let water = HKObjectType.quantityType(forIdentifier: .dietaryWater) { s.insert(water) }
        return s
    }

    private static let quantityReadIds: [HKQuantityTypeIdentifier] = [
        .heartRate, .restingHeartRate, .heartRateVariabilitySDNN, .oxygenSaturation,
        .respiratoryRate, .bodyTemperature, .stepCount, .activeEnergyBurned,
        .basalEnergyBurned, .vo2Max,

        .bodyMass, .bodyFatPercentage, .leanBodyMass, .bodyMassIndex,

        .dietaryWater,

        .dietaryCaffeine,

        .bloodPressureSystolic, .bloodPressureDiastolic, .bloodGlucose,
        .walkingHeartRateAverage, .height,
        .flightsClimbed, .appleStandTime, .sixMinuteWalkTestDistance,
        .stairAscentSpeed, .stairDescentSpeed,
        .appleWalkingSteadiness, .walkingAsymmetryPercentage, .walkingDoubleSupportPercentage,
        .timeInDaylight
    ]
    private static let quantityWriteIds: [HKQuantityTypeIdentifier] = [
        .restingHeartRate, .heartRateVariabilitySDNN, .oxygenSaturation, .respiratoryRate
    ]

    private static let writeDenied: Set<HKQuantityTypeIdentifier> = [
        .appleSleepingWristTemperature,

        .bloodPressureSystolic, .bloodPressureDiastolic, .bloodGlucose,
        .walkingHeartRateAverage, .height,
        .flightsClimbed, .appleStandTime, .sixMinuteWalkTestDistance,
        .stairAscentSpeed, .stairDescentSpeed,
        .appleWalkingSteadiness, .walkingAsymmetryPercentage, .walkingDoubleSupportPercentage,
        .timeInDaylight,
    ]

    private static let highResQuantityWriteIds: [HKQuantityTypeIdentifier] = [
        .heartRate, .activeEnergyBurned, .distanceWalkingRunning, .distanceCycling
    ]

    private static let bodyMassWriteIds: [HKQuantityTypeIdentifier] = [.bodyMass, .bodyFatPercentage, .leanBodyMass, .bodyMassIndex]

    private static let readTypeSignatureKey = "noop.health.readTypeSignature"

    private static let hourlyStepsBackfilledKey = "applehealth.hourlySteps.backfilled"

    private var authorizationTypeSignature: String {
        let reads = readTypes.map { "read:" + $0.identifier }
        let writes = writeTypes.map { "write:" + $0.identifier }
        return (reads + writes).sorted().joined(separator: ",")
    }

    private func persistAuthorizationTypeSignature() {
        UserDefaults.standard.set(authorizationTypeSignature, forKey: Self.readTypeSignatureKey)
    }

    private func requestNewAuthorizationTypesIfNeeded() async {

        guard auth == .authorized,
              UIApplication.shared.applicationState == .active,
              UserDefaults.standard.string(forKey: HealthKitBridge.readTypeSignatureKey)
                  != authorizationTypeSignature
        else { return }
        do {
            try await store.requestAuthorization(toShare: writeTypes, read: readTypes)
            persistAuthorizationTypeSignature()
        } catch {

        }
    }

    func requestAuthorization() async {
        guard HKHealthStore.isHealthDataAvailable() else { auth = .unavailable; return }

        guard HealthKitBridge.hasHealthKitEntitlement else {
            auth = .entitlementMissing
            lastAuthProblem = "This install was signed without Apple Health permission (HealthKit)."
            NSLog("[health] request skipped: no HealthKit entitlement in the signature")
            return
        }
        do {
            try await store.requestAuthorization(toShare: writeTypes, read: readTypes)

            auth = .authorized

            persistAuthorizationTypeSignature()
        } catch {

            auth = .denied
            let ns = error as NSError
            lastAuthProblem = "iOS refused: \(ns.localizedDescription) (\(ns.domain) \(ns.code))"
            NSLog("[health] request failed: %@ %ld %@", ns.domain, ns.code, ns.localizedDescription)
        }
        if auth == .authorized { lastAuthProblem = nil }

        enableLiveDelivery()
    }

    func refreshAuthIfPreviouslyGranted() {
        guard auth == .unknown, HKHealthStore.isHealthDataAvailable() else { return }

        let granted = writeTypes.contains { store.authorizationStatus(for: $0) == .sharingAuthorized }
        if granted {
            auth = .authorized

            enableLiveDelivery()

            let newTypesPending = writeTypes.contains { store.authorizationStatus(for: $0) == .notDetermined }
            let readGrew = UserDefaults.standard.string(forKey: HealthKitBridge.readTypeSignatureKey)
                != self.authorizationTypeSignature
            if (newTypesPending || readGrew), UIApplication.shared.applicationState == .active {
                Task {
                    do {
                        try await store.requestAuthorization(toShare: writeTypes, read: readTypes)

                        self.persistAuthorizationTypeSignature()
                    } catch {  }
                }
            }
        }
    }

    private static let liveQuantityIds: [HKQuantityTypeIdentifier] = [
        .heartRateVariabilitySDNN, .restingHeartRate, .activeEnergyBurned, .heartRate, .vo2Max
    ]

    private var observerQueries: [String: HKObserverQuery] = [:]

    func enableLiveDelivery() {
        guard auth == .authorized, HKHealthStore.isHealthDataAvailable() else { return }

        var types: [HKSampleType] = []
        for id in HealthKitBridge.liveQuantityIds {
            if let t = HKObjectType.quantityType(forIdentifier: id) { types.append(t) }
        }
        if let sleep = HKObjectType.categoryType(forIdentifier: .sleepAnalysis) { types.append(sleep) }

        types.append(HKObjectType.workoutType())

        for type in types {
            let key = type.identifier

            if let existing = observerQueries[key] {
                store.stop(existing)
                observerQueries[key] = nil
            }
            let observer = HKObserverQuery(sampleType: type, predicate: nil) { [weak self] _, completion, _ in

                guard let self else { completion(); return }
                Task { @MainActor in
                    await self.syncFromObserver(type: type)
                    completion()
                }
            }
            store.execute(observer)
            observerQueries[key] = observer

            store.enableBackgroundDelivery(for: type, frequency: .hourly) { _, _ in }
        }
    }

    private func syncFromObserver(type: HKSampleType) async {
        guard auth == .authorized else { return }

        HealthSyncStats.recordWake()
        let (touched, newAnchor) = await fetchTouchedDayWindow(type: type)

        guard let touched else {
            HealthSyncStats.recordEmptyWake()
            if let newAnchor { persistAnchor(newAnchor, for: type) }
            return
        }
        let cal = Calendar.current
        let daysBack = cal.dateComponents([.day], from: cal.startOfDay(for: touched),
                                          to: cal.startOfDay(for: Date())).day ?? 0

        let window = max(1, min(31, daysBack + 1))

        let sinceLastSync = lastSync.map { Date().timeIntervalSince($0) }
        if let age = sinceLastSync, age >= 0, age < Self.observerCoalesceWindow,
           window <= lastSyncDays {
            HealthSyncStats.recordCoalesced()

            return
        }

        if await sync(days: window), let newAnchor {
            persistAnchor(newAnchor, for: type)
        }
    }

    private func fetchTouchedDayWindow(type: HKSampleType) async -> (oldest: Date?, newAnchor: HKQueryAnchor?) {
        let key = HealthKitBridge.anchorDefaultsKey(for: type)
        let priorAnchor: HKQueryAnchor? = {
            guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
            return try? NSKeyedUnarchiver.unarchivedObject(ofClass: HKQueryAnchor.self, from: data)
        }()

        let cal = Calendar.current
        guard let oldestRelevant = cal.date(byAdding: .day, value: -31,
                                            to: cal.startOfDay(for: Date())) else { return (nil, nil) }
        let predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [
            HKQuery.predicateForSamples(withStart: oldestRelevant, end: nil, options: []),
            Self.notNoopAuthored,
        ])
        return await withCheckedContinuation { (cont: CheckedContinuation<(Date?, HKQueryAnchor?), Never>) in
            let q = HKAnchoredObjectQuery(
                type: type, predicate: predicate,
                anchor: priorAnchor, limit: HKObjectQueryNoLimit
            ) { _, samples, _, newAnchor, _ in

                let oldest = (samples ?? [])
                    .filter { !Self.isNoopAuthored($0) }
                    .map { $0.startDate }
                    .min()
                cont.resume(returning: (oldest, newAnchor))
            }
            store.execute(q)
        }
    }

    private func persistAnchor(_ anchor: HKQueryAnchor, for type: HKSampleType) {
        guard let data = try? NSKeyedArchiver.archivedData(withRootObject: anchor, requiringSecureCoding: true) else { return }
        UserDefaults.standard.set(data, forKey: HealthKitBridge.anchorDefaultsKey(for: type))
    }

    private static func anchorDefaultsKey(for type: HKSampleType) -> String {
        "hkAnchor.v1.\(type.identifier)"
    }

    @discardableResult
    func sync(days: Int = 30) async -> Bool {
        guard auth == .authorized else { return false }
        await retireLeftoverHeartRateExperiment()
        guard job == .idle else {

            writeBackPending = true
            return false
        }
        job = .syncing
        return await syncPass(days: days, importingFullHistory: false)
    }

    private func syncPass(days: Int, importingFullHistory: Bool) async -> Bool {

        let passStart = Date()
        defer {
            HealthSyncStats.recordSync(millis: Int(Date().timeIntervalSince(passStart) * 1000))
            finishHealthPass()
        }

        await requestNewAuthorizationTypesIfNeeded()
        guard let store = await repo.storeHandle() else { return false }

        func progress(_ value: Double) {
            guard importingFullHistory else { return }
            job = .importingHistory(progress: min(1, max(0, value)))
        }

        let cal = Calendar.current
        let end = Date()
        guard let start = cal.date(byAdding: .day, value: -days, to: cal.startOfDay(for: end)) else { return false }

        let bodyStart = cal.date(byAdding: .day, value: -HealthKitBridge.bodyCompositionLookbackDays,
                                 to: cal.startOfDay(for: end)) ?? start

        var byDay: [String: DayAgg] = [:]
        func agg(_ day: String) -> DayAgg { byDay[day] ?? DayAgg() }

        var failedReads: [String] = []
        func note(_ outcome: HealthRead, _ label: String) {
            if outcome == .failed { failedReads.append(label) }
        }

        let fitbit = await fitbitSources()
        let fitbitOnly: NSPredicate? = fitbit.isEmpty ? nil : HKQuery.predicateForObjects(from: fitbit)
        let notFitbit: NSPredicate? = fitbitOnly.map { NSCompoundPredicate(notPredicateWithSubpredicate: $0) }

        let restingHeartRateRead = await collect(.restingHeartRate, unit: HKUnit.count().unitDivided(by: .minute()), start: start, end: end, op: .discreteAverage, scope: notFitbit) { day, v in
            var a = agg(day); a.restingHr = v; byDay[day] = a
        }
        note(restingHeartRateRead, "restingHeartRate")
        let heartRateAvgRead = await collect(.heartRate, unit: HKUnit.count().unitDivided(by: .minute()), start: start, end: end, op: .discreteAverage) { day, v in
            var a = agg(day); a.avgHr = v; byDay[day] = a
        }
        note(heartRateAvgRead, "heartRateAvg")
        let heartRateMaxRead = await collect(.heartRate, unit: HKUnit.count().unitDivided(by: .minute()), start: start, end: end, op: .discreteMax) { day, v in
            var a = agg(day); a.maxHr = v; byDay[day] = a
        }
        note(heartRateMaxRead, "heartRateMax")
        let heartRateVariabilitySDNNRead = await collect(.heartRateVariabilitySDNN, unit: .secondUnit(with: .milli), start: start, end: end, op: .discreteAverage) { day, v in
            var a = agg(day); a.hrv = v; byDay[day] = a
        }
        note(heartRateVariabilitySDNNRead, "heartRateVariabilitySDNN")
        let oxygenSaturationRead = await collect(.oxygenSaturation, unit: .percent(), start: start, end: end, op: .discreteAverage, scope: notFitbit) { day, v in
            var a = agg(day); a.spo2 = v * 100; byDay[day] = a
        }
        note(oxygenSaturationRead, "oxygenSaturation")
        let respiratoryRateRead = await collect(.respiratoryRate, unit: HKUnit.count().unitDivided(by: .minute()), start: start, end: end, op: .discreteAverage, scope: notFitbit) { day, v in
            var a = agg(day); a.respRate = v; byDay[day] = a
        }
        note(respiratoryRateRead, "respiratoryRate")
        let stepsReadOk = await collect(.stepCount, unit: .count(), start: start, end: end, op: .cumulativeSum, scope: notFitbit) { day, v in
            var a = agg(day); a.steps = v; byDay[day] = a
        }

        note(stepsReadOk, "stepCount")

        guard stepsReadOk != .failed else {
            lastSyncDays = 0
            lastError = String(localized: "Apple Health sync failed: \(String(localized: "Steps"))")
            writeDespiteFailedRead()
            return false
        }
        let activeEnergyBurnedRead = await collect(.activeEnergyBurned, unit: .kilocalorie(), start: start, end: end, op: .cumulativeSum, scope: notFitbit) { day, v in
            var a = agg(day); a.activeKcal = v; byDay[day] = a
        }
        note(activeEnergyBurnedRead, "activeEnergyBurned")
        let basalEnergyBurnedRead = await collect(.basalEnergyBurned, unit: .kilocalorie(), start: start, end: end, op: .cumulativeSum) { day, v in
            var a = agg(day); a.basalKcal = v; byDay[day] = a
        }
        note(basalEnergyBurnedRead, "basalEnergyBurned")
        let vo2MaxRead = await collect(.vo2Max, unit: HKUnit(from: "ml/kg*min"), start: start, end: end, op: .discreteAverage) { day, v in
            var a = agg(day); a.vo2max = v; byDay[day] = a
        }
        note(vo2MaxRead, "vo2Max")
        progress(0.40)
        guard !Task.isCancelled else { return false }

        let bodyMassRead = await collect(.bodyMass, unit: .gramUnit(with: .kilo), start: bodyStart, end: end, op: .discreteMostRecent) { day, v in
            var a = agg(day); a.weightKg = v; byDay[day] = a
        }
        note(bodyMassRead, "bodyMass")
        let bodyFatPercentageRead = await collect(.bodyFatPercentage, unit: .percent(), start: bodyStart, end: end, op: .discreteAverage) { day, v in
            var a = agg(day); a.bodyFatPct = v * 100; byDay[day] = a
        }
        note(bodyFatPercentageRead, "bodyFatPercentage")
        let leanBodyMassRead = await collect(.leanBodyMass, unit: .gramUnit(with: .kilo), start: bodyStart, end: end, op: .discreteMostRecent) { day, v in
            var a = agg(day); a.leanMassKg = v; byDay[day] = a
        }
        note(leanBodyMassRead, "leanBodyMass")
        let bodyMassIndexRead = await collect(.bodyMassIndex, unit: .count(), start: bodyStart, end: end, op: .discreteMostRecent) { day, v in
            var a = agg(day); a.bmi = v; byDay[day] = a
        }
        note(bodyMassIndexRead, "bodyMassIndex")
        progress(0.60)
        guard !Task.isCancelled else { return false }

        let waterReadOk = await collect(.dietaryWater, unit: .literUnit(with: .milli),
                                        start: start, end: end, op: .cumulativeSum) { day, v in
            var a = agg(day); a.waterMl = v; byDay[day] = a
        }

        await collectSleep(start: start, end: end, scope: notFitbit) { day, asleepMin, deepMin, remMin, coreMin in
            var a = agg(day)
            a.asleepMin = asleepMin; a.deepMin = deepMin; a.remMin = remMin; a.coreMin = coreMin
            byDay[day] = a
        }

        var fitbitByDay: [String: DayAgg] = [:]
        var fitbitMainNights: [String: WearableSleepSession] = [:]
        var fitbitNights: [WearableSleepSession] = []
        var fitbitHeartRate: [HRSample] = []

        let fitbitThroughHealth = !GoogleHealthLink.carriesFitbit
        if let fitbitOnly, fitbitThroughHealth {

            let hrFrom = UserDefaults.standard.bool(forKey: Self.fitbitHeartRateBackfilledKey)
                ? max(start, end.addingTimeInterval(-2 * 86_400)) : start
            if let samples = await heartRateSamples(start: hrFrom, end: end, scope: fitbitOnly) {
                fitbitHeartRate = samples
            } else {
                failedReads.append("fitbitHeartRate")
            }
            func fit(_ day: String) -> DayAgg { fitbitByDay[day] ?? DayAgg() }
            let bpm = HKUnit.count().unitDivided(by: .minute())
            note(await collect(.restingHeartRate, unit: bpm, start: start, end: end, op: .discreteAverage,
                               scope: fitbitOnly) { day, v in var a = fit(day); a.restingHr = v; fitbitByDay[day] = a },
                 "fitbitRestingHeartRate")
            note(await collect(.oxygenSaturation, unit: .percent(), start: start, end: end, op: .discreteAverage,
                               scope: fitbitOnly) { day, v in var a = fit(day); a.spo2 = v * 100; fitbitByDay[day] = a },
                 "fitbitOxygenSaturation")
            note(await collect(.respiratoryRate, unit: bpm, start: start, end: end, op: .discreteAverage,
                               scope: fitbitOnly) { day, v in var a = fit(day); a.respRate = v; fitbitByDay[day] = a },
                 "fitbitRespiratoryRate")
            note(await collect(.stepCount, unit: .count(), start: start, end: end, op: .cumulativeSum,
                               scope: fitbitOnly) { day, v in var a = fit(day); a.steps = v; fitbitByDay[day] = a },
                 "fitbitStepCount")
            note(await collect(.activeEnergyBurned, unit: .kilocalorie(), start: start, end: end, op: .cumulativeSum,
                               scope: fitbitOnly) { day, v in var a = fit(day); a.activeKcal = v; fitbitByDay[day] = a },
                 "fitbitActiveEnergyBurned")
            let readFrom = cal.date(byAdding: .day, value: -1, to: start) ?? start
            if let samples = await sleepSamples(start: readFrom, end: end, scope: fitbitOnly) {
                let nights = HealthSleepNights.sessions(samples.map {
                    HealthSleepNights.Sample(start: $0.startDate, end: $0.endDate, value: $0.value)
                })
                let firstDay = HealthKitBridge.dayString(start)
                fitbitMainNights = HealthSleepNights.mainNights(nights).filter { $0.key >= firstDay }
                fitbitNights = nights.filter { $0.start >= start }
                if let model = samples.lazy.compactMap({ $0.device?.model }).first(where: { !$0.isEmpty }) {
                    UserDefaults.standard.set(model, forKey: Repository.fitbitModelKey)
                }
            } else {
                failedReads.append("fitbitSleep")
            }
        }
        progress(0.75)
        guard !Task.isCancelled else { return false }

        guard failedReads.isEmpty else {
            lastSyncDays = 0
            lastError = String(localized: "Apple Health sync failed: \(failedReads.joined(separator: ", "))")
            writeDespiteFailedRead()
            return false
        }

        let appleRows = byDay.map { (day, a) in
            AppleDaily(day: day, steps: a.steps.map { Int($0) },
                       activeKcal: a.activeKcal, basalKcal: a.basalKcal, vo2max: a.vo2max,
                       avgHr: a.avgHr.map { Int($0.rounded()) }, maxHr: a.maxHr.map { Int($0.rounded()) },
                       walkingHr: nil, weightKg: a.weightKg)
        }
        let dmRows = byDay.map { (day, a) in
            DailyMetric(day: day, totalSleepMin: a.asleepMin, efficiency: nil,
                        deepMin: a.deepMin, remMin: a.remMin, lightMin: a.coreMin, disturbances: nil,
                        restingHr: a.restingHr.map { Int($0.rounded()) }, avgHrv: a.hrv,
                        recovery: nil, strain: nil, exerciseCount: nil,
                        spo2Pct: a.spo2, skinTempDevC: nil, respRateBpm: a.respRate,
                        avgSdnn: a.hrv)
        }

        let aggregates = byDay.map { (day, a) in
            AppleDailyAggregate(
                day: day,
                restingHr: a.restingHr,
                hrvSDNN: a.hrv,
                spo2Pct: a.spo2,
                respRate: a.respRate,
                avgHr: a.avgHr,
                maxHr: a.maxHr,
                steps: a.steps,
                activeKcal: a.activeKcal,
                basalKcal: a.basalKcal,
                vo2max: a.vo2max,
                weightKg: a.weightKg,
                bodyFatPct: a.bodyFatPct,
                leanMassKg: a.leanMassKg,
                bmi: a.bmi,
                asleepMin: a.asleepMin,
                deepMin: a.deepMin,
                remMin: a.remMin,
                coreMin: a.coreMin
            )
        }
        let points = AppleHealthAggregator.metricPoints(aggregates)
            .map { MetricPoint(day: $0.day, key: $0.key, value: $0.value) }

        let workoutRows = await collectWorkouts(start: start, end: end)
        progress(0.85)
        guard !Task.isCancelled else { return false }

        do {
            try await store.upsertAppleDaily(appleRows, deviceId: appleDeviceId)
            try await store.upsertDailyMetrics(dmRows, deviceId: appleDeviceId)
            try await store.upsertMetricSeries(points, deviceId: appleDeviceId)
            if !workoutRows.isEmpty { try await store.upsertWorkouts(workoutRows, deviceId: appleDeviceId) }
            if fitbitOnly != nil {
                if fitbitThroughHealth {
                    try await FitbitStore.store(
                        days: fitbitByDay.mapValues { FitbitStore.Day(restingHr: $0.restingHr, spo2: $0.spo2,
                                                                      respRate: $0.respRate, steps: $0.steps,
                                                                      activeKcal: $0.activeKcal) },
                        mainNights: fitbitMainNights, nights: fitbitNights, start: start, end: end, store: store)
                    if !fitbitHeartRate.isEmpty {
                        _ = try await store.insert(Streams(hr: fitbitHeartRate), deviceId: Repository.fitbitHealthSource)
                        UserDefaults.standard.set(true, forKey: Self.fitbitHeartRateBackfilledKey)
                    }
                }

                if !importingFullHistory {
                    try await dropStaleApplePoints(points, from: start, to: end, store: store)
                }
            }

            if waterReadOk == .read, UserDefaults.standard.bool(forKey: HydrationStore.enabledKey) {
                var waterByDay: [String: Double] = [:]
                var cursor = cal.startOfDay(for: start)
                while cursor <= end {
                    waterByDay[HealthKitBridge.dayString(cursor)] = 0
                    guard let next = cal.date(byAdding: .day, value: 1, to: cursor) else { break }
                    cursor = next
                }
                for (day, a) in byDay { if let ml = a.waterMl { waterByDay[day] = ml } }
                await repo.setImportedHydration(waterByDay)
            }

            if let caffeineStart = cal.date(byAdding: .hour,
                                            value: -Int(CaffeineLogStore.retentionHours), to: end) {

                if let imported = await collectCaffeine(start: caffeineStart, end: end) {
                    LogBook.$source.withValue(.health) { CaffeineLogStore.shared.replaceImported(imported) }
                }
            }

            await OtherAppFood.refresh(repo: repo)

            let hourlyStepsBackfilled = UserDefaults.standard.bool(forKey: Self.hourlyStepsBackfilledKey)
            let hourlyStepsStart: Date = hourlyStepsBackfilled ? start
                : (cal.date(byAdding: .day, value: -90, to: cal.startOfDay(for: end)) ?? start)
            let hourlySteps = try await collectHourlySteps(start: hourlyStepsStart, end: end)

            if !hourlySteps.isEmpty {
                try await store.upsertAppleStepHours(hourlySteps, deviceId: appleDeviceId)
                if !hourlyStepsBackfilled {
                    UserDefaults.standard.set(true, forKey: Self.hourlyStepsBackfilledKey)
                }
            }
            try await writeBack(whoopStore: store)
            await rescoreImportedWorkoutsIfNeeded(store: store)

            if GoogleHealthLink.isConfigured { await GoogleHealthLink.shared.sync(repo: repo) }
            lastSync = Date()

            lastSyncDays = days
            if importingFullHistory, !Task.isCancelled {
                lastFullHistoryImport = lastSync
                UserDefaults.standard.set(lastSync, forKey: Self.lastFullHistoryImportKey)
            }
            lastError = nil

            latestImportedWeightKg = appleRows
                .filter { ($0.weightKg ?? 0) > 10 }
                .max { $0.day < $1.day }?
                .weightKg
            progress(1)
            return true
        } catch {

            lastSyncDays = 0
            lastError = String(localized: "Apple Health sync failed: \(error.localizedDescription)")
            return false
        }
    }

    func startFullHistoryImport() {
        guard auth == .authorized, job == .idle else { return }

        job = .importingHistory(progress: 0)
        fullHistoryTask = Task { [weak self] in
            guard let self else { return }
            _ = await self.syncPass(days: Self.bodyCompositionLookbackDays, importingFullHistory: true)
            self.fullHistoryTask = nil
        }
    }

    func cancelFullHistoryImport() {
        fullHistoryTask?.cancel()
        fullHistoryTask = nil
    }

    @discardableResult
    func writeBackAfterNewData() async -> Bool {

        refreshAuthIfPreviouslyGranted()

        guard auth == .authorized else { return true }

        guard UIApplication.shared.isProtectedDataAvailable else {
            writeBackOwedUntilUnlock = true
            observeUnlockOnce()
            return true
        }
        guard job == .idle else {
            writeBackPending = true
            return true
        }
        job = .writingBack
        let afterFailedRead = writeBackFollowsFailedRead
        writeBackFollowsFailedRead = false
        defer { finishHealthPass() }
        guard let store = await repo.storeHandle() else { return false }
        do {
            try await writeBack(whoopStore: store)
            if !afterFailedRead { lastError = nil }
            return true
        } catch {
            lastError = String(localized: "Apple Health sync failed: \(error.localizedDescription)")
            return false
        }
    }

    private var writeBackOwedUntilUnlock = false
    private var unlockObserver: NSObjectProtocol?

    private func observeUnlockOnce() {
        guard unlockObserver == nil else { return }
        unlockObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.protectedDataDidBecomeAvailableNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                if let observer = self.unlockObserver { NotificationCenter.default.removeObserver(observer) }
                self.unlockObserver = nil
                guard self.writeBackOwedUntilUnlock else { return }
                self.writeBackOwedUntilUnlock = false
                Task { await self.writeBackAfterNewData() }
            }
        }
    }

    private func writeDespiteFailedRead() {
        writeBackPending = true
        writeBackFollowsFailedRead = true
    }

    private func finishHealthPass() {
        job = .idle
        guard writeBackPending else { return }
        writeBackPending = false
        Task { await writeBackAfterNewData() }
    }

    private func writeBack(whoopStore: WhoopStore, days: Int = 14) async throws {
        guard auth == .authorized else { return }
        strapDevice = Self.healthDevice(
            (try? DeviceRegistryStore(dbQueue: whoopStore.registryWriter).all())?.first { $0.id == noopDeviceId })
        let now = Date()

        let full = HealthWriteLedger.fullPassDue(now: now)
        guard let fromDate = Calendar.current.date(byAdding: .day, value: -days, to: now) else { return }
        let fromTs = Int(fromDate.timeIntervalSince1970)
        let nowTs = Int(now.timeIntervalSince1970)

        let sleepFrom = max(0, fromTs - HealthWriteback.sleepReadLeadSeconds)
        let computedSleeps = (try? await whoopStore.sleepSessions(deviceId: computedDeviceId, from: sleepFrom, to: nowTs, limit: 200)) ?? []
        let importedSleeps = (try? await whoopStore.sleepSessions(deviceId: noopDeviceId, from: sleepFrom, to: nowTs, limit: 200)) ?? []
        var sleepsByStart: [Int: CachedSleepSession] = [:]
        for s in computedSleeps { sleepsByStart[s.startTs] = s }
        for s in importedSleeps { sleepsByStart[s.startTs] = s }

        let newestHeartRateTs = (try? await whoopStore.hrFingerprint(deviceId: noopDeviceId, from: nowTs - 2 * 86_400,
                                                                     to: nowTs).maxTs) ?? 0
        let openStarts = Set(computedSleeps.filter {
            HealthWriteback.nightIsStillOpen(endTs: $0.endTs, newestHeartRateTs: newestHeartRateTs, now: nowTs)
        }.map(\.startTs))
        let sessions = sleepsByStart.keys.sorted().filter { !openStarts.contains($0) }.map { sleepsByStart[$0]! }
        let openDays = Set(computedSleeps.filter { openStarts.contains($0.startTs) }
            .map { HealthKitBridge.dayString(Date(timeIntervalSince1970: TimeInterval($0.endTs))) })

        var firstError: Error?
        var reportEntries: [HealthWritebackReport.Entry] = []
        func attempt(_ id: String, types: [HKObjectType], _ op: () async throws -> Int) async {
            let authorized = types.filter { store.authorizationStatus(for: $0) == .sharingAuthorized }.count
            do {
                let count = try await op()
                reportEntries.append(.init(id: id, count: count,
                                           authorizedTypes: authorized, totalTypes: types.count,
                                           detail: count == 0
                                            ? String(localized: "No data")
                                            : String(localized: "Saved")))
            } catch {
                reportEntries.append(.init(id: id, count: 0,
                                           authorizedTypes: authorized, totalTypes: types.count,
                                           detail: error.localizedDescription))
                if firstError == nil { firstError = error }
            }
        }
        let vitalTypes: [HKObjectType] = [
            HKQuantityType.quantityType(forIdentifier: .restingHeartRate),
            HKQuantityType.quantityType(forIdentifier: .heartRateVariabilitySDNN),
            HKQuantityType.quantityType(forIdentifier: .oxygenSaturation),
            HKQuantityType.quantityType(forIdentifier: .respiratoryRate),
        ].compactMap { $0 }

        do {
            try await migrateStrandedHealthRecords(fromTs: fromTs, nowTs: nowTs)
        } catch {
            if firstError == nil { firstError = error }
        }
        await attempt("Vitals", types: vitalTypes) {
            try await writeVitals(whoopStore: whoopStore, days: days, sessions: sessions, holdingDays: openDays, full: full)
        }
        await attempt("Sleep", types: [HKObjectType.categoryType(forIdentifier: .sleepAnalysis)].compactMap { $0 }) {
            let count = try await writeSleep(sessions: sessions, fromTs: fromTs, toTs: nowTs, full: full)
            try await retireUntimedSleepOnce(whoopStore: whoopStore, before: sleepFrom)
            return count
        }
        await attempt("Heart rate", types: [HKQuantityType.quantityType(forIdentifier: .heartRate)].compactMap { $0 }) {
            let current = try await writeHeartRate(whoopStore: whoopStore, fromTs: fromTs, nowTs: nowTs, full: full)
            let migrated = try await continueHeartRateEncodingMigration(whoopStore: whoopStore)
            return current + migrated
        }
        await attempt("Workouts", types: [.workoutType()]) {
            let workouts = try await writeWorkouts(whoopStore: whoopStore, fromTs: fromTs, toTs: nowTs, full: full)
            return workouts + (try await writeTallyWorkouts(whoopStore: whoopStore, fromTs: fromTs, toTs: nowTs))
        }
        lastWritebackReport = .init(completedAt: Date(), entries: reportEntries)
        if let firstError { throw firstError }
        if full { HealthWriteLedger.fullPassDone(now: now) }
    }

    static func mergeVitalRows(computed: [DailyMetric], imported: [DailyMetric]) -> [DailyMetric] {
        var byDay: [String: DailyMetric] = [:]
        for row in computed { byDay[row.day] = row }
        for row in imported {
            byDay[row.day] = byDay[row.day].map { row.fillingNilFields(from: $0) } ?? row
        }
        return byDay.keys.sorted().map { byDay[$0]! }
    }

    private static let strandedRecordsSweptKey = "hkStrandedRecordsSweptTypes.v1"

    private static let sleepSweepTypeId = "sleepAnalysis"
    private static let workoutSweepTypeId = "workout"

    private func migrateStrandedHealthRecords(fromTs: Int, nowTs: Int) async throws {
        let defaults = UserDefaults.standard
        let swept: Set<String> = Set(defaults.stringArray(forKey: Self.strandedRecordsSweptKey) ?? [])
        let bySource = HKQuery.predicateForObjects(from: HKSource.default())
        let byDate = HKQuery.predicateForSamples(
            withStart: Date(timeIntervalSince1970: TimeInterval(fromTs)),
            end: Date(timeIntervalSince1970: TimeInterval(nowTs) + 60),
            options: [])
        let pred = NSCompoundPredicate(andPredicateWithSubpredicates: [bySource, byDate])
        var succeededThisRun: Set<String> = []

        for id in Self.quantityWriteIds {
            let typeId = id.rawValue
            guard !swept.contains(typeId),
                  let type = HKQuantityType.quantityType(forIdentifier: id),
                  store.authorizationStatus(for: type) == .sharingAuthorized else { continue }

            if (try? await store.deleteObjects(of: type, predicate: pred)) != nil {
                succeededThisRun.insert(typeId)
            }
        }

        if !swept.contains(Self.sleepSweepTypeId),
           let sleep = HKObjectType.categoryType(forIdentifier: .sleepAnalysis),
           store.authorizationStatus(for: sleep) == .sharingAuthorized {
            if (try? await store.deleteObjects(of: sleep, predicate: pred)) != nil {
                succeededThisRun.insert(Self.sleepSweepTypeId)
            }
        }

        if !swept.contains(Self.workoutSweepTypeId),
           store.authorizationStatus(for: .workoutType()) == .sharingAuthorized {
            if (try? await store.deleteObjects(of: .workoutType(), predicate: pred)) != nil {
                succeededThisRun.insert(Self.workoutSweepTypeId)
            }
        }

        if !succeededThisRun.isEmpty {
            let updated = HealthWriteback.strandedSweepResult(swept: swept, succeededThisRun: succeededThisRun)
            defaults.set(Array(updated), forKey: Self.strandedRecordsSweptKey)
        }
    }

    private func writeVitals(whoopStore: WhoopStore, days: Int, sessions: [CachedSleepSession],
                             holdingDays: Set<String> = [], full: Bool = true) async throws -> Int {
        let cal = Calendar.current
        let to = HealthKitBridge.dayString(Date())
        guard let fromDate = cal.date(byAdding: .day, value: -days, to: Date()) else { return 0 }
        let from = HealthKitBridge.dayString(fromDate)

        let instantByDay = HealthWriteback.vitalsInstantByDay(Self.sleepPlan(sessions: sessions)) {
            HealthKitBridge.dayString(Date(timeIntervalSince1970: TimeInterval($0)))
        }

        let computed = (try? await whoopStore.dailyMetrics(deviceId: computedDeviceId, from: from, to: to)) ?? []
        let imported = (try? await whoopStore.dailyMetrics(deviceId: noopDeviceId, from: from, to: to)) ?? []

        let rows = HealthKitBridge.mergeVitalRows(computed: computed, imported: imported)
            .filter { !holdingDays.contains($0.day) }

        var spo2CandidateByDay: [String: Int] = [:]
        if PuffinExperiment.spo2CandidateHealthWriteEnabled {
            let points = (try? await whoopStore.metricSeries(
                deviceId: noopDeviceId + "-noop", key: "spo2_candidate",
                from: "0000-01-01", to: "9999-12-31")) ?? []
            for point in points { spo2CandidateByDay[point.day] = Int(point.value.rounded()) }
        }

        struct Candidate { let type: HKQuantityType; let key: String; let sample: HKQuantitySample }
        var candidates: [Candidate] = []
        func add(_ id: HKQuantityTypeIdentifier, _ unit: HKUnit, _ value: Double, _ day: String,
                 _ at: Date, algorithmVersion: Int? = nil) {
            guard let type = HKQuantityType.quantityType(forIdentifier: id),
                  store.authorizationStatus(for: type) == .sharingAuthorized else { return }

            let key = HealthWriteback.appleHealthVitalKey(metricId: id.rawValue, day: day)
            var metadata: [String: Any] = [
                HKMetadataKeyExternalUUID: key,
                Self.originMetadataKey: Self.originMetadataValue,
            ]
            if let algorithmVersion {
                metadata[HKMetadataKeyAlgorithmVersion] = NSNumber(value: algorithmVersion)
            }
            let sample = HKQuantitySample(
                type: type,
                quantity: .init(unit: unit, doubleValue: value),
                start: at, end: at,
                device: strapDevice,
                metadata: metadata
            )
            candidates.append(Candidate(type: type, key: key, sample: sample))
        }

        var retracted: [HKQuantityType: [String]] = [:]
        func retract(_ id: HKQuantityTypeIdentifier, _ day: String) {
            guard let type = HKQuantityType.quantityType(forIdentifier: id),
                  store.authorizationStatus(for: type) == .sharingAuthorized else { return }
            retracted[type, default: []].append(HealthWriteback.appleHealthVitalKey(metricId: id.rawValue, day: day))
        }

        for row in rows {
            guard let date = HealthKitBridge.date(from: row.day) else { continue }
            let noon = cal.date(bySettingHour: 12, minute: 0, second: 0, of: date) ?? date
            let at = instantByDay[row.day].map { Date(timeIntervalSince1970: TimeInterval($0)) } ?? noon
            if let rhr = row.restingHr {
                add(.restingHeartRate, HKUnit.count().unitDivided(by: .minute()), Double(rhr), row.day, at)
            }

            if let sdnn = row.avgSdnn {
                add(.heartRateVariabilitySDNN, .secondUnit(with: .milli), sdnn, row.day, at,
                    algorithmVersion: 1)
            } else {
                retract(.heartRateVariabilitySDNN, row.day)
            }
            if let spo2 = row.spo2Pct {
                add(.oxygenSaturation, .percent(), spo2 / 100, row.day, at)
            } else if PuffinExperiment.spo2CandidateHealthWriteEnabled,
                      let candidate = spo2CandidateByDay[row.day] {

                add(.oxygenSaturation, .percent(), Double(candidate) / 100, row.day, at)
            }
            if let rr = row.respRateBpm {
                add(.respiratoryRate, HKUnit.count().unitDivided(by: .minute()), rr, row.day, at)
            }
        }

        let ledger = HealthWriteLedger(kind: "vitals")
        let window = Set(candidates.map(\.key))
        func fingerprint(_ c: Candidate) -> String {
            "\(c.sample.quantity)|\(Int(c.sample.startDate.timeIntervalSince1970))"
        }
        if !full {
            candidates = candidates.filter { ledger.changed($0.key, fingerprint($0)) }
            retracted = retracted.mapValues { $0.filter(ledger.wrote) }.filter { !$0.value.isEmpty }
        }
        guard !candidates.isEmpty || !retracted.isEmpty else { return 0 }

        let bySource = HKQuery.predicateForObjects(from: HKSource.default())
        var keysByType = Dictionary(grouping: candidates, by: { $0.type }).mapValues { $0.map { $0.key } }
        for (type, keys) in retracted { keysByType[type, default: []] += keys }
        for (type, allKeys) in keysByType {
            let keys = Array(Set(allKeys))
            let byKey = HKQuery.predicateForObjects(withMetadataKey: HKMetadataKeyExternalUUID,
                                                    allowedValues: keys)
            let pred = NSCompoundPredicate(andPredicateWithSubpredicates: [bySource, byKey])
            _ = try? await self.store.deleteObjects(of: type, predicate: pred)
        }
        guard !candidates.isEmpty else {
            ledger.record([:], keeping: window)
            return 0
        }
        try await self.store.save(candidates.map { $0.sample })
        ledger.record(Dictionary(candidates.map { ($0.key, fingerprint($0)) }, uniquingKeysWith: { _, b in b }),
                      keeping: window)
        return candidates.count
    }

    func writeWeighIns(_ samples: [NoopProfileWeight.HealthSample], since: Date) async throws {
        for kind in NoopProfileWeight.HealthSample.Kind.allCases {
            try await writeBody(kind, samples.filter { $0.kind == kind }, since: since)
        }
    }

    private func writeBody(_ kind: NoopProfileWeight.HealthSample.Kind, _ samples: [NoopProfileWeight.HealthSample],
                           since: Date) async throws {
        let id: HKQuantityTypeIdentifier = switch kind {
        case .weight: .bodyMass
        case .bodyFat: .bodyFatPercentage
        case .leanMass: .leanBodyMass
        case .bmi: .bodyMassIndex
        }
        guard let type = HKQuantityType.quantityType(forIdentifier: id),
              store.authorizationStatus(for: type) == .sharingAuthorized else { return }

        let (unit, scale): (HKUnit, Double) = switch kind {
        case .weight, .leanMass: (.gramUnit(with: .kilo), 1)
        case .bodyFat: (.percent(), 0.01)
        case .bmi: (.count(), 1)
        }
        let key = { (sample: NoopProfileWeight.HealthSample) in "noop:\(self.noopDeviceId):\(kind.rawValue):\(sample.rowId)" }
        let wanted = Dictionary(samples.map { (key($0), $0) }, uniquingKeysWith: { a, _ in a })
        let rowDays = Set(samples.map { Self.dayString(Date(timeIntervalSince1970: TimeInterval($0.ts))) })

        let own = NSCompoundPredicate(andPredicateWithSubpredicates: [
            HKQuery.predicateForObjects(from: HKSource.default()),
            HKQuery.predicateForSamples(withStart: since, end: nil, options: [])
        ])
        let existing: [HKQuantitySample] = await withCheckedContinuation { cont in
            store.execute(HKSampleQuery(sampleType: type, predicate: own, limit: HKObjectQueryNoLimit,
                                        sortDescriptors: nil) { _, samples, _ in
                cont.resume(returning: (samples as? [HKQuantitySample]) ?? [])
            })
        }
        var kept = Set<String>()
        var stale: [HKQuantitySample] = []
        for s in existing {
            let k = s.metadata?[HKMetadataKeyExternalUUID] as? String ?? ""
            if let w = wanted[k], Int(s.startDate.timeIntervalSince1970) == w.ts,
               abs(s.quantity.doubleValue(for: unit) - w.value * scale) < 0.0005 * scale,
               (s.metadata?[HKMetadataKeyWasUserEntered] as? Bool ?? false) == w.userEntered,
               s.device?.model == w.scale?.model {
                kept.insert(k)
            } else if kind != .weight || k.hasPrefix("noop:\(noopDeviceId):bodyMass:")
                        || rowDays.contains(Self.dayString(s.startDate)) {
                stale.append(s)
            }
        }
        if !stale.isEmpty { try await store.delete(stale) }
        let new = wanted.filter { !kept.contains($0.key) }.map { k, w in
            let at = Date(timeIntervalSince1970: TimeInterval(w.ts))
            var metadata: [String: Any] = [HKMetadataKeyExternalUUID: k, Self.originMetadataKey: Self.originMetadataValue]
            if w.userEntered { metadata[HKMetadataKeyWasUserEntered] = true }
            let device = w.scale.map {
                HKDevice(name: "\($0.manufacturer) \($0.model)", manufacturer: $0.manufacturer, model: $0.model,
                         hardwareVersion: nil, firmwareVersion: nil, softwareVersion: nil, localIdentifier: nil,
                         udiDeviceIdentifier: nil)
            }
            return HKQuantitySample(type: type, quantity: .init(unit: unit, doubleValue: w.value * scale), start: at, end: at,
                                    device: device, metadata: metadata)
        }
        if !new.isEmpty { try await store.save(new) }
    }

    nonisolated static func healthDevice(_ device: PairedDevice?) -> HKDevice? {
        guard let device, !device.brand.isEmpty else { return nil }
        let model = device.model.isEmpty ? device.brand : device.model
        let name = model.localizedCaseInsensitiveContains(device.brand) ? model : "\(device.brand) \(model)"
        return HKDevice(name: name, manufacturer: device.brand, model: model, hardwareVersion: nil,
                        firmwareVersion: nil, softwareVersion: nil, localIdentifier: nil, udiDeviceIdentifier: nil)
    }

    private static func sleepPlan(sessions: [CachedSleepSession]) -> [HealthWriteback.MergedSleepEntry] {
        let blocks = sessions.map { SleepStageTotals.NightBlock(start: $0.effectiveStartTs, end: $0.endTs) }
        let groups = SleepStageTotals.bridgedNightGroups(blocks, offsetSec: TimeZone.current.secondsFromGMT())
            .map { g in
                g.indices.map { i -> HealthWriteback.SleepFragment in
                    let s = sessions[i]
                    return .init(startTs: s.startTs, effectiveStartTs: s.effectiveStartTs,
                                 endTs: s.endTs, stagesJSON: s.stagesJSON)
                }
            }
        return HealthWriteback.mergedSleepPlan(groups: groups)
    }

    private func writeSleep(sessions: [CachedSleepSession], fromTs: Int, toTs: Int, full: Bool = true) async throws -> Int {
        guard let type = HKObjectType.categoryType(forIdentifier: .sleepAnalysis),
              store.authorizationStatus(for: type) == .sharingAuthorized else { return 0 }
        var samples: [HKCategorySample] = []
        var keys: [String] = []

        let ledger = HealthWriteLedger(kind: "sleep")
        var window = Set<String>()
        var written: [String: String] = [:]

        let owned = HealthWriteback.sleepEntriesOwned(Self.sleepPlan(sessions: sessions), fromTs: fromTs, toTs: toTs)

        var retire: [String] = []
        for entry in owned.write {
            let key = HealthWriteback.appleHealthSleepKey(startTs: entry.keyStartTs)
            let fingerprint = entry.timed ? "\(entry.spanStart)-\(entry.spanEnd)|"
                + entry.intervals.map { "\($0.start)-\($0.end)-\($0.kind)" }.joined(separator: ",") : "untimed"
            window.insert(key)
            guard full || ledger.changed(key, fingerprint) else { continue }
            written[key] = fingerprint
            guard entry.timed else {
                retire.append(contentsOf: entry.allKeyStartTs.map { HealthWriteback.appleHealthSleepKey(startTs: $0) })
                continue
            }
            let meta: [String: Any] = [
                HKMetadataKeyExternalUUID: key,
                Self.originMetadataKey: Self.originMetadataValue,
            ]
            keys.append(contentsOf: entry.allKeyStartTs.map { HealthWriteback.appleHealthSleepKey(startTs: $0) })
            samples.append(HKCategorySample(type: type, value: HKCategoryValueSleepAnalysis.inBed.rawValue,
                                            start: Date(timeIntervalSince1970: TimeInterval(entry.spanStart)),
                                            end: Date(timeIntervalSince1970: TimeInterval(entry.spanEnd)),
                                            device: strapDevice, metadata: meta))
            for seg in entry.intervals {
                let value: HKCategoryValueSleepAnalysis
                switch seg.kind {
                case .awake:       value = .awake
                case .light:       value = .asleepCore
                case .deep:        value = .asleepDeep
                case .rem:         value = .asleepREM
                case .unspecified: value = .asleepUnspecified
                }
                samples.append(HKCategorySample(
                    type: type, value: value.rawValue,
                    start: Date(timeIntervalSince1970: TimeInterval(seg.start)),
                    end: Date(timeIntervalSince1970: TimeInterval(seg.end)),
                    device: strapDevice, metadata: meta))
            }
        }
        if !retire.isEmpty { try await deleteOwnSleep(keys: retire, type: type) }
        guard !samples.isEmpty else {
            ledger.record(written, keeping: window)
            return 0
        }
        try await deleteOwnSleep(keys: keys, type: type)
        try await store.save(samples)
        ledger.record(written, keeping: window)
        return samples.count
    }

    private func deleteOwnSleep(keys: [String], type: HKCategoryType) async throws {
        let pred = NSCompoundPredicate(andPredicateWithSubpredicates: [
            HKQuery.predicateForObjects(from: HKSource.default()),
            HKQuery.predicateForObjects(withMetadataKey: HKMetadataKeyExternalUUID, allowedValues: keys),
        ])
        _ = try? await store.deleteObjects(of: type, predicate: pred)
    }

    private static let untimedSleepRetiredKey = "hkSleepUntimedRetired.v1"

    private func retireUntimedSleepOnce(whoopStore: WhoopStore, before sleepFrom: Int) async throws {
        guard !UserDefaults.standard.bool(forKey: Self.untimedSleepRetiredKey),
              let type = HKObjectType.categoryType(forIdentifier: .sleepAnalysis),
              store.authorizationStatus(for: type) == .sharingAuthorized, sleepFrom > 0 else { return }
        let computed = (try? await whoopStore.sleepSessions(deviceId: computedDeviceId, from: 0, to: sleepFrom, limit: 20_000)) ?? []
        let imported = (try? await whoopStore.sleepSessions(deviceId: noopDeviceId, from: 0, to: sleepFrom, limit: 20_000)) ?? []
        var byStart: [Int: CachedSleepSession] = [:]
        for s in computed { byStart[s.startTs] = s }
        for s in imported { byStart[s.startTs] = s }
        let plan = Self.sleepPlan(sessions: byStart.keys.sorted().map { byStart[$0]! })
        let keys = plan.filter { !$0.timed }.flatMap { $0.allKeyStartTs.map { HealthWriteback.appleHealthSleepKey(startTs: $0) } }

        for start in stride(from: 0, to: keys.count, by: 200) {
            try await deleteOwnSleep(keys: Array(keys[start..<min(start + 200, keys.count)]), type: type)
        }
        UserDefaults.standard.set(true, forKey: Self.untimedSleepRetiredKey)
    }

    private var hrWriteCursorKey: String { "hkHRWriteCursor.v1.\(noopDeviceId)" }

    private func writeHeartRate(whoopStore: WhoopStore, fromTs: Int,
                                nowTs: Int, forceFromTs: Int? = nil, full: Bool = true) async throws -> Int {
        guard let type = HKQuantityType.quantityType(forIdentifier: .heartRate),
              store.authorizationStatus(for: type) == .sharingAuthorized else { return 0 }
        let cursor = UserDefaults.standard.integer(forKey: hrWriteCursorKey)

        let overlap = full ? 48 * 3600 : 10 * 60
        let windowStart = forceFromTs ?? (cursor > 0 ? max(fromTs, cursor - overlap) : fromTs)

        let buckets = await repo.hrBuckets(from: windowStart, to: nowTs, bucketSeconds: 60)
        guard !buckets.isEmpty else { return 0 }

        let pred = NSCompoundPredicate(andPredicateWithSubpredicates: [
            HKQuery.predicateForObjects(from: HKSource.default()),
            HKQuery.predicateForSamples(withStart: Date(timeIntervalSince1970: TimeInterval(windowStart)),
                                        end: Date(timeIntervalSince1970: TimeInterval(nowTs) + 60),
                                        options: [.strictStartDate, .strictEndDate]),
        ])
        _ = try? await store.deleteObjects(of: type, predicate: pred)

        let unit = HKUnit.count().unitDivided(by: .minute())
        let descriptors = HealthWriteback.heartRateSamples(
            buckets: buckets.map { .init(startTs: $0.ts, bpm: $0.bpm) },
            encoding: heartRateEncoding,
            nowTs: nowTs)
        let samples = descriptors.map { descriptor in
            let key = "noop:\(noopDeviceId):hr:\(descriptor.bucketTs)"
            return HKQuantitySample(type: type,
                                    quantity: .init(unit: unit, doubleValue: descriptor.bpm),
                                    start: Date(timeIntervalSince1970: TimeInterval(descriptor.startTs)),
                                    end: Date(timeIntervalSince1970: TimeInterval(descriptor.endTs)),
                                    device: strapDevice,
                                    metadata: [HKMetadataKeyExternalUUID: key,
                                               Self.originMetadataKey: Self.originMetadataValue,
                                               HKMetadataKeyAlgorithmVersion: NSNumber(value: 1)])
        }

        var lastSaved = cursor
        var pending = samples[...]
        var pendingTs = descriptors.map(\.bucketTs)[...]
        while !pending.isEmpty {
            let chunk = Array(pending.prefix(5000))
            let chunkTs = Array(pendingTs.prefix(5000))
            pending = pending.dropFirst(chunk.count)
            pendingTs = pendingTs.dropFirst(chunk.count)
            try await store.save(chunk)
            lastSaved = max(lastSaved, chunkTs.last ?? lastSaved)
            UserDefaults.standard.set(lastSaved, forKey: hrWriteCursorKey)
        }
        return samples.count
    }

    private func retireLeftoverHeartRateExperiment() async {
        guard heartRateExperiment != nil, job == .idle else { return }
        job = .retiringExperiment
        defer { finishHealthPass() }
        do {
            guard let whoopStore = await repo.storeHandle() else { return }
            UserDefaults.standard.set(HealthWriteback.HeartRateSampleEncoding.interval60Seconds.rawValue,
                                      forKey: Self.heartRateEncodingKey)

            let nowTs = Int(Date().timeIntervalSince1970)
            let lookbackStart = nowTs - 14 * 86_400
            _ = try await writeHeartRate(whoopStore: whoopStore,
                                         fromTs: lookbackStart,
                                         nowTs: nowTs,
                                         forceFromTs: lookbackStart)
            try await prepareHeartRateEncodingMigration(whoopStore: whoopStore,
                                                        beforeTs: lookbackStart)
            _ = try await continueHeartRateEncodingMigration(whoopStore: whoopStore)
            UserDefaults.standard.removeObject(forKey: Self.heartRateExperimentKey)
            heartRateExperiment = nil
            lastError = nil
        } catch {
            lastError = String(localized: "Apple Health sync failed: \(error.localizedDescription)")
        }
    }

    private func prepareHeartRateEncodingMigration(whoopStore: WhoopStore,
                                                    beforeTs: Int) async throws {
        let earliest = try await whoopStore.hrSamples(deviceId: noopDeviceId,
                                                       from: 0, to: beforeTs - 1, limit: 1).first?.ts
        guard let earliest else {
            UserDefaults.standard.removeObject(forKey: Self.heartRateMigrationEndKey)
            UserDefaults.standard.removeObject(forKey: Self.heartRateMigrationFloorKey)
            return
        }
        UserDefaults.standard.set(beforeTs, forKey: Self.heartRateMigrationEndKey)
        UserDefaults.standard.set(earliest, forKey: Self.heartRateMigrationFloorKey)
    }

    private func continueHeartRateEncodingMigration(whoopStore: WhoopStore) async throws -> Int {
        let end = UserDefaults.standard.integer(forKey: Self.heartRateMigrationEndKey)
        let floor = UserDefaults.standard.integer(forKey: Self.heartRateMigrationFloorKey)
        guard let chunk = HealthWriteback.heartRateMigrationChunk(endTs: end, floorTs: floor) else {
            return 0
        }
        let count = try await replaceOwnHeartRateWindow(whoopStore: whoopStore,
                                                        window: chunk.window,
                                                        encoding: heartRateEncoding,
                                                        experimentId: nil)
        if chunk.completesMigration {
            UserDefaults.standard.removeObject(forKey: Self.heartRateMigrationEndKey)
            UserDefaults.standard.removeObject(forKey: Self.heartRateMigrationFloorKey)
        } else {
            UserDefaults.standard.set(chunk.window.startTs, forKey: Self.heartRateMigrationEndKey)
        }
        return count
    }

    private func replaceOwnHeartRateWindow(whoopStore: WhoopStore,
                                           window: HealthWriteback.HeartRateExperimentWindow,
                                           encoding: HealthWriteback.HeartRateSampleEncoding,
                                           experimentId: String?) async throws -> Int {
        guard let type = HKQuantityType.quantityType(forIdentifier: .heartRate) else { return 0 }
        let pred = NSCompoundPredicate(andPredicateWithSubpredicates: [
            HKQuery.predicateForObjects(from: HKSource.default()),
            HKQuery.predicateForSamples(
                withStart: Date(timeIntervalSince1970: TimeInterval(window.startTs)),
                end: Date(timeIntervalSince1970: TimeInterval(window.endTs)),
                options: [.strictStartDate, .strictEndDate]),
        ])
        _ = try await store.deleteObjects(of: type, predicate: pred)
        let buckets = try await whoopStore.hrBuckets(deviceId: noopDeviceId,
                                                      from: window.startTs,
                                                      to: window.endTs - 1,
                                                      bucketSeconds: 60)
        let descriptors = HealthWriteback.heartRateSamples(
            buckets: buckets.map { .init(startTs: $0.ts, bpm: $0.bpm) },
            encoding: encoding,
            nowTs: window.endTs)
        let unit = HKUnit.count().unitDivided(by: .minute())
        let samples = descriptors.map { descriptor in
            let key = experimentId.map { "noop:diag:\($0):\(descriptor.bucketTs)" }
                ?? "noop:\(noopDeviceId):hr:\(descriptor.bucketTs)"
            return HKQuantitySample(
                type: type,
                quantity: .init(unit: unit, doubleValue: descriptor.bpm),
                start: Date(timeIntervalSince1970: TimeInterval(descriptor.startTs)),
                end: Date(timeIntervalSince1970: TimeInterval(descriptor.endTs)),
                device: strapDevice,
                metadata: [HKMetadataKeyExternalUUID: key,
                           Self.originMetadataKey: Self.originMetadataValue,
                           HKMetadataKeyAlgorithmVersion: NSNumber(value: 1)])
        }
        var pending = samples[...]
        while !pending.isEmpty {
            let chunk = Array(pending.prefix(5_000))
            try await store.save(chunk)
            pending = pending.dropFirst(chunk.count)
        }
        return samples.count
    }

    private func ownHeartRateSamples(start: Date, end: Date) async -> [HKQuantitySample] {
        guard let type = HKQuantityType.quantityType(forIdentifier: .heartRate) else { return [] }
        let pred = NSCompoundPredicate(andPredicateWithSubpredicates: [
            HKQuery.predicateForObjects(from: HKSource.default()),
            HKQuery.predicateForSamples(withStart: start, end: end,
                                        options: [.strictStartDate, .strictEndDate]),
        ])
        return await withCheckedContinuation { continuation in
            let query = HKSampleQuery(sampleType: type, predicate: pred,
                                      limit: HKObjectQueryNoLimit, sortDescriptors: nil) { _, samples, _ in
                continuation.resume(returning: samples as? [HKQuantitySample] ?? [])
            }
            store.execute(query)
        }
    }

    func tallyChanged() {
        tallyWrite?.cancel()
        tallyWrite = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled, let self else { return }
            await self.writeTallyNow()
        }
    }

    private func writeTallyNow() async {
        refreshAuthIfPreviouslyGranted()
        guard auth == .authorized else { return }
        guard job == .idle else { writeBackPending = true; return }
        job = .writingBack
        defer { finishHealthPass() }
        guard let whoopStore = await repo.storeHandle() else { return }
        let now = Int(Date().timeIntervalSince1970)
        do {
            _ = try await writeTallyWorkouts(whoopStore: whoopStore, fromTs: now - 2 * 86_400, toTs: now)
        } catch {
            lastError = String(localized: "Apple Health sync failed: \(error.localizedDescription)")
        }
    }

    @discardableResult
    private func writeTallyWorkouts(whoopStore: WhoopStore, fromTs: Int, toTs: Int) async throws -> Int {
        guard store.authorizationStatus(for: .workoutType()) == .sharingAuthorized else { return 0 }
        let fromDay = Self.dayString(Date(timeIntervalSince1970: TimeInterval(fromTs)))
        let toDay = Self.dayString(Date(timeIntervalSince1970: TimeInterval(toTs)))
        guard let entries = try? await whoopStore.logEntries(deviceId: LogBook.deviceId, from: fromDay, to: toDay) else { return 0 }
        let sets: [HealthWriteback.TallySet] = entries.compactMap { row in
            guard let e = Tally.exercise(itemID: row.item), let ts = row.start, let amount = row.amount,
                  ts >= fromTs, ts <= toTs else { return nil }
            return .init(ts: ts, end: row.end, amount: amount, seconds: e.seconds)
        }
        let recorded = ((try? await whoopStore.workouts(deviceId: noopDeviceId, from: fromTs, to: toTs, limit: Self.workoutReadLimit)) ?? [])
            + ((try? await whoopStore.workouts(deviceId: computedDeviceId, from: fromTs, to: toTs, limit: Self.workoutReadLimit)) ?? [])
        let bouts = HealthWriteback.tallyBouts(sets, workouts: recorded.map { (start: $0.startTs, end: $0.endTs) })

        let window = NSCompoundPredicate(andPredicateWithSubpredicates: [
            HKQuery.predicateForObjects(from: HKSource.default()),
            HKQuery.predicateForSamples(withStart: Date(timeIntervalSince1970: TimeInterval(fromTs - 3600)),
                                        end: Date(timeIntervalSince1970: TimeInterval(toTs + 3600)), options: []),
            HKQuery.predicateForObjects(withMetadataKey: HKMetadataKeyExternalUUID),
        ])
        let existing: [HKWorkout] = await withCheckedContinuation { continuation in
            let query = HKSampleQuery(sampleType: .workoutType(), predicate: window, limit: HKObjectQueryNoLimit,
                                      sortDescriptors: nil) { _, samples, _ in
                continuation.resume(returning: (samples as? [HKWorkout]) ?? [])
            }
            store.execute(query)
        }
        var ours: [String: HKWorkout] = [:]
        for w in existing {
            if let key = w.metadata?[HKMetadataKeyExternalUUID] as? String, key.hasPrefix(HealthWriteback.tallyBoutKeyPrefix) {
                ours[key] = w
            }
        }
        let wanted = Dictionary(bouts.map { ($0.key, $0) }, uniquingKeysWith: { a, _ in a })
        let stale = ours.filter { key, w in
            guard let bout = wanted[key] else { return true }
            return Int(w.startDate.timeIntervalSince1970) != bout.start || Int(w.endDate.timeIntervalSince1970) != bout.end
        }
        if !stale.isEmpty { try await store.delete(Array(stale.values)) }

        var written = 0
        for bout in bouts where ours[bout.key] == nil || stale[bout.key] != nil {
            let start = Date(timeIntervalSince1970: TimeInterval(bout.start))
            let end = Date(timeIntervalSince1970: TimeInterval(bout.end))
            let config = HKWorkoutConfiguration()
            config.activityType = .functionalStrengthTraining
            config.locationType = .unknown
            let builder = HKWorkoutBuilder(healthStore: store, configuration: config, device: .local())
            do {
                try await builder.beginCollection(at: start)
                try await builder.addMetadata([HKMetadataKeyExternalUUID: bout.key,
                                               Self.originMetadataKey: Self.originMetadataValue])
                let heartRate = await ownHeartRateSamples(start: start, end: end)
                if !heartRate.isEmpty { try await builder.addSamples(heartRate) }
                try await builder.endCollection(at: end)
                if try await builder.finishWorkout() != nil { written += 1 }
            } catch {
                builder.discardWorkout()
                throw error
            }
        }
        return written
    }

    private static let workoutReadLimit = 500

    private func deleteOrphanedWorkouts(fromTs: Int, toTs: Int, keeping: Set<String>) async {
        let pred = NSCompoundPredicate(andPredicateWithSubpredicates: [
            HKQuery.predicateForObjects(from: HKSource.default()),

            HKQuery.predicateForSamples(withStart: Date(timeIntervalSince1970: TimeInterval(fromTs)),
                                        end: Date(timeIntervalSince1970: TimeInterval(toTs)),
                                        options: [.strictStartDate]),
        ])
        let orphans: [HKWorkout] = await withCheckedContinuation { (cont: CheckedContinuation<[HKWorkout], Never>) in
            let q = HKSampleQuery(sampleType: HKObjectType.workoutType(), predicate: pred,
                                  limit: HKObjectQueryNoLimit, sortDescriptors: nil) { _, samples, _ in
                var out: [HKWorkout] = []
                for case let workout as HKWorkout in samples ?? [] {
                    guard let uuid = workout.metadata?[HKMetadataKeyExternalUUID] as? String,
                          uuid.hasPrefix(HealthWriteback.appleHealthWorkoutKeyPrefix) else { continue }
                    if !keeping.contains(uuid) { out.append(workout) }
                }
                cont.resume(returning: out)
            }
            store.execute(q)
        }
        guard !orphans.isEmpty else { return }
        _ = try? await store.delete(orphans)
    }

    private func writeWorkouts(whoopStore: WhoopStore, fromTs: Int, toTs: Int, full: Bool = true) async throws -> Int {
        guard store.authorizationStatus(for: .workoutType()) == .sharingAuthorized else { return 0 }

        let mineRead = try? await whoopStore.workouts(deviceId: noopDeviceId, from: fromTs, to: toTs,
                                                      limit: Self.workoutReadLimit)
        let computedRead = try? await whoopStore.workouts(deviceId: computedDeviceId, from: fromTs, to: toTs,
                                                         limit: Self.workoutReadLimit)
        let mine = mineRead ?? []
        let computed = computedRead ?? []
        var byKey: [String: WorkoutRow] = [:]
        for w in computed + mine where w.source != HealthKitBridge.appleWorkoutSource {
            byKey["\(w.startTs):\(w.sport)"] = w
        }
        let all = byKey.values.sorted { $0.startTs < $1.startTs }

        func key(_ row: WorkoutRow) -> String { HealthWriteback.appleHealthWorkoutKey(startTs: row.startTs) }
        func fingerprint(_ row: WorkoutRow) -> String {
            "\(row.endTs)|\(row.sport)|\(row.energyKcal ?? -1)|\(row.avgHr ?? -1)|\(row.maxHr ?? -1)|\(row.distanceM ?? -1)|\(row.steps ?? -1)"
        }

        let ledger = HealthWriteLedger(kind: "workouts")
        let window = Set(all.map(key))
        let setPrint = window.sorted().joined(separator: ",")

        if full || ledger.changed("set", setPrint), mineRead != nil, computedRead != nil,
           mine.count < Self.workoutReadLimit, computed.count < Self.workoutReadLimit {
            await deleteOrphanedWorkouts(fromTs: fromTs, toTs: toTs, keeping: window)
        }
        let rows = full ? all : all.filter { ledger.changed(key($0), fingerprint($0)) }
        var recorded = Dictionary(rows.map { (key($0), fingerprint($0)) }, uniquingKeysWith: { _, b in b })
        recorded["set"] = setPrint

        guard !rows.isEmpty else {
            ledger.record(recorded, keeping: window.union(["set"]))
            return 0
        }
        let pred = NSCompoundPredicate(andPredicateWithSubpredicates: [
            HKQuery.predicateForObjects(from: HKSource.default()),
            HKQuery.predicateForObjects(withMetadataKey: HKMetadataKeyExternalUUID,
                                        allowedValues: rows.map(key)),
        ])
        _ = try? await store.deleteObjects(of: .workoutType(), predicate: pred)

        var written = 0
        var rewritten: Set<[Int]> = []

        let syncVersion = NSNumber(value: Int64(Date().timeIntervalSince1970 * 1000))
        func childMetadata(_ row: WorkoutRow, _ kind: String) -> [String: Any] {
            [Self.originMetadataKey: Self.originMetadataValue,
             HKMetadataKeySyncIdentifier: HealthWriteback.appleHealthWorkoutChildSyncId(workoutKey: key(row), kind: kind),
             HKMetadataKeySyncVersion: syncVersion]
        }
        for row in rows {
            let start = Date(timeIntervalSince1970: TimeInterval(row.startTs))
            let end = Date(timeIntervalSince1970: TimeInterval(row.endTs))
            guard end > start else { continue }
            let config = HKWorkoutConfiguration()
            config.activityType = Self.activityType(forSport: row.sport)

            let indoor = Self.isIndoor(sport: row.sport)
            if let indoor { config.locationType = indoor ? .indoor : .outdoor }
            if config.activityType == .swimming {
                config.swimmingLocationType = row.sport.lowercased() == "pool swim" ? .pool
                    : row.sport.lowercased() == "open-water swim" ? .openWater : .unknown
            }

            let builder = HKWorkoutBuilder(healthStore: store, configuration: config,
                                           device: row.avgHr != nil ? strapDevice ?? .local() : nil)
            do {
                try await builder.beginCollection(at: start)
                var workoutMetadata: [String: Any] = [HKMetadataKeyExternalUUID: key(row),
                                                      Self.originMetadataKey: Self.originMetadataValue]
                if let indoor { workoutMetadata[HKMetadataKeyIndoorWorkout] = indoor }
                try await builder.addMetadata(workoutMetadata)
                var extras: [HKSample] = []
                if let kcal = row.energyKcal, kcal > 0,
                   let t = HKQuantityType.quantityType(forIdentifier: .activeEnergyBurned),
                   store.authorizationStatus(for: t) == .sharingAuthorized {
                    extras.append(HKQuantitySample(type: t, quantity: .init(unit: .kilocalorie(), doubleValue: kcal),
                                                   start: start, end: end,
                                                   metadata: childMetadata(row, "energy")))
                }
                if let meters = row.distanceM, meters > 0,
                   let id = Self.distanceTypeId(forSport: row.sport),
                   let t = HKQuantityType.quantityType(forIdentifier: id),
                   store.authorizationStatus(for: t) == .sharingAuthorized {
                    extras.append(HKQuantitySample(type: t, quantity: .init(unit: .meter(), doubleValue: meters),
                                                   start: start, end: end,
                                                   metadata: childMetadata(row, "distance")))
                }
                let heartRate = await ownHeartRateSamples(start: start, end: end)
                extras.append(contentsOf: heartRate.map { $0 as HKSample })
                if !extras.isEmpty { try await builder.addSamples(extras) }
                try await builder.endCollection(at: end)
                guard let workout = try await builder.finishWorkout() else { continue }
                written += 1
                rewritten.insert([row.startTs, row.endTs])

                if Self.distanceTypeId(forSport: row.sport) != nil,
                   store.authorizationStatus(for: HKSeriesType.workoutRoute()) == .sharingAuthorized,
                   let route = RouteStore.loadWithPoints(startTs: row.startTs, sport: row.sport),
                   !route.polyline.isEmpty,
                   route.hasExportableMeasurements,
                   let points = route.points {
                    let routeBuilder = HKWorkoutRouteBuilder(healthStore: store, device: .local())
                    do {
                        let locs = points.map { point in
                            CLLocation(coordinate: CLLocationCoordinate2D(latitude: point.lat, longitude: point.lon),
                                       altitude: 0, horizontalAccuracy: point.accuracyM, verticalAccuracy: -1,
                                       timestamp: Date(timeIntervalSince1970: Double(point.tMs) / 1000))
                        }
                        try await routeBuilder.insertRouteData(locs)
                        try await routeBuilder.finishRoute(with: workout, metadata: nil)
                    } catch {

                        routeBuilder.discard()

                    }
                }
            } catch {
                builder.discardWorkout()
                throw error
            }
        }
        await deleteStaleKeylessWorkoutChildren(fromTs: fromTs, toTs: toTs, rewritten: rewritten)

        ledger.record(recorded, keeping: window.union(["set"]))
        return written
    }

    private func deleteStaleKeylessWorkoutChildren(fromTs: Int, toTs: Int, rewritten: Set<[Int]>) async {
        guard !rewritten.isEmpty else { return }
        let ids: [HKQuantityTypeIdentifier] = [.activeEnergyBurned, .distanceWalkingRunning, .distanceCycling]
        let pred = NSCompoundPredicate(andPredicateWithSubpredicates: [
            HKQuery.predicateForObjects(from: HKSource.default()),
            HKQuery.predicateForSamples(withStart: Date(timeIntervalSince1970: TimeInterval(fromTs)),
                                        end: Date(timeIntervalSince1970: TimeInterval(toTs)),
                                        options: [.strictStartDate]),
        ])
        for id in ids {
            guard let type = HKQuantityType.quantityType(forIdentifier: id),
                  store.authorizationStatus(for: type) == .sharingAuthorized else { continue }
            let samples: [HKSample] = await withCheckedContinuation { continuation in
                let query = HKSampleQuery(sampleType: type, predicate: pred,
                                          limit: HKObjectQueryNoLimit, sortDescriptors: nil) { _, samples, _ in
                    continuation.resume(returning: samples ?? [])
                }
                store.execute(query)
            }
            let stale = samples.filter {
                HealthWriteback.isStaleKeylessWorkoutChild(
                    syncId: $0.metadata?[HKMetadataKeySyncIdentifier] as? String,
                    isOurs: $0.metadata?[Self.originMetadataKey] as? String == Self.originMetadataValue,
                    startTs: Int($0.startDate.timeIntervalSince1970),
                    endTs: Int($0.endDate.timeIntervalSince1970),
                    rewritten: rewritten)
            }
            if !stale.isEmpty { _ = try? await store.delete(stale) }
        }
    }

    static func activityType(forSport sport: String) -> HKWorkoutActivityType {
        if sport == LiftingImporter.sport { return .traditionalStrengthTraining }
        return HealthWorkoutType.activityType(forSport: sport)
    }

    static func isIndoor(sport: String) -> Bool? {
        switch sport.lowercased() {
        case "treadmill run", "treadmill walk", "indoor cycle", "spinning", "row machine", "elliptical",
             "stair climber", "pool swim", "climbing": return true
        case "running", "walking", "hiking", "cycling", "rowing", "open-water swim", "outdoor climbing",
             "skiing", "snowboarding", "surfing", "paddling": return false
        default: return nil
        }
    }

    private static func distanceTypeId(forSport sport: String) -> HKQuantityTypeIdentifier? {
        switch sport.lowercased() {
        case "running", "walking", "hiking": return .distanceWalkingRunning
        case "cycling":                      return .distanceCycling
        default:                             return nil
        }
    }

    private struct DayAgg {
        var restingHr: Double?; var avgHr: Double?; var maxHr: Double?; var hrv: Double?
        var spo2: Double?; var respRate: Double?; var steps: Double?
        var activeKcal: Double?; var basalKcal: Double?; var vo2max: Double?
        var weightKg: Double?; var bodyFatPct: Double?; var leanMassKg: Double?; var bmi: Double?
        var asleepMin: Double?; var deepMin: Double?; var remMin: Double?; var coreMin: Double?
        var waterMl: Double?
    }

    nonisolated static var notNoopAuthored: NSPredicate {
        let currentSource = HKQuery.predicateForObjects(from: [HKSource.default()])
        let stableOrigin = HKQuery.predicateForObjects(
            withMetadataKey: originMetadataKey,
            allowedValues: [originMetadataValue])
        return NSCompoundPredicate(andPredicateWithSubpredicates: [
            NSCompoundPredicate(notPredicateWithSubpredicate: currentSource),
            NSCompoundPredicate(notPredicateWithSubpredicate: stableOrigin),
        ])
    }

    nonisolated private static func isNoopAuthored(_ object: HKObject) -> Bool {
        isNoopAuthored(currentSource: object.sourceRevision.source == HKSource.default(),
                       origin: object.metadata?[originMetadataKey] as? String,
                       externalUUID: object.metadata?[HKMetadataKeyExternalUUID] as? String)
    }

    nonisolated static func isNoopAuthored(currentSource: Bool, origin: String?, externalUUID: String?) -> Bool {
        currentSource || origin == originMetadataValue || externalUUID?.hasPrefix("noop:") == true
    }

    @discardableResult

    private func collectHourlySteps(start: Date, end: Date) async throws -> [(ts: Int, steps: Int)] {
        guard let type = HKQuantityType.quantityType(forIdentifier: .stepCount) else { return [] }
        let cal = Calendar.current
        let anchor = cal.startOfDay(for: start)
        let predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [
            HKQuery.predicateForSamples(withStart: start, end: end, options: .strictStartDate),
            Self.notNoopAuthored,
        ])
        return try await withCheckedThrowingContinuation { (cont: CheckedContinuation<[(ts: Int, steps: Int)], Error>) in
            let q = HKStatisticsCollectionQuery(quantityType: type, quantitySamplePredicate: predicate,
                                                options: .cumulativeSum, anchorDate: anchor,
                                                intervalComponents: DateComponents(hour: 1))
            q.initialResultsHandler = { _, results, error in
                if let error {
                    cont.resume(throwing: error)
                    return
                }
                var rows: [(ts: Int, steps: Int)] = []
                results?.enumerateStatistics(from: start, to: end) { stats, _ in
                    if let sum = stats.sumQuantity() {
                        let steps = Int(sum.doubleValue(for: .count()).rounded())
                        rows.append((ts: Int(stats.startDate.timeIntervalSince1970), steps: steps))
                    }
                }
                cont.resume(returning: rows)
            }
            store.execute(q)
        }
    }

    enum HealthRead {

        case read

        case unavailable

        case failed
    }

    private func collect(_ id: HKQuantityTypeIdentifier, unit: HKUnit, start: Date, end: Date,
                         op: HKStatisticsOptions, scope: NSPredicate? = nil,
                         sink: @escaping (String, Double) -> Void) async -> HealthRead {
        guard let type = HKQuantityType.quantityType(forIdentifier: id) else { return .unavailable }
        let cal = Calendar.current
        let anchor = cal.startOfDay(for: start)
        let predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [
            HKQuery.predicateForSamples(withStart: start, end: end, options: .strictStartDate),
            Self.notNoopAuthored,
        ] + (scope.map { [$0] } ?? []))
        return await withCheckedContinuation { (cont: CheckedContinuation<HealthRead, Never>) in
            let q = HKStatisticsCollectionQuery(quantityType: type, quantitySamplePredicate: predicate,
                                                options: op, anchorDate: anchor,
                                                intervalComponents: DateComponents(day: 1))
            q.initialResultsHandler = { _, results, error in

                guard error == nil, let results else { cont.resume(returning: .failed); return }
                results.enumerateStatistics(from: start, to: end) { stats, _ in
                    let q: HKQuantity?
                    switch op {
                    case .cumulativeSum:     q = stats.sumQuantity()
                    case .discreteAverage:   q = stats.averageQuantity()
                    case .discreteMax:       q = stats.maximumQuantity()
                    case .discreteMostRecent: q = stats.mostRecentQuantity()
                    default:                 q = stats.averageQuantity()
                    }
                    if let q { sink(HealthKitBridge.dayString(stats.startDate), q.doubleValue(for: unit)) }
                }
                cont.resume(returning: .read)
            }
            store.execute(q)
        }
    }

    private func collectSleep(start: Date, end: Date, scope: NSPredicate? = nil,
                              sink: @escaping (String, Double?, Double?, Double?, Double?) -> Void) async {
        guard let type = HKObjectType.categoryType(forIdentifier: .sleepAnalysis) else { return }
        let predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [
            HKQuery.predicateForSamples(withStart: start, end: end, options: []),
            Self.notNoopAuthored,
        ] + (scope.map { [$0] } ?? []))
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            let q = HKSampleQuery(sampleType: type, predicate: predicate, limit: HKObjectQueryNoLimit, sortDescriptors: nil) { _, samples, _ in
                var asleep: [String: Double] = [:], deep: [String: Double] = [:]
                var rem: [String: Double] = [:], core: [String: Double] = [:]
                for case let s as HKCategorySample in samples ?? [] where !Self.isNoopAuthored(s) {
                    let mins = s.endDate.timeIntervalSince(s.startDate) / 60
                    let day = HealthKitBridge.dayString(s.endDate)
                    switch s.value {
                    case HKCategoryValueSleepAnalysis.asleepDeep.rawValue:
                        deep[day, default: 0] += mins; asleep[day, default: 0] += mins
                    case HKCategoryValueSleepAnalysis.asleepREM.rawValue:
                        rem[day, default: 0] += mins; asleep[day, default: 0] += mins
                    case HKCategoryValueSleepAnalysis.asleepCore.rawValue, HKCategoryValueSleepAnalysis.asleepUnspecified.rawValue:
                        core[day, default: 0] += mins; asleep[day, default: 0] += mins
                    default:
                        break
                    }
                }
                for day in Set(asleep.keys) {
                    sink(day, asleep[day], deep[day], rem[day], core[day])
                }
                cont.resume()
            }
            store.execute(q)
        }
    }

    nonisolated static let fitbitBundleIds: Set<String> = ["com.fitbit.FitbitMobile"]

    private func fitbitSources() async -> Set<HKSource> {
        let types: [HKSampleType?] = [
            HKObjectType.categoryType(forIdentifier: .sleepAnalysis),
            HKQuantityType.quantityType(forIdentifier: .restingHeartRate),
            HKQuantityType.quantityType(forIdentifier: .oxygenSaturation),
            HKQuantityType.quantityType(forIdentifier: .respiratoryRate),
            HKQuantityType.quantityType(forIdentifier: .stepCount),
            HKQuantityType.quantityType(forIdentifier: .activeEnergyBurned),
        ]
        var found = Set<HKSource>()
        for type in types.compactMap({ $0 }) {
            let sources: Set<HKSource> = await withCheckedContinuation { cont in
                store.execute(HKSourceQuery(sampleType: type, samplePredicate: nil) { _, sources, _ in
                    cont.resume(returning: sources ?? [])
                })
            }
            found.formUnion(sources.filter { Self.fitbitBundleIds.contains($0.bundleIdentifier) })
        }
        return found
    }

    private static let fitbitTakenKeys = ["resting_hr", "spo2", "resp_rate", "steps", "active_kcal",
                                          "asleep_min", "deep_min", "rem_min", "core_min"]

    private func dropStaleApplePoints(_ fresh: [MetricPoint], from: Date, to: Date,
                                      store: WhoopStore) async throws {
        let first = Self.dayString(from), last = Self.dayString(to)
        for key in Self.fitbitTakenKeys {
            let kept = Set(fresh.filter { $0.key == key }.map(\.day))
            let stored = try await store.metricSeries(deviceId: appleDeviceId, key: key, from: first, to: last)
            for point in stored where !kept.contains(point.day) {
                _ = try await store.deleteMetricSeriesPoint(deviceId: appleDeviceId, day: point.day, key: key)
            }
        }
    }

    private static let fitbitHeartRateBackfilledKey = "noop.health.fitbitHeartRateBackfilled"

    private func heartRateSamples(start: Date, end: Date, scope: NSPredicate) async -> [HRSample]? {
        guard let type = HKQuantityType.quantityType(forIdentifier: .heartRate) else { return [] }
        let predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [
            HKQuery.predicateForSamples(withStart: start, end: end, options: .strictStartDate),
            Self.notNoopAuthored,
            scope,
        ])
        let bpm = HKUnit.count().unitDivided(by: .minute())
        let sort = NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: true)
        return await withCheckedContinuation { cont in
            store.execute(HKSampleQuery(sampleType: type, predicate: predicate, limit: HKObjectQueryNoLimit,
                                        sortDescriptors: [sort]) { _, samples, error in
                guard error == nil else { cont.resume(returning: nil); return }
                cont.resume(returning: (samples ?? []).compactMap { sample -> HRSample? in
                    guard let q = sample as? HKQuantitySample else { return nil }
                    let value = Int(q.quantity.doubleValue(for: bpm).rounded())
                    return value > 0 ? HRSample(ts: Int(q.startDate.timeIntervalSince1970), bpm: value) : nil
                })
            })
        }
    }

    private func sleepSamples(start: Date, end: Date, scope: NSPredicate) async -> [HKCategorySample]? {
        guard let type = HKObjectType.categoryType(forIdentifier: .sleepAnalysis) else { return [] }
        let predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [
            HKQuery.predicateForSamples(withStart: start, end: end, options: []),
            Self.notNoopAuthored,
            scope,
        ])
        return await withCheckedContinuation { cont in
            store.execute(HKSampleQuery(sampleType: type, predicate: predicate, limit: HKObjectQueryNoLimit,
                                        sortDescriptors: nil) { _, samples, error in
                cont.resume(returning: error == nil ? (samples ?? []).compactMap { $0 as? HKCategorySample } : nil)
            })
        }
    }

    private func collectCaffeine(start: Date, end: Date) async -> [CaffeineIntake]? {
        guard let type = HKQuantityType.quantityType(forIdentifier: .dietaryCaffeine) else { return nil }
        let predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [
            HKQuery.predicateForSamples(withStart: start, end: end, options: .strictStartDate),
            Self.notNoopAuthored,
        ])
        return await withCheckedContinuation { (cont: CheckedContinuation<[CaffeineIntake]?, Never>) in
            let sort = NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: false)
            let q = HKSampleQuery(sampleType: type, predicate: predicate,
                                  limit: HKObjectQueryNoLimit, sortDescriptors: [sort]) { _, samples, error in

                guard error == nil, let samples = samples as? [HKQuantitySample] else {
                    cont.resume(returning: nil); return
                }
                let out: [CaffeineIntake] = samples.compactMap { s in
                    guard !Self.isNoopAuthored(s) else { return nil }
                    let mg = s.quantity.doubleValue(for: .gramUnit(with: .milli))

                    guard mg.isFinite, mg > 0 else { return nil }

                    return CaffeineIntake(id: s.uuid, at: s.startDate, mg: mg,
                                          externalId: s.uuid.uuidString)
                }
                cont.resume(returning: out)
            }
            store.execute(q)
        }
    }

    static let workoutHeartRateRescoreKey = "applehealth.workoutHeartRate.v2.done"

    private func rescoreImportedWorkoutsIfNeeded(store: WhoopStore) async {
        guard !UserDefaults.standard.bool(forKey: Self.workoutHeartRateRescoreKey) else { return }
        let fresh = await collectWorkouts(start: Date(timeIntervalSince1970: 0), end: Date(), withRoutes: false)

        let reading = Dictionary(fresh.map { ("\($0.startTs)|\($0.sport)", $0) }, uniquingKeysWith: { a, _ in a })
        guard let stored = try? await store.workouts(deviceId: appleDeviceId, from: 0,
                                                     to: Int(Date().timeIntervalSince1970), limit: 100_000) else { return }
        let rows = stored.compactMap { old -> WorkoutRow? in
            guard let new = reading["\(old.startTs)|\(old.sport)"],
                  (new.avgHr, new.maxHr, new.strain) != (old.avgHr, old.maxHr, old.strain) else { return nil }
            return WorkoutRow(startTs: old.startTs, endTs: old.endTs, sport: old.sport, source: old.source,
                              durationS: old.durationS, energyKcal: old.energyKcal, avgHr: new.avgHr,
                              maxHr: new.maxHr, strain: new.strain, distanceM: old.distanceM,
                              zonesJSON: old.zonesJSON, notes: old.notes, steps: old.steps)
        }
        do {
            if !rows.isEmpty { try await store.upsertWorkouts(rows, deviceId: appleDeviceId) }
            UserDefaults.standard.set(true, forKey: Self.workoutHeartRateRescoreKey)
        } catch {

        }
    }

    private func collectWorkouts(start: Date, end: Date, withRoutes: Bool = true) async -> [WorkoutRow] {
        let predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [
            HKQuery.predicateForSamples(withStart: start, end: end, options: .strictStartDate),
            Self.notNoopAuthored,
        ])

        let workoutsAndRows: [HKWorkout] = await withCheckedContinuation { (cont: CheckedContinuation<[HKWorkout], Never>) in
            let sort = NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: true)
            let q = HKSampleQuery(sampleType: HKObjectType.workoutType(), predicate: predicate,
                                  limit: HKObjectQueryNoLimit, sortDescriptors: [sort]) { _, samples, _ in
                cont.resume(returning: (samples ?? []).compactMap { $0 as? HKWorkout })
            }
            store.execute(q)
        }

        var importedRoutes: [(route: WorkoutRoute, startTs: Int, sport: String)] = []
        for workout in workoutsAndRows where withRoutes {
            if let route = await Self.fetchWorkoutRoute(for: workout, store: store),
               route.count >= 2 {
                let latLngs = route.map { RouteMath.LatLng($0.lat, $0.lon) }
                let polyline = RouteMath.encode(latLngs)
                let distanceM = RouteMath.totalMeters(latLngs)
                importedRoutes.append((WorkoutRoute(polyline: polyline, distanceM: distanceM, points: route),
                                       Int(workout.startDate.timeIntervalSince1970),
                                       Self.sportName(workout.workoutActivityType)))
            }
        }
        if withRoutes { RouteStore.storeAll(importedRoutes, keepExisting: true) }

        if withRoutes { WorkoutLegStore.storeAll(workoutsAndRows.map { workout in
            let legs = workout.workoutActivities.map { activity in
                let type = activity.workoutConfiguration.activityType
                return RouteExporter.Leg(startTs: Int(activity.startDate.timeIntervalSince1970),
                                         endTs: Int((activity.endDate ?? workout.endDate).timeIntervalSince1970),
                                         sport: type == .transition ? "Transition" : Self.sportName(type))
            }
            return (legs, Int(workout.startDate.timeIntervalSince1970), Self.sportName(workout.workoutActivityType))
        }) }
        let profile = repo.strainProfile
        var rows: [WorkoutRow] = []
        rows.reserveCapacity(workoutsAndRows.count)

        let restingByDay = await repo.restingHeartRateByDay(
            from: Repository.localDayKey(start.addingTimeInterval(-Double(WorkoutHeartRate.restingWindowDays) * 86_400)),
            to: Repository.localDayKey(end.addingTimeInterval(Double(WorkoutHeartRate.restingWindowDays) * 86_400)))
        for workout in workoutsAndRows {
            let startTs = Int(workout.startDate.timeIntervalSince1970)
            let endTs = max(Int(workout.endDate.timeIntervalSince1970), startTs)
            let watchSamples = await Self.fetchWorkoutHeartRate(for: workout, store: store)
            let steps = await Self.fetchWorkoutSteps(for: workout, store: store)

            let strapSamples = await repo.hrSamples(
                deviceIds: Repository.workoutHrDeviceIds(source: Self.appleWorkoutSource, activeStrapId: repo.deviceId,
                                                        importedIds: repo.importedReadIds),
                from: startTs, to: endTs, limit: 20_000)
            let reading = WorkoutHeartRate.read(
                strap: strapSamples, watch: watchSamples, start: startTs, end: endTs,
                resting: WorkoutHeartRate.restingRate(
                    day: Repository.localDayKey(workout.startDate), byDay: restingByDay),
                maxHR: profile?.hrMax, method: PuffinExperiment.effortMethod, sex: profile?.sex ?? "male")

            let heartRate: (avg: Int, peak: Int)? = reading.map { ($0.avg, $0.peak) } ?? {
                guard !watchSamples.isEmpty else { return nil }
                let mean = Int((Double(watchSamples.reduce(0) { $0 + $1.bpm }) / Double(watchSamples.count)).rounded())
                return (mean, watchSamples.map(\.bpm).max() ?? mean)
            }()
            let effort = reading?.effort
            rows.append(WorkoutRow(
                startTs: startTs, endTs: endTs,
                sport: Self.sportName(workout.workoutActivityType),
                source: HealthKitBridge.appleWorkoutSource,
                durationS: workout.duration > 0 ? workout.duration : Double(endTs - startTs),
                energyKcal: workout.totalEnergyBurned?.doubleValue(for: .kilocalorie()),
                avgHr: heartRate?.avg, maxHr: heartRate?.peak, strain: effort,
                distanceM: workout.totalDistance?.doubleValue(for: .meter()),
                zonesJSON: nil, notes: nil, steps: steps))
        }
        return rows
    }

    nonisolated private static func fetchWorkoutSteps(for workout: HKWorkout,
                                                       store: HKHealthStore) async -> Int? {
        guard let type = HKQuantityType.quantityType(forIdentifier: .stepCount) else { return nil }
        let predicate = HKQuery.predicateForSamples(withStart: workout.startDate, end: workout.endDate,
                                                     options: .strictStartDate)
        return await withCheckedContinuation { (cont: CheckedContinuation<Int?, Never>) in
            let query = HKStatisticsQuery(quantityType: type, quantitySamplePredicate: predicate,
                                          options: .cumulativeSum) { _, statistics, error in
                guard error == nil,
                      let total = statistics?.sumQuantity()?.doubleValue(for: .count()),
                      total.isFinite, total >= 0 else {
                    cont.resume(returning: nil); return
                }
                cont.resume(returning: Int(total.rounded()))
            }
            store.execute(query)
        }
    }

    private static func fetchWorkoutHeartRate(for workout: HKWorkout,
                                               store: HKHealthStore) async -> [HRSample] {
        guard let type = HKQuantityType.quantityType(forIdentifier: .heartRate) else { return [] }
        let predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [
            HKQuery.predicateForObjects(from: workout),
            Self.notNoopAuthored,
        ])
        return await withCheckedContinuation { (cont: CheckedContinuation<[HRSample], Never>) in
            let sort = NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: true)
            let query = HKSampleQuery(sampleType: type, predicate: predicate,
                                      limit: HKObjectQueryNoLimit, sortDescriptors: [sort]) { _, samples, error in
                guard error == nil, let samples = samples as? [HKQuantitySample] else {
                    cont.resume(returning: []); return
                }
                let unit = HKUnit.count().unitDivided(by: .minute())
                let result = samples.compactMap { sample -> HRSample? in
                    let bpm = sample.quantity.doubleValue(for: unit)
                    guard bpm.isFinite, bpm >= 25, bpm <= 240 else { return nil }
                    return HRSample(ts: Int(sample.startDate.timeIntervalSince1970), bpm: Int(bpm.rounded()))
                }
                cont.resume(returning: result)
            }
            store.execute(query)
        }
    }

    nonisolated static func fetchWorkoutRoute(for workout: HKWorkout, store: HKHealthStore) async -> [WorkoutRoutePoint]? {
        let routeType = HKSeriesType.workoutRoute()
        let predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [
            HKQuery.predicateForObjects(from: workout),
            notNoopAuthored,
        ])

        let routes: [HKWorkoutRoute] = await withCheckedContinuation { (cont: CheckedContinuation<[HKWorkoutRoute], Never>) in
            let q = HKSampleQuery(sampleType: routeType, predicate: predicate,
                                  limit: HKObjectQueryNoLimit, sortDescriptors: nil) { _, samples, _ in
                let routeSamples = (samples as? [HKWorkoutRoute]) ?? []
                cont.resume(returning: routeSamples)
            }
            store.execute(q)
        }
        guard !routes.isEmpty else { return nil }

        var points: [WorkoutRoutePoint] = []
        for route in routes {
            await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
                let query = HKWorkoutRouteQuery(route: route) { _, locations, done, _ in
                    for loc in locations ?? [] {
                        points.append(WorkoutRoutePoint(lat: loc.coordinate.latitude,
                                                        lon: loc.coordinate.longitude,
                                                        accuracyM: loc.horizontalAccuracy,
                                                        tMs: Int64(loc.timestamp.timeIntervalSince1970 * 1000),
                                                        altM: loc.verticalAccuracy > 0 ? loc.altitude : nil))
                    }
                    if done { cont.resume(returning: ()) }
                }
                store.execute(query)
            }
        }
        return points.isEmpty ? nil : points
    }

    static let appleWorkoutSource = "apple-health"

    private static func sportName(_ type: HKWorkoutActivityType) -> String {
        switch type {
        case .running:                    return "Running"
        case .walking:                    return "Walking"
        case .hiking:                     return "Hiking"
        case .cycling:                    return "Cycling"
        case .traditionalStrengthTraining,
             .functionalStrengthTraining: return LiftingImporter.sport
        case .highIntensityIntervalTraining: return "HIIT"
        case .coreTraining:               return "Core training"
        case .yoga:                       return "Yoga"
        case .pilates:                    return "Pilates"
        case .rowing:                     return "Rowing"
        case .elliptical:                 return "Elliptical"
        case .stairClimbing, .stairs:     return "Stairs"
        case .jumpRope:                   return "Jump rope"
        case .boxing, .kickboxing:        return "Boxing"
        case .basketball:                 return "Basketball"
        case .soccer:                     return "Soccer"
        case .americanFootball:           return "Football"
        case .baseball:                   return "Baseball"
        case .badminton:                  return "Badminton"
        case .tennis:                     return "Tennis"
        case .tableTennis:                return "Table tennis"
        case .volleyball:                 return "Volleyball"
        case .squash, .racquetball:       return "Squash"
        case .martialArts, .taiChi:       return "Martial arts"
        case .dance, .cardioDance, .socialDance: return "Dancing"
        case .golf:                       return "Golf"
        case .climbing:                   return "Climbing"
        case .downhillSkiing, .crossCountrySkiing: return "Skiing"
        case .snowboarding:               return "Snowboarding"
        case .swimming:                   return "Swimming"
        case .surfingSports:              return "Surfing"
        case .paddleSports:               return "Paddling"
        default:                          return "Workout"
        }
    }

    static let hasHealthKitEntitlement: Bool = {
        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
              let data = try? Data(contentsOf: url) else {

            return true
        }
        guard let xmlStart = data.range(of: Data("<?xml".utf8)),
              let xmlEnd = data.range(of: Data("</plist>".utf8)) else {

            return true
        }
        let plistData = data.subdata(in: xmlStart.lowerBound..<xmlEnd.upperBound)
        guard let plist = try? PropertyListSerialization.propertyList(from: plistData, options: [], format: nil) as? [String: Any],
              let entitlements = plist["Entitlements"] as? [String: Any] else {
            return true
        }

        return entitlements["com.apple.developer.healthkit"] != nil
    }()

    nonisolated private static let dayFormatter: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"; f.timeZone = TimeZone.current; return f
    }()
    nonisolated private static func dayString(_ date: Date) -> String { dayFormatter.string(from: date) }
    nonisolated private static func date(from day: String) -> Date? { dayFormatter.date(from: day) }
}
#endif
