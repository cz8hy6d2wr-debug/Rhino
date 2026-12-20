import SwiftUI
import StrandAnalytics

struct NoopFoodBodyCard: View {
    let report: FoodBodyReport

    var body: some View {
        VStack(alignment: .leading, spacing: NoopSpace.m) {
            NoopSectionLabel("Food and your nights")
            if report.isLearning {
                learning
            } else if report.findings.isEmpty {
                Text("Nothing you eat moves your nights yet, across \(report.pairedDays) logged days.")
                    .font(NoopHTMLFont.sans(NoopType.footnote))
                    .foregroundStyle(NoopHTMLColor.copy)
            } else {
                VStack(spacing: NoopSpace.m) {
                    ForEach(report.findings, id: \.habit) { row($0) }
                }
                Text("The night after, compared with days without. A pattern, not proof.")
                    .font(NoopHTMLFont.sans(NoopType.caption))
                    .foregroundStyle(NoopHTMLColor.muted)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(NoopSpace.cardPadding)
        .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous))
    }

    private var learning: some View {
        let needed = FoodBodyEngine.daysNeeded
        let done = min(report.pairedDays, needed)
        return VStack(alignment: .leading, spacing: NoopSpace.s) {
            Text("Log full days and Aura compares them with your sleep, HRV and recovery.")
                .font(NoopHTMLFont.sans(NoopType.footnote))
                .foregroundStyle(NoopHTMLColor.copy)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: NoopSpace.s) {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.08))
                        Capsule().fill(NoopHTMLColor.green)
                            .frame(width: max(6, geo.size.width * Double(done) / Double(needed)))
                    }
                }
                .frame(height: 6)
                Text("\(done) of \(needed) days")
                    .font(NoopHTMLFont.sans(NoopType.caption))
                    .foregroundStyle(NoopHTMLColor.muted)
                    .monospacedDigit()
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func row(_ f: FoodBodyFinding) -> some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(f.habit.title.noopLocalized)
                    .font(NoopHTMLFont.sans(NoopType.body, weight: .medium))
                    .foregroundStyle(NoopHTMLColor.ink)
                Text("\(f.effect.nWith) days with, \(f.effect.nWithout) without")
                    .font(NoopHTMLFont.sans(NoopType.caption))
                    .foregroundStyle(NoopHTMLColor.muted)
                    .monospacedDigit()
            }
            Spacer(minLength: NoopSpace.s)
            Text(f.change.noopLocalized)
                .font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold))
                .foregroundStyle(f.isGood ? NoopHTMLColor.green : NoopHTMLColor.warm)
                .monospacedDigit()
                .fixedSize()
        }
        .accessibilityElement(children: .combine)
    }
}

#if DEBUG
extension NoopFoodBodyCard {

    static var demo: FoodBodyReport? {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "--noop-food-body"), i + 1 < args.count else { return nil }
        func effect(_ d: Double, _ pct: Double, _ n1: Int, _ n2: Int) -> BehaviorEffect {
            BehaviorEffect(behavior: "", outcome: "", meanWith: 0, meanWithout: 0, delta: d, pctChange: pct,
                           nWith: n1, nWithout: n2, cohensD: d > 0 ? 0.6 : -0.7, pApprox: 0.01, significant: true)
        }
        switch args[i + 1] {
        case "learning": return FoodBodyReport(loggedDays: 6, pairedDays: 5, findings: [])
        case "nothing": return FoodBodyReport(loggedDays: 31, pairedDays: 29, findings: [])
        default:
            return FoodBodyReport(loggedDays: 41, pairedDays: 38, findings: [
                FoodBodyFinding(habit: .lateMeal, outcome: .hrv, effect: effect(-6.1, -9.4, 12, 26), adjustedP: 0.02),
                FoodBodyFinding(habit: .alcohol, outcome: .sleep, effect: effect(-34, -7.5, 7, 31), adjustedP: 0.04),
                FoodBodyFinding(habit: .highProtein, outcome: .recovery, effect: effect(5.8, 9.1, 15, 23), adjustedP: 0.08),
            ])
        }
    }
}
#endif
