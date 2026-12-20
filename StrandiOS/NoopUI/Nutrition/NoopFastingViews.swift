#if os(iOS)
import SwiftUI
import Charts
import WhoopStore

struct NoopIntakeFastingSlot: View {
    @Environment(\.noopVisits) private var visits
    @Environment(Repository.self) private var repo
    @State private var fast: FastLog.State?
    @State private var loaded = false
    @State private var busy = false
    @State private var showSafetyThenStart = false
    @State private var planning = false
    @State private var choosingStart = false
    @State private var showingHistory = false
    @State private var history: [FastLog.Past] = []

    @State private var goals = NutritionGoals.load()
    private let tone = NoopIntakeTone.fasting

    var body: some View {
        NoopIntakeCard(tint: tone) {
            NoopIntakeHeader(symbol: "timer", tint: tone, title: "Fasting", chevron: false)
            if let fast {
                TimelineView(.periodic(from: .now, by: 30)) { context in
                    running(fast, now: Int(context.date.timeIntervalSince1970))
                }
            } else if loaded {
                Text("Log food and Aura times it from your last bite. Or start one now.".noopLocalized)
                    .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
                    .fixedSize(horizontal: false, vertical: true)
                actions {
                    NoopCapsuleAction(title: String(localized: "Start fast"), tint: tone) { start() }
                        .disabled(busy)
                }
            }
            if loaded, !history.isEmpty { week }
        }
        .task(id: visits) { await reload() }
        .onReceive(NotificationCenter.default.publisher(for: FoodLog.didChange)) { _ in Task { await reload() } }
        .onReceive(NotificationCenter.default.publisher(for: .noopFastChanged)) { _ in Task { await reload() } }
        .sheet(isPresented: $showSafetyThenStart) {
            NoopFastingSafetySheet { showSafetyThenStart = false; start() }
                .noopFloatingSheet(height: 520)
        }
        .sheet(isPresented: $choosingStart) {
            NoopFastStartSheet { at in
                choosingStart = false
                begin(at: at)
            }
            .noopFloatingSheet(height: 400)
        }
        .sheet(isPresented: $showingHistory) {

            NoopFastHistorySheet(goalHours: goals.fastGoalHours, rule: goals.fastRule) { showingHistory = false }
                .noopSheet()
        }
        .sheet(isPresented: $planning) {
            NoopFastingPlanSheet { planning = false }
                .noopFloatingSheet(height: 470)
        }
    }

    private func actions<Primary: View>(@ViewBuilder _ primary: () -> Primary) -> some View {
        HStack {
            primary()
            Spacer(minLength: 8)
            Button {
                NoopHaptics.play(.tick)
                planning = true
            } label: {
                HStack(spacing: 4) {
                    Text(goals.fastingStyle == .window16 ? goals.windowName : String(localized: "Plan"))
                    Image(systemName: "chevron.right").font(.system(size: 10, weight: .bold))
                }
                .font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold))
                .foregroundStyle(NoopHTMLColor.copy)
                .noopHitTarget()
            }
            .buttonStyle(NoopHTMLPressStyle())
            .accessibilityLabel("Fasting plan")
        }
    }

    private func running(_ fast: FastLog.State, now: Int) -> some View {
        let goal = Double(goals.fastGoalHours)
        let hours = fast.hours(now: now)
        let progress = min(1, hours / goal)
        let done = fast.start + Int(goal * 3600)
        return VStack(alignment: .leading, spacing: NoopSpace.s) {
            HStack(spacing: NoopSpace.m) {
                ZStack {
                    Circle().stroke(tone.opacity(0.16), lineWidth: 9)
                    Circle().trim(from: 0, to: progress)
                        .stroke(tone, style: StrokeStyle(lineWidth: 9, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .shadow(color: tone.opacity(0.5), radius: 6)
                    Image(systemName: hours >= goal ? "checkmark" : "timer")
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(tone)
                        .contentTransition(.symbolEffect(.replace))
                }
                .frame(width: 74, height: 74)
                .noopAnimation(NoopMotion.reveal, value: progress)
                VStack(alignment: .leading, spacing: 3) {
                    Text(NoopDurationText.short(minutes: (now - fast.start) / 60))
                        .font(NoopHTMLFont.outfit(NoopType.title1, weight: .medium))
                        .foregroundStyle(NoopHTMLColor.ink)
                        .monospacedDigit()
                        .contentTransition(.numericText())
                    Text(hours >= goal
                         ? String(localized: "Past your \(Int(goal)) h goal at \(clock(done))")
                         : String(localized: "Of \(Int(goal)) h · done at \(clock(done))"))
                        .font(NoopHTMLFont.sans(NoopType.footnote))
                        .foregroundStyle(hours >= goal ? tone : NoopHTMLColor.copy)
                }
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .combine)
            Text(fast.started ? String(localized: "Started \(clock(fast.start))")
                 : fast.app.map { String(localized: "Since your last food, \(clock(fast.start)) · from \($0)") }
                 ?? String(localized: "Since your last food, \(clock(fast.start))"))
                .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
            if hours >= Double(FastLog.checkHours) {
                Text("Over \(FastLog.checkHours) hours. If you feel dizzy, faint or unwell, eat. Ending early is fine.".noopLocalized)
                    .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
                    .fixedSize(horizontal: false, vertical: true)
            }
            actions {
                if let row = fast.row {
                    NoopCapsuleAction(title: String(localized: "End fast"), tint: tone) { end(row) }
                        .disabled(busy)
                }
            }
        }
    }

    private var week: some View {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        let goal = Double(goals.fastGoalHours)
        let days: [(key: Date, hours: Double)] = (0..<7).reversed().map { back in
            let day = cal.date(byAdding: .day, value: -back, to: today) ?? today
            let next = cal.date(byAdding: .day, value: 1, to: day) ?? day
            let longest = history.filter { $0.end >= Int(day.timeIntervalSince1970) && $0.end < Int(next.timeIntervalSince1970) }
                .map(\.hours).max() ?? 0
            return (day, longest)
        }
        return Button {
            NoopHaptics.play(.tick)
            showingHistory = true
        } label: {
            HStack(alignment: .bottom, spacing: 6) {
                ForEach(days, id: \.key) { d in
                    VStack(spacing: 4) {
                        ZStack(alignment: .bottom) {
                            Capsule().fill(tone.opacity(0.1))
                            Capsule().fill(d.hours >= goal ? tone : tone.opacity(0.45))
                                .frame(height: max(d.hours > 0 ? 4 : 0, 34 * min(1, d.hours / max(goal, 1))))
                        }
                        .frame(width: 8, height: 34)
                        Text(d.key.formatted(.dateTime.weekday(.narrow)))
                            .font(NoopHTMLFont.sans(NoopType.eyebrow)).foregroundStyle(NoopHTMLColor.muted)
                    }
                    .frame(maxWidth: .infinity)
                }
                Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(NoopHTMLColor.muted).padding(.bottom, 20)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(NoopHTMLPressStyle())
        .accessibilityLabel(String(localized: "Fasts this week. \(days.filter { $0.hours >= goal }.count) of 7 days at your goal."))
        .accessibilityHint("Opens your fasting history")
    }

    private func reload() async {
        goals = NutritionGoals.load()

        await OtherAppFood.askAccess()
        await OtherAppFood.refresh(repo: repo)
        history = await repo.fastHistory(days: 7, rule: goals.fastRule)
        fast = await repo.currentFast(rule: goals.fastRule)
        loaded = true
        FastLiveActivityController.shared.update(fast: fast, goalHours: goals.fastGoalHours)
    }

    private func start() {
        guard !busy else { return }
        if !UserDefaults.standard.bool(forKey: FastLog.safetySeenKey) { showSafetyThenStart = true; return }
        NoopHaptics.play(.tick)
        choosingStart = true
    }

    private func begin(at: Date) {
        guard !busy else { return }
        busy = true
        NoopHaptics.play(.save)
        Task {
            await repo.startFast(day: NoopCycleDay.day(for: at), start: at)
            await reload()
            busy = false
        }
    }

    private func end(_ row: LogEntryRow) {
        guard !busy else { return }
        busy = true
        NoopHaptics.play(.save)
        Task {
            await repo.endFast(row)
            await reload()
            busy = false
        }
    }

    private func clock(_ t: Int) -> String {
        Date(timeIntervalSince1970: TimeInterval(t)).formatted(date: .omitted, time: .shortened)
    }
}

struct NoopFastingStackCard: View {
    let fast: FastLog.State
    let goalHours: Int
    let onEnd: () -> Void
    let onOpen: () -> Void
    let onHide: () -> Void

    static let autoShowHours = 4.0
    static let hiddenKey = "noop.fasting.hiddenStart"

    static func shows(_ fast: FastLog.State?, now: Date = Date()) -> Bool {
        guard let fast, UserDefaults.standard.integer(forKey: hiddenKey) != fast.start else { return false }
        return fast.started || fast.hours(now: Int(now.timeIntervalSince1970)) >= autoShowHours
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            let now = Int(context.date.timeIntervalSince1970)
            let left = fast.start + goalHours * 3600 - now
            let fasted = NoopDurationText.short(minutes: (now - fast.start) / 60)
            NoopNoticeCard(tint: NoopIntakeTone.fasting, eyebrow: "Fasting",
                           title: left > 0 ? String(localized: "\(fasted) · \(NoopDurationText.short(minutes: left / 60)) to go")
                                           : String(localized: "\(fasted) · past your \(goalHours) h goal"),
                           message: fast.started ? String(localized: "Started at \(clock(fast.start)). Your goal is \(goalHours) hours.")
                                                 : String(localized: "Since your last food at \(clock(fast.start)). Your goal is \(goalHours) hours."),
                           decline: String(localized: "Hide"), accept: fast.started ? String(localized: "End fast") : String(localized: "Open"),
                           onDecline: {
                               NoopHaptics.play(.cancel)
                               UserDefaults.standard.set(fast.start, forKey: Self.hiddenKey)
                               onHide()
                           },
                           onAccept: {
                               NoopHaptics.play(.save)
                               fast.started ? onEnd() : onOpen()
                           },
                           onOpen: onOpen) {
                Image(systemName: "timer")
            }
        }
    }

    private func clock(_ t: Int) -> String {
        Date(timeIntervalSince1970: TimeInterval(t)).formatted(date: .omitted, time: .shortened)
    }
}

struct NoopFastStartSheet: View {
    let start: (Date) -> Void
    @State private var at = Date()
    @State private var picked = 0

    private static let presets = [0, 1, 2, 3]

    var body: some View {
        VStack(alignment: .leading, spacing: NoopSpace.m) {
            Text("Start your fast".noopLocalized)
                .font(NoopHTMLFont.outfit(NoopType.title3, weight: .regular))
                .foregroundStyle(NoopHTMLColor.ink)
            NoopSectionLabel("Last bite")
            HStack(spacing: NoopSpace.xs) {
                ForEach(Self.presets, id: \.self) { h in
                    NoopChip(title: h == 0 ? String(localized: "Now") : String(localized: "\(h) h ago"), isOn: picked == h) {
                        picked = h
                        at = Date().addingTimeInterval(-Double(h) * 3600)
                    }
                }
            }
            DatePicker("At", selection: Binding(get: { at }, set: { at = $0; picked = -1 }),
                       in: Date().addingTimeInterval(-86_400)...Date(), displayedComponents: [.hourAndMinute])
                .font(NoopHTMLFont.sans(NoopType.footnote))
                .foregroundStyle(NoopHTMLColor.copy)
                .tint(NoopIntakeTone.fasting)
            Spacer(minLength: 0)
            NoopActionButton(title: "Start") { start(min(at, Date())) }
        }
        .padding(NoopSpace.l)
        .sensoryFeedback(.selection, trigger: picked)
    }
}

struct NoopFastHistorySheet: View {
    let goalHours: Int
    let rule: FastLog.Rule
    let done: () -> Void
    @Environment(Repository.self) private var repo
    @State private var history: [FastLog.Past] = []
    @State private var nights: DetoxLog.Comparison?
    @State private var loaded = false

    @State private var risen = 0

    @State private var celebrated = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let tone = NoopIntakeTone.fasting
    private var goal: Double { Double(goalHours) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: NoopSpace.xl) {
                if loaded, history.isEmpty {
                    empty
                } else if loaded {
                    answer
                    bars
                    if let nights { nightsBlock(nights) }
                    weeks
                }
            }
            .padding(.horizontal, NoopSpace.l)
            .padding(.bottom, NoopSpace.xxl)
        }
        .scrollBounceBehavior(.basedOnSize)
        .noopSheetHeader { NoopSheetHeader(title: "Your fasts") { done() } }
        .noopAnimation(NoopMotion.reveal, value: loaded)
        .task {
            history = await load()
            nights = FastLog.nights(history: history, days: repo.days, goalHours: goalHours)
            loaded = true
            await rise()
        }
        .sensoryFeedback(.success, trigger: celebrated) { _, now in now }
    }

    private func rise() async {
        let count = shown.count
        if reduceMotion {
            risen = count
        } else {
            try? await Task.sleep(for: .milliseconds(250))
            for i in 0..<count {
                withAnimation(NoopMotion.grow) { risen = i + 1 }
                try? await Task.sleep(for: .milliseconds(20))
            }
            try? await Task.sleep(for: .milliseconds(300))
        }
        guard !badges.filter(\.celebrates).isEmpty else { return }
        withAnimation(reduceMotion ? nil : NoopMotion.grow) { celebrated = true }
    }

    private func load() async -> [FastLog.Past] {
        #if DEBUG

        if let i = CommandLine.arguments.firstIndex(of: "--noop-fast-history"), i + 1 < CommandLine.arguments.count {
            return Self.sample(CommandLine.arguments[i + 1])
        }
        #endif
        return await repo.fastHistory(days: 60, rule: rule)
    }

    private var week: [FastLog.Past] {
        let since = Int(Date().timeIntervalSince1970) - 7 * 86_400
        return history.filter { $0.end >= since }
    }

    private var answer: some View {
        let week = week
        let met = week.filter { $0.hours >= goal }.count
        let avg = week.isEmpty ? 0 : week.map(\.hours).reduce(0, +) / Double(week.count)
        let longest = history.map(\.hours).max() ?? 0
        return VStack(alignment: .leading, spacing: NoopSpace.xs) {
            if week.isEmpty {
                Text("No fasts this week".noopLocalized)
                    .font(NoopHTMLFont.outfit(NoopType.title2)).foregroundStyle(NoopHTMLColor.ink)
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("\(met)").font(NoopHTMLFont.outfit(NoopType.title1 * 1.6)).tracking(-1.5)
                        .foregroundStyle(met > 0 ? tone : NoopHTMLColor.ink)
                    Text(String(localized: "of \(week.count)"))
                        .font(NoopHTMLFont.outfit(NoopType.title2)).foregroundStyle(NoopHTMLColor.copy)
                    Spacer(minLength: 0)
                    if badges.contains(where: \.celebrates) { medallion }
                }
                Text(String(localized: "fasts reached \(goalHours) h this week"))
                    .font(NoopHTMLFont.sans(NoopType.body, weight: .medium)).foregroundStyle(NoopHTMLColor.ink)
                if let praise { Text(praise).font(NoopHTMLFont.sans(NoopType.body, weight: .medium)).foregroundStyle(tone) }
            }
            Text(week.isEmpty
                 ? String(localized: "Longest in 60 days: \(NoopDurationText.short(minutes: Int(longest * 60)))")
                 : String(localized: "Average \(NoopDurationText.short(minutes: Int(avg * 60))) · longest in 60 days \(NoopDurationText.short(minutes: Int(longest * 60)))"))
                .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy).monospacedDigit()
            if !badges.isEmpty {
                NoopFlowLayout(spacing: NoopSpace.xs) {
                    ForEach(badges, id: \.title) { b in
                        Label(b.title, systemImage: b.symbol)
                            .font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold)).monospacedDigit()
                            .foregroundStyle(tone)
                            .padding(.horizontal, 10).padding(.vertical, 6)
                            .background(tone.opacity(0.14), in: Capsule())
                            .overlay(Capsule().strokeBorder(tone.opacity(0.3), lineWidth: 0.5))
                    }
                }
                .padding(.top, NoopSpace.xs)
            }
        }
        .padding(.top, NoopSpace.xs)
        .accessibilityElement(children: .combine)
    }

    private var medallion: some View {
        ZStack {
            Circle().stroke(tone.opacity(0.18), lineWidth: 5)
            Circle().trim(from: 0, to: celebrated ? 1 : 0)
                .stroke(tone.gradient, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Image(systemName: "checkmark")
                .font(.system(size: 22, weight: .bold)).foregroundStyle(tone)
                .scaleEffect(celebrated ? 1 : 0.6).opacity(celebrated ? 1 : 0)
        }
        .frame(width: 54, height: 54)
        .accessibilityHidden(true)
    }

    private struct Badge { let title: String; let symbol: String; let celebrates: Bool }

    private var streak: Int {
        var n = 0
        for f in history.reversed() { if f.hours >= goal { n += 1 } else { break } }
        return n
    }

    private var badges: [Badge] {
        var out: [Badge] = []
        let week = week
        let met = week.filter { $0.hours >= goal }.count
        if week.count >= 3, met == week.count {
            out.append(Badge(title: String(localized: "Perfect week"), symbol: "star.fill", celebrates: true))
        }
        if history.count >= 3, let best = history.max(by: { $0.hours < $1.hours }), week.contains(best), best.hours >= goal {
            out.append(Badge(title: String(localized: "Personal best · \(NoopDurationText.short(minutes: Int(best.hours * 60)))"),
                             symbol: "trophy.fill", celebrates: true))
        }
        if streak >= 3 {
            out.append(Badge(title: String(localized: "\(streak)-fast streak"), symbol: "flame.fill", celebrates: false))
        }
        return out
    }

    private var praise: String? {
        let cal = Calendar.current
        let met = week.filter { $0.hours >= goal }.count
        guard met > 0, let thisStart = cal.dateInterval(of: .weekOfYear, for: Date())?.start else { return nil }
        let earlier = Dictionary(grouping: history.filter { $0.hours >= goal }) {
            cal.dateInterval(of: .weekOfYear, for: Self.endDay($0))?.start ?? .distantPast
        }.filter { $0.key < thisStart }
        if earlier.isEmpty || earlier.values.allSatisfy({ $0.count < met }) {
            return earlier.isEmpty ? nil : String(localized: "Your best week in 60 days.")
        }
        if let lastAsGood = earlier.filter({ $0.value.count >= met }).keys.max(),
           let lastWeek = cal.date(byAdding: .weekOfYear, value: -1, to: thisStart), lastAsGood < lastWeek {
            return String(localized: "Your best week since \(lastAsGood.formatted(.dateTime.day().month(.wide))).")
        }
        if streak >= 3 { return String(localized: "\(streak) in a row at \(goalHours) h or more.") }
        return nil
    }

    private var shown: [FastLog.Past] { Array(history.suffix(14)) }

    private var ceiling: Double { max(goal + 6, min(shown.map(\.hours).max() ?? goal, 30)) }

    private var bars: some View {
        let shown = shown
        return VStack(alignment: .leading, spacing: NoopSpace.s) {
            NoopSectionLabel(shown.count == 1 ? String(localized: "Your fast") : String(localized: "Last \(shown.count) fasts"))
            Chart {
                ForEach(Array(shown.enumerated()), id: \.element.id) { i, f in
                    let up = i < risen
                    BarMark(x: .value("Fast", i), y: .value("Hours", up ? min(f.hours, ceiling) : 0), width: .fixed(shown.count > 7 ? 12 : 22))
                        .foregroundStyle(up && f.hours >= goal ? AnyShapeStyle(tone.gradient) : AnyShapeStyle(tone.opacity(0.28)))
                        .cornerRadius(4)
                        .annotation(position: .top, spacing: 3) {

                            if up, f.hours > ceiling {
                                Text(NoopDurationText.short(minutes: Int(f.hours * 60)))
                                    .font(NoopHTMLFont.sans(NoopType.eyebrow, weight: .semibold)).foregroundStyle(tone).fixedSize()
                            }
                        }
                }
                RuleMark(y: .value("Goal", goal))
                    .foregroundStyle(NoopHTMLColor.copy.opacity(0.6))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 4]))
                    .annotation(position: .top, alignment: .trailing, spacing: 3) {
                        Text("\(goalHours) h").font(NoopHTMLFont.sans(NoopType.eyebrow, weight: .semibold))
                            .foregroundStyle(NoopHTMLColor.copy)
                    }
            }
            .chartYScale(domain: 0...ceiling)
            .chartXScale(domain: -0.6...Double(max(shown.count, 7)) - 0.4)
            .chartXAxis(.hidden).chartYAxis(.hidden)
            .noopChart(x: Int.self, snap: Array(shown.indices)) { i in
                guard shown.indices.contains(i) else { return nil }
                let f = shown[i]
                return NoopChartReadout(value: NoopDurationText.short(minutes: Int(f.hours * 60)),
                                        detail: Self.endDay(f).formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)))
            }
            .frame(height: 150)
            if let first = shown.first, let last = shown.last, shown.count > 1 {
                HStack {
                    Text(Self.endDay(first).formatted(.dateTime.day().month(.abbreviated)))
                    Spacer()
                    Text(Self.endDay(last).formatted(.dateTime.day().month(.abbreviated)))
                }
                .font(NoopHTMLFont.sans(NoopType.eyebrow)).foregroundStyle(NoopHTMLColor.faint)
            }
        }
        .padding(NoopSpace.cardPadding)
        .background(Color.white.opacity(0.04), in: RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous))
    }

    @ViewBuilder
    private func nightsBlock(_ c: DetoxLog.Comparison) -> some View {
        VStack(alignment: .leading, spacing: NoopSpace.s) {
            NoopSectionLabel(String(localized: "Your nights in a \(goalHours) h fast"))
            if c.ready {
                NoopChangeRows(changes: c.changes)
                Text(String(localized: "\(c.duringNights) nights in a fast, against \(c.beforeNights) others"))
                    .font(NoopHTMLFont.sans(NoopType.eyebrow)).foregroundStyle(NoopHTMLColor.faint)
            } else {
                Text(String(localized: "Shows after 7 nights in a fast and 7 without. \(min(c.duringNights, DetoxLog.minNights)) of 7 so far."))
                    .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var weeks: some View {
        let cal = Calendar.current
        let groups = Dictionary(grouping: history.reversed()) { cal.dateInterval(of: .weekOfYear, for: Self.endDay($0))?.start ?? .distantPast }
        let starts = groups.keys.sorted(by: >)
        let longest = max(goal, history.map(\.hours).max() ?? goal)
        return VStack(alignment: .leading, spacing: NoopSpace.l) {
            ForEach(starts, id: \.self) { start in
                VStack(alignment: .leading, spacing: NoopSpace.xs) {
                    NoopSectionLabel(Self.weekTitle(start))
                    VStack(spacing: 0) {
                        ForEach(Array((groups[start] ?? []).enumerated()), id: \.element.id) { i, f in
                            if i > 0 { Divider().overlay(NoopHTMLColor.border) }
                            row(f, longest: min(longest, 30))
                        }
                    }
                    .padding(.horizontal, NoopSpace.cardPadding)
                    .background(Color.white.opacity(0.04), in: RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous))
                }
            }
        }
    }

    private func row(_ f: FastLog.Past, longest: Double) -> some View {
        let start = Date(timeIntervalSince1970: TimeInterval(f.start))
        let end = Self.endDay(f)
        let atGoal = f.hours >= goal
        return HStack(spacing: NoopSpace.s) {
            VStack(alignment: .leading, spacing: 2) {
                Text(end.formatted(.dateTime.weekday(.wide)))
                    .font(NoopHTMLFont.sans(NoopType.footnote, weight: .medium)).foregroundStyle(NoopHTMLColor.ink)
                Text("\(start.formatted(date: .omitted, time: .shortened)) – \(end.formatted(date: .omitted, time: .shortened))")
                    .font(NoopHTMLFont.sans(NoopType.eyebrow)).foregroundStyle(NoopHTMLColor.muted)
                    .lineLimit(1).minimumScaleFactor(0.85).monospacedDigit()
            }
            .frame(width: 118, alignment: .leading)

            GeometryReader { proxy in
                let w = proxy.size.width
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.06))
                    Capsule().fill(atGoal ? AnyShapeStyle(tone.gradient) : AnyShapeStyle(tone.opacity(0.35)))
                        .frame(width: max(6, w * min(1, f.hours / longest)))
                    Rectangle().fill(NoopHTMLColor.copy.opacity(0.7))
                        .frame(width: 1, height: 10)
                        .offset(x: w * min(1, goal / longest))
                }
                .frame(height: 6)
                .frame(maxHeight: .infinity)
            }
            .frame(height: 20)
            Text(NoopDurationText.short(minutes: Int(f.hours * 60)))
                .font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold)).monospacedDigit()
                .foregroundStyle(atGoal ? tone : NoopHTMLColor.copy)
                .frame(minWidth: 62, alignment: .trailing)
        }
        .frame(minHeight: 52)
        .accessibilityElement(children: .combine)
        .accessibilityValue(atGoal ? String(localized: "Reached your goal") : "")
    }

    private var empty: some View {
        VStack(spacing: NoopSpace.s) {
            Image(systemName: "timer").font(.system(size: 30, weight: .light)).foregroundStyle(tone)
                .frame(width: 64, height: 64).background(tone.opacity(0.12), in: Circle())
            Text("No fasts yet".noopLocalized)
                .font(NoopHTMLFont.outfit(NoopType.title3)).foregroundStyle(NoopHTMLColor.ink)
            Text("Start a fast from the Fasting card, or log your meals and the gaps between them show here.".noopLocalized)
                .font(NoopHTMLFont.sans(NoopType.footnote)).foregroundStyle(NoopHTMLColor.copy)
                .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 80)
    }

    private static func endDay(_ f: FastLog.Past) -> Date { Date(timeIntervalSince1970: TimeInterval(f.end)) }

    private static func weekTitle(_ start: Date) -> String {
        let cal = Calendar.current
        let thisWeek = cal.dateInterval(of: .weekOfYear, for: Date())?.start
        if start == thisWeek { return String(localized: "This week") }
        if let thisWeek, let last = cal.date(byAdding: .weekOfYear, value: -1, to: thisWeek), start == last {
            return String(localized: "Last week")
        }
        let end = cal.date(byAdding: .day, value: 6, to: start) ?? start
        return "\(start.formatted(.dateTime.day().month(.abbreviated))) – \(end.formatted(.dateTime.day().month(.abbreviated)))"
    }

    #if DEBUG
    static func sample(_ kind: String) -> [FastLog.Past] {
        let lengths: [Double] = kind == "empty" ? [] : kind == "one" ? [16.5]
            : kind == "perfect" ? [14.2, 15.8, 13.4, 15.1, 12.9, 14.6, 15.4, 13.2, 14.8, 16.2, 17.4, 16.8, 18.1, 44.6, 16.3]
            : [14.2, 17.8, 15.4, 43.4, 19.3, 18.2, 15.9, 12.1, 14.0, 15.1, 10.5, 13.6, 13.6, 14.6, 16.4, 15.8, 17.1, 12.9]
        let now = Int(Date().timeIntervalSince1970)
        return lengths.enumerated().map { i, h in
            let end = now - (lengths.count - 1 - i) * 86_400 * 3 / 2 - 3600
            return FastLog.Past(start: end - Int(h * 3600), end: end, started: i % 3 == 0)
        }
    }
    #endif
}

struct NoopFastingPlanSheet: View {
    let done: () -> Void
    @State private var goals = NutritionGoals.load()
    @State private var safety = false

    var body: some View {
        VStack(alignment: .leading, spacing: NoopSpace.m) {
            Text("Your fast".noopLocalized)
                .font(NoopHTMLFont.outfit(NoopType.title3, weight: .regular))
                .foregroundStyle(NoopHTMLColor.ink)
            NoopSectionLabel("Plan")
            NoopFlowLayout(spacing: NoopSpace.xs) {
                ForEach(NutritionGoals.fastingPlans, id: \.title) { plan in
                    NoopChip(title: plan.title.noopLocalized,
                             isOn: goals.fastingStyle == plan.style && (plan.hours == nil || goals.fastGoalHours == plan.hours)) {
                        goals.fasting = plan.style
                        if let hours = plan.hours { goals.fastHours = hours }
                        if plan.style == .fiveTwo, Set(goals.lowDays ?? []).count != 2 { goals.lowDays = [2, 5] }
                        if plan.style != .none, !UserDefaults.standard.bool(forKey: FastLog.safetySeenKey) { safety = true }
                    }
                }
            }

            switch goals.fastingStyle {
            case .window16: windowRow
            case .fiveTwo: lowDaysRow
            case .none: EmptyView()
            }
            NoopSectionLabel("What breaks it")
            HStack(spacing: NoopSpace.xs) {
                NoopChip(title: String(localized: "Clean"), isOn: goals.fastRule == .clean) { goals.fastBreak = .clean }
                NoopChip(title: String(localized: "Strict"), isOn: goals.fastRule == .strict) { goals.fastBreak = .strict }
            }
            Text(goals.fastRule == .clean
                 ? String(localized: "Water, black coffee, plain tea and supplements keep it. Food over \(Int(FastLog.cleanKcal)) kcal and alcohol end it.")
                 : String(localized: "Any calories end it."))
                .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            NoopActionButton(title: "Save") {

                if goals.fastingStyle != .none, NutritionGoals.load().fastingStyle == .none {
                    NoopPageLayout.place("intake-fasting", page: "nutrition", catalog: NoopNutritionScreen.sections, after: ["intake-food"])
                }
                goals.save()
                NoopHaptics.play(.save)
                FoodLog.changed()
                NotificationCenter.default.post(name: .noopFastChanged, object: nil)
                done()
            }
        }
        .padding(NoopSpace.l)
        .sensoryFeedback(.selection, trigger: goals.fasting)
        .sensoryFeedback(.selection, trigger: goals.fastHours)
        .sensoryFeedback(.selection, trigger: goals.fastBreak)
        .noopAnimation(NoopMotion.reveal, value: goals.fasting)
        .sheet(isPresented: $safety) {
            NoopFastingSafetySheet { safety = false }.noopFloatingSheet(height: 520)
        }
    }

    private var windowRow: some View {
        let end = goals.windowEndMinute
        return HStack(spacing: NoopSpace.s) {
            NoopIconButton(systemImage: "minus", size: .small, label: String(localized: "Earlier")) {
                goals.windowEndMinute = ((end ?? 20 * 60) - 30 + 1440) % 1440
            }
            Text(end.map { String(localized: "Eat \(Self.clock($0 - goals.windowMinutes)) to \(Self.clock($0))") }
                 ?? String(localized: "\(24 - goals.fastGoalHours) hours, ending when your kitchen closes"))
                .font(NoopHTMLFont.sans(NoopType.footnote, weight: .medium))
                .foregroundStyle(NoopHTMLColor.ink)
                .monospacedDigit()
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
            NoopIconButton(systemImage: "plus", size: .small, label: String(localized: "Later")) {
                goals.windowEndMinute = ((end ?? 20 * 60) + 30) % 1440
            }
        }
    }

    private var lowDaysRow: some View {
        let low = Set(goals.lowDays ?? [])
        let symbols = Calendar.current.veryShortWeekdaySymbols
        let order = (0..<7).map { (Calendar.current.firstWeekday - 1 + $0) % 7 + 1 }
        return VStack(alignment: .leading, spacing: NoopSpace.xs) {
            HStack(spacing: 6) {
                ForEach(order, id: \.self) { weekday in
                    NoopChip(title: symbols[weekday - 1], isOn: low.contains(weekday)) {
                        var days = goals.lowDays ?? []
                        if let i = days.firstIndex(of: weekday) { days.remove(at: i) }
                        else { days.append(weekday); if days.count > 2 { days.removeFirst() } }
                        goals.lowDays = days
                    }
                }
            }
            Text(low.count == 2
                 ? String(localized: "Low days \(Int(NutritionGoals.lowDayKcal)) kcal; the other five make up the week.")
                 : String(localized: "Pick two low days."))
                .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
        }
    }

    private static func clock(_ minute: Int) -> String {
        let m = ((minute % 1440) + 1440) % 1440
        let date = Calendar.current.date(bySettingHour: m / 60, minute: m % 60, second: 0, of: Date()) ?? Date()
        return date.formatted(date: .omitted, time: .shortened)
    }
}

struct NoopFastingSafetySheet: View {
    let done: () -> Void

    private static let lines: [(symbol: String, text: String)] = [
        ("person.fill.questionmark", "Not for anyone under 18, pregnant or breastfeeding."),
        ("heart.text.square.fill", "Not with a past eating disorder."),
        ("cross.case.fill", "On insulin or diabetes pills that lower blood sugar? Talk to your doctor first."),
        ("fork.knife", "Feel dizzy, faint or unwell? Eat. Ending early is fine."),
        ("timer", "Aura times fasts up to 72 hours. It is not medical advice."),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: NoopSpace.m) {
            Text("Before you fast".noopLocalized)
                .font(NoopHTMLFont.outfit(NoopType.title3, weight: .regular))
                .foregroundStyle(NoopHTMLColor.ink)
            ForEach(Self.lines, id: \.text) { line in
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: line.symbol)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(NoopIntakeTone.fasting)
                        .frame(width: 24)
                    Text(line.text.noopLocalized)
                        .font(NoopHTMLFont.sans(NoopType.footnote))
                        .foregroundStyle(NoopHTMLColor.copy)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
            NoopActionButton(title: "I understand") {
                UserDefaults.standard.set(true, forKey: FastLog.safetySeenKey)
                done()
            }
        }
        .padding(NoopSpace.l)
    }
}
#endif
