#if os(iOS)
import SwiftUI
import StrandFitness

struct NoopGoalsScreen: View {
    var navigation: NoopNavigation
    @ObservedObject private var store = NoopGoalsStore.shared
    @Environment(Repository.self) private var repo

    @State private var month = NoopGoalsStore.cal.dateInterval(of: .month, for: Date())?.start ?? Date()
    @State private var editing: NoopGoalEditRequest?
    @State private var pausing = false
    @State private var howOpen = false
    @State private var rewardsOpen = false

    var body: some View {
        NoopFitnessPage(navigation: navigation, title: "Goals") {
            VStack(alignment: .leading, spacing: 26) {
                if let reading = store.streak {
                    hero(reading)
                }
                if store.loaded || store.streak != nil {
                    NoopNextUpSection()
                    if let recap = store.recap { recapCard(recap) }
                    NoopQuestsSection()
                    if store.streaksOn { NoopRewardsRow { rewardsOpen = true } }
                    goalsSection
                    NoopBodyAgeTargetsSection { navigation.push(.ages) }
                }
                if let reading = store.streak {
                    if !reading.days.isEmpty {
                        VStack(alignment: .leading, spacing: NoopSpace.xs) {
                            NoopSectionHeader("Your days")
                            NoopStreakMonth(reading: reading, month: $month)
                                .padding(NoopSpace.m)
                                .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous).strokeBorder(NoopHTMLColor.border, lineWidth: 0.5))
                        }
                    }
                    rulesSection(reading)
                } else if !store.loaded {
                    loading
                }
            }
            .padding(.top, NoopSpace.xs)
        }
        .task(id: repo.refreshSeq) { await store.refresh(repo: repo) }
        .onReceive(NotificationCenter.default.publisher(for: NoopFitnessModel.changed)) { _ in
            Task { await store.refresh(repo: repo) }
        }
        .sheet(item: $editing) { request in
            NoopPeriodGoalSheet(request: request).environment(repo).noopSheet()
        }
        .sheet(isPresented: $pausing) {
            NoopStreakPauseSheet().noopFloatingSheet(height: 580)
        }
        .sheet(isPresented: $rewardsOpen) {
            NoopRewardsSheet().noopSheet()
        }
    }

    private func hero(_ r: ActivityStreak.Reading) -> some View {
        let line = NoopGoalsText.streakLine(r, pause: store.activePause)
        let next = ActivityStreak.nextMilestone(after: r.current)
        let previous = ActivityStreak.milestones.last { $0 <= r.current } ?? 0
        return VStack(alignment: .leading, spacing: NoopSpace.m) {
            HStack(alignment: .center, spacing: NoopSpace.m) {
                NoopStreakFlame(count: r.current, cover: r.todayCover, atRisk: r.atRisk,
                                size: NoopStreakFlame.size(for: r.current, base: 62), breathes: true)
                    .frame(width: 92, height: 92)
                VStack(alignment: .leading, spacing: 0) {
                    Text("\(r.current)")
                        .font(NoopHTMLFont.outfit(NoopType.display, weight: .light)).tracking(-3.5)
                        .foregroundStyle(NoopHTMLColor.ink).monospacedDigit()
                        .contentTransition(.numericText(value: Double(r.current)))
                        .noopAnimation(NoopMotion.swap, value: r.current)
                        .minimumScaleFactor(0.6).lineLimit(1)
                    Text("day streak")
                        .font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold)).foregroundStyle(NoopHTMLColor.copy)
                        .padding(.top, -10)
                }
                Spacer(minLength: 0)
                if r.longest > r.current {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text("\(r.longest)").font(NoopHTMLFont.outfit(NoopType.title3)).monospacedDigit().foregroundStyle(NoopHTMLColor.inkSoft)
                        Text("best").font(NoopHTMLFont.sans(NoopType.eyebrow, weight: .semibold)).foregroundStyle(NoopHTMLColor.muted)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("Best \(r.longest) days")
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("\(r.current)-day streak")

            HStack(alignment: .top, spacing: NoopSpace.s) {
                Text(line.text.noopLocalized)
                    .font(NoopHTMLFont.sans(NoopType.body, weight: .medium))
                    .foregroundStyle(line.warn ? NoopHTMLColor.amber : NoopHTMLColor.ink)
                    .lineSpacing(3).fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)

                if r.current > 0 { AuraShareIconButton(origin: .streak) }
            }

            if NoopChallengePanel.hasContent {
                NoopChallengePanel()
            } else if r.current > 0 {
                VStack(alignment: .leading, spacing: 7) {
                    HStack {
                        Text("Next: \(next) days").font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold)).foregroundStyle(NoopHTMLColor.inkSoft)
                        Spacer()
                        Text(next - r.current == 1 ? String(localized: "1 day to go") : String(localized: "\(next - r.current) days to go"))
                            .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy).monospacedDigit()
                    }
                    GeometryReader { geo in
                        let f = CGFloat(r.current - previous) / CGFloat(max(1, next - previous))
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.white.opacity(0.07))
                            Capsule().fill(LinearGradient(colors: [NoopHTMLColor.warm, NoopHTMLColor.amber], startPoint: .leading, endPoint: .trailing))
                                .frame(width: max(6, geo.size.width * f))
                        }
                    }
                    .frame(height: 6)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    private var goalsSection: some View {
        VStack(alignment: .leading, spacing: NoopSpace.xs) {
            NoopSectionHeader(title: "Your goals") {
                if !store.goals.isEmpty {
                    NoopIconButton(systemImage: "plus", size: .small, label: "New goal") { editing = .new }
                }
            }
            if store.readings.isEmpty {
                firstGoal
            } else {
                VStack(spacing: NoopSpace.s) {
                    ForEach(store.readings) { r in
                        NoopGoalCard(reading: r) { editing = .edit(r.goal) }
                    }
                }
            }
        }
    }

    private var firstGoal: some View {
        VStack(alignment: .leading, spacing: NoopSpace.s) {
            Text("Set your first goal")
                .font(NoopHTMLFont.outfit(NoopType.title3)).tracking(-0.4).foregroundStyle(NoopHTMLColor.ink)
            Text(store.sessions.isEmpty
                 ? "Pick one you will actually keep. Start small: you can raise it any time."
                 : "Pick one you will actually keep. These come from your last few weeks, and you can change them any time.")
                .font(NoopHTMLFont.sans(NoopType.footnote)).foregroundStyle(NoopHTMLColor.copy)
                .lineSpacing(3).fixedSize(horizontal: false, vertical: true)
            VStack(spacing: NoopSpace.xs) {
                ForEach(templates, id: \.id) { g in
                    Button {
                        noopWithAnimation(NoopMotion.swap) { store.upsert(g) }
                    } label: {
                        HStack(spacing: NoopSpace.s) {
                            NoopGoalSportDisc(sport: g.sport, tone: NoopHTMLColor.warm, size: 32)
                            Text(NoopGoalsText.title(g))
                                .font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink)
                            Spacer(minLength: 0)
                            Image(systemName: "plus").font(.system(size: 13, weight: .bold)).foregroundStyle(NoopHTMLColor.warm)
                        }
                        .padding(.horizontal, NoopSpace.s).frame(minHeight: 52)
                        .background(Color.white.opacity(0.04), in: RoundedRectangle(cornerRadius: NoopRadius.control, style: .continuous))
                    }
                    .buttonStyle(NoopHTMLPressStyle())
                    .accessibilityLabel("Add goal: \(NoopGoalsText.title(g))")
                }
            }
            NoopActionButton(title: "Make your own", variant: .secondary, size: .medium) { editing = .new }
        }
        .padding(NoopSpace.m)
        .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous).strokeBorder(NoopHTMLColor.border, lineWidth: 0.5))
    }

    private var templates: [PeriodGoal] {
        let s = store.sessions, now = Date(), cal = NoopGoalsStore.cal
        let distanceSport = store.sports.first { sport in
            PeriodGoal.naturalMetric(for: sport) == .distance && s.contains { $0.sport == sport && $0.distanceM > 0 }
        }
        var out: [PeriodGoal] = []
        let sport = distanceSport ?? "Running"
        let km = PeriodGoal.suggestions(period: .week, metric: .distance, sport: sport, sessions: s, now: now, calendar: cal)?.steady ?? 10_000
        out.append(PeriodGoal(period: .week, metric: .distance, sport: sport, target: km))
        let n = PeriodGoal.suggestions(period: .week, metric: .sessions, sport: nil, sessions: s, now: now, calendar: cal)?.steady ?? 3
        out.append(PeriodGoal(period: .week, metric: .sessions, sport: nil, target: max(2, n)))
        let t = PeriodGoal.suggestions(period: .month, metric: .time, sport: nil, sessions: s, now: now, calendar: cal)?.steady ?? 12 * 3600
        out.append(PeriodGoal(period: .month, metric: .time, sport: nil, target: t))
        return out
    }

    private func recapCard(_ r: NoopGoalsStore.WeekRecap) -> some View {
        let perfect = r.daysKept >= 7
        return VStack(alignment: .leading, spacing: NoopSpace.s) {
            NoopSectionLabel("Last week")
            if store.streaksOn {
                Text(perfect ? String(localized: "A perfect week. All seven days kept.") : String(localized: "You kept \(r.daysKept) of 7 days."))
                    .font(NoopHTMLFont.outfit(NoopType.title3)).tracking(-0.4)
                    .foregroundStyle(perfect ? NoopHTMLColor.warm : NoopHTMLColor.ink)
                Text(r.trainedDays == 1 ? String(localized: "1 day trained.") : String(localized: "\(r.trainedDays) days trained."))
                    .font(NoopHTMLFont.sans(NoopType.footnote)).foregroundStyle(NoopHTMLColor.copy)
            }
            if !r.goals.isEmpty {
                VStack(spacing: NoopSpace.xs) {
                    ForEach(r.goals) { g in
                        HStack(spacing: 10) {
                            Image(systemName: g.progress.complete ? "checkmark.circle.fill" : "circle.dashed")
                                .font(.system(size: 17, weight: .semibold))
                                .foregroundStyle(g.progress.complete ? NoopHTMLColor.green : NoopHTMLColor.faint)
                            Text(NoopGoalsText.title(g.goal)).font(NoopHTMLFont.sans(NoopType.footnote, weight: .medium)).foregroundStyle(NoopHTMLColor.inkSoft)
                            Spacer(minLength: 0)
                            Text(g.progress.complete ? "Done" : "\(Int((g.progress.fraction * 100).rounded()))%")
                                .font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold)).monospacedDigit()
                                .foregroundStyle(g.progress.complete ? NoopHTMLColor.green : NoopHTMLColor.copy)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                if let first = r.goals.first?.goal {
                    NoopActionButton(title: "Adjust this week", variant: .secondary, size: .medium) { editing = .edit(first) }
                }
            }
        }
        .padding(NoopSpace.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            LinearGradient(colors: [NoopHTMLColor.warm.opacity(perfect ? 0.12 : 0.05), NoopHTMLColor.card], startPoint: .topLeading, endPoint: .bottomTrailing),
            in: RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous).strokeBorder(NoopHTMLColor.border, lineWidth: 0.5))
    }

    private func rulesSection(_ r: ActivityStreak.Reading) -> some View {
        let monthName = Date().formatted(.dateTime.month(.wide))
        return VStack(alignment: .leading, spacing: NoopSpace.xs) {
            NoopSectionHeader("How your streak works")
            VStack(alignment: .leading, spacing: 0) {
                ruleRow("figure.run", NoopHTMLColor.warm, "Train", "Any session you chose to do keeps the day. Short bouts the strap noticed on its own do not.")
                divider
                ruleRow("moon.zzz.fill", NoopHTMLColor.green, "Earned rest", "When recovery is in the red or your HRV trend sits below your normal, resting is the right call, and the day counts on its own.")
                divider
                VStack(alignment: .leading, spacing: NoopSpace.s) {
                    ruleRow("bed.double.fill", NoopHTMLColor.warm, "Free rest days",
                            r.restLeftThisWeek == store.restPerWeek || store.restPerWeek == 0
                                ? (store.restPerWeek == 0 ? String(localized: "None. Every day needs training or earned rest.") : String(localized: "\(store.restPerWeek) a week, taken on their own when you do not train."))
                                : String(localized: "\(r.restLeftThisWeek) of \(store.restPerWeek) left this week."))
                    HStack(spacing: NoopSpace.xs) {
                        ForEach(0...3, id: \.self) { n in
                            NoopChip(title: n == 0 ? "None" : "\(n)", isOn: store.restPerWeek == n) { store.restPerWeek = n }
                        }
                    }
                    .padding(.leading, 46)
                }
                .padding(.bottom, NoopSpace.s)
                divider
                ruleRow("snowflake", NoopHTMLColor.blueLight, "Freezes",
                        (r.freezesLeftThisMonth > 0 ? String(localized: "One a month, used only when a day has nothing else to hold it. Yours for \(monthName.noopLocalized) is still there.")
                                                    : String(localized: "One a month. You used \(monthName.noopLocalized)'s; a new one arrives on the 1st."))
                        + (r.freezesBanked > 0 ? String(localized: " You also hold \(r.freezesBanked) won from chests.") : String(localized: " Chests can hold more.")))
                divider
                VStack(alignment: .leading, spacing: NoopSpace.s) {
                    ruleRow("pause.fill", NoopHTMLColor.inkSoft, "Pause",
                            store.activePause.map { String(localized: "Paused through \($0.end.formatted(.dateTime.weekday(.wide).day().month(.abbreviated))).") }
                                ?? String(localized: "Ill, injured or away? Paused days hold your count without adding to it."))
                    HStack {
                        if store.activePause != nil {
                            NoopActionButton(title: "Resume now", variant: .secondary, size: .small, fullWidth: false) {
                                NoopHaptics.play(.resume)
                                noopWithAnimation(NoopMotion.swap) { store.resume() }
                            }
                        } else {
                            NoopActionButton(title: "Pause streak", variant: .secondary, size: .small, fullWidth: false) { pausing = true }
                        }
                    }
                    .padding(.leading, 46)
                }
                .padding(.bottom, NoopSpace.s)
            }
            .padding(.horizontal, NoopSpace.m)
            .padding(.top, NoopSpace.xxs)
            .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous).strokeBorder(NoopHTMLColor.border, lineWidth: 0.5))
        }
    }

    private var divider: some View { Divider().overlay(NoopHTMLColor.border).padding(.leading, 46) }

    private func ruleRow(_ symbol: String, _ tint: Color, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: NoopSpace.s) {
            Image(systemName: symbol).font(.system(size: 14, weight: .semibold)).foregroundStyle(tint)
                .frame(width: 34, height: 34).background(tint.opacity(0.13), in: Circle())
            VStack(alignment: .leading, spacing: 3) {
                Text(title.noopLocalized).font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink)
                Text(detail.noopLocalized).font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
                    .lineSpacing(3).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, NoopSpace.s)
        .accessibilityElement(children: .combine)
    }

    private var loading: some View {
        VStack(alignment: .leading, spacing: NoopSpace.m) {
            RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous).fill(NoopHTMLColor.card).frame(height: 150)
            RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous).fill(NoopHTMLColor.card).frame(height: 190)
        }
        .redacted(reason: .placeholder)
        .accessibilityLabel("Loading goals")
    }
}

enum NoopGoalEditRequest: Identifiable {
    case new
    case edit(PeriodGoal)
    var id: String {
        switch self {
        case .new: "new"
        case .edit(let g): g.id
        }
    }
}

struct NoopPeriodGoalSheet: View {
    let request: NoopGoalEditRequest
    @ObservedObject private var store = NoopGoalsStore.shared
    @Environment(Repository.self) private var repo
    @Environment(\.dismiss) private var dismiss
    @Environment(\.noopAccent) private var accent

    @State private var period: PeriodGoal.Period = .week
    @State private var metric: PeriodGoal.Metric = .distance
    @State private var sport: String? = "Running"
    @State private var choice: Choice = .steady
    @State private var own: Double = 10_000
    @State private var started = false

    @State private var metricPicked = false

    enum Choice { case steady, build, own }

    private var existing: PeriodGoal? {
        if case .edit(let g) = request { return g }
        return nil
    }

    private var suggestion: (steady: Double, build: Double)? {
        PeriodGoal.suggestions(period: period, metric: metric, sport: sport, sessions: store.sessions,
                               now: Date(), calendar: NoopGoalsStore.cal)
    }

    private var target: Double {
        switch (choice, suggestion) {
        case (.steady, let s?): s.steady
        case (.build, let s?): s.build
        default: own
        }
    }

    private var draft: PeriodGoal {
        PeriodGoal(id: existing?.id ?? UUID().uuidString, period: period, metric: metric, sport: sport,
                   target: target, createdAt: existing?.createdAt ?? Date())
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: NoopSpace.l) {
                field("How often") {
                    NoopTabs(options: [("Week", PeriodGoal.Period.week), ("Month", .month), ("Year", .year)], selection: $period)
                }
                field("Measure") {
                    chips(PeriodGoal.Metric.allCases.map { (NoopGoalsText.metric($0), $0) }, selected: metric) { metricPicked = true; metric = $0 }
                }
                field("Sport") {
                    ScrollView(.horizontal) {
                        HStack(spacing: NoopSpace.xs) {
                            NoopChip(title: "All sports", isOn: sport == nil) { sport = nil }
                            ForEach(sportChoices, id: \.self) { s in
                                NoopChip(title: s, isOn: sport == s) { sport = s }
                            }
                        }
                    }
                    .scrollIndicators(.hidden)
                    .scrollClipDisabled()
                }
                field("Target") {
                    VStack(spacing: NoopSpace.xs) {
                        if let s = suggestion {
                            option(.steady, "Keep steady", NoopGoalsText.amount(s.steady, metric), steadyDetail)
                            option(.build, "Build", NoopGoalsText.amount(s.build, metric), "About ten percent more")
                        }
                        ownOption
                    }
                }
                preview
                VStack(spacing: NoopSpace.xs) {
                    NoopActionButton(title: existing == nil ? "Set goal" : "Save") { save() }
                    if let existing {
                        NoopActionButton(title: "Delete goal", variant: .destructive, size: .medium) {
                            store.remove(existing.id)
                            dismiss()
                        }
                    }
                }
            }
            .padding(.horizontal, NoopSpace.l)
            .padding(.top, NoopSpace.s)
            .padding(.bottom, NoopSpace.xxl)
        }
        .scrollIndicators(.hidden)
        .noopSheetHeader { NoopSheetHeader(title: existing == nil ? "New goal" : "Edit goal") { dismiss() } }
        .background(NoopCanvasFill())
        .onAppear(perform: start)
        .onChange(of: period) { _, _ in reset() }
        .onChange(of: metric) { _, _ in
            if movesOnly, sport == NoopSportIcon.strength { sport = firstMovingSport }
            reset()
        }
        .onChange(of: sport) { _, now in
            if existing == nil, !metricPicked { metric = PeriodGoal.naturalMetric(for: now) }
            reset()
        }
        .sensoryFeedback(.selection, trigger: choice)
    }

    private var sportChoices: [String] {
        var list = store.sports
        for s in ["Running", "Cycling", "Walking"] where !list.contains(s) { list.append(s) }
        if movesOnly { list.removeAll { $0 == NoopSportIcon.strength } }
        if let sport, !list.contains(sport), !(movesOnly && sport == NoopSportIcon.strength) { list.insert(sport, at: 0) }
        return list
    }

    private var movesOnly: Bool { metric == .distance || metric == .climb }

    private var firstMovingSport: String {
        store.sports.first { s in s != NoopSportIcon.strength && store.sessions.contains { $0.sport == s && $0.distanceM > 0 } } ?? "Running"
    }

    private var steadyDetail: String {
        switch period {
        case .week: "Your average over the last 4 weeks"
        case .month: "Your average over the last 3 months"
        case .year: "Your last year"
        }
    }

    private func start() {
        guard !started else { return }
        started = true
        if let g = existing {
            period = g.period; metric = g.metric; sport = g.sport
            own = g.target; choice = .own
        } else {
            sport = firstMovingSport
            metric = PeriodGoal.naturalMetric(for: sport)
            reset()
        }
    }

    private func reset() {
        guard started else { return }
        if let g = existing, g.period == period, g.metric == metric, g.sport == sport {
            own = g.target; choice = .own; return
        }
        if let s = suggestion { own = s.steady; choice = .steady } else { own = Self.fallback(period, metric); choice = .own }
    }

    static func fallback(_ p: PeriodGoal.Period, _ m: PeriodGoal.Metric) -> Double {
        let scale: Double = p == .week ? 1 : p == .month ? 4 : 45
        switch m {
        case .distance: return PeriodGoal.nice(10_000 * scale, .distance)
        case .time: return PeriodGoal.nice(3 * 3600 * scale, .time)
        case .climb: return PeriodGoal.nice(500 * scale, .climb)
        case .sessions: return (3 * scale).rounded()
        }
    }

    private var stepSize: Double {
        switch (metric, period) {
        case (.distance, .week): 1_000
        case (.distance, .month): 5_000
        case (.distance, .year): 50_000
        case (.time, .week): 900
        case (.time, .month): 3600
        case (.time, .year): 10 * 3600
        case (.climb, .week): 50
        case (.climb, .month): 250
        case (.climb, .year): 1_000
        case (.sessions, .year): 5
        case (.sessions, _): 1
        }
    }

    private func field<Content: View>(_ title: String, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: NoopSpace.xs) {
            NoopSectionLabel(title)
            content()
        }
    }

    private func chips<V: Equatable>(_ options: [(String, V)], selected: V, pick: @escaping (V) -> Void) -> some View {
        HStack(spacing: NoopSpace.xs) {
            ForEach(options.indices, id: \.self) { i in
                NoopChip(title: options[i].0, isOn: options[i].1 == selected) { pick(options[i].1) }
            }
        }
    }

    private func option(_ c: Choice, _ title: String, _ value: String, _ detail: String) -> some View {
        let on = choice == c
        return Button { noopWithAnimation(NoopMotion.swap) { choice = c } } label: {
            HStack(spacing: NoopSpace.s) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title.noopLocalized).font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink)
                    Text(detail.noopLocalized).font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
                }
                Spacer(minLength: 0)
                Text(value.noopLocalized).font(NoopHTMLFont.outfit(NoopType.title3)).monospacedDigit()
                    .foregroundStyle(on ? accent.fill : NoopHTMLColor.inkSoft)
            }
            .padding(.horizontal, NoopSpace.m).frame(minHeight: 64)
            .background(on ? accent.fill.opacity(0.10) : NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.control + 4, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: NoopRadius.control + 4, style: .continuous)
                .strokeBorder(on ? accent.fill.opacity(0.8) : NoopHTMLColor.border, lineWidth: on ? 1.5 : 0.5))
        }
        .buttonStyle(NoopHTMLPressStyle())
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityLabel("\(title), \(value). \(detail)")
    }

    private var ownOption: some View {
        let on = choice == .own
        return HStack(spacing: NoopSpace.s) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Your own").font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink)
                Text("Any target you like").font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
            }
            Spacer(minLength: 0)
            stepButton("minus", "Less") { own = max(stepSize, own - stepSize) }
            Text(NoopGoalsText.amount(own, metric))
                .font(NoopHTMLFont.outfit(NoopType.subhead + 1)).monospacedDigit()
                .foregroundStyle(on ? accent.fill : NoopHTMLColor.inkSoft)
                .contentTransition(.numericText(value: own))
                .frame(minWidth: 74)
            stepButton("plus", "More") { own += stepSize }
        }
        .padding(.horizontal, NoopSpace.m).frame(minHeight: 64)
        .background(on ? accent.fill.opacity(0.10) : NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.control + 4, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: NoopRadius.control + 4, style: .continuous)
            .strokeBorder(on ? accent.fill.opacity(0.8) : NoopHTMLColor.border, lineWidth: on ? 1.5 : 0.5))
        .contentShape(Rectangle())
        .onTapGesture { noopWithAnimation(NoopMotion.swap) { choice = .own } }
        .sensoryFeedback(.selection, trigger: own)
    }

    private func stepButton(_ symbol: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button {
            noopWithAnimation(NoopMotion.swap) {
                if choice != .own { own = target; choice = .own }
                action()
            }
        } label: {
            Image(systemName: symbol).font(.system(size: 13, weight: .bold)).foregroundStyle(NoopHTMLColor.ink)
                .frame(width: 34, height: 34).background(Color.white.opacity(0.07), in: Circle()).noopHitTarget()
        }
        .buttonStyle(NoopHTMLPressStyle())
        .accessibilityLabel(label.noopLocalized)
    }

    private var preview: some View {
        let g = draft
        let days: Double = period == .week ? 7 : period == .month ? 30.4 : 365
        let perDay = g.metric == .sessions ? nil : NoopGoalsText.amount(g.target / days, g.metric)
        return VStack(alignment: .leading, spacing: 4) {
            Text(NoopGoalsText.title(g))
                .font(NoopHTMLFont.outfit(NoopType.title3)).tracking(-0.4).foregroundStyle(NoopHTMLColor.ink)
                .contentTransition(.opacity)
            if let perDay {
                Text("About \(perDay) a day").font(NoopHTMLFont.sans(NoopType.footnote)).foregroundStyle(NoopHTMLColor.copy)
            }
        }
        .padding(.top, NoopSpace.xs)
        .accessibilityElement(children: .combine)
    }

    private func save() {
        let g = draft
        store.upsert(g)
        if g.metric == .climb { Task { await store.refreshForClimb(repo: repo) } }
        dismiss()
    }
}

struct NoopStreakPauseSheet: View {
    @ObservedObject private var store = NoopGoalsStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var until = Calendar.current.startOfDay(for: Date())
    @State private var from = Calendar.current.startOfDay(for: Date())

    private var cal: Calendar { NoopGoalsStore.cal }

    private var buttonTitle: String {
        let today = cal.startOfDay(for: Date())
        let start = cal.isDate(from, inSameDayAs: today) ? nil
            : cal.isDateInYesterday(from) ? "yesterday" : from.formatted(.dateTime.weekday(.abbreviated))
        let end = until == today ? "today" : until.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
        guard let start else { return until == today ? String(localized: "Pause today") : String(localized: "Pause through \(end)") }
        return String(localized: "Pause from \(start) through \(end)")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: NoopSpace.m) {
            Text("Pause your streak")
                .font(NoopHTMLFont.outfit(NoopType.title3)).tracking(-0.4).foregroundStyle(NoopHTMLColor.ink)
            Text("Ill, injured or away? Paused days hold your count without adding to it. Up to 90 days, and you can resume any time.")
                .font(NoopHTMLFont.sans(NoopType.footnote)).foregroundStyle(NoopHTMLColor.copy)
                .lineSpacing(3).fixedSize(horizontal: false, vertical: true)
            let today = cal.startOfDay(for: Date())

            let starts: [(String, Date)] = (0...NoopGoalsStore.pauseBackDays).map { back in
                let d = cal.date(byAdding: .day, value: -back, to: today) ?? today
                return (back == 0 ? "Today" : back == 1 ? "Yesterday" : d.formatted(.dateTime.weekday(.wide)), d)
            }
            VStack(alignment: .leading, spacing: NoopSpace.xs) {
                label("Starts")
                HStack(spacing: NoopSpace.xs) {
                    ForEach(starts, id: \.0) { s in
                        NoopChip(title: s.0, isOn: cal.isDate(from, inSameDayAs: s.1), size: .medium) { from = s.1 }
                    }
                }
            }
            let sunday = cal.dateInterval(of: .weekOfYear, for: today).flatMap { cal.date(byAdding: .day, value: -1, to: $0.end) } ?? today
            let options: [(String, Date)] = [
                ("Today", today),
                ("Until Sunday", sunday),
                ("A week", cal.date(byAdding: .day, value: 6, to: today) ?? today),
                ("Two weeks", cal.date(byAdding: .day, value: 13, to: today) ?? today),
            ]
            VStack(alignment: .leading, spacing: NoopSpace.xs) {
                label("Ends")
                LazyVGrid(columns: [GridItem(.flexible(), spacing: NoopSpace.xs), GridItem(.flexible())], spacing: NoopSpace.xs) {
                    ForEach(options, id: \.0) { o in
                        NoopChip(title: o.0, isOn: cal.isDate(until, inSameDayAs: o.1), size: .medium) { until = o.1 }
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            DatePicker("Through", selection: $until, in: today...(cal.date(byAdding: .day, value: 89, to: today) ?? today), displayedComponents: .date)
                .font(NoopHTMLFont.sans(NoopType.subhead, weight: .medium))
                .foregroundStyle(NoopHTMLColor.ink)
                .tint(NoopHTMLColor.warm)
            Spacer(minLength: 0)
            NoopActionButton(title: buttonTitle) {
                NoopHaptics.play(.pause)
                store.pause(from: from, through: until)
                dismiss()
            }
        }
        .padding(NoopSpace.l)
        .sensoryFeedback(.selection, trigger: until)
        .sensoryFeedback(.selection, trigger: from)
    }

    private func label(_ text: String) -> some View {
        Text(text.noopLocalized).font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold)).foregroundStyle(NoopHTMLColor.inkSoft)
    }
}

struct NoopStreakMilestoneView: View {
    let days: Int
    let done: () -> Void

    @State private var lit = false
    @State private var shown = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            NoopHTMLColor.canvas.ignoresSafeArea()
            RadialGradient(colors: [NoopHTMLColor.amber.opacity(lit ? 0.32 : 0), .clear], center: .init(x: 0.5, y: 0.36),
                           startRadius: 10, endRadius: 420)
                .ignoresSafeArea()
            VStack(spacing: NoopSpace.l) {
                Spacer()
                NoopStreakFlame(count: days, size: 120, breathes: lit)
                    .scaleEffect(lit ? 1 : (reduceMotion ? 1 : 0.72), anchor: .bottom)
                    .opacity(lit ? 1 : 0)
                    .blur(radius: lit || reduceMotion ? 0 : 8)
                VStack(spacing: 2) {
                    Text("\(shown)")
                        .font(NoopHTMLFont.outfit(NoopType.display + 20, weight: .light)).tracking(-4)
                        .foregroundStyle(NoopHTMLColor.ink).monospacedDigit()
                        .contentTransition(.numericText(value: Double(shown)))
                    Text("day streak")
                        .font(NoopHTMLFont.sans(NoopType.body, weight: .semibold)).foregroundStyle(NoopHTMLColor.warm)
                }
                Text(NoopGoalsText.milestoneLine(days))
                    .font(NoopHTMLFont.sans(NoopType.body)).foregroundStyle(NoopHTMLColor.inkSoft)
                    .multilineTextAlignment(.center).lineSpacing(4)
                    .padding(.horizontal, NoopSpace.xxl)
                    .opacity(lit ? 1 : 0)
                    .offset(y: lit || reduceMotion ? 0 : 8)
                if let (leg, done) = NoopGoalsStore.shared.legShown {
                    NoopLegBar(challenge: leg, done: done,
                               chest: RewardChest.tier(forLeg: leg.legStart, target: leg.target), hero: true)
                        .padding(.horizontal, NoopSpace.xxl)
                        .opacity(lit ? 1 : 0)
                }
                Spacer()
                NoopActionButton(title: "Keep going") { done() }
                    .environment(\.noopAccent, .of(NoopHTMLColor.warm))
                    .padding(.horizontal, NoopSpace.l)
                    .opacity(lit ? 1 : 0)
            }
            .padding(.bottom, NoopSpace.l)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(days)-day streak. \(NoopGoalsText.milestoneLine(days))")
        .onAppear {
            NoopHaptics.play(.milestone)
            shown = max(0, days - min(days, 7))
            noopWithAnimation(.bouncy(duration: 0.7, extraBounce: 0.08)) { lit = true }
            noopWithAnimation(.smooth(duration: 0.9).delay(0.15)) { shown = days }
        }
    }
}

struct NoopFitnessGoalsCard: View {
    var navigation: NoopNavigation
    @ObservedObject private var store = NoopGoalsStore.shared
    @Environment(Repository.self) private var repo

    var body: some View {
        if store.goalsOn { card }
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 0) {
            if store.loaded || store.streak != nil {
                if let r = store.streak {
                let line = NoopGoalsText.streakLine(r, pause: store.activePause)
                HStack(spacing: 12) {
                    NoopStreakFlame(count: r.current, cover: r.todayCover, atRisk: r.atRisk, size: 26)
                        .frame(width: 40, height: 40)
                        .background(NoopHTMLColor.warm.opacity(r.current > 0 ? 0.12 : 0.05), in: Circle())
                    VStack(alignment: .leading, spacing: 2) {
                        Text(r.current == 0 ? String(localized: "No streak yet") : String(localized: "\(r.current)-day streak"))
                            .font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink)
                            .contentTransition(.numericText(value: Double(r.current)))
                        Text(NoopGoalsText.cardLine(line, store: store)).font(NoopHTMLFont.sans(NoopType.caption))
                            .foregroundStyle(line.warn ? NoopHTMLColor.amber : NoopHTMLColor.copy)
                            .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 6)
                    NoopChevron()
                }

                if let next = NoopNextUp.items(store).first, next.showsOnFitness {
                    Text(NoopNextUp.line(next))
                        .font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold)).foregroundStyle(NoopHTMLColor.warm)
                        .padding(.leading, 52).padding(.top, 6)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                } else {
                    HStack(spacing: 12) {
                        Text("Goals")
                            .font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink)
                        Spacer(minLength: 6)
                        NoopChevron()
                    }
                }
                let shown = Array(store.readings.prefix(2))
                if !shown.isEmpty {
                    Divider().overlay(NoopHTMLColor.border).padding(.vertical, 12)
                    VStack(spacing: 12) {
                        ForEach(shown) { NoopGoalBar(reading: $0) }
                    }
                } else if store.loaded {
                    Divider().overlay(NoopHTMLColor.border).padding(.vertical, 12)
                    HStack(spacing: 8) {
                        Image(systemName: "target").font(.system(size: 13, weight: .semibold)).foregroundStyle(NoopHTMLColor.warm)
                        Text("Set a week, month or year goal").font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold))
                            .foregroundStyle(NoopHTMLColor.inkSoft)
                    }
                }
            } else {
                HStack(spacing: 12) {
                    Circle().fill(Color.white.opacity(0.05)).frame(width: 40, height: 40)
                    RoundedRectangle(cornerRadius: 4, style: .continuous).fill(Color.white.opacity(0.05)).frame(width: 140, height: 14)
                    Spacer()
                }
                .accessibilityHidden(true)
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous).strokeBorder(NoopHTMLColor.border, lineWidth: 0.5))
        .noopPressableCard { navigation.push(.fitnessGoals) }
        .accessibilityHint("Opens Goals")
        .task(id: repo.refreshSeq) { await refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NoopFitnessModel.changed)) { _ in Task { await refresh() } }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)) { _ in Task { await refresh() } }
    }

    private func refresh() async {
        await store.refresh(repo: repo)
    }
}
#endif
