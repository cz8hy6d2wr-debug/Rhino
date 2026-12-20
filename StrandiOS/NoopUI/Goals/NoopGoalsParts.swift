#if os(iOS)
import SwiftUI
import StrandDesign
import Charts
import StrandFitness

struct NoopStreakFlame: View {
    let count: Int
    var cover: ActivityStreak.Cover = .trained
    var atRisk = false
    var size: CGFloat = 64
    var breathes = false

    var skin: NoopFlameSkin? = nil

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(NoopFlameSkin.storageKey) private var chosen = NoopFlameSkin.ember.id
    @ObservedObject private var motion = NoopMotionState.shared

    @State private var breathUp = false

    private var canBreathe: Bool { breathes && alive && !motion.poseStill(reduceMotion) }

    private var colours: NoopFlameSkin { skin ?? NoopFlameSkin.named(chosen) }

    private var alive: Bool { count > 0 }

    var body: some View {
        ZStack {
            if alive && !atRisk {
                Circle()
                    .fill(RadialGradient(colors: [colours.glow.opacity(0.34), .clear],
                                         center: .center, startRadius: 0, endRadius: size * 0.75))
                    .frame(width: size * 1.6, height: size * 1.6)
                    .accessibilityHidden(true)
            }
            flame
                .scaleEffect(breathUp ? 1.035 : 1, anchor: .bottom)
                .brightness(breathUp ? 0.04 : 0)
            if let badge {
                Image(systemName: badge.symbol)
                    .font(.system(size: size * 0.2, weight: .bold))
                    .foregroundStyle(NoopHTMLColor.canvas)
                    .frame(width: size * 0.36, height: size * 0.36)
                    .background(badge.color, in: Circle())
                    .overlay(Circle().strokeBorder(NoopHTMLColor.canvas, lineWidth: max(2, size * 0.04)))
                    .offset(x: size * 0.32, y: size * 0.34)
                    .transition(.scale(scale: 0.8).combined(with: .opacity))
            }
        }
        .frame(width: size * 1.1, height: size * 1.1)
        .opacity(atRisk ? 0.72 : 1)
        .accessibilityHidden(true)
        .task(id: canBreathe) {
            guard canBreathe else { breathUp = false; return }
            let end = ContinuousClock.now.advanced(by: NoopTierFlame.burn)
            while ContinuousClock.now < end, !Task.isCancelled {
                for up in [true, false] {
                    withAnimation(.easeInOut(duration: 1.8)) { breathUp = up }
                    try? await Task.sleep(for: .seconds(1.8))
                }
            }
        }
    }

    @ViewBuilder
    private var flame: some View {
        if alive {
            NoopTierFlame(skin: colours, size: size)
        } else {
            Image(systemName: "flame")
                .font(.system(size: size, weight: .regular))
                .foregroundStyle(LinearGradient(colors: [NoopHTMLColor.muted, NoopHTMLColor.faint], startPoint: .top, endPoint: .bottom))
        }
    }

    private var badge: (symbol: String, color: Color)? {
        guard alive else { return nil }
        switch cover {
        case .earnedRest: return ("moon.zzz.fill", NoopHTMLColor.green)
        case .paused: return ("pause.fill", NoopHTMLColor.inkSoft)
        default: return nil
        }
    }

    static func size(for count: Int, base: CGFloat) -> CGFloat {
        count >= 100 ? base * 1.25 : count >= 30 ? base * 1.15 : count >= 7 ? base * 1.07 : base
    }
}

extension ActivityStreak.Day {
    var label: String {
        switch self {
        case .trained: "Trained"
        case .earnedRest: "Earned rest"
        case .rest: "Rest day"
        case .paused: "Paused"
        case .frozen: "Freeze"
        case .missed: "Missed"
        case .pending: "Today"
        case .idle: "No streak"
        }
    }

    var keeps: Bool { counts || self == .paused || self == .frozen }
}

struct NoopStreakMark: View {
    let day: ActivityStreak.Day?
    let future: Bool
    var check = false

    var body: some View {
        mark.overlay {
            if check, !future, day == .trained {
                Image(systemName: "checkmark").font(.system(size: 14, weight: .heavy)).foregroundStyle(NoopHTMLColor.warmInk)
            } else if check, !future, day == .earnedRest {
                Image(systemName: "moon.zzz.fill").font(.system(size: 12, weight: .semibold)).foregroundStyle(NoopHTMLColor.green)
            }
        }
    }

    @ViewBuilder
    private var mark: some View {
        switch future ? nil : day {
        case .trained?:
            Circle().fill(LinearGradient(colors: [Color(hex: 0xFFC56B), NoopHTMLColor.warm], startPoint: .top, endPoint: .bottom))
        case .earnedRest?:
            Circle().fill(NoopHTMLColor.green.opacity(0.16)).overlay(Circle().strokeBorder(NoopHTMLColor.green.opacity(0.85), lineWidth: 1.5))
        case .rest?:
            Circle().fill(NoopHTMLColor.card).overlay(Circle().strokeBorder(NoopHTMLColor.warm.opacity(0.55), lineWidth: 1.2))
        case .paused?:
            Circle().fill(NoopHTMLColor.card).overlay(Circle().strokeBorder(NoopHTMLColor.inkSoft.opacity(0.5), style: StrokeStyle(lineWidth: 1.2, dash: [2.5, 3])))
        case .frozen?:
            Circle().fill(NoopHTMLColor.blueLight.opacity(0.14)).overlay(Circle().strokeBorder(NoopHTMLColor.blueLight.opacity(0.8), lineWidth: 1.2))
        case .pending?:
            Circle().strokeBorder(NoopHTMLColor.warm, style: StrokeStyle(lineWidth: 1.5, dash: [3, 3]))
        case .missed?:
            Circle().fill(.clear).overlay(alignment: .bottom) {
                Circle().fill(NoopHTMLColor.red.opacity(0.8)).frame(width: 4, height: 4).offset(y: -3)
            }
        case .idle?, nil:
            Color.clear
        }
    }
}

struct NoopStreakMonth: View {
    let reading: ActivityStreak.Reading
    @Binding var month: Date

    private var cal: Calendar { NoopGoalsStore.cal }

    var body: some View {
        let days = gridDays

        let today = reading.days.last.map { cal.startOfDay(for: $0.date) } ?? cal.startOfDay(for: Date())
        VStack(alignment: .leading, spacing: NoopSpace.s) {
            HStack {
                Text(month.formatted(.dateTime.month(.wide).year()))
                    .font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink)
                    .contentTransition(.opacity)
                Spacer()
                step("chevron.left", enabled: canGoBack, label: "Earlier month") { shift(-1) }
                step("chevron.right", enabled: !isCurrentMonth, label: "Later month") { shift(1) }
            }
            HStack(spacing: 0) {
                ForEach(weekdayLetters.indices, id: \.self) { i in
                    Text(weekdayLetters[i]).font(NoopHTMLFont.sans(NoopType.eyebrow, weight: .semibold))
                        .foregroundStyle(NoopHTMLColor.muted).frame(maxWidth: .infinity)
                }
            }
            .accessibilityHidden(true)
            let rows = stride(from: 0, to: days.count, by: 7).map { Array(days[$0..<min($0 + 7, days.count)]) }
            VStack(spacing: 6) {
                ForEach(rows.indices, id: \.self) { r in
                    HStack(spacing: 0) {
                        ForEach(rows[r].indices, id: \.self) { c in
                            let date = rows[r][c]
                            let left = c > 0 ? rows[r][c - 1] : nil
                            let right = c < rows[r].count - 1 ? rows[r][c + 1] : nil
                            cell(date, today: today, joinLeft: keeps(left) && keeps(date), joinRight: keeps(right) && keeps(date))
                        }
                    }
                }
            }
            .gesture(DragGesture(minimumDistance: 24).onEnded { v in
                guard abs(v.translation.width) > abs(v.translation.height) else { return }
                if v.translation.width < 0, !isCurrentMonth { shift(1) } else if v.translation.width > 0, canGoBack { shift(-1) }
            })
            legend.padding(.top, NoopSpace.xxs)
        }
        .sensoryFeedback(.selection, trigger: month)
    }

    private func keeps(_ date: Date?) -> Bool {
        guard let date, inMonth(date) else { return false }
        return reading.day(date, calendar: cal)?.keeps ?? false
    }

    private func inMonth(_ d: Date) -> Bool { cal.isDate(d, equalTo: month, toGranularity: .month) }

    @ViewBuilder
    private func cell(_ date: Date, today: Date, joinLeft: Bool, joinRight: Bool) -> some View {
        let shown = inMonth(date)
        let day = shown ? reading.day(date, calendar: cal) : nil
        let future = date > today
        let number = cal.component(.day, from: date)
        ZStack {

            HStack(spacing: 0) {
                Rectangle().fill(joinLeft ? NoopHTMLColor.warm.opacity(0.16) : .clear)
                Rectangle().fill(joinRight ? NoopHTMLColor.warm.opacity(0.16) : .clear)
            }
            .frame(height: 26)
            NoopStreakMark(day: day, future: future || !shown)
                .frame(width: 34, height: 34)
            Text("\(number)")
                .font(NoopHTMLFont.sans(NoopType.caption, weight: day == .trained ? .bold : .medium))
                .monospacedDigit()
                .foregroundStyle(numberColor(day, future: future))
        }
        .frame(maxWidth: .infinity)
        .frame(height: 36)
        .opacity(shown ? 1 : 0)
        .accessibilityElement()
        .accessibilityLabel(shown ? "\(date.formatted(.dateTime.weekday(.wide).day().month(.wide))), \(future ? String(localized: "ahead") : (day?.label ?? String(localized: "no streak")).noopLocalized)" : "")
        .accessibilityHidden(!shown)
    }

    private func numberColor(_ day: ActivityStreak.Day?, future: Bool) -> Color {
        if future { return NoopHTMLColor.muted.opacity(0.7) }
        switch day {
        case .trained?: return NoopHTMLColor.warmInk
        case .earnedRest?: return NoopHTMLColor.green
        case .frozen?: return NoopHTMLColor.blueLight
        case .pending?: return NoopHTMLColor.ink
        case .rest?, .paused?: return NoopHTMLColor.inkSoft
        case .missed?, .idle?, nil: return NoopHTMLColor.faint
        }
    }

    private var legend: some View {
        let items: [(String, AnyView)] = [
            ("Trained", AnyView(Circle().fill(NoopHTMLColor.warm))),
            ("Earned rest", AnyView(Circle().strokeBorder(NoopHTMLColor.green, lineWidth: 1.5))),
            ("Rest day", AnyView(Circle().strokeBorder(NoopHTMLColor.warm.opacity(0.6), lineWidth: 1.2))),
            ("Freeze", AnyView(Circle().strokeBorder(NoopHTMLColor.blueLight, lineWidth: 1.2))),
            ("Paused", AnyView(Circle().strokeBorder(NoopHTMLColor.inkSoft.opacity(0.6), style: StrokeStyle(lineWidth: 1.2, dash: [2, 2])))),
        ]
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: NoopSpace.s) { ForEach(items.indices, id: \.self) { legendItem(items[$0]) } }
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: NoopSpace.s) { ForEach(0..<3, id: \.self) { legendItem(items[$0]) } }
                HStack(spacing: NoopSpace.s) { ForEach(3..<items.count, id: \.self) { legendItem(items[$0]) } }
            }
        }
        .accessibilityHidden(true)
    }

    private func legendItem(_ item: (String, AnyView)) -> some View {
        HStack(spacing: 5) {
            item.1.frame(width: 9, height: 9)
            Text(item.0).font(NoopHTMLFont.sans(NoopType.eyebrow)).foregroundStyle(NoopHTMLColor.copy).fixedSize()
        }
    }

    private func step(_ symbol: String, enabled: Bool, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 13, weight: .semibold))
                .foregroundStyle(enabled ? NoopHTMLColor.ink : NoopHTMLColor.muted)
                .frame(width: 32, height: 32)
                .background(Color.white.opacity(enabled ? 0.06 : 0.03), in: Circle())
                .noopHitTarget()
        }
        .buttonStyle(NoopHTMLPressStyle())
        .disabled(!enabled)
        .accessibilityLabel(label.noopLocalized)
    }

    private var isCurrentMonth: Bool { cal.isDate(month, equalTo: Date(), toGranularity: .month) }

    private var canGoBack: Bool {
        guard let first = reading.days.first?.date else { return false }
        return !cal.isDate(month, equalTo: first, toGranularity: .month) && month > first
    }

    private func shift(_ by: Int) {
        guard let next = cal.date(byAdding: .month, value: by, to: month) else { return }
        noopWithAnimation(NoopMotion.swap) { month = next }
    }

    private var weekdayLetters: [String] {
        let symbols = cal.veryShortStandaloneWeekdaySymbols
        return (0..<7).map { symbols[(cal.firstWeekday - 1 + $0) % 7] }
    }

    private var gridDays: [Date] {
        guard let interval = cal.dateInterval(of: .month, for: month),
              let start = cal.dateInterval(of: .weekOfYear, for: interval.start)?.start else { return [] }
        var out: [Date] = []
        var d = start
        while d < interval.end || out.count % 7 != 0 {
            out.append(d)
            guard let n = cal.date(byAdding: .day, value: 1, to: d) else { break }
            d = n
        }
        return out
    }
}

struct NoopGoalCard: View {
    let reading: NoopGoalsStore.GoalReading
    let action: () -> Void

    var body: some View {
        let g = reading.goal, p = reading.progress
        let verdict = NoopGoalsText.verdict(reading)
        VStack(alignment: .leading, spacing: NoopSpace.s) {
            HStack(spacing: 10) {
                NoopGoalSportDisc(sport: g.sport, tone: NoopGoalsText.tone(verdict.tone))
                VStack(alignment: .leading, spacing: 2) {
                    Text(NoopGoalsText.title(g))
                        .font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink)
                        .lineLimit(2)
                    Text(subtitle(p, g))
                        .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy).monospacedDigit()
                }
                Spacer(minLength: 0)
                NoopFixedChevron(direction: .right, color: NoopHTMLColor.chevronDim)
            }
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(NoopGoalsText.amount(p.done, g.metric, unit: g.metric == .time))
                        .font(NoopHTMLFont.outfit(NoopType.title1, weight: .light)).tracking(-1)
                        .foregroundStyle(NoopHTMLColor.ink).monospacedDigit()
                        .contentTransition(.numericText(value: p.done))
                        .lineLimit(1).minimumScaleFactor(0.7)
                    Text("of \(NoopGoalsText.amount(p.target, g.metric))")
                        .font(NoopHTMLFont.sans(NoopType.footnote)).foregroundStyle(NoopHTMLColor.copy)
                        .lineLimit(1)
                }
                Text(verdict.text.noopLocalized)
                    .font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold))
                    .foregroundStyle(NoopGoalsText.tone(verdict.tone))
                    .fixedSize(horizontal: false, vertical: true)
            }
            NoopGoalPaceGraph(progress: p, metric: g.metric, tone: NoopGoalsText.tone(verdict.tone))
                .frame(height: 92)
        }
        .padding(NoopSpace.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous).strokeBorder(NoopHTMLColor.border, lineWidth: 0.5))
        .noopPressableCard(action)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(NoopGoalsText.title(g)). \(NoopGoalsText.amount(p.done, g.metric)) of \(NoopGoalsText.amount(p.target, g.metric)). \(verdict.text).")
        .accessibilityHint("Edit the goal")
    }

    private func subtitle(_ p: PeriodGoal.Progress, _ g: PeriodGoal) -> String {
        let left = p.daysLeft == 0 ? String(localized: "ended") : p.daysLeft == 1 ? String(localized: "last day") : String(localized: "\(p.daysLeft) days left")
        return "\(NoopGoalsText.period(g.period)) · \(left)"
    }
}

struct NoopGoalSportDisc: View {
    let sport: String?
    var tone: Color = NoopHTMLColor.warm
    var size: CGFloat = 36

    var body: some View {
        Group {
            if let sport {
                NoopSportIcon(sport: sport, size: size * 0.42, color: tone)
            } else {
                Image(systemName: "figure.mixed.cardio").font(.system(size: size * 0.42, weight: .semibold)).foregroundStyle(tone)
            }
        }
        .frame(width: size, height: size)
        .background(tone.opacity(0.14), in: Circle())
        .accessibilityHidden(true)
    }
}

struct NoopGoalPaceGraph: View {
    let progress: PeriodGoal.Progress
    let metric: PeriodGoal.Metric
    let tone: Color

    var body: some View {
        let p = progress
        let start = p.interval.start, end = p.interval.end
        let cal = NoopGoalsStore.cal
        let points: [(Date, Double)] = [(start, 0)] + p.daily.enumerated().compactMap { i, v in
            cal.date(byAdding: .day, value: i + 1, to: start).map { (min($0, Date()), v) }
        }
        let top = max(p.target, p.done) * 1.08
        Chart {

            LineMark(x: .value("Day", start), y: .value("Pace", 0), series: .value("Line", "pace"))
                .foregroundStyle(NoopHTMLColor.inkSoft.opacity(0.35))
                .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 4]))
            LineMark(x: .value("Day", end), y: .value("Pace", p.target), series: .value("Line", "pace"))
                .foregroundStyle(NoopHTMLColor.inkSoft.opacity(0.35))
                .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 4]))
            RuleMark(y: .value("Target", p.target))
                .foregroundStyle(NoopHTMLColor.inkSoft.opacity(0.18))
                .lineStyle(StrokeStyle(lineWidth: 1))
            ForEach(points.indices, id: \.self) { i in
                AreaMark(x: .value("Day", points[i].0), y: .value("Done", points[i].1))
                    .foregroundStyle(LinearGradient(colors: [tone.opacity(0.26), tone.opacity(0)], startPoint: .top, endPoint: .bottom))
                    .interpolationMethod(.stepEnd)
                LineMark(x: .value("Day", points[i].0), y: .value("Done", points[i].1), series: .value("Line", "done"))
                    .foregroundStyle(tone)
                    .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                    .interpolationMethod(.stepEnd)
            }
            if let last = points.last, p.daysLeft > 0 {
                PointMark(x: .value("Day", last.0), y: .value("Done", last.1))
                    .foregroundStyle(tone).symbolSize(44)
            }
        }
        .chartXScale(domain: start...end)
        .chartYScale(domain: 0...max(top, 1))
        .chartYAxis(.hidden)
        .chartXAxis {
            AxisMarks(values: axisDates) { _ in
                AxisValueLabel(format: axisFormat)
                    .font(NoopHTMLFont.sans(NoopType.eyebrow)).foregroundStyle(NoopHTMLColor.muted)
            }
        }
        .accessibilityHidden(true)
    }

    private var axisDates: [Date] {
        let p = progress, cal = NoopGoalsStore.cal
        switch p.interval.duration {
        case ..<(8 * 86_400):
            return (0..<7).compactMap { cal.date(byAdding: .day, value: $0, to: p.interval.start) }
        case ..<(32 * 86_400):
            return [0, 7, 14, 21, 28].compactMap { cal.date(byAdding: .day, value: $0, to: p.interval.start) }.filter { $0 < p.interval.end }
        default:
            return [0, 3, 6, 9].compactMap { cal.date(byAdding: .month, value: $0, to: p.interval.start) }
        }
    }

    private var axisFormat: Date.FormatStyle {
        switch progress.interval.duration {
        case ..<(8 * 86_400): .dateTime.weekday(.narrow)
        case ..<(32 * 86_400): .dateTime.day()
        default: .dateTime.month(.abbreviated)
        }
    }
}

struct NoopGoalBar: View {
    let reading: NoopGoalsStore.GoalReading

    var body: some View {
        let g = reading.goal, p = reading.progress
        let tone = NoopGoalsText.tone(NoopGoalsText.verdict(reading).tone)
        HStack(spacing: 10) {
            NoopGoalSportDisc(sport: g.sport, tone: tone, size: 26)
            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .firstTextBaseline) {
                    Text(NoopGoalsText.title(g)).font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold))
                        .foregroundStyle(NoopHTMLColor.inkSoft).lineLimit(1)
                    Spacer(minLength: 6)
                    Text("\(NoopGoalsText.amount(p.done, g.metric, unit: false)) / \(NoopGoalsText.amount(p.target, g.metric))")
                        .font(NoopHTMLFont.sans(NoopType.eyebrow, weight: .semibold)).monospacedDigit()
                        .foregroundStyle(NoopHTMLColor.copy).fixedSize()
                }
                GeometryReader { geo in
                    let w = geo.size.width
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.07))
                        Capsule().fill(tone).frame(width: max(5, w * min(1, p.fraction)))
                        if !p.complete, p.daysLeft > 0 {

                            Capsule().fill(NoopHTMLColor.ink).frame(width: 2.5, height: 10)
                                .overlay(Capsule().stroke(NoopHTMLColor.card, lineWidth: 1.5))
                                .offset(x: min(w - 2.5, w * min(1, p.elapsed)) - 1.25)
                        }
                    }
                }
                .frame(height: 5)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(NoopGoalsText.title(g)): \(NoopGoalsText.amount(p.done, g.metric)) of \(NoopGoalsText.amount(p.target, g.metric)), \(NoopGoalsText.verdict(reading).text)")
    }
}

struct NoopBodyAgeTargetsSection: View {
    let open: () -> Void
    private var targets: AgesTargets { AgesTargets.shared }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if !targets.snapshot.isEmpty {
            VStack(alignment: .leading, spacing: NoopSpace.xs) {
                NoopSectionHeader("Body age targets")
                VStack(spacing: NoopSpace.s) {
                    ForEach(targets.snapshot) { t in
                        Button(action: open) { card(t) }.buttonStyle(NoopHTMLPressStyle())
                    }
                }
            }
        }
    }

    private func card(_ t: AgesTargets.Reading) -> some View {
        VStack(alignment: .leading, spacing: NoopSpace.s) {
            HStack(alignment: .firstTextBaseline) {
                Text(t.name.noopLocalized)
                    .font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink)
                Spacer(minLength: 8)
                Text(t.reached ? String(localized: "Reached") : String(localized: "worth \(t.worth.formatted(.number.precision(.fractionLength(1)))) yr"))
                    .font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold))
                    .foregroundStyle(NoopHTMLColor.green)
                NoopFixedChevron(direction: .right, color: NoopHTMLColor.chevronDim)
            }
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.07))
                    Capsule().fill(NoopHTMLColor.green).frame(width: max(6, g.size.width * t.progress))
                }
            }
            .frame(height: 6)
            .animation(reduceMotion ? nil : .spring(duration: 0.7, bounce: 0), value: t.progress)
            HStack {
                Text("\(t.nowText) now").monospacedDigit()
                Spacer()
                Text("target \(t.targetText)").monospacedDigit()
            }
            .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
        }
        .padding(NoopSpace.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous).strokeBorder(NoopHTMLColor.border, lineWidth: 0.5))
        .accessibilityElement(children: .combine)
    }
}
#endif
