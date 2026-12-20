#if os(iOS)
import SwiftUI

struct NoopFitnessWeekMixCard: View {
    let week: [NoopFitnessSnapshot.WeekDay]

    let history: [NoopFitnessSession]
    let now: Date
    @Environment(Repository.self) private var repo
    @EnvironmentObject private var fitness: NoopFitnessSettings

    @State private var grown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private func minutes(_ sessions: [NoopFitnessSession], _ kind: NoopFitnessSession.Kind) -> Double {
        sessions.filter { $0.kind == kind }.reduce(0) { $0 + $1.durationS } / 60
    }

    private var strength: Double { week.reduce(0) { $0 + minutes($1.sessions, .strength) } }
    private var cardio: Double { week.reduce(0) { $0 + minutes($1.sessions, .cardio) } }
    private var sessionCount: Int { week.reduce(0) { $0 + $1.sessions.count } }

    private var usualSession: Double {
        let recent = history.filter { $0.kind == .strength && $0.durationS > 0 }.sorted { $0.start > $1.start }
            .prefix(10).map { $0.durationS / 60 }.sorted()
        return recent.isEmpty ? 45 : recent[recent.count / 2]
    }

    private func planned(_ day: NoopFitnessSnapshot.WeekDay) -> [NoopFitnessSettings.Plan] {
        guard day.date >= Calendar.current.startOfDay(for: now) || isToday(day) else { return [] }
        guard minutes(day.sessions, .strength) == 0 else { return [] }
        return fitness.plans(on: day.date)
    }

    private func isToday(_ day: NoopFitnessSnapshot.WeekDay) -> Bool {
        Calendar.current.isDate(day.date, inSameDayAs: NoopCycleDay.Nights(repo.sleeps).dayStart(for: now))
    }

    private var plannedCount: Int { week.reduce(0) { $0 + planned($1).count } }

    private var lastWeek: Double? {
        guard let monday = week.first?.date,
              let start = Calendar.current.date(byAdding: .day, value: -7, to: monday),
              history.contains(where: { $0.start < monday }) else { return nil }
        return history.filter { $0.start >= start && $0.start < monday }.reduce(0) { $0 + $1.durationS } / 60
    }

    var body: some View {
        let total = strength + cardio
        let peak = max(30, week.map { minutes($0.sessions, .strength) + minutes($0.sessions, .cardio) }.max() ?? 0,
                       plannedCount > 0 ? usualSession : 0)
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(total > 0 ? Self.duration(total) : "Nothing yet")
                        .font(NoopHTMLFont.outfit(NoopType.title2, weight: .light)).foregroundStyle(NoopHTMLColor.ink)
                        .monospacedDigit().contentTransition(.numericText())
                    Text(subtitle(total))
                        .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
                }
                Spacer()
                if let last = lastWeek, last > 0 {

                    let ahead = total > last
                    HStack(spacing: 4) {
                        if ahead { Image(systemName: "arrow.up.right").font(.system(size: 10, weight: .bold)) }
                        Text(ahead ? "Past last week's \(Self.duration(last))" : "Last week \(Self.duration(last))")
                            .font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold)).monospacedDigit()
                    }
                    .foregroundStyle(ahead ? NoopHTMLColor.green : NoopHTMLColor.copy)
                    .padding(.horizontal, 10).frame(height: 28)
                    .background((ahead ? NoopHTMLColor.green : Color.white).opacity(0.08), in: Capsule())
                }
            }

            HStack(alignment: .bottom, spacing: 10) {
                ForEach(Array(week.enumerated()), id: \.element.id) { i, day in
                    column(day, peak: peak, index: i)
                }
            }
            .frame(height: 112)

            HStack(spacing: 16) {
                legend(NoopHTMLColor.volt, "Weights", strength)
                legend(NoopHTMLColor.blueLight, "Cardio and sports", cardio)
                Spacer(minLength: 0)
            }
            if let next = week.lazy.compactMap({ d in self.planned(d).first.map { (d, $0) } }).first {
                HStack(spacing: 6) {
                    Capsule().strokeBorder(NoopHTMLColor.volt.opacity(0.7), style: StrokeStyle(lineWidth: 1.2, dash: [3, 2.5]))
                        .frame(width: 7, height: 12)
                    Text((isToday(next.0) ? String(localized: "Planned today: \(next.1.routineName)")
                          : String(localized: "Next: \(next.1.routineName), \(next.0.date.formatted(.dateTime.weekday(.wide)))"))
                         + (plannedCount > 1 ? String(localized: " · \(plannedCount) planned") : ""))
                        .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
                        .lineLimit(1)
                }
            }
        }
        .padding(16)
        .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous).strokeBorder(NoopHTMLColor.border, lineWidth: 0.5))
        .onAppear {
            guard !grown else { return }
            if reduceMotion { grown = true } else { withAnimation(.spring(response: 0.7, dampingFraction: 0.82).delay(0.1)) { grown = true } }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("This week, \(Self.duration(total)): weights \(Self.duration(strength)), cardio and sports \(Self.duration(cardio))."
                            + (plannedCount > 0 ? String(localized: " \(plannedCount) planned still to do.") : ""))
        .padding(.bottom, 22)
    }

    private func column(_ day: NoopFitnessSnapshot.WeekDay, peak: Double, index: Int) -> some View {
        let s = minutes(day.sessions, .strength), c = minutes(day.sessions, .cardio)

        let today = Calendar.current.isDate(day.date, inSameDayAs: NoopCycleDay.Nights(repo.sleeps).dayStart(for: now))
        let future = day.date > now && !today
        let height: CGFloat = 86
        let plans = planned(day)
        return VStack(spacing: 7) {
            ZStack(alignment: .bottom) {
                Capsule().fill(Color.white.opacity(future ? 0.025 : 0.05)).frame(width: 14, height: height)
                if !plans.isEmpty {

                    Capsule().strokeBorder(NoopHTMLColor.volt.opacity(0.7), style: StrokeStyle(lineWidth: 1.2, dash: [3, 2.5]))
                        .frame(width: 14, height: max(10, height * CGFloat(min(1, usualSession * Double(plans.count) / peak))))
                        .opacity(grown ? 1 : 0)
                        .animation(reduceMotion ? nil : .easeOut(duration: 0.4).delay(0.3 + Double(index) * 0.04), value: grown)
                }
                if s + c > 0 {
                    VStack(spacing: 2) {
                        if c > 0 {
                            Capsule().fill(NoopHTMLColor.blueLight.gradient)
                                .frame(width: 14, height: max(6, height * CGFloat(c / peak)))
                        }
                        if s > 0 {
                            Capsule().fill(NoopHTMLColor.volt.gradient)
                                .frame(width: 14, height: max(6, height * CGFloat(s / peak)))
                        }
                    }
                    .scaleEffect(x: 1, y: grown ? 1 : 0.02, anchor: .bottom)
                    .animation(reduceMotion ? nil : .spring(response: 0.6, dampingFraction: 0.8).delay(Double(index) * 0.04), value: grown)
                }
            }
            .frame(height: height, alignment: .bottom)
            Text(day.date.formatted(.dateTime.weekday(.narrow)))
                .font(NoopHTMLFont.sans(NoopType.eyebrow, weight: today ? .bold : .medium))
                .foregroundStyle(today ? NoopHTMLColor.ink : NoopHTMLColor.muted)
        }
        .frame(maxWidth: .infinity)
    }

    private func subtitle(_ total: Double) -> String {
        let done = total > 0 ? String(localized: "\(sessionCount) sessions this week") : nil
        let left = plannedCount > 0 ? String(localized: "\(plannedCount) planned") : nil
        switch (done, left) {
        case let (d?, _?): return d
        case let (d?, nil): return d
        case let (nil, l?): return String(localized: "Nothing yet · \(l)")
        default: return String(localized: "The week fills in as you train")
        }
    }

    private func legend(_ color: Color, _ title: String, _ minutes: Double) -> some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(title.noopLocalized).font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
            Text(minutes > 0 ? Self.duration(minutes) : "—").font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold))
                .foregroundStyle(NoopHTMLColor.ink).monospacedDigit()
        }
    }

    static func duration(_ minutes: Double) -> String {
        let m = Int(minutes)
        return NoopDurationText.short(minutes: m, padMinutes: true)
    }
}
#endif
