import SwiftUI
import StrandAnalytics
import StrandDesign
import WhoopStore

struct BodyVitalReading: Identifiable {
    let key: String
    let label: String
    let unit: String
    let value: Double?
    let format: (Double) -> String
    let banding: VitalBands.Result
    let metricColor: Color
    let day: String?
    let source: DailyMetricSource?
    let missingCaption: String

    var sparkline: [Double]? = nil

    var caveat: String? = nil

    var secondary: String? = nil

    var personal: BaselineState? = nil

    var id: String { key }

    var stateCaption: String {
        guard let day else { return missingCaption }

        var parts = secondary.map { [$0] } ?? []
        parts.append(Self.dayLabel(day))
        if let sourceText = Self.sourceLabel(source, key: key) {
            parts.append(sourceText)
        }
        parts.append(stateText)
        if let caveat { parts.append(caveat) }
        return parts.joined(separator: " · ")
    }

    private var stateText: String {

        if key == "spo2raw" {
            return banding.band == .noData ? String(localized: "No data")
                                           : String(localized: "Uncalibrated")
        }
        switch (banding.band, banding.basis) {
        case (.noData, _):               return String(localized: "No data")
        case (.inRange, .personal):      return String(localized: "In your range")
        case (.outOfRange, .personal):   return String(localized: "Off baseline")
        case (.inRange, .population):    return String(localized: "Typical range")
        case (.outOfRange, .population): return String(localized: "Outside range")
        }
    }

    private static func sourceLabel(_ source: DailyMetricSource?, key: String) -> String? {
        guard let source else { return nil }
        switch source {
        case .whoopImport:
            return String(localized: "WHOOP import")
        case .noopComputed:

            if key == "skin" { return String(localized: "vs baseline") }
            return String(localized: "NOOP computed")
        case .appleHealth:
            return String(localized: "Apple Health")
        case .localCache:
            return nil
        }
    }

    static func dayLabel(_ day: String) -> String {
        if day == BodyVitalSigns.logicalDayKey(Date()) { return String(localized: "Today") }
        guard let date = BodyVitalSigns.dayParser.date(from: day) else { return day }
        return BodyVitalSigns.dayFormatter.string(from: date)
    }
}

enum BodyVitalSigns {

    static func readings(days: [DailyMetric],
                         today: DailyMetric?,
                         temperatureUnit: TemperatureUnit) -> [BodyVitalReading] {
        var sourceRows = days.map { SourcedDailyMetric(metric: $0, source: .localCache) }
        if let today, !days.contains(where: { $0.day == today.day }) {
            sourceRows.append(SourcedDailyMetric(metric: today, source: .localCache))
        }
        return readings(sourceRows: sourceRows, temperatureUnit: temperatureUnit)
    }

    static func readings(sourceRows: [SourcedDailyMetric],
                         temperatureUnit: TemperatureUnit,
                         now: Date = Date(),
                         spo2CandidateByDay: [String: Double] = [:],
                         hrvOverCountByDay: [String: Double] = [:],

                         skinTempPreferred: SkinTempDisplay.Kind = .absolute) -> [BodyVitalReading] {
        let logicalDay = logicalDayKey(now)

        func points(key: String, _ value: (DailyMetric) -> Double?) -> [VitalPoint] {
            let allowedSources = DailyMetricSource.vitalPrecedence(for: key)
            var byDay: [String: VitalPoint] = [:]
            for source in allowedSources {
                for row in sourceRows where row.source == source {
                    guard let v = value(row.metric), byDay[row.metric.day] == nil else { continue }
                    byDay[row.metric.day] = VitalPoint(day: row.metric.day, value: v, source: row.source)
                }
            }
            return byDay.values.sorted { $0.day < $1.day }
        }

        func latest(_ pts: [VitalPoint]) -> VitalPoint? {
            if let today = pts.last(where: { $0.day == logicalDay }) { return today }
            return Baselines.freshestCarried(pts.map { (day: $0.day, value: $0) },
                                             todayKey: logicalDay)?.value
        }

        func history(before day: String?, _ pts: [VitalPoint]) -> [Double?] {
            VitalBands.calendarSeries(pts.filter { point in
                guard let day else { return true }
                return point.day < day
            }.map { ($0.day, Optional($0.value)) })
        }

        let respPoints = points(key: "resp", \.respRateBpm)
        let spo2Points = points(key: "spo2", \.spo2Pct)

        let spo2CandidateOn = PuffinExperiment.spo2CandidateDisplayEnabled && !spo2CandidateByDay.isEmpty
        let spo2CandidatePoints: [VitalPoint] = spo2CandidateOn
            ? spo2CandidateByDay.map { (day, value) in
                VitalPoint(day: day, value: value, source: .noopComputed)
            }.sorted { $0.day < $1.day }
            : []

        let spo2rawPoints = points(key: "spo2raw") { m in
            guard let r = m.spo2Red, let i = m.spo2Ir else { return nil }
            return (Double(r) + Double(i)) / 2.0
        }
        let rhrPoints = points(key: "rhr") { $0.restingHr.map(Double.init) }
        let hrvPoints = points(key: "hrv", \.avgHrv)
        let skinPoints = points(key: "skin", \.skinTempDevC)

        let skinAbsPoints = points(key: "skin", \.skinTempC)

        let respRow = latest(respPoints)

        let spo2Row = latest(spo2Points) ?? latest(spo2CandidatePoints)
        let spo2IsCandidate = spo2Row != nil && latest(spo2Points) == nil
        let spo2rawRow = latest(spo2rawPoints)
        let rhrRow = latest(rhrPoints)
        let hrvRow = latest(hrvPoints)
        let skinRowDeviation = latest(skinPoints)

        let hrvCaveat: String? = (hrvRow.map { (hrvOverCountByDay[$0.day] ?? 0) >= 0.5 } ?? false)
            ? String(localized: "unverified · over-reports R-R")
            : nil

        let hrvMissingCaption = Self.hrvBlankedByOverCount(hrvOverCountByDay: hrvOverCountByDay,
                                                           todayKey: logicalDay)
            ? String(localized: "Over-reports R-R, so no value is shown")
            : String(localized: "No HRV value")

        func trail(_ pts: [VitalPoint], window: Int = 14) -> [Double] {
            pts.suffix(window).map(\.value)
        }

        let skinAbsCandidate = latest(skinAbsPoints)
        let skinRowDay: String? = [skinRowDeviation?.day, skinAbsCandidate?.day].compactMap { $0 }.max()
        let skinAbsCandidateOnDay = skinAbsCandidate.flatMap { $0.day == skinRowDay ? $0 : nil }

        let skinLeadsAbsolute = SkinTempDisplay.leadReading(absC: skinAbsCandidateOnDay?.value,
                                                            devC: skinRowDeviation?.value,
                                                            prefer: skinTempPreferred)?.kind == .absolute
        let skinAbsRow = skinLeadsAbsolute ? skinAbsCandidateOnDay : nil
        let skinRow = skinAbsRow ?? skinRowDeviation ?? skinAbsCandidateOnDay
        let skin = skinRow?.value
        let skinIsAbsolute = skinAbsRow != nil || (skin.map(VitalBands.isAbsoluteSkinTemp) ?? true)

        let skinSeries = skinAbsRow != nil ? skinAbsPoints : skinPoints
        let skinResult: VitalBands.Result
        if let skin {
            skinResult = VitalBands.band(
                value: skin,
                history: VitalBands.skinTempHistory(matching: skin, in: history(before: skinRow?.day, skinSeries)),
                populationRange: skinIsAbsolute ? 33...36 : (-0.6)...0.6,
                cfg: skinIsAbsolute ? Baselines.metricCfg["skin_temp"]! : VitalBands.skinTempDeviationCfg
            )
        } else {
            skinResult = VitalBands.Result(band: .noData, basis: .population, nights: 0)
        }

        let skinKind: SkinTempDisplay.Kind = skinIsAbsolute ? .absolute : .deviation
        let fahrenheit = temperatureUnit == .fahrenheit
        let skinUnitLabel = SkinTempDisplay.unitSymbol(kind: skinKind, fahrenheit: fahrenheit)
        let skinTitle = skinIsAbsolute
            ? String(localized: "Skin Temp")
            : String(localized: "Skin Temp Δ")
        let skinFormat: (Double) -> String = { c in
            SkinTempDisplay.numberString(c, kind: skinKind, fahrenheit: fahrenheit, decimals: 1)
        }

        let skinSecondary: String? = skinAbsRow == nil ? nil
            : skinPoints.last(where: { $0.day == skinRow?.day }).map { dev in
                let n = SkinTempDisplay.numberString(dev.value, kind: .deviation,
                                                     fahrenheit: fahrenheit, decimals: 1)
                return "\(n) \(SkinTempDisplay.unitSymbol(kind: .deviation, fahrenheit: fahrenheit))"
            }

        return [
            BodyVitalReading(
                key: "resp",
                label: String(localized: "Resp Rate"),
                unit: "rpm",
                value: respRow?.value,
                format: { String(format: "%.1f", $0) },
                banding: VitalBands.band(
                    value: respRow?.value,
                    history: history(before: respRow?.day, respPoints),
                    populationRange: 12...20,
                    cfg: Baselines.respCfg
                ),
                metricColor: StrandPalette.metricCyan,
                day: respRow?.day,
                source: respRow?.source,
                missingCaption: String(localized: "No respiratory-rate value"),
                sparkline: trail(respPoints),
                personal: Baselines.foldHistory(history(before: respRow?.day, respPoints), cfg: Baselines.respCfg)
            ),
            BodyVitalReading(
                key: "spo2",
                label: String(localized: "Blood O₂"),
                unit: "%",
                value: spo2Row?.value,
                format: { String(format: "%.0f", $0) },

                banding: VitalBands.band(
                    value: spo2Row?.value,
                    history: [],
                    populationRange: 95...100,
                    cfg: nil
                ),
                metricColor: StrandPalette.metricCyan,
                day: spo2Row?.day,
                source: spo2Row?.source,

                missingCaption: spo2IsCandidate
                    ? String(localized: "strap estimate (unverified)")
                    : (PuffinExperiment.spo2CandidateDisplayEnabled && spo2Row == nil
                       ? String(localized: "toggle ON · no estimate yet")
                       : (spo2rawRow != nil
                          ? String(localized: "Raw counts only — needs an import")
                          : String(localized: "No SpO₂ import or Health value"))),
                sparkline: spo2IsCandidate ? trail(spo2CandidatePoints) : trail(spo2Points)
            ),
            BodyVitalReading(
                key: "spo2raw",
                label: String(localized: "Raw SpO₂"),
                unit: "ADC",
                value: spo2rawRow?.value,
                format: { String(format: "%.0f", $0) },

                banding: VitalBands.band(
                    value: spo2rawRow?.value,
                    history: [],
                    populationRange: 0...65535,
                    cfg: nil
                ),
                metricColor: StrandPalette.metricCyan,
                day: spo2rawRow?.day,
                source: spo2rawRow?.source,
                missingCaption: String(localized: "No raw SpO₂ decode for the night"),
                sparkline: trail(spo2rawPoints)
            ),
            BodyVitalReading(
                key: "rhr",
                label: String(localized: "Resting HR"),
                unit: "bpm",
                value: rhrRow?.value,
                format: { String(Int($0.rounded())) },
                banding: VitalBands.band(
                    value: rhrRow?.value,
                    history: history(before: rhrRow?.day, rhrPoints),
                    populationRange: 40...60,
                    cfg: Baselines.restingHRCfg
                ),
                metricColor: StrandPalette.metricRose,
                day: rhrRow?.day,
                source: rhrRow?.source,
                missingCaption: String(localized: "No resting HR value"),
                sparkline: trail(rhrPoints),
                personal: Baselines.foldHistory(history(before: rhrRow?.day, rhrPoints), cfg: Baselines.restingHRCfg)
            ),
            BodyVitalReading(
                key: "hrv",
                label: String(localized: "HRV"),
                unit: "ms",
                value: hrvRow?.value,
                format: { String(Int($0.rounded())) },
                banding: VitalBands.band(
                    value: hrvRow?.value,
                    history: history(before: hrvRow?.day, hrvPoints),
                    populationRange: 40...120,
                    cfg: Baselines.hrvCfg
                ),
                metricColor: StrandPalette.metricPurple,
                day: hrvRow?.day,
                source: hrvRow?.source,
                missingCaption: hrvMissingCaption,
                sparkline: trail(hrvPoints),
                caveat: hrvCaveat,
                personal: Baselines.foldHistory(history(before: hrvRow?.day, hrvPoints), cfg: Baselines.hrvCfg)
            ),
            BodyVitalReading(
                key: "skin",
                label: skinTitle,
                unit: skinUnitLabel,
                value: skin,
                format: skinFormat,
                banding: skinResult,
                metricColor: StrandPalette.metricAmber,
                day: skinRow?.day,
                source: skinRow?.source,

                missingCaption: String(localized: "No nightly skin-temp yet — needs ~4 worn nights (or import a WHOOP CSV)"),

                sparkline: trail(skinSeries.filter { VitalBands.isAbsoluteSkinTemp($0.value) == skinIsAbsolute }),

                secondary: skinSecondary,
                personal: skin.map { value in
                    Baselines.foldHistory(
                        VitalBands.skinTempHistory(matching: value, in: history(before: skinRow?.day, skinSeries)),
                        cfg: skinIsAbsolute ? Baselines.metricCfg["skin_temp"]! : VitalBands.skinTempDeviationCfg)
                }
            ),
        ]
    }

    static func hrvBlankedByOverCount(hrvOverCountByDay: [String: Double],
                                      todayKey: String) -> Bool {
        guard let newest = hrvOverCountByDay.keys.max() else { return false }
        guard newest >= Baselines.cutoffKey(todayKey: todayKey) else { return false }
        return (hrvOverCountByDay[newest] ?? 0) >= 0.5
    }

    static func latestDayLabel(_ readings: [BodyVitalReading]) -> String? {
        readings.compactMap(\.day).max().map(BodyVitalReading.dayLabel)
    }

    static func logicalDayKey(_ now: Date, rolloverHour: Int = 4) -> String {
        localDayFormatter.string(from: now.addingTimeInterval(-Double(rolloverHour) * 3_600))
    }

    private static let localDayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    static let dayParser: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "d MMM"
        return f
    }()
}

private struct VitalPoint: Equatable {
    let day: String
    let value: Double
    let source: DailyMetricSource
}

private extension DailyMetricSource {

    static func vitalPrecedence(for key: String) -> [DailyMetricSource] {
        switch key {
        case "skin":
            return [.whoopImport, .noopComputed, .localCache]
        default:
            return [.whoopImport, .noopComputed, .appleHealth, .localCache]
        }
    }
}
