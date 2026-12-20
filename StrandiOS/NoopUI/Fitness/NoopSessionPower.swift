import SwiftUI
import Charts
import StrandAnalytics
import StrandImport
import WhoopStore

struct NoopSessionPower: View {
    let row: WorkoutRow

    @State private var summary: PowerAnalysis.Summary?
    @State private var bands: [PowerAnalysis.Band] = []
    @State private var critical: PowerAnalysis.CriticalPower?

    private static let minimumSeconds = 60
    private static let bandWidth = 25
    private static let tint = NoopHTMLColor.warm

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let summary {
                NoopSessionHeading(title: "Power")
                summaryCard(summary)
                if bands.count >= 2 { distributionCard.transition(.opacity) }
            }
        }
        .task(id: "\(row.startTs)|\(row.sport)") { await load() }
    }

    private func load() async {
        func readings(_ xs: [TCXExporter.SensorSample]) -> [PowerAnalysis.Reading] {
            xs.map { PowerAnalysis.Reading(ts: $0.ts, watts: Double($0.value)) }
        }
        var session = readings(await SessionExport.power(row))
        var history: [PowerAnalysis.Reading]?
        #if DEBUG

        if ProcessInfo.processInfo.arguments.contains("--noop-power-sample") {
            session = Self.sample(start: row.startTs, end: row.endTs)
            history = session + (0..<1200).map { PowerAnalysis.Reading(ts: row.startTs - 7 * 86_400 + $0, watts: 268) }
        }
        #endif
        guard let s = PowerAnalysis.summary(session), s.seconds >= Self.minimumSeconds else { return }
        noopWithAnimation(NoopMotion.fade) {
            summary = s
            bands = PowerAnalysis.distribution(session, width: Self.bandWidth)
        }
        var past = history ?? []
        if history == nil { past = readings(await SessionExport.power(row, lookbackDays: 90)) }
        let fit = PowerAnalysis.criticalPower(PowerAnalysis.bestEfforts(past))
        noopWithAnimation(NoopMotion.fade) { critical = fit }
    }

    #if DEBUG

    private static func sample(start: Int, end: Int) -> [PowerAnalysis.Reading] {
        stride(from: start, to: end, by: 2).map { ts in
            let t = ts - start
            let inRep = t >= 600 && (t - 600) % 300 < 180
            let wobble = Double((t * 7919) % 23) - 11
            return PowerAnalysis.Reading(ts: ts, watts: (inRep ? 320 : 195) + wobble)
        }
    }
    #endif

    private func summaryCard(_ s: PowerAnalysis.Summary) -> some View {
        NoopSessionCard {
            VStack(alignment: .leading, spacing: 14) {
                NoopSessionCardTitle(symbol: "bolt.fill", title: "Power")

                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 0) { figures(s) }
                    VStack(alignment: .leading, spacing: 12) { figures(s) }
                }
                if let critical {
                    Divider().overlay(NoopHTMLColor.border)
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text("Critical power").font(NoopHTMLFont.sans(NoopType.subhead, weight: .medium))
                                .foregroundStyle(NoopHTMLColor.ink)
                            if critical.isEstimate {
                                Text("estimate").font(NoopHTMLFont.sans(NoopType.eyebrow, weight: .semibold))
                                    .foregroundStyle(Self.tint)
                                    .padding(.horizontal, 7).frame(minHeight: 18)
                                    .background(Self.tint.opacity(0.13), in: Capsule())
                            }
                            Spacer()
                            HStack(alignment: .firstTextBaseline, spacing: 3) {
                                Text("\(Int(critical.watts.rounded()))")
                                    .font(NoopHTMLFont.outfit(NoopType.title3, weight: .medium))
                                    .foregroundStyle(NoopHTMLColor.ink).monospacedDigit()
                                Text("W").font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
                            }
                        }
                        Text(criticalLine(critical))
                            .font(NoopHTMLFont.sans(NoopType.footnote)).foregroundStyle(NoopHTMLColor.copy)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .transition(.opacity)
                }
            }
        }
    }

    private func criticalLine(_ c: PowerAnalysis.CriticalPower) -> String {
        let base = "The power you could hold for a long time, from your best 3 to 20 minute efforts in the last 90 days."
        return c.isEstimate ? base + String(localized: " A hard effort of 10 minutes or more makes it firmer.") : base
    }

    private var distributionCard: some View {
        let width = Self.bandWidth
        return NoopSessionCard {
            VStack(alignment: .leading, spacing: 14) {
                NoopSessionCardTitle(symbol: "chart.bar.fill", title: "Time at power")
                Chart {
                    ForEach(bands, id: \.low) { band in

                        RectangleMark(xStart: .value("From", Double(band.low) + 1.5),
                                      xEnd: .value("To", Double(band.low + width) - 1.5),
                                      yStart: .value("Minutes", 0.0),
                                      yEnd: .value("Minutes", Double(band.seconds) / 60))
                            .foregroundStyle(Self.tint.opacity(band.seconds > 0 ? 0.85 : 0))
                            .clipShape(RoundedRectangle(cornerRadius: 2, style: .continuous))
                    }
                    if let critical {
                        RuleMark(x: .value("Critical power", critical.watts))
                            .foregroundStyle(NoopHTMLColor.ink.opacity(0.6))
                            .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                            .annotation(position: .trailing, alignment: .top, spacing: 4) {
                                Text("CP").font(NoopHTMLFont.sans(NoopType.eyebrow, weight: .semibold))
                                    .foregroundStyle(NoopHTMLColor.copy)
                            }
                    }
                }
                .chartXScale(domain: Double(bands.first?.low ?? 0)...Double((bands.last?.low ?? 0) + width))
                .chartXAxis {

                    AxisMarks(values: .automatic(desiredCount: 3)) { value in
                        AxisValueLabel {
                            if let w = value.as(Double.self) { Text("\(Int(w)) W") }
                        }
                        .font(NoopHTMLFont.sans(NoopType.eyebrow)).foregroundStyle(NoopHTMLColor.faint)
                    }
                }
                .chartYAxis {
                    AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) { value in
                        AxisGridLine().foregroundStyle(NoopHTMLColor.border)
                        AxisValueLabel {
                            if let m = value.as(Double.self) { Text("\(Int(m.rounded())) min") }
                        }
                        .font(NoopHTMLFont.sans(NoopType.eyebrow)).foregroundStyle(NoopHTMLColor.faint)
                    }
                }
                .frame(height: 150)

                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                .accessibilityLabel("Minutes spent in each \(width) watt band")
            }
        }
    }

    @ViewBuilder private func figures(_ s: PowerAnalysis.Summary) -> some View {
        figure("Avg", s.average)
        figure("Weighted", s.weightedAverage)
        figure("Max", s.max)
    }

    private func figure(_ label: String, _ watts: Double?) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label.noopLocalized).font(NoopHTMLFont.sans(NoopType.footnote)).foregroundStyle(NoopHTMLColor.copy)
                .lineLimit(1).fixedSize()
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(watts.map { "\(Int($0.rounded()))" } ?? "—")
                    .font(NoopHTMLFont.outfit(NoopType.title2, weight: .medium)).foregroundStyle(NoopHTMLColor.ink)
                    .monospacedDigit()
                if watts != nil {
                    Text("W").font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
                }
            }
            .fixedSize()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}
