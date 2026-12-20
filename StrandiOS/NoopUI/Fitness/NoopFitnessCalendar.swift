#if os(iOS)
import SwiftUI
import UIKit
import WhoopStore

private enum NoopCalendarDates {
    static let cal: Calendar = {
        var c = Calendar.current
        c.firstWeekday = 2
        return c
    }()

    static func monthStart(_ d: Date) -> Date {
        cal.date(from: cal.dateComponents([.year, .month], from: d)) ?? d
    }

    static func weekStart(_ d: Date) -> Date {
        cal.dateInterval(of: .weekOfYear, for: d)?.start ?? d
    }

    static func grid(for month: Date) -> [Date] {
        let first = weekStart(month)
        return (0..<42).compactMap { cal.date(byAdding: .day, value: $0, to: first) }
    }

    static func week(from monday: Date) -> [Date] {
        (0..<7).compactMap { cal.date(byAdding: .day, value: $0, to: monday) }
    }
}

enum NoopCalendarMetric: String, CaseIterable, Identifiable {
    case none, distance, time, elevation, energy
    var id: String { rawValue }
    var title: String {
        switch self {
        case .none: "None"
        case .distance: "Distance"
        case .time: "Active duration"
        case .elevation: "Elevation gain"
        case .energy: "Active energy"
        }
    }
}

final class NoopCalendarIndex {
    let byDay: [Date: [NoopFitnessSession]]
    let plansByDay: [Date: [NoopFitnessSettings.Plan]]
    let climbs: [String: Double]
    let first: Date
    let last: Date
    let months: [Date]
    let weeks: [Date]
    let dayCount: Int
    let filtered: Bool

    init(sessions: [NoopFitnessSession], plans: [NoopFitnessSettings.Plan], activities: Set<String>,
         climbs: [String: Double], now: Date) {
        let cal = NoopCalendarDates.cal
        let shown = activities.isEmpty ? sessions : sessions.filter { activities.contains(Self.activity($0)) }
        byDay = Dictionary(grouping: shown) { $0.day }
            .mapValues { $0.sorted { $0.start < $1.start } }
        plansByDay = Dictionary(grouping: plans) { cal.startOfDay(for: $0.date) }
        self.climbs = climbs
        filtered = !activities.isEmpty

        let thisMonth = NoopCalendarDates.monthStart(now)
        let earliest = sessions.map(\.start).min().map(NoopCalendarDates.monthStart) ?? thisMonth
        let start = min(earliest, cal.date(byAdding: .month, value: -12, to: thisMonth) ?? thisMonth)
        let latestPlan = plans.map(\.date).max().map(NoopCalendarDates.monthStart) ?? thisMonth
        let end = max(latestPlan, cal.date(byAdding: .month, value: 12, to: thisMonth) ?? thisMonth)
        var months: [Date] = []
        var m = start
        while m <= end {
            months.append(m)
            m = cal.date(byAdding: .month, value: 1, to: m) ?? end.addingTimeInterval(1)
        }
        self.months = months
        first = NoopCalendarDates.weekStart(start)
        last = cal.date(byAdding: .day, value: -1, to: cal.date(byAdding: .month, value: 1, to: end) ?? end) ?? end
        var weeks: [Date] = []
        var w = first
        while w <= last {
            weeks.append(w)
            w = cal.date(byAdding: .weekOfYear, value: 1, to: w) ?? last.addingTimeInterval(1)
        }
        self.weeks = weeks
        dayCount = (cal.dateComponents([.day], from: first, to: last).day ?? 0) + 1
    }

    static func activity(_ s: NoopFitnessSession) -> String {
        s.kind == .strength ? NoopSportIcon.strength : s.title
    }

    func day(at row: Int) -> Date {
        NoopCalendarDates.cal.date(byAdding: .day, value: row, to: first) ?? first
    }

    func row(of day: Date) -> Int {
        let n = NoopCalendarDates.cal.dateComponents([.day], from: first, to: day).day ?? 0
        return min(max(0, n), dayCount - 1)
    }

    func sessions(on day: Date) -> [NoopFitnessSession] { byDay[day] ?? [] }

    func plans(on day: Date) -> [NoopFitnessSettings.Plan] {
        let done = sessions(on: day)
        return (plansByDay[day] ?? []).filter { p in !done.contains { $0.routineID == p.routineID } }
    }

    func badge(on day: Date, metric: NoopCalendarMetric) -> String? {
        let done = sessions(on: day)
        guard !done.isEmpty else { return nil }
        switch metric {
        case .none:
            return nil
        case .time:

            let m = Int(done.reduce(0) { $0 + $1.durationS } / 60)
            return m >= 60 ? String(format: "%d:%02d", m / 60, m % 60) : "\(m)m"
        case .energy:
            let k = done.compactMap(\.kcal).reduce(0, +)
            return k > 0 ? "\(Int(k.rounded()))" : nil
        case .distance:
            let m = done.compactMap { $0.row?.distanceM }.reduce(0, +)
            return m > 0 ? String(format: "%.1f", locale: AppLanguage.activeLocale, m / 1000) : nil
        case .elevation:
            let m = done.compactMap { climbs[$0.id] }.reduce(0, +)
            return m > 0 ? "\(Int(m.rounded()))" : nil
        }
    }

    func estimatedHeight(of row: Int) -> CGFloat {
        let d = day(at: row)
        let items = sessions(on: d).count + plans(on: d).count
        var height: CGFloat = items == 0 ? 100 : 62 + CGFloat(items) * 104
        if NoopCalendarDates.cal.component(.day, from: d) == 1 { height += 170 }
        return height
    }
}

struct NoopFitnessCalendarScreen: View {
    var navigation: NoopNavigation
    @ObservedObject var fitness: NoopFitnessModel
    @EnvironmentObject private var settings: NoopFitnessSettings
    @Environment(Repository.self) private var repo
    @Environment(AppModel.self) private var model
    @EnvironmentObject private var liftFlow: NoopLiftFlowModel
    @Environment(\.noopAccent) private var accent

    @State private var selected: Date
    @State private var month: Date?
    @State private var weekStart: Date?
    @AppStorage("fitness.calendar.collapsed") private var collapsed = false
    @AppStorage("fitness.calendar.metric") private var metricRaw = NoopCalendarMetric.none.rawValue
    @State private var activities: Set<String> = []
    @State private var climbs: [String: Double] = [:]
    @State private var index: NoopCalendarIndex?
    @State private var indexVersion = 0
    @State private var cardHeight: CGFloat = 0

    @State private var insets = UIEdgeInsets(top: 59, left: 0, bottom: 34, right: 0)
    @State private var pickingMetric = false
    @State private var pickingActivities = false
    @State private var planningDay: NoopCalendarSheetDay?
    @State private var loggingDay: NoopCalendarSheetDay?
    @State private var pageTick = 0
    @State private var list = NoopCalendarListController()

    @State private var pagerQuietUntil = Date.distantPast
    @Namespace private var ring

    private static let rowHeight: CGFloat = 46

    private static var debugOpenDay: Date? {
        #if DEBUG
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--noop-calendar-day"), args.indices.contains(i + 1) else { return nil }
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"
        return f.date(from: args[i + 1])
        #else
        return nil
        #endif
    }
    private static let collapse = Animation.spring(duration: 0.38, bounce: 0)

    init(navigation: NoopNavigation, fitness: NoopFitnessModel) {
        self.navigation = navigation
        self.fitness = fitness
        let start = NoopCalendarDates.cal.startOfDay(for: navigation.fitnessCalendarDay ?? Self.debugOpenDay ?? Date())
        _selected = State(initialValue: start)
        _month = State(initialValue: NoopCalendarDates.monthStart(start))
        _weekStart = State(initialValue: NoopCalendarDates.weekStart(start))
    }

    private var metric: NoopCalendarMetric { NoopCalendarMetric(rawValue: metricRaw) ?? .none }

    private var today: Date { NoopCycleDay.date(NoopCycleDay.today(repo)) ?? NoopCalendarDates.cal.startOfDay(for: Date()) }
    private var plansKey: [String] { settings.plans.map { "\($0.id)" } }

    var body: some View {
        ZStack(alignment: .top) {
            listLayer(topInset: cardHeight)
            bottomFade
            card(top: insets.top)
                .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { cardHeight = $0 }
            floatingActions(bottom: insets.bottom)
                .frame(maxHeight: .infinity, alignment: .bottom)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .ignoresSafeArea()
        .sheet(isPresented: $pickingMetric) {
            NoopCalendarMetricSheet(metric: Binding(get: { metric }, set: { metricRaw = $0.rawValue }))
                .noopSheet([.height(440)])
        }
        .sheet(isPresented: $pickingActivities) {
            NoopCalendarActivitySheet(sessions: fitness.snapshot?.history.sessions ?? [], selected: $activities)
                .noopSheet()
        }
        .sheet(item: $planningDay) { day in
            NoopFitnessPlanSheet(routines: fitness.snapshot?.routines ?? [], day: day.date)
                .environmentObject(settings).noopSheet()
        }
        .sheet(item: $loggingDay) { day in
            NoopManualWorkoutSheet(startingAt: logTime(on: day.date)) { row, _ in
                Task {
                    await NoopLogActivity.save(row, repo: repo, app: model)
                    NoopFitnessModel.markChanged()
                    await repo.refresh()
                }
            }
            .environment(repo)
            .noopSheet()
        }
        .sensoryFeedback(.selection, trigger: pageTick)
        .onAppear {

            insets = Self.windowInsets
            rebuild()
        }
        .onChange(of: fitness.snapshot?.history.sessions.count) { rebuild() }
        .onChange(of: fitness.changeTick) { rebuild() }
        .onChange(of: plansKey) { rebuild() }
        .onChange(of: activities) { rebuild() }
        .onChange(of: climbs.count) { rebuild() }
        .onChange(of: selected) { navigation.fitnessCalendarDay = selected }
        .onChange(of: month) { old, new in monthPaged(from: old, to: new) }
        .onChange(of: weekStart) { old, new in weekPaged(from: old, to: new) }
        .task(id: metricRaw) { await loadClimbs() }
    }

    private static var windowInsets: UIEdgeInsets {
        UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .first?.keyWindow?.safeAreaInsets ?? .zero
    }

    private var bottomFade: some View {
        LinearGradient(colors: [NoopHTMLColor.canvas.opacity(0), NoopHTMLColor.canvas.opacity(0.92)],
                       startPoint: .top, endPoint: .bottom)
            .frame(height: 130)
            .frame(maxHeight: .infinity, alignment: .bottom)
            .allowsHitTesting(false)
    }

    private func card(top: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: NoopSpace.xs) {
                NoopCloseButton(label: "Close calendar") { navigation.back(or: .fitness) }
                Spacer()
                NoopChip(title: metric == .none ? "By metric" : metric.title, isOn: metric != .none) { pickingMetric = true }
                NoopIconButton(systemImage: "line.3.horizontal.decrease", size: .small,
                               label: activities.isEmpty ? String(localized: "Filter activities") : String(localized: "Filter activities, \(activities.count) on")) {
                    pickingActivities = true
                }
                .overlay(alignment: .topTrailing) {
                    if !activities.isEmpty {
                        Circle().fill(accent.fill).frame(width: 9, height: 9).offset(x: 1, y: -1)
                            .transition(.scale(scale: 0.5).combined(with: .opacity))
                    }
                }
            }
            .padding(.bottom, NoopSpace.s)
            .padding(.horizontal, NoopSpace.m)

            Button {
                noopWithAnimation(Self.collapse) { collapsed.toggle() }
            } label: {
                HStack(spacing: NoopSpace.xs) {
                    Text(title.noopLocalized)
                        .font(NoopHTMLFont.sans(NoopType.body, weight: .semibold))
                        .foregroundStyle(NoopHTMLColor.ink)
                        .contentTransition(.numericText())
                    Image(systemName: "chevron.up")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(NoopHTMLColor.copy)
                        .rotationEffect(.degrees(collapsed ? 180 : 0))
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(NoopHTMLPressStyle())
            .accessibilityLabel(title.noopLocalized)
            .accessibilityValue(collapsed ? "Showing one week" : "Showing the month")
            .accessibilityHint("Switches between month and week")
            .padding(.horizontal, NoopSpace.m)

            HStack(spacing: 0) {
                ForEach(Array(NoopCalendarDates.week(from: NoopCalendarDates.weekStart(today)).enumerated()), id: \.offset) { _, d in
                    Text(d.formatted(.dateTime.weekday(.abbreviated)))
                        .font(NoopHTMLFont.sans(NoopType.eyebrow, weight: .medium))
                        .foregroundStyle(NoopCalendarDates.cal.isDate(d, inSameDayAs: today) ? NoopHTMLColor.inkSoft : NoopHTMLColor.muted)
                        .frame(maxWidth: .infinity)
                }
            }
            .accessibilityHidden(true)
            .padding(.horizontal, NoopSpace.m)
            .padding(.bottom, NoopSpace.xxs)

            gridArea
        }
        .padding(.top, top + NoopSpace.xxs)
        .padding(.bottom, NoopSpace.s)
        .background {
            let shape = UnevenRoundedRectangle(bottomLeadingRadius: NoopRadius.panel, bottomTrailingRadius: NoopRadius.panel, style: .continuous)
            shape.fill(NoopHTMLColor.card)
                .background(shape.fill(NoopHTMLColor.canvas))
                .shadow(color: .black.opacity(0.22), radius: 18, y: 8)
        }
    }

    private var title: String {
        let shown = collapsed ? selected : (month ?? selected)
        return shown.formatted(.dateTime.month(.wide).year())
    }

    private var gridArea: some View {
        let shownMonth = month ?? NoopCalendarDates.monthStart(selected)
        let row = NoopCalendarDates.grid(for: shownMonth).firstIndex { $0 == selected }.map { $0 / 7 } ?? 0
        return ZStack(alignment: .top) {
            monthPager
                .frame(height: Self.rowHeight * 6)
                .offset(y: collapsed ? -CGFloat(row) * Self.rowHeight : 0)
                .opacity(collapsed ? 0 : 1)
                .allowsHitTesting(!collapsed)
                .accessibilityHidden(collapsed)
            weekPager
                .frame(height: Self.rowHeight)
                .opacity(collapsed ? 1 : 0)
                .allowsHitTesting(collapsed)
                .accessibilityHidden(!collapsed)
        }
        .frame(height: collapsed ? Self.rowHeight : Self.rowHeight * 6, alignment: .top)
        .clipped()
    }

    @ViewBuilder
    private var monthPager: some View {
        if let index {
            NoopCalendarPager(items: index.months, position: $month,
                              renderKey: [AnyHashable(selected), AnyHashable(today), AnyHashable(metric), AnyHashable(indexVersion)]) { m in
                NoopCalendarPage(days: NoopCalendarDates.grid(for: m), month: m,
                                 selected: selectedIfShown(in: m), today: today, metric: metric,
                                 index: index, version: indexVersion, ring: ring, ringID: "month", tap: tap)
                    .equatable()
            }
        } else {
            NoopCalendarSkeletonGrid(rows: 6, rowHeight: Self.rowHeight).padding(.horizontal, NoopSpace.m)
        }
    }

    @ViewBuilder
    private var weekPager: some View {
        if let index {
            NoopCalendarPager(items: index.weeks, position: $weekStart,
                              renderKey: [AnyHashable(selected), AnyHashable(today), AnyHashable(metric), AnyHashable(indexVersion)]) { w in
                NoopCalendarPage(days: NoopCalendarDates.week(from: w), month: nil,
                                 selected: NoopCalendarDates.weekStart(selected) == w ? selected : nil,
                                 today: today, metric: metric, index: index, version: indexVersion,
                                 ring: ring, ringID: "week", tap: tap)
                    .equatable()
            }
        } else {
            NoopCalendarSkeletonGrid(rows: 1, rowHeight: Self.rowHeight).padding(.horizontal, NoopSpace.m)
        }
    }

    private func selectedIfShown(in m: Date) -> Date? {
        NoopCalendarDates.monthStart(selected) == m ? selected : nil
    }

    private func listLayer(topInset: CGFloat) -> some View {
        ZStack(alignment: .top) {
            if let index {
                NoopCalendarList(index: index, version: indexVersion, controller: list, topInset: topInset,
                                 initialDay: selected, onTopDay: dayScrolled) { day in
                    row(day, index: index)
                }
            }

            Color.clear
                .overlay(alignment: .top) {
                    NoopCalendarSkeletonList().padding(.top, topInset + NoopSpace.l)
                }
                .clipped()
                .opacity(index == nil ? 1 : 0)
                .allowsHitTesting(false)
                .noopAnimation(NoopMotion.swap, value: index == nil)
        }
    }

    private func row(_ day: Date, index: NoopCalendarIndex) -> some View {
        NoopCalendarDayRow(day: day, today: today, sessions: index.sessions(on: day), plans: index.plans(on: day),
                           filtered: index.filtered, summary: summary(for: day, index: index),
                           routinesExist: !(fitness.snapshot?.routines.isEmpty ?? true),
                           navigation: navigation, plan: { planningDay = .init(date: $0) }, log: { loggingDay = .init(date: $0) })
            .environmentObject(settings)
            .environment(repo)
            .environment(model)
            .environmentObject(liftFlow)
            .environment(\.noopAccent, accent)
    }

    private func summary(for day: Date, index: NoopCalendarIndex) -> NoopCalendarMonthSummary? {
        let cal = NoopCalendarDates.cal
        guard cal.component(.day, from: day) == 1 else { return nil }
        guard let end = cal.date(byAdding: .month, value: 1, to: day) else { return nil }
        var sessions: [NoopFitnessSession] = []
        var d = day
        while d < end {
            sessions += index.sessions(on: d)
            d = cal.date(byAdding: .day, value: 1, to: d) ?? end
        }
        guard !sessions.isEmpty else { return nil }
        return NoopCalendarMonthSummary(month: day, sessions: sessions)
    }

    private func floatingActions(bottom: CGFloat) -> some View {
        HStack(alignment: .bottom) {
            if selected != today {
                NoopSheetAction(title: "Today") { go(to: today, haptic: true) }
                    .transition(.scale(scale: 0.94, anchor: .leading).combined(with: .opacity))
            }
            Spacer()
            addControl(selected) {
                NoopIconDiscShape(size: .large) {
                    Image(systemName: "plus").font(.system(size: 18, weight: .semibold))
                }
            }
            .accessibilityLabel("Add to \(selected.formatted(.dateTime.weekday(.wide).day().month(.wide)))")
        }
        .noopAnimation(NoopMotion.quick, value: selected == today)
        .padding(.horizontal, NoopSpace.m)
        .padding(.bottom, bottom + NoopSpace.xs)
    }

    @ViewBuilder
    private func addControl<Face: View>(_ day: Date, @ViewBuilder label: () -> Face) -> some View {
        if day > today {
            Button { planningDay = .init(date: day) } label: { label() }.buttonStyle(NoopHTMLPressStyle())
        } else if day < today {
            Button { loggingDay = .init(date: day) } label: { label() }.buttonStyle(NoopHTMLPressStyle())
        } else {
            Menu {
                Button { loggingDay = .init(date: day) } label: { Label("Log a workout", systemImage: "square.and.pencil") }
                Button { planningDay = .init(date: day) } label: { Label("Plan a routine", systemImage: "calendar.badge.plus") }
            } label: { label() }
        }
    }

    private func logTime(on day: Date) -> Date {
        let cal = NoopCalendarDates.cal
        if day == today { return Date() }
        return cal.date(bySettingHour: 12, minute: 0, second: 0, of: day) ?? day
    }

    private func tap(_ day: Date) {
        go(to: day, haptic: true)
    }

    private func go(to day: Date, haptic: Bool, fromPager: Bool = false) {
        if haptic { pageTick += 1 }
        select(day, fromPager: fromPager)
        list.scroll(to: day, animated: !UIAccessibility.isReduceMotionEnabled)
    }

    private func dayScrolled(_ day: Date) {
        select(day)
    }

    private func select(_ day: Date, fromPager: Bool = false) {
        selected = day
        let m = NoopCalendarDates.monthStart(day)
        let w = NoopCalendarDates.weekStart(day)
        guard m != month || w != weekStart else { return }

        if fromPager {
            month = m
            weekStart = w
            return
        }
        pagerQuietUntil = Date().addingTimeInterval(0.5)
        noopWithAnimation(NoopMotion.settle) {
            month = m
            weekStart = w
        }
    }

    private func monthPaged(from old: Date?, to new: Date?) {
        guard let new, new != old, Date() > pagerQuietUntil,
              NoopCalendarDates.monthStart(selected) != new else { return }
        pageTick += 1
        let cal = NoopCalendarDates.cal
        go(to: cal.isDate(new, equalTo: today, toGranularity: .month) ? today : new, haptic: false, fromPager: true)
    }

    private func weekPaged(from old: Date?, to new: Date?) {
        guard let new, new != old, collapsed, Date() > pagerQuietUntil,
              NoopCalendarDates.weekStart(selected) != new else { return }
        pageTick += 1
        go(to: NoopCalendarDates.weekStart(today) == new ? today : new, haptic: false, fromPager: true)
    }

    private func rebuild() {
        guard let snapshot = fitness.snapshot else { return }
        let next = NoopCalendarIndex(sessions: snapshot.history.sessions, plans: settings.plans,
                                     activities: activities, climbs: climbs, now: Date())
        index = next
        indexVersion += 1
    }

    private func loadClimbs() async {
        guard metric == .elevation, climbs.isEmpty else { return }
        let rows = (fitness.snapshot?.history.sessions ?? []).compactMap { s -> (String, WorkoutRow)? in
            guard let row = s.row, (row.distanceM ?? 0) > 0 else { return nil }
            return (s.id, row)
        }
        let found = await Task.detached(priority: .utility) { () -> [String: Double] in
            var out: [String: Double] = [:]
            for (id, row) in rows {
                let key = RouteStore.key(startTs: row.startTs, sport: row.sport)
                guard let points = RoutePointStore.load(for: key),
                      let gain = NoopElevation.make(points: points, row: row)?.gainM else { continue }
                out[id] = gain
            }
            return out
        }.value
        climbs = found
    }
}

struct NoopCalendarSheetDay: Identifiable {
    let date: Date
    var id: Date { date }
}

private struct NoopCalendarPage: View, Equatable {
    let days: [Date]

    let month: Date?
    let selected: Date?
    let today: Date
    let metric: NoopCalendarMetric
    let index: NoopCalendarIndex
    let version: Int
    let ring: Namespace.ID

    let ringID: String
    let tap: (Date) -> Void

    private static let columns = Array(repeating: GridItem(.flexible(), spacing: 0), count: 7)

    static func == (a: Self, b: Self) -> Bool {
        a.days.first == b.days.first && a.selected == b.selected && a.today == b.today
            && a.metric == b.metric && a.version == b.version
    }

    var body: some View {
        LazyVGrid(columns: Self.columns, spacing: 0) {
            ForEach(days, id: \.self) { day in
                NoopCalendarDayCell(day: day,
                                    outside: month.map { !NoopCalendarDates.cal.isDate(day, equalTo: $0, toGranularity: .month) } ?? false,
                                    isSelected: selected == day, isToday: today == day, isFuture: day > today,
                                    sessions: index.sessions(on: day), planned: !index.plans(on: day).isEmpty,
                                    badge: index.badge(on: day, metric: metric), ring: ring, ringID: ringID) { tap(day) }
            }
        }
        .padding(.horizontal, NoopSpace.m)
        .noopAnimation(NoopMotion.quick, value: selected)
    }
}

private struct NoopCalendarDayCell: View {
    let day: Date
    let outside: Bool
    let isSelected: Bool
    let isToday: Bool
    let isFuture: Bool
    let sessions: [NoopFitnessSession]
    let planned: Bool
    let badge: String?
    let ring: Namespace.ID
    let ringID: String
    let action: () -> Void

    private static let disc: CGFloat = 36

    var body: some View {
        Button(action: action) {
            ZStack {
                if let first = sessions.first {
                    Circle().fill(NoopFitnessSessionRow.tint(first).opacity(0.16))
                    NoopSportIcon(sport: NoopFitnessSessionRow.sport(first), size: 16, color: NoopFitnessSessionRow.tint(first))
                } else {
                    if planned {
                        Circle().strokeBorder(NoopHTMLColor.volt.opacity(0.7), style: StrokeStyle(lineWidth: 1, dash: [2, 2]))
                    }
                    Text("\(NoopCalendarDates.cal.component(.day, from: day))")
                        .font(NoopHTMLFont.sans(NoopType.caption, weight: isToday ? .bold : .medium))
                        .monospacedDigit()
                        .foregroundStyle(isToday ? NoopHTMLColor.ink : isFuture ? NoopHTMLColor.muted : NoopHTMLColor.copy)
                }
                if isSelected {
                    Circle().strokeBorder(NoopHTMLColor.ink.opacity(0.85), lineWidth: 1.2)
                        .matchedGeometryEffect(id: ringID, in: ring)
                }
            }
            .frame(width: Self.disc, height: Self.disc)
            .overlay(alignment: .bottom) {
                if isToday {
                    Circle().fill(NoopHTMLColor.blueLight).frame(width: 4, height: 4).offset(y: 5)
                }
            }
            .overlay(alignment: .topTrailing) { marker }
            .opacity(outside ? 0.32 : 1)
            .frame(maxWidth: .infinity, minHeight: 46)
            .contentShape(Rectangle())
        }
        .buttonStyle(NoopHTMLPressStyle())
        .accessibilityLabel(accessibility.noopLocalized)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    @ViewBuilder
    private var marker: some View {
        if let badge, let first = sessions.first {
            Text(badge.noopLocalized)
                .font(NoopHTMLFont.sans(NoopType.eyebrow, weight: .bold))
                .monospacedDigit()
                .lineLimit(1)
                .fixedSize()
                .foregroundStyle(NoopHTMLColor.canvas)
                .padding(.horizontal, 5)
                .frame(height: 16)
                .background(NoopFitnessSessionRow.tint(first), in: Capsule())
                .offset(x: 12, y: -5)
                .transition(.scale(scale: 0.8, anchor: .bottomLeading).combined(with: .opacity))
        } else if sessions.count > 1 {
            Text("\(sessions.count)")
                .font(NoopHTMLFont.sans(NoopType.eyebrow, weight: .bold))
                .foregroundStyle(NoopHTMLColor.canvas)
                .frame(width: 16, height: 16)
                .background(NoopHTMLColor.ink, in: Circle())
                .offset(x: 5, y: -4)
        }
    }

    private var accessibility: String {
        var parts = [day.formatted(.dateTime.weekday(.wide).day().month(.wide))]
        if isToday { parts.append("today") }
        if !sessions.isEmpty { parts.append(sessions.map(\.title).joined(separator: ", ")) }
        if planned { parts.append(String(localized: "planned")) }
        if let badge { parts.append(badge) }
        return parts.joined(separator: ", ")
    }
}

private struct NoopCalendarSkeletonGrid: View {
    let rows: Int
    let rowHeight: CGFloat

    var body: some View {
        VStack(spacing: 0) {
            ForEach(0..<rows, id: \.self) { row in
                HStack(spacing: 0) {
                    ForEach(0..<7, id: \.self) { _ in
                        Circle().fill(Color.white.opacity(0.06 - Double(row) * 0.006))
                            .frame(width: 36, height: 36)
                            .frame(maxWidth: .infinity)
                    }
                }
                .frame(height: rowHeight)
            }
        }
        .accessibilityHidden(true)
    }
}

private struct NoopCalendarSkeletonList: View {
    var body: some View {
        VStack(alignment: .leading, spacing: NoopSpace.xl) {
            ForEach(0..<4, id: \.self) { i in
                VStack(alignment: .leading, spacing: NoopSpace.s) {
                    Capsule().fill(Color.white.opacity(0.07)).frame(width: 130, height: 12)
                    RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous)
                        .fill(Color.white.opacity(0.04 - Double(i) * 0.006)).frame(height: 66)
                }
            }
        }
        .padding(.horizontal, NoopSpace.m)
        .accessibilityLabel("Loading activities")
    }
}

struct NoopCalendarMonthSummary {
    let month: Date
    let sessions: [NoopFitnessSession]
}

private struct NoopCalendarDayRow: View {
    let day: Date
    let today: Date
    let sessions: [NoopFitnessSession]
    let plans: [NoopFitnessSettings.Plan]
    let filtered: Bool
    let summary: NoopCalendarMonthSummary?
    let routinesExist: Bool
    var navigation: NoopNavigation
    let plan: (Date) -> Void
    let log: (Date) -> Void
    @EnvironmentObject private var settings: NoopFitnessSettings

    var body: some View {
        VStack(alignment: .leading, spacing: NoopSpace.xs) {
            if let summary { monthHeader(summary).padding(.bottom, NoopSpace.m) }
            HStack {
                Text(heading.noopLocalized)
                    .font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold))
                    .foregroundStyle(day == today ? NoopHTMLColor.ink : NoopHTMLColor.inkSoft)
                Spacer()
                addButton
            }
            if sessions.isEmpty && plans.isEmpty {
                emptyLine
            }
            ForEach(sessions) { s in
                NoopFitnessSessionButton(session: s, navigation: navigation, returnRoute: .fitnessCalendar)
            }
            ForEach(plans) { planRow($0) }
        }
        .padding(.horizontal, NoopSpace.m)
        .padding(.top, NoopSpace.xs)
        .padding(.bottom, NoopSpace.s)
    }

    private var heading: String {
        if day == today { return String(localized: "Today, \(day.formatted(.dateTime.month(.wide).day()))") }
        return day.formatted(.dateTime.weekday(.abbreviated).month(.wide).day())
    }

    @ViewBuilder
    private var addButton: some View {
        if day > today {
            NoopFitnessIconButton(glyph: .plus, compact: true) { plan(day) }
                .accessibilityLabel("Plan a routine on this day")
        } else if day < today {
            NoopFitnessIconButton(glyph: .plus, compact: true) { log(day) }
                .accessibilityLabel("Log a workout on this day")
        } else {
            Menu {
                Button { log(day) } label: { Label("Log a workout", systemImage: "square.and.pencil") }
                Button { plan(day) } label: { Label("Plan a routine", systemImage: "calendar.badge.plus") }
            } label: {
                NoopFitnessIconGlyph(glyph: .plus, compact: true)
            }
            .accessibilityLabel("Add to today")
        }
    }

    private var emptyLine: some View {
        HStack(spacing: NoopSpace.s) {
            if !filtered && day <= today {
                NoopCanonicalGlyph(name: .moon, size: 15, color: NoopHTMLColor.copy)
                    .frame(width: 32, height: 32)
                    .background(Color.white.opacity(0.05), in: Circle())
            }
            Text(filtered ? "Nothing matching" : day > today ? "Nothing planned" : day == today ? "Rest day so far" : "Rest day")
                .font(NoopHTMLFont.sans(NoopType.footnote))
                .foregroundStyle(NoopHTMLColor.copy)
        }
        .frame(minHeight: 40)
    }

    private func planRow(_ p: NoopFitnessSettings.Plan) -> some View {
        Button {
            navigation.fitnessRoutineID = p.routineID
            navigation.push(.fitnessRoutine)
        } label: {
            HStack(spacing: 13) {
                NoopSportIcon(sport: NoopSportIcon.strength, size: 17, color: NoopHTMLColor.volt)
                    .frame(width: 38, height: 38)
                    .overlay(Circle().strokeBorder(NoopHTMLColor.volt.opacity(0.6), style: StrokeStyle(lineWidth: 1, dash: [3, 3])))
                VStack(alignment: .leading, spacing: 3) {
                    Text(p.routineName.noopLocalized).font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink)
                    Text(p.includesTime == false ? String(localized: "Planned") : String(localized: "Planned · \(p.date.formatted(date: .omitted, time: .shortened))"))
                        .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
                }
                Spacer()
                NoopFixedChevron(direction: .right, color: NoopHTMLColor.chevronDim)
            }
            .padding(15)
            .overlay(RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous)
                .strokeBorder(NoopHTMLColor.volt.opacity(0.35), style: StrokeStyle(lineWidth: 1, dash: [5, 4])))
        }
        .buttonStyle(NoopHTMLPressStyle())
        .contextMenu {
            Button(role: .destructive) { settings.remove(p) } label: { Label("Remove this one", systemImage: "trash") }
            Button(role: .destructive) { settings.removeUpcoming(routineID: p.routineID) } label: {
                Label("Remove every upcoming one", systemImage: "calendar.badge.minus")
            }
        }
    }

    private func monthHeader(_ s: NoopCalendarMonthSummary) -> some View {
        let cal = NoopCalendarDates.cal
        let time = s.sessions.reduce(0) { $0 + $1.durationS }
        let lifts = s.sessions.filter { $0.kind == .strength }.count
        let days = Set(s.sessions.map { cal.startOfDay(for: $0.start) }).count
        return VStack(alignment: .leading, spacing: NoopSpace.xs) {
            HStack(spacing: 0) {
                cell("\(s.sessions.count)", s.sessions.count == 1 ? String(localized: "session") : String(localized: "sessions"))
                cell("\(days)", days == 1 ? String(localized: "active day") : String(localized: "active days"))
                cell(NoopFitnessHome.duration(time), "active")
                cell("\(lifts)", lifts == 1 ? "lift" : "lifts")
            }
            .padding(.vertical, NoopSpace.s)
            Button {
                navigation.fitnessReportStart = s.month
                navigation.push(.fitnessReport)
            } label: {
                HStack(spacing: NoopSpace.xs) {
                    Text("Review \(s.month.formatted(.dateTime.month(.wide)))")
                        .font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink)
                    Spacer()
                    NoopFixedChevron(direction: .right, color: NoopHTMLColor.chevronDim)
                }
                .padding(.horizontal, NoopSpace.m)
                .frame(minHeight: 44)
            }
            .buttonStyle(NoopHTMLPressStyle())
        }
        .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous).strokeBorder(NoopHTMLColor.border, lineWidth: 0.5))
    }

    private func cell(_ value: String, _ label: String) -> some View {
        VStack(spacing: 2) {
            Text(value.noopLocalized).font(NoopHTMLFont.outfit(NoopType.body)).foregroundStyle(NoopHTMLColor.ink).monospacedDigit()
            Text(label.noopLocalized).font(NoopHTMLFont.sans(NoopType.eyebrow)).foregroundStyle(NoopHTMLColor.copy)
        }
        .frame(maxWidth: .infinity)
    }
}

@MainActor
final class NoopCalendarListController {
    fileprivate weak var table: UITableView?
    fileprivate var index: NoopCalendarIndex?
    fileprivate var programmatic = false
    fileprivate var target: Int?
    fileprivate var corrections = 0

    func scroll(to day: Date, animated: Bool) {
        guard let table, let index, table.numberOfSections > 0 else { return }
        let target = index.row(of: day)
        let path = IndexPath(row: target, section: 0)

        if table.indexPathsForVisibleRows?.first == path, abs(table.rectForRow(at: path).minY - table.contentOffset.y - table.contentInset.top) < 1 { return }
        guard animated else {
            table.scrollToRow(at: path, at: .top, animated: false)
            return
        }

        if let current = table.indexPathsForVisibleRows?.first?.row, abs(current - target) > 24 {
            let near = target + (current < target ? -10 : 10)
            table.scrollToRow(at: IndexPath(row: min(max(0, near), index.dayCount - 1), section: 0), at: .top, animated: false)
            table.layoutIfNeeded()
        }
        programmatic = true
        self.target = target
        corrections = 0
        table.setContentOffset(table.contentOffset, animated: false)
        table.scrollToRow(at: path, at: .top, animated: true)
    }
}

private struct NoopCalendarList<Row: View>: UIViewRepresentable {
    let index: NoopCalendarIndex
    let version: Int
    let controller: NoopCalendarListController
    let topInset: CGFloat
    let initialDay: Date
    let onTopDay: (Date) -> Void
    @ViewBuilder let row: (Date) -> Row

    private static var bottomInset: CGFloat { 110 }

    func makeUIView(context: Context) -> UITableView {
        let table = UITableView(frame: .zero, style: .plain)
        table.backgroundColor = .clear
        table.separatorStyle = .none
        table.showsVerticalScrollIndicator = false
        table.contentInsetAdjustmentBehavior = .never
        table.scrollsToTop = false
        table.allowsSelection = false
        table.rowHeight = UITableView.automaticDimension
        table.register(UITableViewCell.self, forCellReuseIdentifier: "day")
        table.dataSource = context.coordinator
        table.delegate = context.coordinator
        table.contentInset = UIEdgeInsets(top: topInset, left: 0, bottom: Self.bottomInset, right: 0)
        controller.table = table
        controller.index = index
        context.coordinator.version = version
        return table
    }

    func updateUIView(_ table: UITableView, context: Context) {
        let c = context.coordinator
        c.parent = self
        controller.index = index
        if c.version != version {
            c.version = version
            c.heights.removeAll()
            let top = c.topVisibleRow(in: table)
            table.reloadData()
            if let top, c.didPlaceInitially {
                table.scrollToRow(at: IndexPath(row: top, section: 0), at: .top, animated: false)
            }
        }

        let delta = topInset - table.contentInset.top
        if abs(delta) > 0.5 {

            table.layoutIfNeeded()
            let top = c.topVisibleRow(in: table)
            let into = top.map { table.contentOffset.y + table.contentInset.top - table.rectForRow(at: IndexPath(row: $0, section: 0)).minY } ?? 0
            let y = { () -> CGFloat in
                top.map { table.rectForRow(at: IndexPath(row: $0, section: 0)).minY + into - topInset } ?? table.contentOffset.y - delta
            }
            let target = y()
            let apply = {
                table.contentInset.top = topInset
                table.contentOffset.y = target
            }
            if c.didPlaceInitially, !UIAccessibility.isReduceMotionEnabled {
                UIView.animate(springDuration: 0.38, bounce: 0, options: [.allowUserInteraction, .beginFromCurrentState], animations: apply) { _ in
                    guard !table.isTracking, !table.isDecelerating else { return }
                    let settled = y()
                    if abs(table.contentOffset.y - settled) > 0.5 { table.setContentOffset(CGPoint(x: 0, y: settled), animated: true) }
                }
            } else {
                apply()
            }
        }
        if !c.didPlaceInitially, table.bounds.height > 0, topInset > 0 {
            c.didPlaceInitially = true
            table.layoutIfNeeded()
            let path = IndexPath(row: index.row(of: initialDay), section: 0)
            table.scrollToRow(at: path, at: .top, animated: false)

            Self.settle(table, on: path, passes: 4)
        }
    }

    static func settle(_ table: UITableView, on path: IndexPath, passes: Int) {
        guard passes > 0 else { return }
        DispatchQueue.main.async {
            table.layoutIfNeeded()
            let want = table.rectForRow(at: path).minY - table.contentInset.top
            guard abs(table.contentOffset.y - want) > 0.5 else { return }
            table.scrollToRow(at: path, at: .top, animated: false)
            settle(table, on: path, passes: passes - 1)
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    @MainActor
    final class Coordinator: NSObject, UITableViewDataSource, UITableViewDelegate {
        var parent: NoopCalendarList
        var version = 0
        var didPlaceInitially = false
        var heights: [Int: CGFloat] = [:]
        private var lastTop: Int?

        init(_ parent: NoopCalendarList) { self.parent = parent }

        func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
            parent.index.dayCount
        }

        func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
            let cell = tableView.dequeueReusableCell(withIdentifier: "day", for: indexPath)
            cell.backgroundColor = .clear
            cell.selectionStyle = .none
            let day = parent.index.day(at: indexPath.row)
            cell.contentConfiguration = UIHostingConfiguration { parent.row(day) }
                .margins(.all, 0)
                .minSize(height: 0)
            return cell
        }

        func tableView(_ tableView: UITableView, estimatedHeightForRowAt indexPath: IndexPath) -> CGFloat {
            heights[indexPath.row] ?? parent.index.estimatedHeight(of: indexPath.row)
        }

        func tableView(_ tableView: UITableView, willDisplay cell: UITableViewCell, forRowAt indexPath: IndexPath) {
            heights[indexPath.row] = cell.bounds.height
        }

        func topVisibleRow(in table: UITableView) -> Int? {
            table.indexPathForRow(at: CGPoint(x: 1, y: table.contentOffset.y + table.contentInset.top + 1))?.row
        }

        func scrollViewDidScroll(_ scrollView: UIScrollView) {
            guard let table = scrollView as? UITableView, !parent.controller.programmatic,
                  table.isTracking || table.isDecelerating,
                  let top = topVisibleRow(in: table), top != lastTop else { return }
            lastTop = top
            NoopScrollDetent.pass()
            parent.onTopDay(parent.index.day(at: top))
        }

        func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
            NoopHaptics.prepare()
            parent.controller.programmatic = false
            parent.controller.target = nil
        }

        func scrollViewDidEndScrollingAnimation(_ scrollView: UIScrollView) {
            guard let table = scrollView as? UITableView else { return }
            let controller = parent.controller

            if let target = controller.target, controller.corrections < 3 {
                let want = table.rectForRow(at: IndexPath(row: target, section: 0)).minY - table.contentInset.top
                let limit = max(-table.contentInset.top, table.contentSize.height + table.contentInset.bottom - table.bounds.height)
                let y = min(want, limit)
                if abs(table.contentOffset.y - y) > 0.5 {
                    controller.corrections += 1
                    table.setContentOffset(CGPoint(x: 0, y: y), animated: true)
                    return
                }
            }
            controller.programmatic = false
            controller.target = nil
            lastTop = topVisibleRow(in: table)
        }
    }
}

private struct NoopCalendarPager<Page: View>: UIViewRepresentable {
    let items: [Date]
    @Binding var position: Date?

    let renderKey: [AnyHashable]
    @ViewBuilder let page: (Date) -> Page

    func makeUIView(context: Context) -> NoopSizedCollectionView {
        let flow = UICollectionViewFlowLayout()
        flow.scrollDirection = .horizontal
        flow.minimumLineSpacing = 0
        flow.minimumInteritemSpacing = 0
        let pager = NoopSizedCollectionView(frame: .zero, collectionViewLayout: flow)
        pager.backgroundColor = .clear

        pager.isPagingEnabled = false
        pager.decelerationRate = .fast
        pager.showsHorizontalScrollIndicator = false
        pager.contentInsetAdjustmentBehavior = .never
        pager.scrollsToTop = false
        pager.isPrefetchingEnabled = false
        pager.register(UICollectionViewCell.self, forCellWithReuseIdentifier: "page")
        pager.dataSource = context.coordinator
        pager.delegate = context.coordinator
        pager.onSize = { [weak pager] size in
            guard size.width > 0, let pager else { return }
            flow.itemSize = size
            flow.invalidateLayout()
            pager.layoutIfNeeded()
        }
        pager.onPlaced = { [weak pager, coordinator = context.coordinator] in
            guard let pager else { return }
            coordinator.place(pager)
        }
        return pager
    }

    func updateUIView(_ pager: NoopSizedCollectionView, context: Context) {
        let c = context.coordinator
        let oldItems = c.parent.items
        let oldKey = c.renderKey
        c.parent = self
        c.renderKey = renderKey

        let moving = pager.isTracking || pager.isDragging || pager.isDecelerating
        if oldItems != items {
            pager.reloadData()
            c.place(pager)
        } else if oldKey != renderKey, !moving {
            pager.reconfigureItems(at: pager.indexPathsForVisibleItems)
        } else if oldKey != renderKey {
            c.reconfigureOnSettle = true
        }

        if !moving, let position, let target = items.firstIndex(of: position), target != c.current {
            c.current = target
            c.target = CGFloat(target)
            pager.setContentOffset(CGPoint(x: CGFloat(target) * pager.bounds.width, y: 0),
                                   animated: !UIAccessibility.isReduceMotionEnabled)
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    @MainActor
    final class Coordinator: NSObject, UICollectionViewDataSource, UICollectionViewDelegate {
        var parent: NoopCalendarPager
        var renderKey: [AnyHashable] = []
        var current = 0

        init(_ parent: NoopCalendarPager) {
            self.parent = parent
            current = parent.position.flatMap { parent.items.firstIndex(of: $0) } ?? 0
        }

        func place(_ pager: UICollectionView) {
            current = parent.position.flatMap { parent.items.firstIndex(of: $0) } ?? current
            target = CGFloat(current)
            pager.contentOffset = CGPoint(x: CGFloat(current) * pager.bounds.width, y: 0)
        }

        var reconfigureOnSettle = false

        func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) { settle(scrollView) }

        func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
            if !decelerate { settle(scrollView) }
        }

        var target: CGFloat = 0

        func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
            let w = scrollView.bounds.width
            guard w > 0 else { return }

            if abs(scrollView.contentOffset.x - target * w) < 1 { target = (scrollView.contentOffset.x / w).rounded() }
        }

        func scrollViewWillEndDragging(_ scrollView: UIScrollView, withVelocity velocity: CGPoint,
                                       targetContentOffset: UnsafeMutablePointer<CGPoint>) {
            let w = scrollView.bounds.width
            guard w > 0, !parent.items.isEmpty else { return }
            let position = scrollView.contentOffset.x / w
            var page: CGFloat
            if velocity.x > 0.2 { page = max(floor(position) + 1, target + 1) }
            else if velocity.x < -0.2 { page = min(ceil(position) - 1, target - 1) }
            else { page = position.rounded() }

            page = min(max(page, floor(position) - 1, 0), ceil(position) + 1, CGFloat(parent.items.count - 1))
            target = page
            targetContentOffset.pointee.x = page * w
        }

        private func settle(_ scrollView: UIScrollView) {
            guard scrollView.bounds.width > 0, let pager = scrollView as? UICollectionView else { return }
            if reconfigureOnSettle {
                reconfigureOnSettle = false
                pager.reconfigureItems(at: pager.indexPathsForVisibleItems)
            }
            let n = Int((scrollView.contentOffset.x / scrollView.bounds.width).rounded())
            guard n != current, parent.items.indices.contains(n) else { return }
            current = n
            parent.position = parent.items[n]
        }

        func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
            parent.items.count
        }

        func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
            let cell = collectionView.dequeueReusableCell(withReuseIdentifier: "page", for: indexPath)
            let item = parent.items[indexPath.item]
            let page = parent.page
            cell.contentConfiguration = UIHostingConfiguration {
                page(item).frame(maxHeight: .infinity, alignment: .top)
            }
            .margins(.all, 0)
            .minSize(height: 0)
            return cell
        }
    }
}

private struct NoopCalendarMetricSheet: View {
    @Binding var metric: NoopCalendarMetric
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: NoopSpace.xs) {
            ForEach(NoopCalendarMetric.allCases) { m in
                Button {
                    noopWithAnimation(NoopMotion.quick) { metric = m }
                    dismiss()
                } label: {
                    HStack {
                        Text(m.title.noopLocalized).font(NoopHTMLFont.sans(NoopType.subhead, weight: .medium)).foregroundStyle(NoopHTMLColor.ink)
                        Spacer()
                        if metric == m {
                            Image(systemName: "checkmark.circle.fill").font(.system(size: 20)).foregroundStyle(NoopHTMLColor.ink)
                        }
                    }
                    .padding(.horizontal, NoopSpace.m)
                    .frame(minHeight: 52)
                    .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.button, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: NoopRadius.button, style: .continuous)
                        .strokeBorder(metric == m ? NoopHTMLColor.borderStrong : .clear, lineWidth: 0.8))
                }
                .buttonStyle(NoopHTMLPressStyle())
                .accessibilityAddTraits(metric == m ? .isSelected : [])
            }
            Text("Shown on days with finished sessions. Planned days have no figure yet.")
                .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, NoopSpace.xxs)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, NoopSpace.l)
        .noopSheetHeader { NoopSheetHeader(title: "Show on calendar") { dismiss() } }
    }
}

private struct NoopCalendarActivitySheet: View {
    let sessions: [NoopFitnessSession]
    @Binding var selected: Set<String>
    @Environment(\.dismiss) private var dismiss
    @State private var category: String?
    @State private var search = ""
    @FocusState private var searching: Bool

    private struct Activity: Identifiable {
        let name: String
        let count: Int
        var id: String { name }
    }

    private var activities: [Activity] {
        Dictionary(grouping: sessions, by: NoopCalendarIndex.activity)
            .map { Activity(name: $0.key, count: $0.value.count) }
            .sorted { $0.count != $1.count ? $0.count > $1.count : $0.name < $1.name }
    }

    private static func category(of name: String) -> String {
        let n = name.lowercased()
        if name == NoopSportIcon.strength || n.contains("strength") || n.contains("weight") { return "Strength" }
        if n.contains("run") || n.contains("jog") { return "Running" }
        if n.contains("walk") || n.contains("hik") { return "Walking" }
        if n.contains("cycl") || n.contains("bik") || n.contains("ride") { return "Cycling" }
        if n.contains("swim") { return "Swimming" }
        return "Other"
    }

    private var categories: [String] {
        let present = Set(activities.map { Self.category(of: $0.name) })
        return ["Strength", "Running", "Walking", "Cycling", "Swimming", "Other"].filter(present.contains)
    }

    private var matching: [Activity] {
        let q = search.trimmingCharacters(in: .whitespaces)
        return activities.filter {
            (category == nil || Self.category(of: $0.name) == category)
                && (q.isEmpty || $0.name.localizedCaseInsensitiveContains(q))
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: NoopSpace.m) {
                if categories.count > 1 {
                    ScrollView(.horizontal) {
                        HStack(spacing: NoopSpace.xs) {
                            ForEach(categories, id: \.self) { c in
                                NoopChip(title: c, isOn: category == c) { category = category == c ? nil : c }
                            }
                        }
                        .padding(.horizontal, NoopSpace.l)
                    }
                    .scrollIndicators(.hidden)
                    .padding(.horizontal, -NoopSpace.l)
                }
                if activities.isEmpty {
                    message("Finish a session and its activity appears here.")
                } else if matching.isEmpty {
                    message(String(localized: "No activity called \u{201C}\(search)\u{201D}."))
                } else {
                    groups
                }
            }
            .padding(.horizontal, NoopSpace.l)
            .padding(.bottom, NoopSpace.xl)
        }
        .scrollDismissesKeyboard(.interactively)
        .noopSheetHeader {
            NoopSheetHeader(title: "Select activity") { dismiss() } trailing: {
                if !selected.isEmpty {
                    NoopSheetAction(title: "Clear") { noopWithAnimation(NoopMotion.quick) { selected = [] } }
                }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { searchField }
    }

    @ViewBuilder
    private var groups: some View {
        let top = (category == nil && search.isEmpty && activities.count > 6) ? Array(activities.prefix(5)) : []
        if !top.isEmpty { group("Most frequent", top) }
        ForEach(categories, id: \.self) { c in
            let items = matching.filter { Self.category(of: $0.name) == c }
            if !items.isEmpty { group(c, items) }
        }
    }

    private func group(_ title: String, _ items: [Activity]) -> some View {
        VStack(alignment: .leading, spacing: NoopSpace.xs) {
            NoopSectionHeader(title)
            VStack(spacing: 0) {
                ForEach(items) { a in row(a) }
            }
            .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous))
        }
    }

    private func row(_ a: Activity) -> some View {
        let on = selected.contains(a.name)
        return Button {
            noopWithAnimation(NoopMotion.quick) {
                if on { selected.remove(a.name) } else { selected.insert(a.name) }
            }
        } label: {
            HStack(spacing: NoopSpace.s) {
                NoopSportIcon(sport: a.name, size: 16, color: a.name == NoopSportIcon.strength ? NoopHTMLColor.volt : NoopHTMLColor.blueLight)
                    .frame(width: 28)
                Text(a.name.noopLocalized).font(NoopHTMLFont.sans(NoopType.footnote, weight: .medium)).foregroundStyle(NoopHTMLColor.ink)
                Spacer()
                Text("\(a.count)").font(NoopHTMLFont.sans(NoopType.caption)).monospacedDigit().foregroundStyle(NoopHTMLColor.copy)
                Image(systemName: on ? "checkmark.square.fill" : "square")
                    .font(.system(size: 20))
                    .foregroundStyle(on ? NoopHTMLColor.ink : NoopHTMLColor.muted)
                    .contentTransition(.symbolEffect(.replace))
            }
            .padding(.horizontal, NoopSpace.m)
            .frame(minHeight: 50)
        }
        .buttonStyle(NoopHTMLPressStyle())
        .sensoryFeedback(.selection, trigger: on)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func message(_ text: String) -> some View {
        Text(text.noopLocalized).font(NoopHTMLFont.sans(NoopType.footnote)).foregroundStyle(NoopHTMLColor.copy)
            .frame(maxWidth: .infinity).padding(.top, NoopSpace.xxl)
    }

    private var searchField: some View {
        HStack(spacing: NoopSpace.xs) {
            Image(systemName: "magnifyingglass").font(.system(size: 14, weight: .medium)).foregroundStyle(NoopHTMLColor.copy)
            TextField("Search", text: $search)
                .font(NoopHTMLFont.sans(NoopType.footnote))
                .foregroundStyle(NoopHTMLColor.ink)
                .focused($searching)
                .submitLabel(.search)
                .autocorrectionDisabled()
        }
        .padding(.horizontal, NoopSpace.m)
        .frame(height: 46)
        .background(NoopHTMLColor.card, in: Capsule())
        .overlay(Capsule().strokeBorder(NoopHTMLColor.border, lineWidth: 0.5))
        .padding(.horizontal, NoopSpace.l)
        .padding(.top, NoopSpace.xs)
        .padding(.bottom, NoopSpace.xs)
        .background(NoopCanvasFill())
    }
}
#endif
