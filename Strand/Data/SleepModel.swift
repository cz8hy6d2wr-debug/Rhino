import SwiftUI
import Foundation
import StrandDesign
import StrandAnalytics
import WhoopStore

struct Stages {
    var awake: Double
    var light: Double
    var deep: Double
    var rem: Double

    var total: Double { awake + light + deep + rem }

    var asleep: Double { light + deep + rem }
}

struct Night {
    let session: CachedSleepSession
    let stages: Stages

    var realSegments: [SleepInterval]? = nil

    var sourceBlocks: [CachedSleepSession] = []

    var motionEpochs: [Double] = []

    var habitualMidsleepSec: Int? = nil

    var editTarget: CachedSleepSession? {
        SleepNightDecode.mainNightSession(sourceBlocks, habitualMidsleepSec: habitualMidsleepSec)
    }

    var onsetDate: Date { Date(timeIntervalSince1970: TimeInterval(session.effectiveStartTs)) }

    var onsetText: String { Night.timeFmt.string(from: Date(timeIntervalSince1970: TimeInterval(session.effectiveStartTs))) }
    var wakeText: String { Night.timeFmt.string(from: Date(timeIntervalSince1970: TimeInterval(session.endTs))) }

    var spanLabel: String {
        let onsetDay = Date(timeIntervalSince1970: TimeInterval(session.effectiveStartTs))
        let wakeDay  = Date(timeIntervalSince1970: TimeInterval(session.endTs))
        let cal = Calendar.current

        if cal.isDate(onsetDay, inSameDayAs: wakeDay) {
            let nightDay = cal.date(byAdding: .day, value: -1, to: wakeDay) ?? wakeDay
            return Night.dateFmt.string(from: nightDay)
        }
        return "\(Night.spanFmt.string(from: onsetDay)) → \(Night.dateFmt.string(from: wakeDay))"
    }

    private static var timeFmt: DateFormatter { AppClock.hourMinuteFormatter() }
    private static let dateFmt: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "EEE d MMM"; return f
    }()

    private static let spanFmt: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "EEE d"; return f
    }()
}

struct SleepModel {

    typealias Metric = (latest: Double?, latestDay: String?, typical: Double?, series: [Double])

    static func carriedMetricCaption(latestDay: String?, latest: Double?) -> String? {
        guard let latestDay, latest != nil else { return nil }
        return String(localized: "Carried · \(Self.shortDayLabel(latestDay))")
    }

    static func shortDayLabel(_ key: String) -> String {
        guard let date = dayKeyParser.date(from: key) else { return key }
        return Self.shortDayFormatter.string(from: date)
    }

    private static let dayKeyParser: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        return f
    }()

    private static let shortDayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = AppLanguage.activeLocale
        f.setLocalizedDateFormatFromTemplate("dMMM")
        return f
    }()

    let night: Night

    let intervals: [SleepInterval]

    let isPersistedHypnogram: Bool

    let isStubNight: Bool

    let performance: Metric
    let efficiency: Metric
    let consistency: Metric
    let hoursVsNeeded: Metric
    let restorative: Metric
    let respiratory: Metric
    let sleepDebt: Metric

    let typicalTotalMin: Double?
    let typicalDeepMin: Double?
    let typicalRemMin: Double?
    let typicalLightMin: Double?

    let trendPoints: [TrendPoint]

    let sleepDebtLedger: SleepDebtLedger
}

extension SleepModel {

    static func navDays(navSessions: [CachedSleepSession]) -> [[CachedSleepSession]] {
        let cal = Calendar.current
        func endDay(_ s: CachedSleepSession) -> Date {
            cal.startOfDay(for: Date(timeIntervalSince1970: TimeInterval(s.endTs)))
        }
        let groups = Dictionary(grouping: navSessions, by: endDay)
        return groups.keys.sorted(by: >).map { key in
            (groups[key] ?? []).sorted { $0.effectiveStartTs < $1.effectiveStartTs }
        }
    }

    static func nightOnsetTs(_ group: [CachedSleepSession]) -> Int {
        guard let first = group.first else { return 0 }
        let refAsleepMin = group.map {
            SleepNightDecode.decodedAsleepMinutes($0.stagesJSON, effectiveStartTs: $0.effectiveStartTs)
        }.max() ?? 0
        for frag in group {
            if !isPreOnsetAwakeStub(frag, refAsleepMin: refAsleepMin) { return frag.effectiveStartTs }
        }
        return first.effectiveStartTs
    }

    static func isPreOnsetAwakeStub(_ frag: CachedSleepSession, refAsleepMin: Double = 0) -> Bool {
        let spanMin = Double(frag.endTs - frag.effectiveStartTs) / 60.0
        let asleepMin = SleepNightDecode.decodedAsleepMinutes(frag.stagesJSON,
                                                       effectiveStartTs: frag.effectiveStartTs)
        return SleepNightDecode.isPreOnsetAwakeStub(spanMin: spanMin, asleepMin: asleepMin, refAsleepMin: refAsleepMin)
    }

    static func mergeDay(_ sessions: [CachedSleepSession],
                         habitualMidsleepSec: Int?,
                         motionByStart: [Int: [Double]]) -> Night? {
        let fullGroup = SleepNightDecode.mainNightGroup(sessions, habitualMidsleepSec: habitualMidsleepSec)
        guard let last = fullGroup.last else { return nil }
        let onset = nightOnsetTs(fullGroup), wake = last.endTs
        let group = fullGroup.drop { $0.effectiveStartTs < onset }
        var stages = Stages(awake: 0, light: 0, deep: 0, rem: 0)
        var segs: [SleepInterval] = []
        var motion: [Double] = []
        for frag in group {
            if let seg = SleepNightDecode.decodeSegments(frag.stagesJSON, sessionStart: frag.effectiveStartTs), seg.stages.total > 0 {
                stages.awake += seg.stages.awake; stages.light += seg.stages.light
                stages.deep  += seg.stages.deep;  stages.rem   += seg.stages.rem
                let shift = TimeInterval(frag.effectiveStartTs - onset)
                for iv in seg.intervals {
                    segs.append(SleepInterval(stage: iv.stage, start: iv.start + shift, end: iv.end + shift))
                }
            } else if let st = SleepNightDecode.decodeStages(frag.stagesJSON), st.total > 0 {
                stages.awake += st.awake; stages.light += st.light
                stages.deep  += st.deep;  stages.rem   += st.rem
            }
            if let m = motionByStart[frag.startTs] { motion.append(contentsOf: m) }
        }
        let orderedFrags = Array(group)
        for (prev, next) in zip(orderedFrags, orderedFrags.dropFirst()) {
            let gapStart = prev.endTs, gapEnd = next.effectiveStartTs
            guard gapEnd > gapStart else { continue }
            segs.append(SleepInterval(stage: .awake,
                                      start: TimeInterval(gapStart - onset),
                                      end: TimeInterval(gapEnd - onset)))
        }
        guard stages.asleep > 0 else { return nil }
        let eff = stages.total > 0 ? stages.asleep / stages.total : nil
        let synth = CachedSleepSession(startTs: onset, endTs: wake, efficiency: eff,
                                       restingHr: nil, avgHrv: nil, stagesJSON: nil)
        let realSegs = segs.count >= 2 ? segs.sorted { $0.start < $1.start } : nil
        return Night(session: synth, stages: stages, realSegments: realSegs, sourceBlocks: sessions,
                     motionEpochs: motion, habitualMidsleepSec: habitualMidsleepSec)
    }

    static func decodedNight(at offset: Int, navDays: [[CachedSleepSession]],
                             habitualMidsleepSec: Int?, motionByStart: [Int: [Double]]) -> Night? {
        guard offset >= 0, offset < navDays.count else { return nil }
        return mergeDay(navDays[offset], habitualMidsleepSec: habitualMidsleepSec, motionByStart: motionByStart)
    }

    static func napSleepMinutesByDay(navDays: [[CachedSleepSession]], habitualMidsleepSec: Int?) -> [String: Double] {
        var result: [String: Double] = [:]
        for blocks in navDays {
            guard let endTs = blocks.first?.endTs else { continue }
            let day = Repository.localDayKey(Date(timeIntervalSince1970: TimeInterval(endTs)))
            result[day] = SleepNightDecode.napSleepMinutes(blocks, habitualMidsleepSec: habitualMidsleepSec)
        }
        return result
    }

    static func mean(_ vals: [Double]) -> Double? {
        guard !vals.isEmpty else { return nil }
        return vals.reduce(0, +) / Double(vals.count)
    }

    static func debtNeedMin(days: [DailyMetric]) -> Double {
        SleepNeedPrefs.resolve(estimatedMinutes: AnalyticsEngine.Rest.personalizedNeedHours(
            nightlyHours: days.compactMap { $0.totalSleepMin.map { $0 / 60.0 } },
            age: nil) * 60.0)
    }

    static func nightAdjustments(days: [DailyMetric], napSleepMinByDay: [String: Double]) -> [String: Double] {
        SleepNeed.nightAdjustments(
            strainByDay: days.reduce(into: [:]) { $0[$1.day] = $1.strain },
            napMinByDay: napSleepMinByDay)
    }

    static func metric(days: [DailyMetric], now: Date = Date(),
                       _ transform: (DailyMetric) -> Double?) -> Metric {
        let points = days.compactMap { d -> (day: String, value: Double)? in
            guard let v = transform(d), v.isFinite else { return nil }
            return (d.day, v)
        }
        let series = points.map(\.value)

        let fresh = Baselines.freshestCarried(points, todayKey: BodyVitalSigns.logicalDayKey(now))

        let todayKey = BodyVitalSigns.logicalDayKey(now)
        let latestDay = (fresh != nil && fresh!.day != todayKey) ? fresh!.day : nil
        return (fresh?.value, latestDay, mean(series), series)
    }

    static func sleepDebtSeries(days: [DailyMetric], importedSleep: [String: ImportedSleepFigures],
                                napSleepMinByDay: [String: Double]) -> Metric {
        let need = debtNeedMin(days: days)
        let credited = days.map { d in
            (day: d.day, totalSleepMin: SleepDebt.creditedSleepMin(mainSleepMin: d.totalSleepMin))
        }
        let importedDebt = importedSleep.compactMapValues(\.debtMin)
        let series = SleepDebt.debtSeries(
            series: credited,
            needHours: need / 60.0,
            importedDebtMin: importedDebt,
            adjustMinByDay: nightAdjustments(days: days, napSleepMinByDay: napSleepMinByDay)
        ).map(\.value)
        return (series.last, nil, mean(series), series)
    }

    static func debtLedger(days: [DailyMetric], napSleepMinByDay: [String: Double]) -> SleepDebtLedger {
        SleepDebt.ledger(
            series: days.map { day in
                (day: day.day, totalSleepMin: SleepDebt.creditedSleepMin(mainSleepMin: day.totalSleepMin))
            },
            needHours: debtNeedMin(days: days) / 60.0,
            adjustMinByDay: nightAdjustments(days: days, napSleepMinByDay: napSleepMinByDay))
    }

}
