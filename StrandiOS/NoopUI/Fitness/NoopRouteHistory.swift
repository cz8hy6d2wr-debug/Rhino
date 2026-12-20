#if os(iOS)
import SwiftUI
import Charts
import WhoopStore
import StrandAnalytics

struct NoopRouteHistory {
    struct Effort: Identifiable {
        let startTs: Int
        let seconds: Double
        let isThis: Bool
        var id: Int { startTs }
        var date: Date { Date(timeIntervalSince1970: TimeInterval(startTs)) }
    }

    let efforts: [Effort]

    var this: Effort? { efforts.first { $0.isThis } }
    var best: Effort? { efforts.min { $0.seconds < $1.seconds } }

    var rank: Int? { this.map { t in efforts.filter { $0.seconds < t.seconds }.count + 1 } }
    var average: Double { efforts.map(\.seconds).reduce(0, +) / Double(max(1, efforts.count)) }

    var rankLine: String {
        guard let rank else { return "" }
        if efforts.count == 1 { return "First time on this route" }
        switch rank {
        case 1: return "Your fastest on this route"
        case 2: return "Second fastest on this route"
        case 3: return "Third fastest on this route"
        default: return String(localized: "\(rank)th of \(efforts.count) on this route")
        }
    }

    static let minimumEarlier = 2

    @MainActor
    static func load(for row: WorkoutRow, repo: Repository) async -> NoopRouteHistory? {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--noop-match-sample") { return sample(for: row) }
        #endif
        guard let own = RouteStore.load(startTs: row.startTs, sport: row.sport) else { return nil }
        let rows = (await repo.workoutRows(days: 365))
            .filter { $0.sport.caseInsensitiveCompare(row.sport) == .orderedSame && $0.startTs != row.startTs }
        let candidates: [(row: WorkoutRow, polyline: String)] = rows.compactMap { r in
            RouteStore.load(startTs: r.startTs, sport: r.sport).map { (r, $0.polyline) }
        }
        guard candidates.count >= minimumEarlier else { return nil }
        let mine = own.polyline
        let matched: [WorkoutRow] = await Task.detached(priority: .utility) {
            let a = RouteMath.decode(mine).map { RouteMatch.Point(lat: $0.lat, lon: $0.lon) }
            return candidates.filter { c in
                RouteMatch.same(a, RouteMath.decode(c.polyline).map { RouteMatch.Point(lat: $0.lat, lon: $0.lon) })
            }.map(\.row)
        }.value
        guard matched.count >= minimumEarlier else { return nil }
        func seconds(_ r: WorkoutRow) -> Double { r.durationS ?? Double(r.endTs - r.startTs) }
        return NoopRouteHistory(efforts: (matched.map { Effort(startTs: $0.startTs, seconds: seconds($0), isThis: false) }
                                          + [Effort(startTs: row.startTs, seconds: seconds(row), isThis: true)])
                                    .sorted { $0.startTs < $1.startTs })
    }

    private static let feltKey = "noop.haptics.routeBestFelt"

    @MainActor func feelNewBest(row: WorkoutRow) {
        guard rank == 1, efforts.count > 1, Date().timeIntervalSince1970 - Double(row.startTs) < 3 * 86_400 else { return }
        let felt = UserDefaults.standard.array(forKey: Self.feltKey) as? [Int] ?? []
        guard !felt.contains(row.startTs) else { return }
        UserDefaults.standard.set(Array((felt + [row.startTs]).suffix(30)), forKey: Self.feltKey)
        NoopHaptics.play(.newBest)
    }

    #if DEBUG

    static func sample(for row: WorkoutRow) -> NoopRouteHistory {
        let this = row.durationS ?? Double(row.endTs - row.startTs)
        let past: [(days: Int, k: Double)] = [(58, 1.09), (44, 1.05), (31, 0.97), (19, 1.03), (8, 1.01)]
        return NoopRouteHistory(efforts: past.map { Effort(startTs: row.startTs - $0.days * 86_400, seconds: this * $0.k, isThis: false) }
                                + [Effort(startTs: row.startTs, seconds: this, isThis: true)])
    }
    #endif
}

struct NoopRouteHistoryCard: View {
    let history: NoopRouteHistory
    private let tint = NoopHTMLColor.blueLight

    var body: some View {
        NoopSessionCard {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    NoopSessionCardTitle(symbol: "point.topleft.down.to.point.bottomright.curvepath.fill", title: "On this route")
                    Spacer()
                    Text("\(history.efforts.count) runs").font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold))
                        .foregroundStyle(NoopHTMLColor.faint)
                }
                Text(history.rankLine.noopLocalized).font(NoopHTMLFont.outfit(NoopType.title3, weight: .medium))
                    .foregroundStyle(history.rank == 1 ? NoopHTMLColor.gold : NoopHTMLColor.ink)
                Chart {
                    ForEach(history.efforts) { e in
                        LineMark(x: .value("Date", e.date), y: .value("Time", e.seconds / 60))
                            .foregroundStyle(tint.opacity(0.35)).interpolationMethod(.monotone)
                        PointMark(x: .value("Date", e.date), y: .value("Time", e.seconds / 60))
                            .symbolSize(e.isThis ? 110 : 40)
                            .foregroundStyle(e.isThis ? tint : NoopHTMLColor.copy)
                    }
                    if let best = history.best {
                        RuleMark(y: .value("Best", best.seconds / 60))
                            .foregroundStyle(NoopHTMLColor.gold.opacity(0.6))
                            .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                    }
                }
                .chartYScale(domain: .automatic(includesZero: false, reversed: true))
                .chartXAxis {
                    AxisMarks(values: .automatic(desiredCount: 3)) { _ in
                        AxisValueLabel(format: .dateTime.day().month(.abbreviated))
                            .font(NoopHTMLFont.sans(NoopType.eyebrow)).foregroundStyle(NoopHTMLColor.faint)
                    }
                }
                .chartYAxis {
                    AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) { v in
                        AxisGridLine().foregroundStyle(NoopHTMLColor.border)
                        AxisValueLabel { if let m = v.as(Double.self) { Text(NoopEffortText.clock(m * 60)) } }
                            .font(NoopHTMLFont.sans(NoopType.eyebrow)).foregroundStyle(NoopHTMLColor.faint)
                    }
                }
                .frame(height: 130)
                HStack(spacing: 0) {
                    figure("This run", history.this?.seconds)
                    figure("Best", history.best?.seconds)
                    figure("Average", history.average)
                }
            }
        }
    }

    private func figure(_ label: String, _ s: Double?) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label.noopLocalized).font(NoopHTMLFont.sans(NoopType.footnote)).foregroundStyle(NoopHTMLColor.copy)
            Text(s.map(NoopEffortText.clock) ?? "—").font(NoopHTMLFont.outfit(NoopType.title3, weight: .medium))
                .foregroundStyle(NoopHTMLColor.ink).monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

#endif
