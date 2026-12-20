#if os(iOS)
import SwiftUI
import Charts
import WhoopStore
import StrandAnalytics

struct NoopMetric: Identifiable {

    struct Zone {
        let label: String
        let range: Range<Double>
        let color: Color
    }

    let id: String
    let title: String

    var short: String
    let unit: String
    var decimals = 0

    var higherIsBetter: Bool? = true

    var zones: [Zone] = []

    var scale: ClosedRange<Double>? = nil
    let about: String

    let value: (DailyMetric) -> Double?

    var isDuration = false

    var series: Series? = nil

    var zoneCaption: String? = nil

    var points: (@MainActor () -> [NoopMetricPoint])? = nil

    var fill: (@MainActor (Repository) async -> Void)? = nil

    var zoneDots = false

    var ranges: [NoopMetricRange] = NoopMetricRange.standard

    var guidance: NoopMetricGuidance? = nil

    var report: NoopLabReports.Report? = nil

    struct Series {
        let key: String
        let source: String

        var transform: (Double) -> Double = { $0 }
    }

    func format(_ v: Double) -> String {
        if isDuration {
            let m = Int((v * 60).rounded())
            return NoopDurationText.short(minutes: m, padMinutes: true)
        }
        return decimals == 0 ? "\(Int(v.rounded()))" : String(format: "%.\(decimals)f", locale: AppLanguage.activeLocale, v)
    }

    var shownUnit: String { isDuration ? "" : unit.noopLocalized }
}

struct NoopMetricPoint: Identifiable, Equatable {
    let date: Date
    let value: Double

    var source: String? = nil

    var ownScale = false
    var id: Date { date }
}

struct NoopMetricNormal: Equatable {
    let low: Double
    let high: Double
    let mean: Double

    init?(_ values: [Double]) {
        guard values.count >= 5 else { return nil }
        let m = values.reduce(0, +) / Double(values.count)
        let sd = (values.map { ($0 - m) * ($0 - m) }.reduce(0, +) / Double(values.count - 1)).squareRoot()
        mean = m
        low = m - sd
        high = m + sd
    }

    enum Status { case below, within, above }
    func status(_ v: Double) -> Status { v < low ? .below : v > high ? .above : .within }
}

struct NoopMetricTrend: Identifiable {
    let days: Int
    let change: Double?
    let line: [Double]

    var delta: Double? = nil
    var id: Int { days }

    static func all(_ points: [NoopMetricPoint], spans: [Int] = [3, 7, 14, 30, 90]) -> [NoopMetricTrend] {
        let cal = Calendar.current
        let byDay = Dictionary(points.map { (cal.startOfDay(for: $0.date), $0.value) }, uniquingKeysWith: { a, _ in a })
        guard let last = byDay.keys.max() else { return spans.map { .init(days: $0, change: nil, line: []) } }

        let sortedDays = byDay.keys.sorted()
        func rolling(_ end: Date) -> Double? {
            let vs = (0..<7).compactMap { byDay[cal.date(byAdding: .day, value: -$0, to: end) ?? end] }
            if vs.count >= 3 { return vs.reduce(0, +) / Double(vs.count) }
            guard let floor = cal.date(byAdding: .day, value: -120, to: end),
                  let day = sortedDays.last(where: { $0 <= end && $0 > floor }) else { return nil }
            return byDay[day]
        }
        return spans.map { span in
            let line = (0...span).reversed().compactMap { rolling(cal.date(byAdding: .day, value: -$0, to: last) ?? last) }
            guard let now = rolling(last), let then = rolling(cal.date(byAdding: .day, value: -span, to: last) ?? last),
                  then != 0, line.count >= 2 else { return .init(days: span, change: nil, line: line) }
            return .init(days: span, change: (now - then) / abs(then), line: line, delta: now - then)
        }
    }
}

extension NoopMetric {

    var hue: Color {
        switch id {
        case "recovery": return NoopHTMLColor.green
        case "hrv": return NoopHTMLColor.aqua
        case "rhr": return NoopHTMLColor.blush
        case "resp": return NoopHTMLColor.blue
        case "spo2": return NoopHTMLColor.red
        case "temp": return NoopHTMLColor.amber
        case "asleep": return NoopHTMLColor.night
        case "efficiency": return NoopHTMLColor.nightLight
        case "deep": return Color(hex: 0x6F7FE8)
        case "rem": return Color(hex: 0x58C4E8)
        case "wakes": return NoopHTMLColor.warm
        default:
            if id.hasPrefix("stress."), let m = NoopStressMeasure(rawValue: String(id.dropFirst(7))) { return m.tint }

            if id.hasPrefix("lab.") { return NoopLabTint.current }
            if let d = MetricCatalog.all.first(where: { $0.id == id }) { return NoopMarkerHue.of(d) }
            return NoopHTMLColor.aqua
        }
    }

    static let recovery = NoopMetric(
        id: "recovery", title: "Recovery", short: "Recovery", unit: "%",
        zones: [.init(label: "Poor", range: 0..<34, color: NoopHTMLColor.red),
                .init(label: "Normal", range: 34..<67, color: NoopHTMLColor.warm),
                .init(label: "Optimal", range: 67..<101, color: NoopHTMLColor.green)],
        scale: 0...100,
        about: "How ready your body is for strain today, from last night's heart rate variability, resting heart rate and sleep, each against your own recent baseline.",
        value: { $0.recovery })

    static let hrv = NoopMetric(
        id: "hrv", title: "Heart rate variability", short: "HRV", unit: "ms",
        about: "The beat-to-beat variation in your heart rhythm during sleep. Higher than your own normal usually means you are well recovered; a run of low nights often comes before illness or after hard training.",
        value: { $0.avgHrv },

        series: .init(key: "hrv", source: Repository.whoopSource))

    static let restingHR = NoopMetric(
        id: "rhr", title: "Resting heart rate", short: "Resting HR", unit: "bpm", higherIsBetter: false,
        about: "Your lowest sustained heart rate while asleep. It falls as fitness improves and rises with stress, illness, alcohol and late meals.",
        value: { $0.restingHr.map(Double.init) },
        series: .init(key: "rhr", source: Repository.whoopSource))

    static let respiration = NoopMetric(
        id: "resp", title: "Respiratory rate", short: "Respiration", unit: "/min", decimals: 1, higherIsBetter: nil,
        about: "Breaths per minute while asleep. It is very stable from night to night, so a rise of one or more breaths above your normal is worth noticing.",
        value: { $0.respRateBpm },
        series: .init(key: "resp_rate", source: Repository.whoopSource))

    static let spo2 = NoopMetric(
        id: "spo2", title: "Blood oxygen", short: "SpO₂", unit: "%", decimals: 1,
        about: "The average oxygen saturation of your blood during sleep. Most healthy readings sit between 95 and 100 %.",
        value: { $0.spo2Pct },
        series: .init(key: "spo2", source: Repository.whoopSource))

    static let skinTemp = NoopMetric(
        id: "temp", title: "Skin temperature", short: "Skin temp", unit: "°C", decimals: 1, higherIsBetter: nil,
        about: "How far your skin temperature during sleep sat from your own baseline. A sustained rise can come with illness, the menstrual cycle or a warm room.",
        value: { $0.skinTempDevC })

    static let skinTempAbsolute = NoopMetric(
        id: "temp", title: "Skin temperature", short: "Skin temp", unit: "°C", decimals: 1, higherIsBetter: nil,
        about: "Your skin temperature during sleep. It moves with the room, the season and illness, so compare it with your own normal rather than a fixed number.",
        value: { $0.skinTempC })

    static func skinLeadsAbsolute(_ days: [DailyMetric]) -> Bool {
        guard let latest = days.filter({ $0.skinTempC != nil || $0.skinTempDevC != nil }).max(by: { $0.day < $1.day })
        else { return false }
        return SkinTempDisplay.leadReading(absC: latest.skinTempC, devC: latest.skinTempDevC)?.kind == .absolute
    }

    static let vitals: [NoopMetric] = [.recovery, .hrv, .restingHR, .respiration, .spo2, .skinTemp]

    static let asleep = NoopMetric(
        id: "asleep", title: "Time asleep", short: "Asleep", unit: "h", decimals: 1,
        about: "Every minute staged as sleep in your main night, without the time awake in bed. Most adults need seven to nine hours; your own need is on Rest.",
        value: { $0.totalSleepMin.map { $0 / 60 } }, isDuration: true,
        series: .init(key: "sleep_total_min", source: Repository.whoopSource, transform: { $0 / 60 }))

    static let efficiency = NoopMetric(
        id: "efficiency", title: "Sleep efficiency", short: "Efficiency", unit: "%",
        zones: [.init(label: "Restless", range: 0..<80, color: NoopHTMLColor.warm),
                .init(label: "Normal", range: 80..<90, color: NoopHTMLColor.night),
                .init(label: "Efficient", range: 90..<101, color: NoopHTMLColor.green)],
        scale: 50...100,
        about: "The share of your time in bed spent asleep. Above 85 % is considered good; it falls with long wakes in the night and long lie-ins awake.",
        value: { $0.efficiency.map { $0 <= 1 ? $0 * 100 : $0 } })

    static let deep = NoopMetric(
        id: "deep", title: "Deep sleep", short: "Deep", unit: "h", decimals: 1,
        about: "The slowest, most restorative stage, mostly in the first half of the night. It shrinks with alcohol, late meals and a warm room.",
        value: { $0.deepMin.map { $0 / 60 } }, isDuration: true,
        series: .init(key: "sleep_deep_min", source: Repository.whoopSource, transform: { $0 / 60 }))

    static let rem = NoopMetric(
        id: "rem", title: "REM sleep", short: "REM", unit: "h", decimals: 1,
        about: "The dreaming stage, mostly in the second half of the night, so a short night cuts it first.",
        value: { $0.remMin.map { $0 / 60 } }, isDuration: true,
        series: .init(key: "sleep_rem_min", source: Repository.whoopSource, transform: { $0 / 60 }))

    static let disturbances = NoopMetric(
        id: "wakes", title: String(localized: "Disturbances"), short: String(localized: "Wakes"), unit: "", higherIsBetter: false,
        about: "How many times sleep was broken by a wake long enough to stage. A few a night is normal.",
        value: { $0.disturbances.map(Double.init) })

    static let sleep: [NoopMetric] = [.asleep, .efficiency, .deep, .rem, .disturbances, .respiration]
}

struct NoopMetricSheetRequest: Identifiable, Equatable {
    var metricID: String

    var group: String = "vitals"

    var peers: [String] = []
    var id: String { group + "." + metricID }

    var metrics: [NoopMetric] {
        switch group {
        case "sleep": NoopMetric.sleep
        case "stress": Self.family(of: "my-whoop:stress") ?? NoopMetric.stress
        case "marker" where !peers.isEmpty:
            Self.unique(peers.flatMap { id in
                Self.family(of: id) ?? [Self.merged(id) ?? MetricCatalog.all.first { $0.id == id }.map(NoopMetric.init(marker:))].compactMap { $0 }
            })
        case "marker":
            Self.family(of: metricID) ?? Self.merged(metricID).map { [$0] }
                ?? MetricCatalog.all.first { $0.id == metricID }.map { [NoopMetric(marker: $0)] } ?? NoopMetric.vitals

        case "lab": MainActor.assumeIsolated { (peers.isEmpty ? [String(metricID.dropFirst("lab.".count))] : peers).compactMap { NoopMetric(lab: $0) } }
        default: NoopMetric.vitals
        }
    }

    var selectedID: String { group == "marker" ? Self.merged(metricID)?.id ?? metricID : metricID }

    static func merged(_ id: String) -> NoopMetric? {
        let parts = id.split(separator: ":").map(String.init)
        switch parts.last {
        case NoopMetric.hrv.id: return .hrv
        case NoopMetric.restingHR.id: return .restingHR
        default: break
        }
        guard parts.count == 2 else { return nil }
        if parts[0] == Repository.whoopSource { return strapMeasures[parts[1]] }

        guard joinedKeys.contains(parts[1]) else { return nil }
        if let own = strapMeasures[parts[1]] { return own }
        return MetricCatalog.all.first { $0.source == Repository.whoopSource && $0.key == parts[1] }.map(NoopMetric.init(marker:))
    }

    static let families: [[String]] = [
        ["apple-health:vo2max", "my-whoop:vo2max_est"],
        ["my-whoop:energy_kcal", "apple-health:active_kcal"],
        ["my-whoop:stress", "xiaomi-band:stress"],

        ["my-whoop:steps", "my-whoop:steps_est"],
    ]

    static func family(of id: String) -> [NoopMetric]? {

        let parts = id.split(separator: ":").map(String.init)
        let strapID = parts.count == 2 && joinedKeys.contains(parts[1]) ? Repository.whoopSource + ":" + parts[1] : id
        guard let ids = families.first(where: { $0.contains(id) || $0.contains(strapID) }) else { return nil }
        let markers: [NoopMetric] = ids.compactMap { fid in
            MetricCatalog.all.first { $0.id == fid }.map { d in
                var m = NoopMetric(marker: d)
                if d.key == "stress" { m.short = d.sourceLabel }
                return m
            }
        }
        return ids.contains("my-whoop:stress") ? NoopMetric.stress + markers : markers
    }

    static let joinedKeys: Set<String> = ["hrv", "rhr", "spo2", "resp_rate", "sleep_total_min", "sleep_deep_min",
                                          "sleep_rem_min", "sleep_light_min", "steps", "avg_hr", "max_hr", "energy_kcal"]

    private static let strapMeasures: [String: NoopMetric] = [
        "recovery": .recovery, "resp_rate": .respiration, "spo2": .spo2, "skin_temp": .skinTemp,
        "sleep_total_min": .asleep, "sleep_efficiency": .efficiency, "sleep_deep_min": .deep, "sleep_rem_min": .rem,
    ]

    private static func unique(_ metrics: [NoopMetric]) -> [NoopMetric] {
        var seen = Set<String>()
        return metrics.filter { seen.insert($0.id).inserted }
    }
}

extension NoopMetric {

    static let fractionKeys: Set<String> = ["sleep_efficiency"]

    init(marker d: MetricDescriptor) {
        let minutes = d.unit == "min"
        let norms = NoopMarkerNorms.ranges(for: d.key, source: d.source, profile: .current)

        let defaults = UserDefaults.standard
        let system = UnitSystem(rawValue: defaults.string(forKey: UnitPrefs.systemKey) ?? "") ?? .metric
        let fahrenheit = UnitPrefs.resolveTemperature(system: system,
                                                       override: defaults.string(forKey: UnitPrefs.temperatureKey) ?? "") == .fahrenheit
        let pounds = d.unit == "kg" && system == .imperial
        let toF = d.unit == "°C" && fahrenheit
        let unit = minutes ? "h" : pounds ? "lb" : toF ? "°F" : d.unit
        let transform: (Double) -> Double = minutes ? { $0 / 60 }
            : d.unit == "%" && Self.fractionKeys.contains(d.key) ? { $0 <= 1 ? $0 * 100 : $0 }
            : pounds ? UnitFormatter.kgToPounds

            : toF ? { VitalBands.isAbsoluteSkinTemp($0) ? UnitFormatter.celsiusToFahrenheit($0) : UnitFormatter.celsiusDeltaToFahrenheit($0) }
            : { $0 }
        self.init(id: d.id, title: d.title, short: d.title, unit: unit, decimals: minutes ? 1 : d.decimals,
                  higherIsBetter: d.higherIsBetter, zones: norms?.zones ?? [], scale: norms?.scale,
                  about: d.description ?? String(localized: "\(d.title.noopLocalized), from \(NoopMarkers.sourceLabel(d).noopLocalized)."),
                  value: { _ in nil }, isDuration: minutes,
                  series: .init(key: d.key, source: d.source, transform: transform),
                  zoneCaption: norms?.caption)
    }
}

enum NoopMetricRange: String, CaseIterable, Identifiable {
    case month = "30D", quarter = "3M", half = "6M", year = "1Y", twoYears = "2Y", fiveYears = "5Y", all = "All"
    var id: String { rawValue }

    var days: Int {
        switch self {
        case .month: 30; case .quarter: 91; case .half: 182; case .year: 365
        case .twoYears: 730; case .fiveYears: 1826; case .all: 36_500
        }
    }
    static let standard: [NoopMetricRange] = [.month, .quarter, .half, .year]
    static let lab: [NoopMetricRange] = [.year, .twoYears, .fiveYears, .all]
}

struct NoopMetricSheet: View {
    let metrics: [NoopMetric]
    @State var selectedID: String
    @Environment(Repository.self) private var repo
    @Environment(\.dismiss) private var dismiss
    @Environment(\.noopInSheet) private var inSheet
    @EnvironmentObject private var coach: AICoachEngine
    @Environment(\.noopNavigation) private var appNavigation

    @State private var sveaChatOpen = false

    @State private var days: [DailyMetric] = []
    @State private var range: NoopMetricRange = .month
    @State private var offset = 0
    @State private var picked: Date?

    @State private var seriesPoints: [NoopMetricPoint] = []

    @State private var allReadings = false

    @State private var anchor: Date?
    @State private var choosingDay = false

    @State private var collapse: CGFloat = 0

    @State private var pinned = false

    @State private var rhinoCounts: [String: Int] = [:]
    @State private var rhinoTotals: [String: Int] = [:]
    @State private var readiness: NoopHRVReadiness?

    @State private var debtRecord: NoopRestRecord?

    @State private var patterns: [PersonalInsight] = []

    private var isDebt: Bool { metric.series?.key == "sleep_debt_min" }

    private var isLab: Bool { metric.id.hasPrefix("lab.") }

    private var metric: NoopMetric {
        let m = metrics.first { $0.id == selectedID } ?? metrics[0]
        return m.id == NoopMetric.skinTemp.id && skinAbsolute ? .skinTempAbsolute : m
    }

    @State private var skinAbsolute = false

    private var own: NoopAccent { NoopAccent(fill: metric.hue) }

    private var all: [NoopMetricPoint] {
        if metric.points != nil || (metric.series != nil && !seriesPoints.isEmpty) { return seriesPoints }

        return days.compactMap { d in
            guard let v = metric.value(d), let date = Self.dayFormatter.date(from: d.day) else { return nil }
            return NoopMetricPoint(date: date, value: v)
        }.sorted { $0.date < $1.date }
    }

    private var window: ClosedRange<Date> {
        let cal = Calendar.current
        let end = cal.date(byAdding: .day, value: -range.days * offset, to: cal.startOfDay(for: anchor ?? Date())) ?? Date()
        var start = cal.date(byAdding: .day, value: -(range.days - 1), to: end) ?? end

        if range == .all, let first = all.first?.date {
            start = min(cal.date(byAdding: .day, value: -30, to: cal.startOfDay(for: first)) ?? first,
                        cal.date(byAdding: .day, value: -364, to: end) ?? end)
        }
        return start...end.addingTimeInterval(86_399)
    }

    private var shown: [NoopMetricPoint] { all.filter { window.contains($0.date) } }

    private var normal: NoopMetricNormal? {
        if isLab { return nil }
        let anchor = shown.last?.date ?? all.last { $0.date <= window.upperBound }?.date ?? window.upperBound
        let cutoff = Calendar.current.date(byAdding: .day, value: -30, to: anchor) ?? anchor
        return NoopMetricNormal(all.filter { $0.date > cutoff && $0.date <= anchor }.map(\.value))
    }

    private var focus: NoopMetricPoint? {
        if let picked, let p = shown.min(by: { abs($0.date.timeIntervalSince(picked)) < abs($1.date.timeIntervalSince(picked)) }) { return p }
        return shown.last
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: NoopSpace.l, pinnedViews: [.sectionHeaders]) {
                hero

                    .opacity(1 - collapse)
                    .scaleEffect(1 - 0.05 * collapse, anchor: .topLeading)
                    .blur(radius: 4 * collapse)
                    .noopSheetEntrance(0)
                if metrics.count > 1 { chips.noopSheetEntrance(1) }
                chartCard.noopSheetEntrance(2)
                if metric.id == "hrv" || metric.id == "recovery" {
                    rhinoQuality
                }
                if metric.id == NoopMetric.hrv.id, let readiness { NoopHRVReadinessCard(readiness: readiness).noopSheetEntrance(3) }

                Section {
                    Group {
                        if !metric.zones.isEmpty { zonesCard }
                        if isDebt, let debtRecord, !shown.isEmpty { debtFigures(debtRecord) }
                        if isLab { labChangeCard } else { trendsCard }

                        if !all.isEmpty { readingsCard }
                        if let guidance = metric.guidance { NoopMetricGuidanceCard(guidance: guidance, origin: metric.title) }
                        if let key = metric.ageKey, !NoopMetricHowTo.improve(key).isEmpty { improveCard(key) }
                        if let speed = metric.ageKey.flatMap(NoopMetricHowTo.speed) ?? labSpeed { speedCard(speed) }
                        if let report = metric.report, !report.pages.isEmpty { NoopLabReportLink(report: report) }
                        if !patterns.isEmpty { patternsCard }
                        aboutCard
                    }
                    .noopSheetEntrance(4)
                } header: {
                    NoopMetricRangeBar(range: $range, offset: $offset, canGoBack: canGoBack, options: metric.ranges,
                                       anchored: anchor != nil, calendar: { choosingDay = true })
                        .padding(.vertical, NoopSpace.xs)
                        .background {
                            if pinned {

                                ZStack {
                                    NoopHTMLColor.canvas
                                    if inSheet { own.fill.opacity(0.195) }
                                }
                                    .padding(.horizontal, -NoopSpace.l)
                                    .mask(LinearGradient(stops: [.init(color: .black, location: 0.75), .init(color: .clear, location: 1)],
                                                         startPoint: .top, endPoint: .bottom))
                                    .padding(.top, -200)
                            }
                        }
                        .onGeometryChange(for: Bool.self) { $0.frame(in: .scrollView).minY <= 1 } action: { pinned = $0 }
                }
            }
            .padding(.horizontal, NoopSpace.l)
            .padding(.top, NoopSpace.s)

            .padding(.bottom, hasSvea ? NoopSpace.xxl + 48 : NoopSpace.xxl)
        }
        .scrollIndicators(.hidden)
        .overlay(alignment: .bottom) {
            if hasSvea { svea }
        }
        .animation(NoopMotion.swap, value: trendLine?.text)
        .modifier(NoopScrollCollapse(collapse: $collapse))
        .noopSheetHeader {
            NoopSheetHeader(title: metric.title) { dismiss() }
        }

        .background(NoopCanvasFill())
        .background {
            if inSheet {
                ZStack {

                    NoopHTMLColor.canvas
                    LinearGradient(colors: [own.fill.opacity(0.20), own.fill.opacity(0.07)], startPoint: .top, endPoint: .bottom)
                }
                .ignoresSafeArea()
            }
        }
        .environment(\.noopAccent, own)
        .animation(NoopMotion.swap, value: selectedID)
        .sheet(isPresented: $sveaChatOpen) {
            if let appNavigation {
                NoopSveaCoach(navigation: appNavigation)
                    .environment(\.noopSveaInSheet, true)
                    .environment(repo)
                    .presentationBackground(NoopHTMLColor.canvas)
                    .presentationCornerRadius(32)
            }
        }
        .sheet(isPresented: $choosingDay) {
            NoopMetricDayPicker(anchor: $anchor, range: range, earliest: all.first?.date)
                .noopFloatingSheet(height: 520)
        }
        .task(id: "\(repo.refreshSeq)|\(selectedID)") { await load() }
        .onChange(of: selectedID) { _, _ in picked = nil; openOnLatest() }
        .onChange(of: range) { _, _ in picked = nil; offset = 0 }
        .onChange(of: offset) { _, _ in picked = nil }
        .onChange(of: anchor) { _, _ in picked = nil; offset = 0 }

        .onChange(of: all, initial: true) { _, points in
            if let screen = CoachScreenContext.measure(metric, points: points) { coach.lastScreen = screen }
        }
    }

    private var canGoBack: Bool {
        guard let first = all.first?.date else { return false }
        return first < window.lowerBound
    }

    private var hero: some View {
        let status = focus.flatMap { statusText($0.value) }
        return NoopMetricHero(
            value: focus.map { metric.format($0.value) } ?? "—",
            unit: focus == nil || metric.shownUnit.isEmpty ? nil : metric.shownUnit,
            caption: focus.map { p in
                let date = p.date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).year())
                return p.source.map { "\(date) · \($0)" } ?? date
            }
                ?? "No readings in this period",
            comparison: debtLine,
            status: status,
            range: status == nil ? nil : heroRange(focus?.value),
            years: focus == nil ? nil : metric.ageKey.flatMap { NoopAgesYears.shared.byKey[$0] })
    }

    private func heroRange(_ v: Double?) -> String? {
        let unit = metric.unit == "%" ? "%" : ""
        if let v, let index = metric.zones.firstIndex(where: { $0.range.contains(v) }) {
            let zone = metric.zones[index]
            if index == 0 { return String(localized: "under \(metric.format(zone.range.upperBound))\(unit)") }
            if index == metric.zones.count - 1 { return String(localized: "\(metric.format(zone.range.lowerBound))\(unit) and over") }
            return "\(metric.format(zone.range.lowerBound))–\(metric.format(zone.range.upperBound))\(unit)"
        }
        return normal.map { "\(metric.format($0.low))–\(metric.format($0.high))\(unit)" }
    }

    private func statusText(_ v: Double) -> (text: String, color: Color)? {
        if let zone = metric.zones.first(where: { $0.range.contains(v) }) { return (zone.label, zone.color) }
        guard let normal else { return nil }
        switch normal.status(v) {
        case .within: return ("Normal range", NoopHTMLColor.green)
        case .below: return ("Below normal", tone(up: false))
        case .above: return ("Above normal", tone(up: true))
        }
    }

    private func tone(up: Bool) -> Color {
        guard let better = metric.higherIsBetter else { return NoopHTMLColor.blueLight }
        return up == better ? NoopHTMLColor.green : NoopHTMLColor.warm
    }

    private var chips: some View {
        ScrollView(.horizontal) {
            HStack(spacing: NoopSpace.xs) {
                ForEach(metrics) { m in
                    NoopChip(title: m.short, isOn: m.id == selectedID) { selectedID = m.id }
                }
            }
        }
        .scrollIndicators(.hidden)
        .scrollClipDisabled()
    }

    private var chartCard: some View {
        NoopMetricChart(points: shown, window: chartWindow, metric: metric, normal: normal, band: band, picked: $picked)
            .frame(height: 320)
            .padding(.top, NoopSpace.xs)
    }

    private var chartWindow: ClosedRange<Date> {

        if isLab { return window }
        guard let first = all.first?.date, first > window.lowerBound, first < window.upperBound else { return window }
        let start = Calendar.current.date(byAdding: .day, value: -1, to: Calendar.current.startOfDay(for: first)) ?? first
        return max(start, window.lowerBound)...window.upperBound
    }

    private var band: [NoopMetricBandPoint] {

        if isLab {

            guard let inRange = metric.zones.first(where: {
                $0.label == String(localized: "In range") || $0.label == String(localized: "Younger")
                    || (metric.id.hasPrefix("lab.") && NoopLabBand.isNormal($0))
            }) else { return [] }
            let low = max(inRange.range.lowerBound, metric.scale?.lowerBound ?? inRange.range.lowerBound)
            let high = min(inRange.range.upperBound, metric.scale?.upperBound ?? inRange.range.upperBound)
            return [.init(date: chartWindow.lowerBound, low: low, high: high),
                    .init(date: chartWindow.upperBound, low: low, high: high)]
        }
        let cal = Calendar.current
        return shown.compactMap { p in
            let cutoff = cal.date(byAdding: .day, value: -30, to: p.date) ?? p.date
            guard let n = NoopMetricNormal(all.filter { $0.date > cutoff && $0.date <= p.date }.map(\.value)) else { return nil }
            return NoopMetricBandPoint(date: cal.startOfDay(for: p.date).addingTimeInterval(43_200), low: n.low, high: n.high)
        }
    }

    private var zonesCard: some View {
        let reading = focus?.value
        let current = reading.flatMap { v in metric.zones.first { $0.range.contains(v) } }
        let lo = metric.scale?.lowerBound ?? metric.zones.first?.range.upperBound ?? 0
        let hi = metric.scale?.upperBound ?? metric.zones.last?.range.lowerBound ?? 100
        func at(_ v: Double) -> CGFloat { CGFloat((min(max(v, lo), hi) - lo) / max(hi - lo, 0.0001)) }
        return VStack(alignment: .leading, spacing: NoopSpace.s) {
            GeometryReader { geo in
                let w = geo.size.width
                ZStack(alignment: .topLeading) {
                    ForEach(Array(metric.zones.enumerated()), id: \.offset) { _, z in
                        let a = at(max(z.range.lowerBound, lo)), b = at(min(z.range.upperBound, hi))
                        let on = current?.label == z.label
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .fill(z.color.opacity(on ? 0.9 : 0.22))
                            .frame(width: max(4, (b - a) * w - 4), height: 18)
                            .offset(x: a * w + 2, y: 8)
                    }
                    if let reading {
                        Image(systemName: "triangle.fill")
                            .font(.system(size: 10))
                            .rotationEffect(.degrees(180))
                            .foregroundStyle(NoopHTMLColor.ink)
                            .offset(x: at(reading) * w - 5, y: 0)
                    }
                }
            }
            .frame(height: 28)
            GeometryReader { geo in
                ZStack(alignment: .topLeading) {
                    ForEach(Array(metric.zones.dropFirst().enumerated()), id: \.offset) { i, z in
                        let x = at(z.range.lowerBound) * geo.size.width
                        Text(zoneEdge(z.range.lowerBound, first: i == 0, last: i == metric.zones.count - 2))
                            .font(NoopHTMLFont.sans(NoopType.caption))
                            .monospacedDigit()
                            .foregroundStyle(NoopHTMLColor.copy)
                            .fixedSize()
                            .offset(x: min(max(0, x - 4), geo.size.width - 44))
                    }
                }
            }
            .frame(height: 18)

            (Text(current?.label ?? String(localized: "Range not known yet")).foregroundColor(current?.color ?? NoopHTMLColor.muted)
                .font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold))
             + Text(metric.zoneCaption.map { "  ·  " + Self.zoneAudience($0) } ?? "").foregroundColor(NoopHTMLColor.copy)
                .font(NoopHTMLFont.sans(NoopType.footnote)))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, NoopSpace.xxs)
        }
        .modifier(NoopMetricSection(flat: true))
    }

    static func zoneAudience(_ caption: String) -> String {
        let text = caption.noopLocalized
        for lead in ["Standardized ", "Recommended "] where text.hasPrefix(lead) { return String(text.dropFirst(lead.count)) }
        return text
    }

    private func zoneEdge(_ v: Double, first: Bool, last: Bool) -> String {
        let unit = metric.unit == "%" ? "%" : ""
        return metric.format(v) + unit
    }

    private var readingsCard: some View {
        let rows = Array(shown.reversed())
        return NoopMetricCard(title: "Readings", flat: true, eyebrow: true) {
            if rows.isEmpty {
                Text("No readings in this period").font(NoopHTMLFont.sans(NoopType.footnote)).foregroundStyle(NoopHTMLColor.copy)
            }
            VStack(spacing: 0) {
                ForEach(Array(rows.prefix(allReadings ? rows.count : 3).enumerated()), id: \.element.id) { index, p in
                    if index > 0 { Divider().overlay(NoopHTMLColor.border) }
                    HStack(alignment: .firstTextBaseline, spacing: NoopSpace.s) {
                        Text(p.date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)))
                            .foregroundStyle(NoopHTMLColor.copy)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text(metric.format(p.value) + (metric.shownUnit.isEmpty ? "" : metric.shownUnit == "%" ? "%" : " \(metric.shownUnit)"))
                            .monospacedDigit().foregroundStyle(NoopHTMLColor.ink)
                            .frame(maxWidth: .infinity, alignment: .center)

                        Text((p.source ?? "").noopLocalized)
                            .foregroundStyle(NoopHTMLColor.copy).lineLimit(2).multilineTextAlignment(.trailing)
                            .frame(maxWidth: .infinity, alignment: .trailing)
                    }
                    .font(NoopHTMLFont.sans(NoopType.subhead))
                    .frame(minHeight: 44)
                }
            }
            if rows.count > 3 {

                Button {
                    withAnimation(NoopMotion.arrive) { allReadings.toggle() }
                } label: {
                    Text(allReadings ? String(localized: "Show fewer") : String(localized: "Show all \(rows.count) readings"))
                        .font(NoopHTMLFont.sans(NoopType.caption))
                        .foregroundStyle(NoopHTMLColor.faint)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(NoopHTMLPressStyle())
            }
        }
    }

    private var labChangeCard: some View {
        let results = all
        return NoopMetricCard(title: "Since your last test", flat: true, eyebrow: true) {
            if results.count >= 2, let last = results.last {
                let previous = results[results.count - 2]
                let change = last.value - previous.value
                let word = change > 0 ? String(localized: "Up") : change < 0 ? String(localized: "Down") : String(localized: "No change")
                HStack(alignment: .firstTextBaseline, spacing: NoopSpace.xs) {
                    Text(word).font(NoopHTMLFont.sans(NoopType.body, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink)
                    if change != 0 {
                        Text("\(metric.format(abs(change))) \(metric.shownUnit)")
                            .font(NoopHTMLFont.sans(NoopType.body, weight: .semibold)).monospacedDigit()
                            .foregroundStyle(NoopHTMLColor.ink)
                    }
                }
                Text("From \(metric.format(previous.value)) on \(previous.date.formatted(.dateTime.day().month(.abbreviated).year())), across \(results.count) results.")
                    .font(NoopHTMLFont.sans(NoopType.footnote)).foregroundStyle(NoopHTMLColor.copy)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text("This is your first result. Your next report shows how it moved.")
                    .font(NoopHTMLFont.sans(NoopType.footnote)).foregroundStyle(NoopHTMLColor.copy)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var trendsCard: some View {
        NoopMetricTrendCard(points: all.filter { $0.date <= window.upperBound }, higherIsBetter: metric.higherIsBetter,
                            format: { metric.format($0) + (metric.shownUnit.isEmpty ? "" : (metric.shownUnit == "%" ? "%" : " \(metric.shownUnit)")) },
                            bounds: bounds, flat: true, eyebrow: true)
    }

    private var bounds: ClosedRange<Double>? {
        if let scale = metric.scale { return scale }
        if metric.unit == "%" { return 0...100 }
        return all.allSatisfy({ $0.value >= 0 }) ? 0...Double.greatestFiniteMagnitude : nil
    }

    private var debtLine: String? {
        guard isDebt, let need = debtRecord?.needMin, need > 0, let v = focus?.value else { return nil }
        let needText = NoopRestRecord.duration(need)
        return v < 1.0 / 6 ? String(localized: "No debt against your need of \(needText) a night")
                           : String(localized: "Behind your need of \(needText) a night")
    }

    private func debtFigures(_ record: NoopRestRecord) -> some View {
        let figures = record.debtFigures(in: chartWindow)
        return VStack(alignment: .leading, spacing: NoopSpace.s) {
            Text("This period")
                .font(NoopHTMLFont.sans(NoopType.body, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: NoopSpace.m), GridItem(.flexible())], alignment: .leading,
                      spacing: NoopSpace.m) {
                ForEach(figures, id: \.label) { f in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(f.label.noopLocalized)
                            .font(NoopHTMLFont.sans(NoopType.caption, weight: .medium)).foregroundStyle(NoopHTMLColor.copy)
                            .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                        Text(f.value.noopLocalized)
                            .font(NoopHTMLFont.outfit(NoopType.title3, weight: .medium)).monospacedDigit()
                            .foregroundStyle(NoopHTMLColor.ink)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .modifier(NoopMetricSection(flat: true))
    }

    static func aboutName(_ title: String) -> String {
        guard let first = title.split(separator: " ").first,
              first.dropFirst().allSatisfy(\.isLowercase) else { return title }
        return first.lowercased() + title.dropFirst(first.count)
    }

    private var labSpeed: NoopMetricHowTo.Speed? {
        isLab ? NoopMetricHowTo.labSpeed(String(metric.id.dropFirst("lab.".count))) : nil
    }

    private func improveCard(_ key: String) -> some View {
        NoopMetricCard(title: "How to improve", flat: true, eyebrow: true) {
            VStack(alignment: .leading, spacing: NoopSpace.m) {
                ForEach(NoopMetricHowTo.improve(key), id: \.title) { tip in
                    HStack(alignment: .firstTextBaseline, spacing: NoopSpace.s) {
                        Image(systemName: tip.symbol)
                            .font(.system(size: 20, weight: .regular))
                            .foregroundStyle(metric.hue)
                            .frame(width: 30)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(tip.title).font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink)

                            Text(tip.body).font(NoopHTMLFont.sans(NoopType.footnote)).foregroundStyle(NoopHTMLColor.muted)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
    }

    static let patternOutcome: [String: PersonalInsightsStore.Outcome] = [
        NoopMetric.recovery.id: .charge, NoopMetric.hrv.id: .hrv, NoopMetric.restingHR.id: .restingPulse,
        NoopMetric.deep.id: .deep, NoopMetric.rem.id: .rem, NoopMetric.asleep.id: .total,

        "sleep_deep_min": .deep, "sleep_rem_min": .rem, "sleep_total_min": .total,
    ]

    static func patternOutcome(for id: String) -> PersonalInsightsStore.Outcome? {
        patternOutcome[id] ?? id.split(separator: ":").last.flatMap { patternOutcome[String($0)] }
    }

    private var patternsCard: some View {
        NoopMetricCard(title: "What lines up with it", flat: true, eyebrow: true) {
            VStack(alignment: .leading, spacing: NoopSpace.m) {
                ForEach(patterns, id: \.input) { p in
                    HStack(alignment: .firstTextBaseline, spacing: NoopSpace.s) {
                        Image(systemName: p.delta < 0 ? "arrow.down" : "arrow.up")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(tone(up: p.delta > 0))
                            .frame(width: 30)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(p.input.noopLocalized).font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold))
                                .foregroundStyle(NoopHTMLColor.ink)
                            Text(Self.patternLine(p)).font(NoopHTMLFont.sans(NoopType.footnote)).foregroundStyle(NoopHTMLColor.muted)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                Text("From your own days. A link, not proof of cause.")
                    .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.muted)
            }
        }
    }

    static func patternLine(_ p: PersonalInsight) -> String {
        let size = PersonalInsight.format(abs(p.delta), unit: p.unit)
        let change = p.delta < 0 ? String(localized: "\(size) lower") : String(localized: "\(size) higher")
        let when = p.lag == 1 ? String(localized: "the next morning") : String(localized: "two mornings later")
        return String(localized: "\(change) \(when) · \(p.nWith) days with, \(p.nWithout) without")
    }

    private func speedCard(_ speed: NoopMetricHowTo.Speed) -> some View {
        NoopMetricCard(title: "How fast it changes", flat: true, eyebrow: true) {
            HStack(alignment: .center, spacing: NoopSpace.l) {
                Text(speed.headline).font(NoopHTMLFont.outfit(NoopType.title3, weight: .medium)).foregroundStyle(NoopHTMLColor.ink)
                    .fixedSize()
                VStack(spacing: NoopSpace.xs) {
                GeometryReader { geo in
                    let x = geo.size.width * min(max(speed.position / 2, 0), 1)
                    ZStack(alignment: .leading) {
                        Capsule().fill(NoopHTMLColor.border).frame(height: 4)
                        Capsule().fill(metric.hue.opacity(0.5)).frame(width: max(4, x), height: 4)
                        Circle().fill(metric.hue).frame(width: 12, height: 12).offset(x: max(0, min(x - 6, geo.size.width - 12)))
                    }
                    .frame(maxHeight: .infinity)
                }
                .frame(height: 12)
                .accessibilityHidden(true)
                HStack {
                    Text("Days"); Spacer(); Text("Weeks"); Spacer(); Text("Months")
                }
                .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.muted)
                .accessibilityHidden(true)
                }
            }
        }
    }

    private var aboutCard: some View {
        let why = metric.ageKey.flatMap(NoopMetricHowTo.why)
        return NoopMetricCard(title: "About \(Self.aboutName(metric.title))", flat: true, eyebrow: true) {
            VStack(alignment: .leading, spacing: NoopSpace.m) {

                if !metric.about.hasPrefix(metric.title + ", from ") {
                    Text(metric.about.noopLocalized).font(NoopHTMLFont.sans(NoopType.footnote)).foregroundStyle(NoopHTMLColor.inkSoft)
                        .lineSpacing(3).fixedSize(horizontal: false, vertical: true)
                }
                if why != nil || normal != nil {
                    HStack(alignment: .top, spacing: NoopSpace.m) {
                        if let why { stat(why.figure, why.per) }
                        if let normal {
                            stat("\(metric.format(normal.low))–\(metric.format(normal.high))\(metric.shownUnit.isEmpty ? "" : " " + metric.shownUnit)",
                                 String(localized: "your 30-day normal"))
                        }
                    }
                }
            }
        }
    }

    private func stat(_ value: String, _ caption: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(NoopHTMLFont.outfit(NoopType.title3, weight: .medium)).monospacedDigit().foregroundStyle(metric.hue)
                .lineLimit(1).minimumScaleFactor(0.7)
            Text(caption).font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var trendLine: (text: String, question: String)? {
        guard NoopAISwitches.companionOn, !isLab,
              let t = NoopMetricTrend.all(all.filter { $0.date <= window.upperBound }, spans: [30]).first,
              let change = t.change else { return nil }

        let name = metric.short.components(separatedBy: " (").first ?? metric.short

        if abs(change) < 0.01 {
            return (String(localized: "\(name) holding steady"),
                    String(localized: "My \(metric.title.lowercased()) has held steady over the last 30 days. What does that say, and what could improve it?"))
        }
        let up = change > 0
        return (up ? String(localized: "\(name) rising") : String(localized: "\(name) easing down"),
                up ? String(localized: "My \(metric.title.lowercased()) has been rising over the last 30 days. Why, and what should I do?")
                   : String(localized: "My \(metric.title.lowercased()) has been easing down over the last 30 days. Why, and what should I do?"))
    }

    private var noteFigures: String { NoopSveaSheetNote.figures(metric, points: all) }
    private var hasSvea: Bool {

        coach.proactiveLevel != .off && ((!noteFigures.isEmpty && NoopSveaSheetFloat.canWrite(coach)) || trendLine != nil)
    }

    private var svea: some View {
        NoopSveaSheetFloat(key: NoopSveaSheetNote.key(metric), label: metric.title, reading: metric.short, figures: noteFigures, folded: collapse > 0.5, fallback: trendLine,
                           open: { note in
            if appNavigation != nil {
                coach.openPageNote(note, label: metric.title)
                sveaChatOpen = true
            } else {
                dismiss()
                NotificationCenter.default.post(name: .noopOpenSveaNote, object: note, userInfo: ["origin": metric.title])
            }
        }, ask: { question in
            if appNavigation != nil {
                coach.newConversation(origin: metric.title)
                if let screen = coach.lastScreen, screen.label == metric.title { coach.screenContext = screen }
                coach.startSend(question)
                sveaChatOpen = true
            } else {
                dismiss()
                NotificationCenter.default.post(name: .noopAskSvea, object: question, userInfo: ["origin": metric.title])
            }
        })
        .padding(.bottom, NoopSpace.s)

        .background(alignment: .bottom) {
            LinearGradient(stops: [.init(color: .clear, location: 0),
                                   .init(color: NoopHTMLColor.canvas.opacity(0.7), location: 0.7)],
                           startPoint: .top, endPoint: .bottom)
                .frame(height: 90)
                .ignoresSafeArea(edges: .bottom)
                .allowsHitTesting(false)
        }
    }

    private var rhinoQuality: some View {
        let latest = rhinoTotals.keys.max()
        let selected = picked.map { Self.dayFormatter.string(from: $0) }
        let key = selected ?? latest ?? ""
        let a = rhinoCounts[key] ?? 0
        let n = rhinoTotals[key] ?? 0
        let ok = a >= 3 && a * 2 >= n
        let tint: Color = !ok ? .orange : (a * 5 >= n * 4 ? .green : .blue)
        return VStack(alignment: .leading, spacing: 10) {
            Label("HRV · Messqualität", systemImage: "waveform.path.ecg").font(.headline)
            if rhinoTotals[key] != nil && rhinoCounts[key] != nil {
                Text((selected == nil ? "Letzte Auswertung · " : "Auswertung · ") + key)
                    .font(.caption).foregroundStyle(.secondary)
                Text("\(a) von \(n) Fenstern nutzbar").font(.title3.bold()).monospacedDigit()
                ProgressView(value: Double(a), total: Double(max(n,1))).tint(tint)
                Text(ok ? "HRV berechnet" : "HRV ausgesetzt · zu wenig Daten").foregroundStyle(tint)
            } else {
                Text("Für diese Auswahl liegt keine lokale Fensterprüfung vor.")
            }
            Text("Je 5 Minuten. Mindestens 3 Fenster und die Hälfte aller geprüften Fenster müssen nutzbar sein. Der Anteil zeigt die Datenabdeckung, keine Messgenauigkeit.")
                .font(.footnote).foregroundStyle(.secondary)
            if metric.id == "recovery" {
                DisclosureGroup("Wie entsteht der Erholungswert?") {
                    Text("HRV und Ruhepuls werden mit deiner persönlichen Basis verglichen. Die HRV hat das größte Gewicht. Je nach Datenlage fließen Schlaf, Atmung, Hauttemperatur, Erholungsverlauf und Vortagesbelastung ein. Fehlende Faktoren verändern die Gewichtung. Importierte Werte können abweichen.")
                        .font(.footnote).padding(.top, 6)
                }
            }
        }.padding().background(.secondary.opacity(0.09), in: RoundedRectangle(cornerRadius: 18))
    }

    private func load() async {
        if metric.id == "hrv" || metric.id == "recovery" {
            let accepted = await repo.exploreSeries(key: "rhino_valid", source: Repository.whoopSource, fullHistory: true)
            let totals = await repo.exploreSeries(key: "rhino_total", source: Repository.whoopSource, fullHistory: true)
            guard !Task.isCancelled else { return }
            rhinoCounts = Dictionary(accepted.map { ($0.day, Int($0.value)) }, uniquingKeysWith: { _, b in b })
            rhinoTotals = Dictionary(totals.map { ($0.day, Int($0.value)) }, uniquingKeysWith: { _, b in b })
        }

        days = repo.days
        skinAbsolute = NoopMetric.skinLeadsAbsolute(days)
        let outcome = Self.patternOutcome(for: selectedID)?.rawValue
        patterns = outcome == nil ? [] : await repo.personalInsights().filter { $0.outcome == outcome }
        readiness = metrics.contains { $0.id == NoopMetric.hrv.id } ? NoopHRVReadiness.build(days: days) : nil
        if !metrics.contains(where: { $0.id == selectedID }), let first = metrics.first { selectedID = first.id }
        if let points = metric.points {
            seriesPoints = points()
            openOnLatest()
            if let fill = metric.fill {
                await fill(repo)
                if !Task.isCancelled { seriesPoints = points() }
            }
            return
        }

        if let s = metric.series, s.source == Repository.whoopSource, NoopMetricSheetRequest.joinedKeys.contains(s.key) {
            let combined = await repo.combinedSeries(key: s.key, fullHistory: true, dropUnmatched: true)
            if !combined.points.isEmpty {
                let strap = await repo.activeDeviceBrand() ?? String(localized: "Strap")
                seriesPoints = combined.points.compactMap { p in
                    Self.dayFormatter.date(from: p.day).map {
                        NoopMetricPoint(date: $0, value: s.transform(p.value),
                                        source: NoopMarkerStore.readingSource(p, strap: strap), ownScale: p.ownScale)
                    }
                }
                openOnLatest()
                return
            }
        }
        if let s = metric.series, let kind = NoopBodySeries.measure(source: s.source, key: s.key) {
            seriesPoints = await NoopBodySeries.daily(kind, repo: repo).compactMap { r in
                Self.dayFormatter.date(from: r.day).map { NoopMetricPoint(date: $0, value: s.transform(r.value), source: r.source) }
            }
        } else if let s = metric.series {
            let rows = await repo.exploreSeries(key: s.key, source: s.source, fullHistory: true)
            seriesPoints = rows.compactMap { r in Self.dayFormatter.date(from: r.day).map { NoopMetricPoint(date: $0, value: s.transform(r.value)) } }

            if seriesPoints.isEmpty, s.source == "my-whoop", let derived = await NoopRestRecord.derivedPoints(key: s.key, repo: repo) {
                seriesPoints = derived.map { NoopMetricPoint(date: $0.date, value: s.transform($0.value)) }
            }
            debtRecord = s.key == "sleep_debt_min" ? await NoopRestRecord.current(repo) : nil
        }
        openOnLatest()
    }

    private func openOnLatest() {
        guard let latest = all.last?.date else { return }
        let age = Calendar.current.dateComponents([.day], from: latest, to: Date()).day ?? 0
        offset = 0

        let oldest = metric.ranges == NoopMetricRange.lab
            ? Calendar.current.dateComponents([.day], from: all.first?.date ?? latest, to: Date()).day ?? age
            : age
        range = metric.ranges.first { $0.days > oldest } ?? metric.ranges.last ?? .year
    }

    static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = .current
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()
}

struct NoopMetricHero: View {
    let value: String
    var unit: String? = nil
    let caption: String
    var comparison: String? = nil
    var status: (text: String, color: Color)? = nil

    var range: String? = nil

    var trailing: String? = nil

    var years: Double? = nil

    @Environment(\.noopAccent) private var accent

    var body: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(value.noopLocalized)
                        .font(NoopHTMLFont.outfit(NoopType.title1 + 8, weight: .medium)).monospacedDigit()
                        .foregroundStyle(NoopHTMLColor.ink)
                        .contentTransition(.numericText())
                        .lineLimit(1).minimumScaleFactor(0.6)
                    if let unit {
                        Text(unit.noopLocalized).font(NoopHTMLFont.sans(NoopType.subhead, weight: .medium)).foregroundStyle(NoopHTMLColor.copy)
                    }
                }
                Text(caption.noopLocalized).font(NoopHTMLFont.sans(NoopType.footnote)).foregroundStyle(NoopHTMLColor.copy)
                if let comparison {
                    Text(comparison.noopLocalized).font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.muted)
                }
            }
            Spacer(minLength: NoopSpace.s)
            VStack(alignment: .trailing, spacing: 4) {
                if let status {

                    let word = Text(status.text.noopLocalized).font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold))
                        .foregroundStyle(status.color).lineLimit(1)
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: NoopSpace.xs) {
                            word
                            if let years, abs(years) >= 0.05 { NoopAgeYearsTag(years: years) }
                        }
                        VStack(alignment: .trailing, spacing: 4) {
                            word
                            if let years, abs(years) >= 0.05 { NoopAgeYearsTag(years: years) }
                        }
                    }
                } else if let years, abs(years) >= 0.05 {
                    NoopAgeYearsTag(years: years)
                }
                if let range {
                    HStack(spacing: 6) {
                        RoundedRectangle(cornerRadius: 2, style: .continuous).fill(accent.fill.opacity(0.25)).frame(width: 14, height: 10)
                        Text(range.noopLocalized).font(NoopHTMLFont.sans(NoopType.footnote, weight: .medium)).monospacedDigit()
                            .foregroundStyle(NoopHTMLColor.inkSoft)
                    }
                    .accessibilityLabel("Range \(range)")
                } else if let trailing {
                    Text(trailing.noopLocalized).font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
                        .multilineTextAlignment(.trailing)
                }
            }
        }
        .noopAnimation(NoopMotion.fadeShort, value: value)
    }
}

struct NoopMetricTrendCard: View {
    let points: [NoopMetricPoint]
    var higherIsBetter: Bool? = true

    var format: ((Double) -> String)? = nil

    var bounds: ClosedRange<Double>? = nil
    var flat = false

    var eyebrow = false

    var body: some View {
        let trends = NoopMetricTrend.all(points, spans: eyebrow ? [7, 30, 90] : [3, 7, 14, 30, 90])
        let lastDay = points.last?.date
        NoopMetricCard(title: format == nil ? "Trend" : "Trends analysis",
                       subtitle: format == nil
                         ? (lastDay.map { String(localized: "Your 7-day average up to \($0.formatted(.dateTime.day().month(.abbreviated))), against the same span before") }
                            ?? String(localized: "Your 7-day average, against the same span before"))
                         : eyebrow
                           ? lastDay.map { String(localized: "7-day averages · last reading \($0.formatted(.dateTime.day().month(.abbreviated)))") }
                           : lastDay.map { String(localized: "Last reading on \($0.formatted(.dateTime.day().month(.abbreviated).year()))") },
                       flat: flat, eyebrow: eyebrow) {
            if let format {
                headline(format)
                    .padding(.bottom, NoopSpace.xs)
            }
            VStack(spacing: 0) {
                ForEach(Array(trends.enumerated()), id: \.element.id) { i, t in
                    HStack(spacing: NoopSpace.s) {
                        Text("\(t.days)-day").font(NoopHTMLFont.sans(NoopType.footnote, weight: .medium)).foregroundStyle(NoopHTMLColor.ink)
                            .frame(width: 64, alignment: .leading)
                        changeLabel(t)
                        Spacer(minLength: NoopSpace.xs)
                        NoopSparkline(values: t.line,
                                      color: t.change.map { abs($0) < 0.01 ? NoopHTMLColor.muted : tone(up: $0 >= 0) } ?? NoopHTMLColor.muted)
                            .frame(width: 96, height: 28)
                    }
                    .frame(minHeight: 48)
                    .overlay(alignment: .top) {
                        if i > 0 { Rectangle().fill(NoopHTMLColor.border).frame(height: 0.5) }
                    }
                }
            }
            if format != nil, !eyebrow {
                Text("Based on 7-day rolling averages.")
                    .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.muted)
            }
        }
    }

    private func headline(_ format: (Double) -> String) -> some View {
        let recentWeek = points.suffix(7).map(\.value)
        let last = recentWeek.isEmpty ? nil : recentWeek.reduce(0, +) / Double(recentWeek.count)
        let projected = Self.projection(points).map { v in bounds.map { min(max(v, $0.lowerBound), $0.upperBound) } ?? v }
        return HStack(alignment: .top, spacing: 0) {
            stat(String(localized: "7-day average"), last.map(format) ?? "\u{2014}")
            Rectangle().fill(NoopHTMLColor.border).frame(width: 0.5, height: 48)
                .padding(.horizontal, NoopSpace.m)
            stat("30-day projection", projected.map(format) ?? "\u{2014}")
        }
    }

    static func projection(_ points: [NoopMetricPoint]) -> Double? {
        guard let end = points.last?.date,
              let start = Calendar.current.date(byAdding: .day, value: -30, to: end) else { return nil }

        var recent = points.filter { $0.date > start }
        if recent.count < 10, let wide = Calendar.current.date(byAdding: .day, value: -90, to: end) {
            recent = points.filter { $0.date > wide }
            guard recent.count >= 4 else { return nil }
        }
        let xs = recent.map { $0.date.timeIntervalSince(end) / 86_400 }, ys = recent.map(\.value)
        let mx = xs.reduce(0, +) / Double(xs.count), my = ys.reduce(0, +) / Double(ys.count)
        let sxx = xs.map { ($0 - mx) * ($0 - mx) }.reduce(0, +)
        guard sxx > 0 else { return my }
        let slope = zip(xs, ys).map { ($0 - mx) * ($1 - my) }.reduce(0, +) / sxx
        let value = my + slope * (30 - mx)
        let all = points.map(\.value)
        guard let lo = all.min(), let hi = all.max() else { return value }
        return min(max(value, lo - (hi - lo)), hi + (hi - lo))
    }

    private func stat(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label.replacingOccurrences(of: "  ", with: " "))
                .font(NoopHTMLFont.sans(NoopType.caption, weight: .medium)).foregroundStyle(NoopHTMLColor.copy)
                .lineLimit(1).minimumScaleFactor(0.8)
            Text(value.noopLocalized).font(NoopHTMLFont.outfit(NoopType.title2, weight: .medium)).monospacedDigit()
                .foregroundStyle(NoopHTMLColor.ink).lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func tone(up: Bool) -> Color {
        guard let better = higherIsBetter else { return NoopHTMLColor.blueLight }
        return up == better ? NoopHTMLColor.green : NoopHTMLColor.warm
    }

    @ViewBuilder
    private func changeLabel(_ t: NoopMetricTrend) -> some View {
        if let change = t.change, abs(change) < 0.01 {
            HStack(spacing: 6) {
                Image(systemName: "equal").font(.system(size: 11, weight: .bold)).foregroundStyle(NoopHTMLColor.canvas)
                    .frame(width: 20, height: 20).background(NoopHTMLColor.muted, in: Circle())
                Text("No change").font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold)).foregroundStyle(NoopHTMLColor.inkSoft)
            }
        } else if let change = t.change {
            let up = change >= 0
            HStack(spacing: 6) {
                Image(systemName: up ? "arrow.up" : "arrow.down")
                    .font(.system(size: 11, weight: .bold)).foregroundStyle(NoopHTMLColor.canvas)
                    .frame(width: 20, height: 20).background(tone(up: up), in: Circle())
                Text(amount(t, up: up))
                    .font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold)).monospacedDigit().foregroundStyle(NoopHTMLColor.ink)
            }
        } else {
            Text("Not enough data").font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.muted)
        }
    }

    private func amount(_ t: NoopMetricTrend, up: Bool) -> String {
        if let format, let d = t.delta { return (up ? "+" : "\u{2212}") + format(abs(d)) }
        return "\(up ? "+" : "\u{2212}")\(Int((abs(t.change ?? 0) * 100).rounded()))%"
    }
}

struct NoopMetricGuidance {
    let low: Bool
    let tips: [String]
    let urgent: Bool
    let retest: String?

    let question: String
}

extension Notification.Name {
    static let noopAskSvea = Notification.Name("noop.svea.ask")

    static let noopOpenSveaNote = Notification.Name("noop.svea.openNote")

    static let noopChangeWithSvea = Notification.Name("noop.svea.change")
}

struct NoopMetricGuidanceCard: View {
    let guidance: NoopMetricGuidance

    var origin: String? = nil
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NoopMetricCard(title: guidance.urgent ? "See a doctor" : "What moves it", flat: true, eyebrow: true) {
            VStack(alignment: .leading, spacing: NoopSpace.s) {
                if guidance.urgent {
                    Text(guidance.low
                         ? "This marker being low can matter. Show this result to a doctor soon rather than changing anything yourself."
                         : "This marker being high can matter. Show this result to a doctor soon rather than changing anything yourself.")
                        .font(NoopHTMLFont.sans(NoopType.footnote, weight: .medium)).foregroundStyle(NoopHTMLColor.warm)
                        .fixedSize(horizontal: false, vertical: true)
                }
                ForEach(guidance.tips, id: \.self) { tip in
                    HStack(alignment: .firstTextBaseline, spacing: NoopSpace.s) {

                        Circle().fill(NoopHTMLColor.green).frame(width: 5, height: 5)
                            .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + NoopType.footnote * 0.33 }
                        Text(tip.noopLocalized).font(NoopHTMLFont.sans(NoopType.footnote)).foregroundStyle(NoopHTMLColor.inkSoft)
                            .lineSpacing(3).fixedSize(horizontal: false, vertical: true)
                    }
                }
                if let retest = guidance.retest {
                    Text(retest.noopLocalized).font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
                }
                Text("General guidance, not medical advice. A doctor can tell you what this means for you.")
                    .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.muted)
                    .fixedSize(horizontal: false, vertical: true)
                if NoopAISwitches.companionOn {
                    NoopActionButton(title: String(localized: "Ask Svea about this"), systemImage: "bubble.left.and.text.bubble.right",
                                     variant: .secondary, size: .medium) {
                        dismiss()
                        NotificationCenter.default.post(name: .noopAskSvea, object: guidance.question,
                                                        userInfo: origin.map { ["origin": $0] })
                    }
                    .padding(.top, NoopSpace.xxs)
                }
            }
        }
    }
}

struct NoopMetricCard<Content: View>: View {
    let title: String
    var subtitle: String? = nil

    var flat = false

    var eyebrow = false
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: eyebrow ? NoopSpace.m : NoopSpace.s) {
            VStack(alignment: .leading, spacing: 2) {
                if eyebrow {
                    NoopSectionLabel(title)
                } else {
                    Text(title.noopLocalized).font(NoopHTMLFont.sans(NoopType.body, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink)
                }
                if let subtitle {
                    Text(subtitle.noopLocalized).font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
                }
            }
            content
        }
        .modifier(NoopMetricSection(flat: flat))
    }
}

struct NoopMetricSection: ViewModifier {
    let flat: Bool

    func body(content: Content) -> some View {
        if flat {
            content
                .padding(.top, NoopSpace.l)
                .frame(maxWidth: .infinity, alignment: .leading)
                .overlay(alignment: .top) { Rectangle().fill(NoopHTMLColor.borderStrong).frame(height: 0.5) }
        } else {
            content
                .padding(NoopSpace.m)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous).strokeBorder(NoopHTMLColor.border, lineWidth: 0.5))
        }
    }
}

struct NoopMetricRangeBar: View {
    @Binding var range: NoopMetricRange
    @Binding var offset: Int
    var canGoBack: Bool
    var options: [NoopMetricRange] = NoopMetricRange.standard

    var anchored = false

    var calendar: (() -> Void)? = nil

    var body: some View {
        HStack(spacing: NoopSpace.xs) {
            NoopIconButton(systemImage: "chevron.left", size: .small, label: "Earlier") { offset += 1 }
                .disabled(!canGoBack).opacity(canGoBack ? 1 : 0.35)
            NoopTabs(options: options.map { ($0.rawValue, $0) }, selection: $range)
            if let calendar {
                NoopIconButton(systemImage: anchored ? "calendar.badge.clock" : "calendar", size: .small,
                               label: "Choose a day", action: calendar)
            }
            NoopIconButton(systemImage: "chevron.right", size: .small, label: "Later") { offset -= 1 }
                .disabled(offset == 0).opacity(offset == 0 ? 0.35 : 1)
        }
        .sensoryFeedback(.selection, trigger: offset)
    }
}

struct NoopMetricDayPicker: View {
    @Binding var anchor: Date?
    let range: NoopMetricRange
    let earliest: Date?

    @Environment(\.dismiss) private var dismiss
    @State private var day = Date()

    private var span: String {
        let start = Calendar.current.date(byAdding: .day, value: -(range.days - 1), to: day) ?? day
        let f = Date.FormatStyle().day().month(.abbreviated)
        return String(localized: "Last \(range.rawValue): \(start.formatted(f)) – \(day.formatted(f.year()))")
    }

    var body: some View {
        VStack(spacing: NoopSpace.m) {
            DatePicker("Period ends", selection: $day, in: (earliest ?? .distantPast)...Date(), displayedComponents: .date)
                .datePickerStyle(.graphical)
                .tint(NoopHTMLColor.blueLight)
                .labelsHidden()
            Text(span.noopLocalized)
                .font(NoopHTMLFont.sans(NoopType.caption)).monospacedDigit()
                .foregroundStyle(NoopHTMLColor.copy)
                .contentTransition(.numericText())
                .noopAnimation(NoopMotion.reveal, value: span)
            NoopActionButton(title: "Done", variant: .secondary) {
                anchor = Calendar.current.isDateInToday(day) ? nil : day
                dismiss()
            }
            NoopActionButton(title: "Reset", variant: .plain, size: .small) {
                anchor = nil
                dismiss()
            }
        }
        .padding(.horizontal, NoopSpace.l)
        .padding(.bottom, NoopSpace.l)
        .onAppear { day = anchor ?? Date() }
        .sensoryFeedback(.selection, trigger: day)
    }
}

struct NoopScrollCollapse: ViewModifier {
    @Binding var collapse: CGFloat

    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content.onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y + $0.contentInsets.top } action: { _, y in
                collapse = min(max(y / 70, 0), 1)
            }
        } else {
            content
        }
    }
}

struct NoopSparkline: View {
    let values: [Double]
    let color: Color

    var body: some View {
        GeometryReader { geo in
            if values.count >= 2, let lo = values.min(), let hi = values.max() {
                let span = max(hi - lo, 0.0001)
                let pts = values.enumerated().map { i, v in
                    CGPoint(x: geo.size.width * CGFloat(i) / CGFloat(values.count - 1),
                            y: geo.size.height * (1 - CGFloat((v - lo) / span)) * 0.8 + geo.size.height * 0.1)
                }
                ZStack {
                    Path { p in
                        p.move(to: CGPoint(x: pts[0].x, y: geo.size.height))
                        pts.forEach { p.addLine(to: $0) }
                        p.addLine(to: CGPoint(x: pts.last!.x, y: geo.size.height))
                    }
                    .fill(LinearGradient(colors: [color.opacity(0.22), color.opacity(0)], startPoint: .top, endPoint: .bottom))
                    Path { p in p.addLines(pts) }
                        .stroke(color, style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
                }
            } else {
                Rectangle().fill(NoopHTMLColor.muted.opacity(0.5)).frame(height: 1.5)
                    .frame(maxHeight: .infinity)
            }
        }
        .accessibilityHidden(true)
    }
}

struct NoopMetricBandPoint: Identifiable {
    let date: Date
    let low: Double
    let high: Double
    var id: Date { date }
}

struct NoopMetricChart: View {
    let points: [NoopMetricPoint]
    let window: ClosedRange<Date>
    let metric: NoopMetric
    let normal: NoopMetricNormal?

    var band: [NoopMetricBandPoint] = []
    @Binding var picked: Date?

    @Environment(\.noopAccent) private var accent
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var drawn: CGFloat = 0

    private var average: Double? {
        points.isEmpty ? nil : points.map(\.value).reduce(0, +) / Double(points.count)
    }

    private var yDomain: ClosedRange<Double> {

        let values = points.map(\.value)

        let vs = (values + [normal?.low, normal?.high].compactMap { $0 } + band.flatMap { [$0.low, $0.high] })
            .filter(\.isFinite)
        guard let lo = vs.min(), let hi = vs.max() else { return 0...1 }
        let pad = max((hi - lo) * 0.12, abs(hi) * 0.02, 1)

        let floor = metric.isDuration ? 0 : metric.scale?.lowerBound ?? -.infinity

        let bottom = lo >= floor ? max(floor, lo - pad) : lo - pad
        return bottom...(hi + pad)
    }

    private var yTicks: [Double] {
        let span = yDomain.upperBound - yDomain.lowerBound
        return NoopChartAxis.yValues(yDomain).filter { $0 < yDomain.upperBound - span * 0.04 }
    }

    private func axisLabel(_ v: Double) -> String {
        metric.isDuration ? metric.format(v) : v.formatted(.number.precision(.fractionLength(0...1)))
    }

    var body: some View {
        if points.isEmpty {
            VStack(spacing: 6) {
                Text("No readings in this period").font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink)
                Text("Step back with the arrows, or choose a longer span.").font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            chart

                .mask(alignment: .leading) {
                    GeometryReader { g in
                        Rectangle().frame(width: reduceMotion ? g.size.width : g.size.width * drawn)
                    }
                }
                .opacity(reduceMotion ? Double(drawn) : 1)
                .onAppear { draw() }
                .onChange(of: metric.id) { _, _ in drawn = 0; draw() }
        }
    }

    private func draw() {
        withAnimation(reduceMotion ? NoopMotion.fadeShort : .easeOut(duration: 0.7)) { drawn = 1 }
    }

    private func dotColor(_ v: Double) -> Color {
        guard metric.zoneDots else { return accent.fill }
        return metric.zones.first { $0.range.contains(v) }?.color ?? accent.fill
    }

    private func midday(_ d: Date) -> Date { Calendar.current.startOfDay(for: d).addingTimeInterval(43_200) }

    static func switches(_ points: [NoopMetricPoint]) -> [NoopMetricPoint] {
        points.indices.dropFirst().compactMap { i in
            let a = points[i - 1], b = points[i]
            return (a.ownScale || b.ownScale) && a.source != b.source ? b : nil
        }
    }

    private var chart: some View {
        let sparse = points.count <= 45
        let last = points.last?.date
        let switches = Self.switches(points)
        return NoopChartZoomReader { zoom in Chart {
            if band.count >= 2 {
                ForEach(band) { b in
                    AreaMark(x: .value("Day", b.date), yStart: .value("Low", b.low), yEnd: .value("High", b.high),
                             series: .value("Band", "normal"))
                        .foregroundStyle(accent.fill.opacity(0.16))
                        .interpolationMethod(.monotone)
                }
            } else if let normal {
                RectangleMark(xStart: .value("Start", window.lowerBound), xEnd: .value("End", window.upperBound),
                              yStart: .value("Low", normal.low), yEnd: .value("High", normal.high))
                    .foregroundStyle(accent.fill.opacity(0.14))
            }
            NoopGapAwareLine(points: points.map { (date: midday($0.date), value: $0.value) },
                             tint: accent.fill, lineWidth: 2.2, breaks: Set(switches.map { midday($0.date) }))
            ForEach(switches) { p in
                RuleMark(x: .value("Switch", midday(p.date)))
                    .foregroundStyle(NoopHTMLColor.inkSoft.opacity(0.35))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))

                    .annotation(position: .trailing, alignment: .top, spacing: 4) {
                        Text("\((p.source ?? "").noopLocalized) from here")
                            .font(NoopHTMLFont.sans(NoopType.eyebrow, weight: .semibold))
                            .foregroundStyle(NoopHTMLColor.muted)
                            .lineLimit(1)
                            .padding(.top, NoopSpace.xxs)
                    }
                    .accessibilityLabel(Text("\((p.source ?? "").noopLocalized) from here, on its own scale"))
            }
            ForEach(points) { p in
                let isLast = p.date == last, isPicked = p.date == picked
                if sparse || isPicked || isLast {
                    PointMark(x: .value("Day", midday(p.date)), y: .value(metric.short, p.value))
                        .symbol {
                            let size: CGFloat = isPicked || isLast ? 14 : 8
                            Circle()
                                .fill(NoopHTMLColor.canvas)
                                .overlay(Circle().strokeBorder(isPicked || isLast ? NoopHTMLColor.ink : dotColor(p.value),
                                                               lineWidth: isPicked || isLast ? 3 : 1.8))
                                .frame(width: size, height: size)
                                .shadow(color: isLast ? accent.fill.opacity(0.7) : .clear, radius: 6)
                        }
                }
            }
            if let average {
                RuleMark(y: .value("Average", average))
                    .foregroundStyle(accent.fill.opacity(0.6))
                    .lineStyle(StrokeStyle(lineWidth: 1.2, dash: [2, 4]))
                    .annotation(position: .overlay, alignment: .center) {
                        Text("Avg \(metric.format(average))\(metric.unit == "%" ? "%" : "")")
                            .font(NoopHTMLFont.sans(NoopType.eyebrow, weight: .semibold)).monospacedDigit()
                            .foregroundStyle(NoopHTMLColor.canvas)
                            .padding(.horizontal, 9).padding(.vertical, 4)
                            .background(accent.fill, in: Capsule())
                    }
            }
            if let picked {
                RuleMark(x: .value("Picked", picked, unit: .day))
                    .foregroundStyle(NoopHTMLColor.inkSoft.opacity(0.4))
                    .lineStyle(StrokeStyle(lineWidth: 1))
            }
        }
        .chartXScale(domain: window.lowerBound...window.upperBound)
        .chartYScale(domain: yDomain)
        .clipped()
        .chartYAxis {
            AxisMarks(position: .trailing, values: yTicks) { v in
                AxisGridLine().foregroundStyle(Color.white.opacity(0.06))
                AxisValueLabel { Text(v.as(Double.self).map(axisLabel) ?? "") }
                    .font(NoopHTMLFont.sans(NoopType.eyebrow))
                    .foregroundStyle(zoom > 1.001 ? Color.clear : NoopHTMLColor.muted)
            }
        }
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: NoopChartAxis.ticks(4, zoom))) { _ in
                AxisValueLabel(format: .dateTime.day().month(.abbreviated))
                    .font(NoopHTMLFont.sans(NoopType.eyebrow)).foregroundStyle(NoopHTMLColor.muted)
            }
        }
        .chartOverlay { proxy in
            NoopPinnedYAxisLabels(proxy: proxy, values: yTicks) { axisLabel($0) }
            GeometryReader { geo in
                Rectangle().fill(.clear).contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0)
                        .onChanged { g in
                            guard let frame = proxy.plotFrame else { return }
                            let x = g.location.x - geo[frame].origin.x
                            if let d: Date = proxy.value(atX: x) {
                                let near = points.min { abs($0.date.timeIntervalSince(d)) < abs($1.date.timeIntervalSince(d)) }
                                if near?.date != picked { picked = near?.date }
                            }
                        })
            }
        }
        .sensoryFeedback(.selection, trigger: picked)
        }
        .noopChartZoom()
    }
}

extension NoopMetric {

    var ageKey: String? {
        switch id {
        case "hrv": return "hrv"
        case "rhr": return "rhr"
        case "asleep": return "sleep"
        default: break
        }
        switch series?.key {
        case "hrv": return "hrv"
        case "rhr": return "rhr"
        case "sleep_total_min": return "sleep"
        case "sleep_consistency": return "consistency"
        case "steps": return "steps"
        case "vo2max_est": return "vo2max"
        case "body_fat", "scale_body_fat": return "bodyfat"
        default: return nil
        }
    }
}

enum NoopMetricHowTo {
    struct Tip { let symbol: String; let title: String; let body: String }

    struct Speed { let headline: String; let position: Double }

    struct Why { let figure: String; let per: String }

    static func improve(_ key: String) -> [Tip] {
        switch key {
        case "rhr": [
            Tip(symbol: "figure.run", title: String(localized: "Easy cardio most days"), body: String(localized: "30–45 minutes at a talking pace.")),
            Tip(symbol: "wineglass", title: String(localized: "Nothing heavy before bed"), body: String(localized: "No alcohol or big meals 3 h before.")),
            Tip(symbol: "bed.double", title: String(localized: "Keep a steady bedtime"), body: String(localized: "Short or late nights raise it."))]
        case "hrv": [
            Tip(symbol: "chart.line.flattrend.xyaxis", title: String(localized: "Keep training load steady"), body: String(localized: "An easy day after every hard one.")),
            Tip(symbol: "wineglass", title: String(localized: "Less alcohol in the evening"), body: String(localized: "Even two drinks lower it all night.")),
            Tip(symbol: "moon", title: String(localized: "Sleep a full, regular night"), body: String(localized: "Same bedtime, 7–8 hours asleep."))]
        case "vo2max": [
            Tip(symbol: "bolt.heart", title: String(localized: "One interval session a week"), body: String(localized: "4 × 4 min hard, 3 min easy between.")),
            Tip(symbol: "figure.outdoor.cycle", title: String(localized: "Two or three long, easy sessions"), body: String(localized: "45 minutes or more at a talking pace.")),
            Tip(symbol: "scalemass", title: String(localized: "Less body fat helps too"), body: String(localized: "It is counted per kg of body weight."))]
        case "sleep": [
            Tip(symbol: "bed.double", title: String(localized: "Protect 8 hours in bed"), body: String(localized: "Time in bed sets how much you sleep.")),
            Tip(symbol: "alarm", title: String(localized: "Same wake time every day"), body: String(localized: "Weekends too, within 30 minutes.")),
            Tip(symbol: "moon.stars", title: String(localized: "Cool, dark and quiet"), body: String(localized: "No light or noise keeps sleep deep."))]
        case "consistency": [
            Tip(symbol: "alarm", title: String(localized: "Wake at the same time"), body: String(localized: "Within the same 30 minutes, daily.")),
            Tip(symbol: "moon", title: String(localized: "Keep a steady bedtime"), body: String(localized: "Within an hour of your usual time.")),
            Tip(symbol: "sun.max", title: String(localized: "Morning daylight"), body: String(localized: "Go outside within an hour of waking."))]
        case "steps": [
            Tip(symbol: "fork.knife", title: String(localized: "Walk after meals"), body: String(localized: "10 minutes after each meal adds up.")),
            Tip(symbol: "phone", title: String(localized: "Walk while you talk"), body: String(localized: "Take calls and short trips on foot.")),
            Tip(symbol: "figure.walk", title: String(localized: "Aim for 7,000 to 11,000"), body: String(localized: "Gains stop at 11,000 a day."))]
        case "bodyfat": [
            Tip(symbol: "fork.knife", title: String(localized: "Eat enough protein"), body: String(localized: "About 1.6 g per kg of body weight.")),
            Tip(symbol: "dumbbell", title: String(localized: "Lift two or three times a week"), body: String(localized: "It keeps muscle while fat comes off.")),
            Tip(symbol: "tortoise", title: String(localized: "Lose slowly"), body: String(localized: "About 0.5 % of body weight a week."))]
        default: []
        }
    }

    static func speed(_ key: String) -> Speed? {
        switch key {
        case "rhr": Speed(headline: String(localized: "2–4 weeks"), position: 1)
        case "hrv": Speed(headline: String(localized: "4–8 weeks"), position: 1.3)
        case "vo2max": Speed(headline: String(localized: "6–12 weeks"), position: 1.5)
        case "sleep": Speed(headline: String(localized: "Tonight"), position: 0)
        case "consistency": Speed(headline: String(localized: "About a week"), position: 0.6)
        case "steps": Speed(headline: String(localized: "Today"), position: 0)
        case "bodyfat": Speed(headline: String(localized: "Weeks to months"), position: 1.6)
        default: nil
        }
    }

    static func labSpeed(_ key: String) -> Speed? {
        switch key {
        case "hba1c": Speed(headline: String(localized: "3 months"), position: 2)
        case "rdw", "rdw_sd", "mcv", "mch", "mchc", "rbc", "haemoglobin", "hematocrit":
            Speed(headline: String(localized: "3–4 months"), position: 2)
        case "ldl", "hdl", "non_hdl", "total_cholesterol", "triglycerides", "vldl", "custom_apob":
            Speed(headline: String(localized: "6–12 weeks"), position: 1.5)
        case "fasting_glucose", "insulin":
            Speed(headline: String(localized: "Day to day"), position: 0.2)
        case "crp": Speed(headline: String(localized: "1–2 weeks"), position: 0.8)
        case "vitamin_d": Speed(headline: String(localized: "2–3 months"), position: 1.9)
        case "ferritin", "iron", "transferrin_saturation", "tibc", "transferrin":
            Speed(headline: String(localized: "2–3 months"), position: 1.9)
        case "vitamin_b12", "folate": Speed(headline: String(localized: "1–3 months"), position: 1.8)
        case "albumin", "total_protein": Speed(headline: String(localized: "Weeks"), position: 1.2)
        case "creatinine", "egfr", "urea", "bun":
            Speed(headline: String(localized: "Day to day"), position: 0.3)
        case "alt", "ast", "ggt", "alp":
            Speed(headline: String(localized: "2–6 weeks"), position: 1.2)
        case "wbc", "lymphocytes", "neutrophils", "monocytes", "eosinophils", "basophils":
            Speed(headline: String(localized: "Days"), position: 0.3)
        case "tsh", "free_t4", "free_t3", "total_t3", "total_t4":
            Speed(headline: String(localized: "6–8 weeks"), position: 1.5)
        case "testosterone", "free_testosterone":
            Speed(headline: String(localized: "Hour to hour"), position: 0)
        default: nil
        }
    }

    static func why(_ key: String) -> Why? {
        func years(_ inputs: VitalityEngine.Inputs) -> String? {
            guard let c = VitalityEngine.contributions(inputs).first(where: { $0.key == key }) else { return nil }
            return abs(VitalityEngine.ageEffectYears(for: c)).formatted(.number.precision(.fractionLength(1))) + " yr"
        }
        switch key {
        case "rhr": return years(.init(chronoAge: 40, restingHR: 70, restingHRNorm: 60))
            .map { Why(figure: $0, per: String(localized: "per 10 bpm over your age norm")) }
        case "vo2max": return years(.init(chronoAge: 40, vo2max: 36.5, expectedVO2max: 40))
            .map { Why(figure: $0, per: String(localized: "per 3.5 ml/kg/min off your age norm")) }
        case "sleep": return years(.init(chronoAge: 40, sleepHours: 9))
            .map { Why(figure: $0, per: String(localized: "per hour outside 7–8 h")) }
        case "consistency": return years(.init(chronoAge: 40, sleepConsistency: 0.65))
            .map { Why(figure: $0, per: String(localized: "per 10 points off 75")) }
        case "hrv": return years(.init(chronoAge: 40, rmssd: 45, rmssdNorm: 50))
            .map { Why(figure: $0, per: String(localized: "per 10 % off your age norm")) }
        case "steps": return years(.init(chronoAge: 40, steps: 6000))
            .map { Why(figure: $0, per: String(localized: "per 1,000 steps a day off 7,000")) }
        case "bodyfat": return years(.init(chronoAge: 40, bodyFatPercent: 35, bodyFatReference: 25))
            .map { Why(figure: $0, per: String(localized: "per 10 points over the low-risk level")) }
        default: return nil
        }
    }
}
#endif
