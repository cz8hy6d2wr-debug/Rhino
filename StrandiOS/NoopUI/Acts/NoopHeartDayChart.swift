#if os(iOS)
import Charts
import SwiftUI

struct NoopHeartDayChart: View {

    let dayPoints: [(ts: Int, bpm: Double, maxBpm: Double)]
    let start: Date?
    let end: Date
    let resting: Double?

    var past = false

    @Environment(Repository.self) private var repo
    @State private var fine: [(time: Date, bpm: Double)] = []

    private var points: [(time: Date, bpm: Double)] {
        !fine.isEmpty ? fine : dayPoints.map { (Date(timeIntervalSince1970: TimeInterval($0.ts)), $0.bpm) }
    }

    var body: some View {
        let points = points
        NoopSessionCard {
            VStack(alignment: .leading, spacing: 14) {
                NoopSessionCardTitle(symbol: "heart.fill", title: "Heart rate")
                if points.isEmpty {
                    Text(past ? "No heart rate was recorded this day."
                              : "No heart rate recorded yet today. The line fills in as the strap records.")
                        .font(NoopHTMLFont.sans(NoopType.footnote)).foregroundStyle(NoopHTMLColor.copy)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    figures(points.map(\.bpm))
                    chart(points)
                    if let resting {
                        Text("Dashes are your own resting line, \(Int(resting.rounded())) bpm")
                            .font(NoopHTMLFont.sans(NoopType.eyebrow)).foregroundStyle(NoopHTMLColor.faint)
                    }
                }
            }
        }
        .task(id: "\(start?.timeIntervalSince1970 ?? 0):\(dayPoints.count)") { await load() }
    }

    private func figures(_ values: [Double]) -> some View {
        let average = values.reduce(0, +) / Double(max(1, values.count))

        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 0) {
                figure("Avg", average); figure("Min", values.min() ?? 0); figure("Max", values.max() ?? 0)
            }
            VStack(alignment: .leading, spacing: 12) {
                figure("Avg", average); figure("Min", values.min() ?? 0); figure("Max", values.max() ?? 0)
            }
        }
    }

    private func figure(_ label: String, _ bpm: Double) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label.noopLocalized).font(NoopHTMLFont.sans(NoopType.footnote)).foregroundStyle(NoopHTMLColor.copy)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text("\(Int(bpm.rounded()))").font(NoopHTMLFont.outfit(NoopType.title2, weight: .medium))
                    .foregroundStyle(NoopHTMLColor.ink).monospacedDigit()
                Text("bpm").font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func chart(_ points: [(time: Date, bpm: Double)]) -> some View {
        let values = points.map(\.bpm) + (resting.map { [$0] } ?? [])
        let lo = max(30, (values.min() ?? 50) - 6), hi = (values.max() ?? 100) + 6
        let opens = start ?? points.first!.time
        let closes = max(end, points.last!.time, opens.addingTimeInterval(60))

        let margin = closes.timeIntervalSince(opens) * 0.015
        let first = opens.addingTimeInterval(-margin), last = closes.addingTimeInterval(margin)
        let dates = points.map(\.time)
        let tint = NoopHTMLColor.blue
        return NoopChartZoomReader { zoom in
            Chart {
                if let resting {
                    RuleMark(y: .value("Resting", resting))
                        .foregroundStyle(Color.white.opacity(0.28))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 4]))
                }
                if points.count > 1 {

                    NoopGapAwareLine(points: points.map { (date: $0.time, value: $0.bpm) }, tint: tint, floor: lo,
                                     minimumGap: NoopChartGaps.threshold(dates, minimum: 1200))
                }
                if let p = points.last {
                    PointMark(x: .value("Time", p.time), y: .value("bpm", p.bpm))
                        .symbol { Circle().fill(.white).frame(width: 7, height: 7).shadow(color: tint, radius: 5) }
                }
            }
            .chartYScale(domain: lo...hi)
            .chartXScale(domain: first...last)
            .chartPlotStyle { $0.clipped() }
            .chartYAxis {
                AxisMarks(position: .trailing, values: NoopChartAxis.yValues(lo...hi, count: 3)) { value in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [3, 4])).foregroundStyle(Color.white.opacity(0.08))
                    AxisValueLabel {
                        if let v = value.as(Double.self) {
                            Text("\(Int(v))").font(NoopHTMLFont.sans(NoopType.eyebrow)).foregroundStyle(NoopHTMLColor.faint)
                        }
                    }
                }
            }
            .chartXAxis {

                AxisMarks(values: Self.axisDates(opens, closes, count: NoopChartAxis.ticks(3, zoom))) { value in
                    AxisValueLabel(anchor: value.index == 0 ? .topLeading
                                   : value.index == value.count - 1 ? .topTrailing : .top,
                                   collisionResolution: .disabled) {
                        if let d = value.as(Date.self) { Text(AppClock.hourMinuteFormatter().string(from: d)) }
                    }
                    .font(NoopHTMLFont.sans(NoopType.eyebrow)).foregroundStyle(NoopHTMLColor.faint)
                }
            }
            .noopChart(x: Date.self, snap: dates, zoom: false) { x in
                points.first { $0.time == x }.map { p in
                    NoopChartReadout(value: "\(Int(p.bpm.rounded())) bpm",
                                     detail: AppClock.hourMinuteFormatter().string(from: p.time), y: p.bpm, tint: tint)
                }
            }
        }

        .noopChartZoom()
        .padding(.top, 30)
        .frame(height: 220)
    }

    static func axisDates(_ first: Date, _ last: Date, count: Int) -> [Date] {
        let span = last.timeIntervalSince(first)
        guard span > 0, count > 1 else { return [first] }
        return (0..<count).map { first.addingTimeInterval(span * Double($0) / Double(count - 1)) }
    }

    private func load() async {
        guard let start else { fine = []; return }
        let from = Int(start.timeIntervalSince1970), to = Int(end.timeIntervalSince1970)
        guard to > from else { return }
        let result = await repo.timelineSeries(metric: .hr, from: from, to: to, targetPoints: 360)
        guard !Task.isCancelled else { return }
        fine = result.points.map { ($0.date, $0.value) }
        #if DEBUG

        let args = CommandLine.arguments
        if fine.isEmpty, dayPoints.isEmpty, args.contains("--noop-sample-heart") {
            let count = args.firstIndex(of: "--noop-sample-heart-count").flatMap { args.indices.contains($0 + 1) ? Int(args[$0 + 1]) : nil }
                ?? max(1, (to - from) / 180)
            let step = count > 1 ? Double(to - from) / Double(count - 1) : 0
            fine = (0..<count).map { i in
                let t = Double(i) / Double(max(1, count - 1))
                return (Date(timeIntervalSince1970: Double(from) + step * Double(i)),
                        66 + 9 * sin(t * 9) + (t > 0.55 && t < 0.62 ? 58 : 0))
            }
        }
        #endif
    }
}
#endif
