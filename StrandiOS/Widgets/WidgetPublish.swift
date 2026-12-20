#if os(iOS)
import Foundation
import StrandAnalytics
import WidgetKit

extension WidgetSnapshot {

    @MainActor
    static func activeBatteryPct(from model: AppModel) -> Int? {
        LiveConsoleReadout.batteryPercent(
            activeIsWhoop: LiveConsoleReadout.activeIsWhoop(
                devices: model.deviceRegistry?.devices ?? [],
                activeId: model.deviceRegistry?.activeDeviceId,
            ),
            whoopPct: model.live.batteryPct,
            ringPct: model.live.ouraBatteryPct,
        )
    }

    @MainActor
    static func publish(from model: AppModel) async {

        await PhoneActivity.timeWork("widgets") { await publishNow(from: model) }
    }

    @MainActor
    private static func publishNow(from model: AppModel) async {
        await refreshWidgetPresence()
        let days = model.repo.days
        let now = Date()

        let day = Repository.widgetAnchor(days: days, now: now)

        var restScore: Double?
        if let day {
            let restSeries = await model.repo.exploreSeries(key: "sleep_performance", source: "my-whoop")
            let restByDay = Dictionary(restSeries.map { ($0.day, $0.value) }, uniquingKeysWith: { _, last in last })
            let anchorIsToday = day.day == Repository.localDayKey(now)
            restScore = restByDay[day.day] ?? (anchorIsToday ? restSeries.last?.value : nil)
        }

        let effortScale = UnitPrefs.resolveEffortScale(
            UserDefaults.standard.string(forKey: UnitPrefs.effortScaleKey) ?? ""
        )
        let strain = day?.strain
        let effortDisplay: String? = strain.map { stored in
            if effortScale == .whoop {
                return String(format: "%.1f", UnitFormatter.effortValue(stored, scale: .whoop))
            }
            return "\(Int(stored.rounded()))"
        }

        let stress = await StressDayCurve.today(repo: model.repo, dayStart: NoopCycleDay.dayStart(for: now))

        let stressPoints: [StressPoint]? = stress.map { scored in
            scored.result.timeline.map {

                StressPoint(ts: Int64($0.startTs), level: $0.level, moving: $0.maskedForActivity)
            }
        }

        let storedStress: WidgetSnapshot? = stress == nil ? load() : nil

        var restingWeek: [Int?] = Array(days.suffix(7)).map(\.restingHr)
        if restingWeek.count < 7 {
            restingWeek.insert(contentsOf: Array<Int?>(repeating: nil, count: 7 - restingWeek.count), at: 0)
        }
        let publishedRestingWeek = restingWeek.contains(where: { $0 != nil }) ? restingWeek : nil

        let calendar = Calendar.current
        let startOfToday = calendar.startOfDay(for: now)
        let startOfTomorrow = calendar.date(byAdding: .day, value: 1, to: startOfToday)
            ?? startOfToday.addingTimeInterval(86_400)
        let energyContext = EnergyEngine.DayContext(
            isToday: true,
            dayDurationSeconds: startOfTomorrow.timeIntervalSince(startOfToday),
            elapsedSeconds: now.timeIntervalSince(startOfToday)
        )
        let energyProfile = UserProfile(
            weightKg: model.profile.weightKg,
            heightCm: model.profile.heightCm,
            age: Double(model.profile.age),
            sex: model.profile.sex,
            stepTicksPerStep: model.profile.stepTicksPerStep
        )
        let energySummary = EnergyEngine.summarize(
            day.map { DayEnergy.inputs($0, sources: model.repo.energySources) }
                ?? .init(day: Repository.localDayKey(now)),
            profile: energyProfile,
            context: energyContext
        )
        func roundedEnergy(_ value: Double?) -> Int? {
            guard let value, value.isFinite, value > 0 else { return nil }
            return Int(value.rounded())
        }
        let energySnapshot: NoopWidgetEnergySnapshot? = {

            guard UserDefaults.standard.bool(forKey: "noop.energy.profileConfirmed") else { return nil }
            let bmr = roundedEnergy(energySummary.estimatedBMR24h)
            let total = roundedEnergy(energySummary.totalBurnedSoFar)
            guard bmr != nil || total != nil else { return nil }
            return NoopWidgetEnergySnapshot(
                estimatedBMR24h: bmr,
                basalBurnedSoFar: roundedEnergy(energySummary.basalBurnedSoFar),
                activeBurnedSoFar: roundedEnergy(energySummary.activeBurnedSoFar),
                totalBurnedSoFar: total,
                projectedLow: roundedEnergy(energySummary.projectedRangeKcal?.lowerBound),
                projectedHigh: roundedEnergy(energySummary.projectedRangeKcal?.upperBound),
                coverage: energySummary.coverage.overall,
                source: energySummary.source.rawValue,
                profileConfirmed: true
            )
        }()
        let snap = WidgetSnapshot(

            recovery: day?.recovery.map { Int($0.rounded()) },
            bpm: model.bpm ?? model.live.heartRate,
            batteryPct: activeBatteryPct(from: model),
            bonded: model.live.bonded,
            updated: Date(),
            chargeSource: day?.recovery == nil ? nil : WidgetSnapshot.morningRecoverySource,

            effort: strain.map { Int($0.rounded()) },
            rest: restScore.map { Int($0.rounded()) },
            hrv: day?.avgHrv.map { Int($0.rounded()) },
            restingHr: day?.restingHr,
            restingHrWeek: publishedRestingWeek,
            energy: energySnapshot,
            effortDisplay: effortDisplay,
            effortWhoop: effortScale == .whoop,

            stressSeries: stressPoints ?? storedStress?.stressSeries,

            stressDay: stress.map { _ in WidgetSnapshot.localDayNumber(now) } ?? storedStress?.stressDay
        )
        saveAndReloadIfChanged(snap)
        await WidgetPanelsPublisher.publish(from: model)
    }

    @MainActor
    static func publishLive(from model: AppModel) async {
        let now = Date()
        guard var snap = load(), !liveUpdateRequiresFullBuild(previous: snap, now: now) else {
            await publish(from: model)
            return
        }

        let previous = snap
        snap.bpm = model.bpm ?? model.live.heartRate
        snap.batteryPct = Self.activeBatteryPct(from: model)
        snap.bonded = model.live.bonded
        snap.updated = now
        saveAndReloadIfChanged(snap, previous: previous)
    }

    @MainActor
    private static func saveAndReloadIfChanged(_ snap: WidgetSnapshot, previous: WidgetSnapshot? = nil) {
        let previous = previous ?? load()
        if renderedContentChanged(from: previous, to: snap) {
            snap.save(previousSeries: previous?.hrSeries ?? [])
            WidgetCenter.shared.reloadAllTimelines()

            if WidgetTelemetry.widgetsInstalled {
                WidgetTelemetry.noteReloaded()
            } else {
                WidgetTelemetry.noteNoWidget()
            }
        } else if WidgetSnapshot.traceNeedsPoint(previous: previous, bpm: snap.bpm, now: snap.updated) {

            snap.save(previousSeries: previous?.hrSeries ?? [])
            WidgetTelemetry.noteDeclined()
        } else if liveUpdateRequiresFullBuild(previous: previous, now: snap.updated) {

            snap.save(previousSeries: previous?.hrSeries ?? [])
            WidgetTelemetry.noteDeclined()
        } else {

            WidgetTelemetry.noteDeclined()
        }
    }

    @MainActor
    private static func refreshWidgetPresence() async {
        let installed: Bool? = await withCheckedContinuation { continuation in
            WidgetCenter.shared.getCurrentConfigurations { result in
                switch result {
                case .success(let widgets): continuation.resume(returning: !widgets.isEmpty)
                case .failure: continuation.resume(returning: nil)
                }
            }
        }
        if let installed { WidgetTelemetry.noteWidgetsInstalled(installed) }
    }

    @MainActor
    enum HRPublishThrottle {
        static let interval: TimeInterval = 60
        private static var lastPublishedAt: Date = .distantPast

        static func admit(now: Date = Date()) -> Bool {
            guard now.timeIntervalSince(lastPublishedAt) >= interval else {
                WidgetTelemetry.noteGated(now: now)
                return false
            }
            lastPublishedAt = now
            WidgetTelemetry.noteAdmitted(now: now)
            return true
        }
    }
}
#endif
