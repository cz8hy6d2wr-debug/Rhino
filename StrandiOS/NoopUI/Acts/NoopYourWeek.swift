#if os(iOS)
import SwiftUI
import StrandAnalytics
import WhoopStore

struct NoopYourWeekPage: View {
    var navigation: NoopNavigation
    @Environment(Repository.self) private var repo
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false

    private static func tint(_ m: WeeklyMetric) -> Color {
        switch m {
        case .effort: NoopHTMLColor.amber
        case .rest: NoopHTMLColor.night
        case .rhr: NoopHTMLColor.blush
        case .hrv: NoopHTMLColor.aqua
        case .charge: NoopHTMLColor.green
        }
    }

    private static func higherIsBetter(_ m: WeeklyMetric) -> Bool? {
        switch m {
        case .rest, .hrv: true
        case .rhr: false
        case .effort, .charge: nil
        }
    }

    private static func label(_ m: WeeklyMetric) -> String {
        switch m {
        case .effort: "Effort"
        case .rest: "Sleep"
        case .rhr: "Resting heart rate"
        case .hrv: "HRV"
        case .charge: "Readiness"
        }
    }

    var body: some View {

        let digest = WeeklyDigestSource.digest(from: repo.days, anchorDay: Repository.localDayKey(Date()))
        let metrics = digest.metrics.filter { $0.metric != .charge && $0.thisWeek.n > 0 }
        let recap = AgesWeekRecap.load()
        let plan = AgesTargets.shared.snapshot
        let nights = nightsThisWeek

        NoopUtilityPage(back: "Trends", title: "Your week",
                        lead: "This week against last, in your own numbers. A day without a reading is left out, not counted as zero.",
                        navigation: navigation, fallback: .trends) {
            if let recap {
                bodyAgeCard(recap)
            }
            NoopHTMLCard(radius: 22, padding: 16) {
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        NoopSectionLabel("This week against last")
                        Spacer()
                        Text("\(digest.daysWithData) of 7 days").font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.faint)
                    }
                    if metrics.isEmpty {
                        Text("Nothing measured this week yet.").font(NoopHTMLFont.sans(NoopType.footnote)).foregroundStyle(NoopHTMLColor.copy)
                    }
                    ForEach(Array(metrics.enumerated()), id: \.offset) { i, m in
                        metricRow(m, index: i)
                    }
                }
            }
            if !plan.isEmpty {
                NoopHTMLCard(radius: 22, padding: 16) {
                    VStack(alignment: .leading, spacing: 14) {
                        NoopSectionLabel("Your plan")
                        ForEach(plan) { t in
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text(t.name.noopLocalized).font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold))
                                    Spacer()
                                    Text(t.reached ? "Reached" : "\(Int((t.progress * 100).rounded()))%")
                                        .font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold)).foregroundStyle(NoopHTMLColor.green)
                                        .monospacedDigit()
                                }
                                GeometryReader { g in
                                    ZStack(alignment: .leading) {
                                        Capsule().fill(Color.white.opacity(0.07))
                                        Capsule().fill(LinearGradient(colors: [NoopHTMLColor.aqua, NoopHTMLColor.green],
                                                                      startPoint: .leading, endPoint: .trailing))
                                            .frame(width: max(6, g.size.width * (shown ? t.progress : 0)))
                                    }
                                }
                                .frame(height: 6)
                                Text("\(t.nowText) now, target \(t.targetText)").font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
                            }
                        }
                    }
                }
            }
            if let longest = nights.max(by: { $0.minutes < $1.minutes }), let shortest = nights.min(by: { $0.minutes < $1.minutes }),
               nights.count >= 2 {
                NoopHTMLCard(radius: 22, padding: 16) {
                    VStack(alignment: .leading, spacing: 12) {
                        NoopSectionLabel("Nights")
                        HStack(spacing: 10) {
                            nightTile("Longest", longest, NoopHTMLColor.night)
                            nightTile("Shortest", shortest, NoopHTMLColor.warm)
                        }
                    }
                }
            }
            ShareLink(item: shareText(metrics: metrics, recap: recap)) {
                Label("Share your week", systemImage: "square.and.arrow.up")
                    .font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold))
                    .foregroundStyle(NoopHTMLColor.ink)
                    .frame(maxWidth: .infinity).frame(minHeight: 50)
                    .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: NoopRadius.control, style: .continuous))
            }
            .buttonStyle(NoopHTMLPressStyle())
            NoopUtilityNote(text: "A comparison on fewer than three days a side is marked rough. Readings, not a diagnosis.")
        }
        .onAppear {
            if reduceMotion { shown = true } else { withAnimation(.spring(duration: 0.8, bounce: 0).delay(0.2)) { shown = true } }
        }
    }

    private func bodyAgeCard(_ recap: AgesWeekRecap) -> some View {
        let down = recap.change < 0
        let tone = abs(recap.change) < 0.05 ? NoopHTMLColor.night : (down ? NoopHTMLColor.green : NoopHTMLColor.warm)
        return VStack(alignment: .leading, spacing: 6) {
            NoopSectionLabel("Body age", color: tone)
            Text(abs(recap.change) < 0.05 ? "Held at \(AgesFormat.plain(recap.bodyAge))"
                 : "\(down ? "Down" : "Up") \(AgesFormat.plain(abs(recap.change))) this week")
                .font(NoopHTMLFont.outfit(NoopType.title2, weight: .light))
                .foregroundStyle(NoopHTMLColor.ink)
            Text("Now \(AgesFormat.plain(recap.bodyAge))." + (recap.mover.map { " \($0) \(down ? "did the most" : "moved it most")." } ?? ""))
                .font(NoopHTMLFont.sans(NoopType.footnote)).foregroundStyle(NoopHTMLColor.copy)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(LinearGradient(colors: [tone.opacity(0.28), NoopHTMLColor.night.opacity(0.14), NoopHTMLColor.card],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
        )
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(tone.opacity(0.3), lineWidth: 0.5))
    }

    private func metricRow(_ m: WeeklyMetricSummary, index: Int) -> some View {
        let tint = Self.tint(m.metric)
        let d = m.wowDelta
        let hasLast = m.weekOverWeek.previous.n > 0
        let good: Bool? = Self.higherIsBetter(m.metric).map { abs(d) < 0.5 ? true : ($0 ? d > 0 : d < 0) }
        let deltaColor: Color = !hasLast || abs(d) < 0.5 ? NoopHTMLColor.faint : (good == nil ? tint : (good! ? NoopHTMLColor.green : NoopHTMLColor.warm))
        let delta = !hasLast ? "no last week" : abs(d) < 0.5 ? "same as last week"
            : "\(d > 0 ? "up" : "down") \(Int(abs(d).rounded()))\(m.metric.unit.isEmpty ? "" : " " + m.metric.unit)"
        return HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 3, style: .continuous).fill(tint).frame(width: 4, height: 34)
            VStack(alignment: .leading, spacing: 2) {
                Text(Self.label(m.metric).noopLocalized).font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold))
                    .foregroundStyle(NoopHTMLColor.ink)
                Text(delta + (m.isRoughComparison ? " · rough" : "")).font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(deltaColor)
            }
            Spacer()
            Text("\(Int(m.thisWeek.mean.rounded()))").font(NoopHTMLFont.outfit(NoopType.title3, weight: .light)).monospacedDigit()
                .foregroundStyle(tint)
            if !m.metric.unit.isEmpty {
                Text(m.metric.unit).font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.faint)
            }
        }
        .opacity(shown ? 1 : 0)
        .offset(y: shown ? 0 : 6)
        .animation(reduceMotion ? nil : .spring(duration: 0.5, bounce: 0).delay(Double(index) * 0.05), value: shown)
    }

    private struct Night { let day: String; let minutes: Double }

    private var nightsThisWeek: [Night] {
        let from = Repository.localDayKey(Date().addingTimeInterval(-6 * 86_400))
        return repo.days.filter { $0.day >= from }.compactMap { d in d.totalSleepMin.flatMap { $0 > 0 ? Night(day: d.day, minutes: $0) : nil } }
    }

    private func nightTile(_ title: String, _ n: Night, _ color: Color) -> some View {
        let weekday = Repository.dayKeyDate(n.day).map { $0.formatted(.dateTime.weekday(.wide)) } ?? n.day
        let m = Int(n.minutes.rounded())
        return VStack(alignment: .leading, spacing: 4) {
            Text(title.uppercased()).font(NoopHTMLFont.sans(NoopType.eyebrow, weight: .semibold)).tracking(1.2).foregroundStyle(color)
            Text("\(m / 60)h \(String(format: "%02d", m % 60))").font(NoopHTMLFont.outfit(NoopType.title3, weight: .light)).monospacedDigit()
            Text(weekday).font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(color.opacity(0.10), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func shareText(metrics: [WeeklyMetricSummary], recap: AgesWeekRecap?) -> String {
        var lines = ["My week in Aura"]
        if let r = recap {
            lines.append(abs(r.change) < 0.05 ? "Body age held at \(AgesFormat.plain(r.bodyAge))"
                         : "Body age \(r.change < 0 ? "down" : "up") \(AgesFormat.plain(abs(r.change))), now \(AgesFormat.plain(r.bodyAge))")
        }
        for m in metrics {
            lines.append("\(Self.label(m.metric)): \(Int(m.thisWeek.mean.rounded()))\(m.metric.unit.isEmpty ? "" : " " + m.metric.unit)")
        }
        return lines.joined(separator: "\n")
    }
}
#endif
