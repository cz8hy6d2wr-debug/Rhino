#if os(iOS)
import Charts
import StrandAnalytics
import SwiftUI
import WhoopStore

struct NoopStressDaySummary: Codable, Equatable {

    var average: Double?
    var low = 0, medium = 0, high = 0

    var awake: Double?
    var asleep: Double?
    var split: Bool? = nil
}

enum NoopStressMeasure: String, Identifiable, CaseIterable {
    case day, awake, asleep
    var id: String { rawValue }

    var title: String {
        switch self {
        case .day: "Stress"
        case .awake: "Awake stress"
        case .asleep: "Sleep stress"
        }
    }

    var chip: String {
        switch self {
        case .day: "Stress"
        case .awake: "Awake"
        case .asleep: "Asleep"
        }
    }

    var about: String {
        switch self {
        case .day: "Each scored hour's heart rate against your own calm daytime level, on a 0 to 3 scale. Under 1 is low, 2 and over is high."
        case .awake: "The same score for your waking hours only. Time you were moving is left out, because exertion is not stress."
        case .asleep: "The same score for the hours of the night. Low here means the night let your body settle."
        }
    }

    var symbol: String {
        switch self {
        case .day: "gauge.with.dots.needle.50percent"
        case .awake: "sun.max.fill"
        case .asleep: "moon.fill"
        }
    }

    var tint: Color {
        switch self {
        case .day: NoopStressPalette.medium
        case .awake: NoopHTMLColor.warm
        case .asleep: NoopHTMLColor.nightLight
        }
    }

    func value(_ s: NoopStressDaySummary) -> Double? {
        switch self {
        case .day: s.average
        case .awake: s.awake
        case .asleep: s.asleep
        }
    }

    func value(_ d: NoopStressDay) -> Double? {
        switch self {
        case .day: d.average
        case .awake: d.average(asleep: false)
        case .asleep: d.average(asleep: true)
        }
    }
}

@MainActor
final class NoopStressTrendStore: ObservableObject {
    static let shared = NoopStressTrendStore()

    @Published private(set) var days: [String: NoopStressDaySummary] = [:]

    @Published private(set) var progress: (done: Int, of: Int)?

    private let url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("NoopStressDays.json")
    private var filling = false
    #if DEBUG
    private let demo = ProcessInfo.processInfo.arguments.contains("--noop-stress-demo")
    #else
    private let demo = false
    #endif

    private init() {
        guard !demo, let data = try? Data(contentsOf: url) else { return }
        days = (try? JSONDecoder().decode([String: NoopStressDaySummary].self, from: data)) ?? [:]
    }

    static func key(back: Int) -> String {
        Repository.localDayKey(Calendar.current.date(byAdding: .day, value: -back, to: Date()) ?? Date())
    }

    func record(back: Int, day: NoopStressDay?) {
        guard back > 0, let (key, summary) = Self.summary(back: back, day: day) else { return }
        days[key] = summary
    }

    private static func summary(back: Int, day: NoopStressDay?) -> (String, NoopStressDaySummary)? {
        var summary = NoopStressDaySummary(average: day?.average, awake: day?.average(asleep: false),
                                           asleep: day?.average(asleep: true), split: true)
        if let bands = day?.bands, day?.average != nil {
            summary.low = bands.low
            summary.medium = bands.medium
            summary.high = bands.high
        }

        if summary.average == nil && back <= 3 { return nil }
        return (key(back: back), summary)
    }

    func fill(count: Int, repo: Repository) async {
        guard !filling else { return }

        let missing = (1...count).filter { back in
            days[Self.key(back: back)].map { $0.average != nil && $0.split != true } ?? true
        }
        guard !missing.isEmpty else { return }
        filling = true
        progress = (0, missing.count)
        defer { filling = false; progress = nil; save() }

        var scored: [String: NoopStressDaySummary] = [:]
        func publish(_ done: Int) {
            days.merge(scored) { $1 }
            scored = [:]
            progress = (done, missing.count)
        }
        for (i, back) in missing.enumerated() {
            if Task.isCancelled { publish(i); return }
            if let (key, summary) = Self.summary(back: back, day: await NoopStressHistory.score(back: back, repo: repo)) {
                scored[key] = summary
            }
            if i % 5 == 4 { publish(i + 1) }
            if i % 10 == 9 { save() }
        }
        publish(missing.count)
    }

    var today: NoopStressDaySummary?

    func points(_ m: NoopStressMeasure) -> [NoopMetricPoint] {
        var all = days
        if let today { all[Repository.localDayKey(Date())] = today }
        return all.compactMap { key, s in
            guard let v = m.value(s), let date = NoopMetricSheet.dayFormatter.date(from: key) else { return nil }
            return NoopMetricPoint(date: date, value: v)
        }.sorted { $0.date < $1.date }
    }

    private func save() {
        guard !demo, let data = try? JSONEncoder().encode(days) else { return }
        try? data.write(to: url, options: .atomic)
    }
}

enum NoopStressTrendView {
    struct Point: Identifiable {
        let date: Date
        let level: Double
        let high: Int
        var id: Date { date }
    }

    @MainActor
    static func daily(_ measure: NoopStressMeasure, range: Int, today: NoopStressDay,
                      store: NoopStressTrendStore) -> [Point] {
        let calendar = Calendar.current
        let todayStart = calendar.startOfDay(for: Date())
        var daily: [Point] = (1..<range).reversed().compactMap { back in
            guard let s = store.days[NoopStressTrendStore.key(back: back)], let v = measure.value(s),
                  let date = calendar.date(byAdding: .day, value: -back, to: todayStart) else { return nil }
            return Point(date: date, level: v, high: s.high)
        }
        if let v = measure.value(today) { daily.append(Point(date: todayStart, level: v, high: today.bands.high)) }
        return daily
    }

    static func normal(_ pts: [Point]) -> ClosedRange<Double>? {
        guard pts.count >= 7 else { return nil }
        let levels = pts.map(\.level)
        let mean = levels.reduce(0, +) / Double(levels.count)
        let sd = (levels.map { ($0 - mean) * ($0 - mean) }.reduce(0, +) / Double(levels.count)).squareRoot()
        return max(0, mean - sd)...min(3, mean + max(sd, 0.1))
    }
}

extension NoopMetric {

    static var stress: [NoopMetric] { NoopStressMeasure.allCases.map(stress) }

    static func stress(_ m: NoopStressMeasure) -> NoopMetric {
        NoopMetric(id: "stress." + m.rawValue, title: m.title, short: m.chip, unit: "", decimals: 1,
                   higherIsBetter: false,
                   zones: [.init(label: "Low", range: 0..<1, color: NoopStressPalette.low),
                           .init(label: "Medium", range: 1..<DaytimeStress.highBandFloor, color: NoopStressPalette.medium),
                           .init(label: "High", range: DaytimeStress.highBandFloor..<3.01, color: NoopStressPalette.high)],
                   scale: 0...3, about: m.about, value: { _ in nil },
                   points: { NoopStressTrendStore.shared.points(m) },
                   fill: { repo in await NoopStressTrendStore.shared.fill(count: 365, repo: repo) },
                   zoneDots: true)
    }
}

struct NoopStressTrendCards: View {
    let today: NoopStressDay
    @ObservedObject private var store = NoopStressTrendStore.shared
    @Environment(Repository.self) private var repo
    @State private var open: NoopMetricSheetRequest?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Trends").font(NoopHTMLFont.sans(NoopType.body, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink)
                Spacer()
                if let p = store.progress {
                    Text("Reading earlier days \(p.done) of \(p.of)")
                        .font(NoopHTMLFont.sans(NoopType.eyebrow)).foregroundStyle(NoopHTMLColor.faint).monospacedDigit()
                }
            }
            ForEach(NoopStressMeasure.allCases) { card($0) }
        }
        .task {
            store.today = NoopStressDaySummary(average: today.average, awake: today.average(asleep: false),
                                               asleep: today.average(asleep: true), split: true)
            await store.fill(count: 30, repo: repo)
        }
        .sheet(item: $open) { request in
            NoopMetricSheet(metrics: request.metrics, selectedID: request.selectedID)
                .environment(repo)
                .environment(\.noopAccent, NoopAccent(fill: NoopStressPalette.medium))
                .noopSheet()
        }
    }

    private func card(_ m: NoopStressMeasure) -> some View {
        let pts = NoopStressTrendView.daily(m, range: 30, today: today, store: store)
        let band = NoopStressTrendView.normal(pts)
        let latest = pts.last
        return Button { NoopHaptics.play(.tick); open = NoopMetricSheetRequest(metricID: "stress." + m.rawValue, group: "stress") } label: {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Image(systemName: m.symbol).font(.system(size: 13, weight: .semibold)).foregroundStyle(m.tint)
                        .frame(width: 26, height: 26).background(m.tint.opacity(0.16), in: Circle())
                    Text(m.title.noopLocalized).font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink)
                    Spacer()
                    NoopFixedChevron(direction: .right, color: NoopHTMLColor.chevronDim)
                }
                HStack(alignment: .bottom, spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        if let latest {
                            HStack(alignment: .firstTextBaseline, spacing: 6) {
                                Text(NoopStressPalette.shown(latest.level).formatted(.number.precision(.fractionLength(1))))
                                    .font(NoopHTMLFont.outfit(NoopType.title2, weight: .light)).monospacedDigit()
                                    .foregroundStyle(NoopHTMLColor.ink)
                                Text(NoopStressPalette.name(latest.level).noopLocalized)
                                    .font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold))
                                    .foregroundStyle(NoopStressPalette.color(latest.level))
                            }
                        } else {
                            Text("No data yet").font(NoopHTMLFont.outfit(NoopType.title3, weight: .light)).foregroundStyle(NoopHTMLColor.copy)
                        }
                        status(latest, band: band, count: pts.count)
                    }
                    Spacer(minLength: 0)
                    if pts.count >= 2 { spark(pts, band: band, tint: m.tint).frame(width: 150, height: 56) }
                }
            }
            .padding(16)
            .background(RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(LinearGradient(colors: [m.tint.opacity(0.12), NoopHTMLColor.card], startPoint: .topLeading, endPoint: .bottomTrailing)))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(m.tint.opacity(0.22), lineWidth: 0.5))
            .contentShape(Rectangle())
        }
        .buttonStyle(NoopHTMLPressStyle())
    }

    @ViewBuilder
    private func status(_ latest: NoopStressTrendView.Point?, band: ClosedRange<Double>?, count: Int) -> some View {
        let (text, color): (String, Color) = {
            guard let latest, let band else {
                return (count == 0 ? String(localized: "Fills in as days are scored")
                        : String(localized: "\(max(0, 7 - count)) more days to a normal range"), NoopHTMLColor.faint)
            }
            if latest.level > band.upperBound { return (String(localized: "Above your normal"), NoopStressPalette.high) }
            if latest.level < band.lowerBound { return (String(localized: "Below your normal"), NoopStressPalette.low) }
            return (String(localized: "Within your normal"), NoopHTMLColor.copy)
        }()
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(text).font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(color)
        }
    }

    private func spark(_ pts: [NoopStressTrendView.Point], band: ClosedRange<Double>?, tint: Color) -> some View {
        let levels = pts.map(\.level) + [band?.lowerBound, band?.upperBound].compactMap { $0 }
        let lo = levels.min() ?? 0, hi = levels.max() ?? 3
        let pad = max(0.15, (hi - lo) * 0.2)
        return Chart {
            if let band {
                RectangleMark(yStart: .value("Low", band.lowerBound), yEnd: .value("High", band.upperBound))
                    .foregroundStyle(tint.opacity(0.18))
            }
            ForEach(pts) { p in
                LineMark(x: .value("Day", p.date), y: .value("Stress", p.level))
                    .interpolationMethod(.monotone)
                    .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                    .foregroundStyle(NoopStressSheet.levelGradient(pts.map(\.level)))
            }
        }

        .chartYScale(domain: max(0, lo - pad)...min(3, hi + pad))
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .allowsHitTesting(false)
    }
}

#endif
