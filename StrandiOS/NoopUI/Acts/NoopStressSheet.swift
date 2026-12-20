#if os(iOS)
import Charts
import StrandAnalytics
import StrandDesign
import SwiftUI
import WhoopProtocol
import WhoopStore

enum NoopStressPalette {
    static let low = Color(hex: 0x5B9BE0)
    static let medium = Color(hex: 0x5FCF9A)
    static let high = Color(hex: 0xF2A65C)

    static func color(_ level: Double) -> Color {
        level >= DaytimeStress.highBandFloor ? high : level >= 1 ? medium : low
    }

    static func shown(_ level: Double) -> Double { (level * 10).rounded(.down) / 10 }

    static func name(_ level: Double) -> String {
        level >= DaytimeStress.highBandFloor ? "High" : level >= 1 ? "Medium" : "Low"
    }
}

struct NoopStressBands: Equatable {
    var low = 0, medium = 0, high = 0, moving = 0
    var scored: Int { low + medium + high }

    init() {}
    init(hours: [(level: Double?, masked: Bool)]) {
        for h in hours {
            if let l = h.level {
                if l >= DaytimeStress.highBandFloor { high += 60 } else if l >= 1 { medium += 60 } else { low += 60 }
            } else if h.masked { moving += 60 }
        }
    }
}

struct NoopStressDay {
    let start: Date
    let end: Date
    let timeline: [(time: Date, level: Double?, masked: Bool)]
    let hours: [(start: Date, level: Double?, masked: Bool)]
    let sleep: (start: Date, end: Date)?
    let sessions: [(start: Date, end: Date, sport: String)]
    let personal: Bool
    let isToday: Bool

    var bands: NoopStressBands { NoopStressBands(hours: hours.map { ($0.level, $0.masked) }) }

    func bands(asleep: Bool) -> NoopStressBands {
        guard let sleep else { return asleep ? NoopStressBands() : bands }
        return NoopStressBands(hours: hours.filter { h in
            let mid = h.start.addingTimeInterval(TimeInterval(DaytimeStress.bucketSeconds / 2))
            return (mid >= sleep.start && mid < sleep.end) == asleep
        }.map { ($0.level, $0.masked) })
    }

    var average: Double? {
        let l = hours.compactMap(\.level)
        return l.isEmpty ? nil : l.reduce(0, +) / Double(l.count)
    }

    func average(asleep: Bool) -> Double? {
        guard let sleep else { return asleep ? nil : average }
        let l = hours.filter { h in
            let mid = h.start.addingTimeInterval(TimeInterval(DaytimeStress.bucketSeconds / 2))
            return (mid >= sleep.start && mid < sleep.end) == asleep
        }.compactMap(\.level)
        return l.isEmpty ? nil : l.reduce(0, +) / Double(l.count)
    }

    var latest: (time: Date, level: Double)? {
        timeline.last(where: { $0.level != nil }).map { ($0.time, $0.level!) }
    }

    var shown: Double? { (isToday ? latest?.level : average).map(NoopStressPalette.shown) }
}

struct NoopStoredStressDay: Codable {
    struct Point: Codable { let t: Double; let level: Double?; let masked: Bool }
    struct Session: Codable { let start: Double; let end: Double; let sport: String }
    let start: Double
    let end: Double
    let timeline: [Point]
    let hours: [Point]
    let sleepStart: Double?
    let sleepEnd: Double?
    let sessions: [Session]
    let personal: Bool

    init(_ d: NoopStressDay) {
        start = d.start.timeIntervalSince1970
        end = d.end.timeIntervalSince1970
        timeline = d.timeline.map { Point(t: $0.time.timeIntervalSince1970, level: $0.level, masked: $0.masked) }
        hours = d.hours.map { Point(t: $0.start.timeIntervalSince1970, level: $0.level, masked: $0.masked) }
        sleepStart = d.sleep?.start.timeIntervalSince1970
        sleepEnd = d.sleep?.end.timeIntervalSince1970
        sessions = d.sessions.map { Session(start: $0.start.timeIntervalSince1970, end: $0.end.timeIntervalSince1970, sport: $0.sport) }
        personal = d.personal
    }

    var day: NoopStressDay {
        func date(_ t: Double) -> Date { Date(timeIntervalSince1970: t) }
        let sleep: (start: Date, end: Date)? = if let sleepStart, let sleepEnd { (date(sleepStart), date(sleepEnd)) } else { nil }
        return NoopStressDay(start: date(start), end: date(end),
                             timeline: timeline.map { (date($0.t), $0.level, $0.masked) },
                             hours: hours.map { (date($0.t), $0.level, $0.masked) },
                             sleep: sleep,
                             sessions: sessions.map { (date($0.start), date($0.end), $0.sport) },
                             personal: personal, isToday: false)
    }
}

@MainActor
enum NoopStressDays {
    private static let store = DayResultStore<NoopStoredStressDay>(name: "stress-day", version: 1)
    private static var inFlight: [String: Task<(day: NoopStressDay?, changed: Bool), Never>] = [:]

    private static var checked: [String: (seq: Int, refresh: Int)] = [:]

    static func kept(_ start: Date) -> NoopStressDay?? {
        store.entry(Repository.localDayKey(start)).map { $0.value?.day }
    }

    static func refresh(_ start: Date, repo: Repository) async -> (day: NoopStressDay?, changed: Bool) {
        let key = Repository.localDayKey(start)
        if let running = inFlight[key] { return await running.value }
        let task = Task { @MainActor in await check(start, key: key, repo: repo) }
        inFlight[key] = task
        let result = await task.value
        inFlight[key] = nil
        return result
    }

    private static func check(_ start: Date, key: String, repo: Repository) async -> (day: NoopStressDay?, changed: Bool) {
        let calendar = Calendar.current
        guard let end = calendar.date(byAdding: .day, value: 1, to: start).map(calendar.startOfDay) else { return (nil, false) }
        #if DEBUG

        if ProcessInfo.processInfo.arguments.contains("--noop-stress-demo") {
            let back = calendar.dateComponents([.day], from: start, to: calendar.startOfDay(for: Date())).day ?? 1
            return (NoopStressHistory.demoDay(back: back, start: start, end: end), true)
        }
        #endif
        let kept = store.entry(key)
        let from = Int(start.timeIntervalSince1970), to = Int(end.timeIntervalSince1970) - 1
        let stamp = await repo.rawChangeSeq().map { (seq: $0, refresh: repo.refreshSeq) }
        if let kept, let last = checked[key], last.refresh == repo.refreshSeq,
           !repo.rawChanged(from: from, to: to, since: last.seq) { return (kept.value?.day, false) }

        let back = max(0, calendar.dateComponents([.day], from: start, to: Date()).day ?? 0)
        let nights = await repo.allSleepSessions(days: back + 3)
            .filter { $0.endTs >= from && $0.effectiveStartTs <= to }
        let workouts = await repo.workoutRows(days: back + 2).filter { $0.endTs > from && $0.startTs < to }
        let tz = TimeZone.current.secondsFromGMT(for: start)
        let streams = await repo.dayStreamFingerprintUnion(from: from, to: to)
        let token = "\(tz)|\(streams)|"
            + nights.map { "\($0.effectiveStartTs)-\($0.endTs)" }.joined(separator: ",") + "|"
            + workouts.map { "\($0.startTs)-\($0.endTs)-\($0.sport)" }.joined(separator: ",")
        if let kept, kept.token == token {
            checked[key] = stamp
            return (kept.value?.day, false)
        }

        let day = await NoopPerf.time("stress.score") {
            await score(start: start, end: end, tz: tz, nights: nights, workouts: workouts, repo: repo)
        }

        let shown = day.flatMap { $0.hours.contains(where: { $0.level != nil }) ? $0 : nil }
        store.keep(key, token: token, value: shown.map(NoopStoredStressDay.init))
        checked[key] = stamp
        return (shown, true)
    }

    private static func score(start: Date, end: Date, tz: Int, nights: [CachedSleepSession], workouts: [WorkoutRow],
                              repo: Repository) async -> NoopStressDay? {
        let from = Int(start.timeIntervalSince1970), to = Int(end.timeIntervalSince1970) - 1
        let hr = await repo.hrSamples(from: from, to: to, limit: 200_000)
        guard hr.count >= DaytimeStress.minHourHRSamples else { return nil }
        let rr = await repo.rrIntervals(from: from, to: to, limit: 200_000)
        let gravity = await repo.gravitySamplesUnion(from: from, to: to, limit: 200_000)
        let asleep = nights.map { $0.effectiveStartTs...$0.endTs }
        let mode = await DaytimeStressMode.selected(repo: repo, startOfToday: start, personalBaseline: true)
        let personal: Bool = if case .baselineRelative = mode { true } else { false }
        let result = await Task.detached(priority: .utility) {
            DaytimeStress.analyze(hr: hr, rr: rr, gravity: gravity, tzOffsetSeconds: tz, mode: mode,
                                  includeTimeline: true, asleep: asleep)
        }.value

        let night = nights.max { ($0.endTs - $0.effectiveStartTs) < ($1.endTs - $1.effectiveStartTs) }
        let half = TimeInterval(DaytimeStress.bucketSeconds / 2)
        return NoopStressDay(
            start: start, end: end,
            timeline: result.timeline.map { (Date(timeIntervalSince1970: TimeInterval($0.startTs) + half), $0.level, $0.maskedForActivity) },
            hours: result.hours.map { (Date(timeIntervalSince1970: TimeInterval($0.startTs)), $0.level, $0.maskedForActivity) },
            sleep: night.map { (Date(timeIntervalSince1970: TimeInterval($0.effectiveStartTs)), Date(timeIntervalSince1970: TimeInterval($0.endTs))) },
            sessions: workouts.map { (Date(timeIntervalSince1970: TimeInterval($0.startTs)), Date(timeIntervalSince1970: TimeInterval($0.endTs)), $0.sport) },
            personal: personal, isToday: false)
    }

    static func forget() {
        checked = [:]
        store.removeAll()
    }
}

@MainActor
final class NoopStressHistory: ObservableObject {
    @Published private(set) var days: [Int: NoopStressDay] = [:]
    @Published private(set) var empty: Set<Int> = []
    private var loading: Set<Int> = []
    private var checked: Set<Int> = []

    static let reach = 27

    func seed(today: NoopStressDay) { days[0] = today }

    private static func start(back: Int) -> Date? {
        let calendar = Calendar.current
        return calendar.date(byAdding: .day, value: -back, to: calendar.startOfDay(for: Date())).map(calendar.startOfDay)
    }

    func showKept(_ backs: ClosedRange<Int>) {
        for back in backs where back > 0 && back <= Self.reach && days[back] == nil && !empty.contains(back) {
            if let start = Self.start(back: back), let kept = NoopStressDays.kept(start) { show(back, kept) }
        }
    }

    private func show(_ back: Int, _ day: NoopStressDay?) {
        if let day {
            days[back] = day
            empty.remove(back)
        } else {
            days[back] = nil
            empty.insert(back)
        }
    }

    func load(_ back: Int, repo: Repository) async {
        guard back > 0, back <= Self.reach, let start = Self.start(back: back) else { return }
        showKept(back...back)
        guard !checked.contains(back), !loading.contains(back) else { return }
        loading.insert(back)
        defer { loading.remove(back) }
        let result = await NoopStressDays.refresh(start, repo: repo)
        checked.insert(back)
        NoopStressTrendStore.shared.record(back: back, day: result.day)
        if result.changed || (days[back] == nil && !empty.contains(back)) { show(back, result.day) }
    }

    static func score(back: Int, repo: Repository) async -> NoopStressDay? {
        guard let start = start(back: back) else { return nil }
        return await NoopStressDays.refresh(start, repo: repo).day
    }

    #if DEBUG
    static func demoDay(back: Int, start: Date, end: Date) -> NoopStressDay {
        let sleep = (start.addingTimeInterval(-1800), start.addingTimeInterval(7 * 3600))
        let walk = (start.addingTimeInterval(12 * 3600), start.addingTimeInterval(13 * 3600))
        let run = (start.addingTimeInterval(18 * 3600), start.addingTimeInterval(19 * 3600))
        let seed = Double(back) * 1.7
        let timeline: [(time: Date, level: Double?, masked: Bool)] = stride(from: start.addingTimeInterval(900), to: end, by: 1800).map { t in
            if t > walk.0 && t < walk.1 { return (t, nil, true) }
            if t > run.0 && t < run.1 { return (t, nil, true) }
            let h = t.timeIntervalSince(start) / 3600
            let asleep = t < sleep.1
            let base = asleep ? 0.45 + 0.25 * sin(h + seed) : 1.1 + 0.7 * sin(h * 0.55 + seed) + 0.35 * sin(h * 2.3 + seed)
            return (t, min(2.9, max(0.1, base + Double(back % 3) * 0.15)), false)
        }
        return NoopStressDay(start: start, end: end, timeline: timeline,
                             hours: timeline.enumerated().filter { $0.offset % 2 == 0 }.map { ($0.element.time.addingTimeInterval(-900), $0.element.level, $0.element.masked) },
                             sleep: sleep, sessions: [(run.0, run.1, "Running")], personal: true, isToday: false)
    }
    #endif
}

@MainActor
final class NoopStressReport: ObservableObject {
    @Published private(set) var typical: NoopStressBands?
    @Published private(set) var typicalDays = 0
    @Published private(set) var overnight: StressModel?
    @Published private(set) var loaded = false

    static let weeksBack = 4

    func load(repo: Repository, day: Date = Date()) async {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: day)
        let starts = (1...Self.weeksBack).compactMap {
            calendar.date(byAdding: .day, value: -7 * $0, to: today).map(calendar.startOfDay)
        }
        let kept = starts.map(NoopStressDays.kept)

        if kept.allSatisfy({ $0 != nil }) {
            show(kept.map { $0 ?? nil })
        } else {
            typical = nil
            typicalDays = 0
            loaded = false
        }
        if calendar.isDateInToday(day) {
            overnight = StressModel(days: repo.days, stored: await repo.series(key: "stress", source: "my-whoop"))
        }
        var days: [NoopStressDay?] = []
        for start in starts {
            days.append(await NoopStressDays.refresh(start, repo: repo).day)
            if Task.isCancelled { return }
        }
        show(days)
    }

    private func show(_ days: [NoopStressDay?]) {
        let bands = days.compactMap { $0?.bands }.filter { $0.scored >= 180 }
        var next: NoopStressBands?
        if !bands.isEmpty {
            var avg = NoopStressBands()
            avg.low = bands.map(\.low).reduce(0, +) / bands.count
            avg.medium = bands.map(\.medium).reduce(0, +) / bands.count
            avg.high = bands.map(\.high).reduce(0, +) / bands.count
            next = avg
        }
        if typical != next { typical = next }
        if typicalDays != bands.count { typicalDays = bands.count }
        if !loaded { loaded = true }
    }
}

struct NoopStressSheet: View {
    let timeline: [(time: Date, level: Double?, masked: Bool)]
    let scoredHours: [(start: Date, level: Double?, masked: Bool)]
    let sleep: (start: Date, end: Date)?
    let sessions: [(start: Date, end: Date, sport: String)]
    let personal: Bool
    var onBreathe: (() -> Void)? = nil

    var navigation: NoopNavigation? = nil

    @Environment(Repository.self) private var repo
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @StateObject private var report = NoopStressReport()
    @StateObject private var history = NoopStressHistory()

    @State private var back = 0
    @State private var step = 1

    private var todayDay: NoopStressDay {
        let start = Calendar.current.startOfDay(for: Date())
        return NoopStressDay(start: [sleep?.start, timeline.first?.time].compactMap { $0 }.min().map { min($0, start) } ?? start,
                             end: Date(), timeline: timeline, hours: scoredHours, sleep: sleep, sessions: sessions,
                             personal: personal, isToday: true)
    }
    private var day: NoopStressDay? { back == 0 ? todayDay : history.days[back] }
    private var dayDate: Date { Calendar.current.date(byAdding: .day, value: -back, to: Date()) ?? Date() }
    private var weekday: String { dayDate.formatted(.dateTime.weekday(.wide)) }
    private var tone: Color { day?.shown.map(NoopStressPalette.color) ?? NoopStressPalette.low }

    var body: some View {
        ScrollView {
            stack
                .padding(.horizontal, NoopSpace.l)
                .padding(.top, NoopSpace.xs)
                .padding(.bottom, 30 + 56)
        }
        .noopSheetHeader(inset: 18, top: 18) { header }

        .overlay(alignment: .bottom) {
            if back == 0, let navigation {
                NoopSveaPageFloat(page: .stress, navigation: navigation)
                    .padding(.bottom, NoopSpace.s)
            }
        }
        .background(NoopCanvasFill())

        .background {
            ZStack {
                NoopHTMLColor.canvas
                LinearGradient(colors: [NoopStressPalette.medium.opacity(0.18), NoopStressPalette.medium.opacity(0.06)],
                               startPoint: .top, endPoint: .bottom)
            }
            .ignoresSafeArea()
        }
        .environment(\.noopAccent, NoopAccent(fill: NoopStressPalette.medium))
        .sensoryFeedback(.selection, trigger: back)
        .task {
            history.seed(today: todayDay)
            history.showKept(1...6)
            for b in 1...6 { await history.load(b, repo: repo) }
        }
        .task(id: back) {
            NoopPerf.event("stress.day")

            await history.load(back, repo: repo)
            await report.load(repo: repo, day: dayDate)
        }
    }

    private var stack: some View {
            VStack(alignment: .leading, spacing: NoopSpace.l) {
                weekStrip
                dayHeader
                Group {
                    if let day, day.hours.contains(where: { $0.level != nil }) || day.isToday {
                        dayContent(day)
                    } else if history.empty.contains(back) {
                        emptyDay
                    } else {

                        VStack(alignment: .leading, spacing: NoopSpace.s) {
                            NoopSkeletonBlock(width: 140, height: 22)
                            NoopSkeletonBlock(height: 200, radius: NoopRadius.card)
                            NoopSkeletonBlock(width: 200, height: 12)
                        }
                        .frame(minHeight: 260, alignment: .top)
                        .noopSkeleton()
                    }
                }
                .id(back)
                .transition(reduceMotion ? .opacity : .asymmetric(insertion: .move(edge: step > 0 ? .leading : .trailing).combined(with: .opacity),
                                                                   removal: .opacity))
                NoopStressTrendCards(today: todayDay)
                if let onBreathe, back == 0 { breatheCard(onBreathe) }
                Text(methodNote.noopLocalized)
                    .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.faint)
                    .lineSpacing(3).fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 4)
            }
            .background(alignment: .top) {

            RadialGradient(colors: [tone.opacity(0.22), tone.opacity(0.06), .clear], center: .top, startRadius: 10, endRadius: 420)
                .frame(height: 520)
                .ignoresSafeArea()
                .animation(.smooth(duration: 0.5), value: back)
                .allowsHitTesting(false)
                .padding(.horizontal, -NoopSpace.l)
            }
    }

    private var header: some View {
        NoopSheetHeader(title: "Stress", subtitle: dayDate.formatted(.dateTime.weekday(.wide).day().month(.wide))) {
            dismiss()
        }
    }

    private func go(to target: Int) {
        let t = min(max(target, 0), NoopStressHistory.reach)
        guard t != back else { return }
        step = t > back ? 1 : -1
        withAnimation(reduceMotion ? .easeInOut(duration: 0.2) : .smooth(duration: 0.38)) { back = t }
    }

    private func card<C: View>(@ViewBuilder _ content: () -> C) -> some View {
        content().modifier(NoopMetricSection(flat: true))
    }

    private func label(_ text: String) -> some View {
        Text(text.noopLocalized)
            .font(NoopHTMLFont.sans(NoopType.body, weight: .semibold))
            .foregroundStyle(NoopHTMLColor.ink)
    }

    private var windowEnd: Int { (back / 7) * 7 }

    private var weekStrip: some View {
        let window = (0..<7).map { windowEnd + 6 - $0 }
        let loaded = window.compactMap { b in (b == 0 ? todayDay : history.days[b]).map(\.bands) }.filter { $0.scored > 0 }
        let avgHigh = loaded.isEmpty ? nil : loaded.map(\.high).reduce(0, +) / loaded.count
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text((windowEnd == 0 ? "Last 7 days" : "Earlier week").noopLocalized.noopCaps)
                    .font(NoopHTMLFont.sans(NoopType.eyebrow, weight: .semibold)).noopCapsTracking(1.3)
                    .foregroundStyle(NoopHTMLColor.copy)
                Spacer()
                if let avgHigh {
                    HStack(spacing: 5) {
                        RoundedRectangle(cornerRadius: 2, style: .continuous).fill(NoopStressPalette.high).frame(width: 8, height: 8)
                        Text("\(NoopStressSheet.clock(avgHigh)) high a day")
                            .font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold)).monospacedDigit()
                            .foregroundStyle(NoopHTMLColor.inkSoft)
                    }
                }
            }
            HStack(spacing: 6) {
                ForEach(window, id: \.self) { b in dayColumn(b) }
            }
        }
        .padding(14)
        .background(Color.white.opacity(0.035), in: RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous).strokeBorder(Color.white.opacity(0.06), lineWidth: 0.5))
    }

    private func dayColumn(_ b: Int) -> some View {
        let d = b == 0 ? todayDay : history.days[b]
        let bands = d?.bands
        let date = Calendar.current.date(byAdding: .day, value: -b, to: Date()) ?? Date()
        let on = b == back
        let total = CGFloat(max(bands?.scored ?? 0, 1))
        return Button { go(to: b) } label: {
            VStack(spacing: 6) {
                GeometryReader { g in
                    VStack(spacing: 2) {
                        Spacer(minLength: 0)
                        if let bands, bands.scored > 0 {
                            ForEach([(bands.high, NoopStressPalette.high), (bands.medium, NoopStressPalette.medium), (bands.low, NoopStressPalette.low)],
                                    id: \.1.description) { minutes, color in
                                if minutes > 0 {
                                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                                        .fill(color.opacity(on ? 1 : 0.75))
                                        .frame(height: max(4, (g.size.height - 4) * CGFloat(minutes) / total))
                                }
                            }
                        } else {
                            RoundedRectangle(cornerRadius: 3, style: .continuous)
                                .fill(Color.white.opacity(history.empty.contains(b) ? 0.05 : 0.09))
                                .frame(height: history.empty.contains(b) ? 6 : g.size.height * 0.5)
                                .opacity(history.empty.contains(b) || b == 0 ? 1 : 0.6)
                        }
                    }
                }
                .frame(width: 14, height: 56)
                Text(b == 0 ? String(localized: "Today") : date.formatted(.dateTime.weekday(.abbreviated)))
                    .font(NoopHTMLFont.sans(NoopType.eyebrow, weight: on ? .semibold : .regular))
                    .foregroundStyle(on ? NoopHTMLColor.ink : NoopHTMLColor.faint)
                    .lineLimit(1).minimumScaleFactor(0.7)
            }
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity)
            .background(on ? Color.white.opacity(0.08) : .clear, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(on ? tone.opacity(0.45) : .clear, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(NoopHTMLPressStyle())
        .accessibilityLabel(date.formatted(.dateTime.weekday(.wide).day().month()))
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private var dayHeader: some View {
        HStack {
            Button { go(to: back + 1) } label: {
                NoopFixedChevron(direction: .left, color: back < NoopStressHistory.reach ? NoopHTMLColor.ink : NoopHTMLColor.faint)
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(NoopPlainHitStyle())
            .disabled(back >= NoopStressHistory.reach)
            Spacer()
            Text(back == 0 ? String(localized: "Today") : back == 1 ? String(localized: "Yesterday")
                 : dayDate.formatted(.dateTime.weekday(.wide).day().month(.abbreviated)))
                .font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold))
                .foregroundStyle(NoopHTMLColor.ink)
                .contentTransition(.opacity)
            Spacer()
            Button { go(to: back - 1) } label: {
                NoopFixedChevron(direction: .right, color: back > 0 ? NoopHTMLColor.ink : NoopHTMLColor.faint)
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(NoopPlainHitStyle())
            .disabled(back == 0)
        }
        .padding(.bottom, -NoopSpace.s)
    }

    private var swipe: NoopSidewaysSwipeModifier {
        NoopSidewaysSwipeModifier { dx in go(to: back + (dx > 0 ? 1 : -1)) }
    }

    private var emptyDay: some View {
        VStack(spacing: 10) {
            Image(systemName: "waveform.path.ecg").font(.system(size: 26, weight: .light)).foregroundStyle(NoopHTMLColor.faint)
            Text("No stress scored this day")
                .font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold)).foregroundStyle(NoopHTMLColor.inkSoft)
            Text("The strap needs about an hour of heart rate while you're still. Off the wrist or moving all day leaves nothing to score.")
                .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.faint)
                .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, minHeight: 240)
        .contentShape(Rectangle())
        .modifier(swipe)
    }

    @ViewBuilder private func dayContent(_ d: NoopStressDay) -> some View {
        VStack(alignment: .leading, spacing: NoopSpace.l) {
            NoopStressGauge(level: d.shown, updated: d.latest?.time, comparison: gaugeComparison(d),
                            note: d.isToday ? nil : String(localized: "Average of the day"))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 4)
                .contentShape(Rectangle())
                .modifier(swipe)
            card {
                VStack(alignment: .leading, spacing: NoopSpace.s) {
                    label(d.isToday ? "Today" : "Across the day")
                    chart(d).frame(height: 240)
                    chartKey(d)
                }
            }
            insight(d)

            splitCard(d)
            comparisonCard(d)
            if d.isToday { overnightCard }
        }
    }

    private func gaugeComparison(_ d: NoopStressDay) -> String? {
        let today = d.bands
        guard let typical = report.typical, today.scored > 0, typical.scored > 0 else { return nil }
        let t = Double(today.high) / Double(today.scored), u = Double(typical.high) / Double(typical.scored)
        if abs(t - u) < 0.1 { return String(localized: "About as much high stress as a typical \(weekday)") }
        return t > u ? String(localized: "More high stress than a typical \(weekday)") : String(localized: "Less high stress than a typical \(weekday)")
    }

    private func insight(_ d: NoopStressDay) -> some View {
        let b = d.bands
        let text: String
        if b.scored == 0 {
            text = d.isToday ? "No hour has been scored yet today. It needs about an hour of heart rate while you're awake and still."
                             : "No hour was scored this day."
        } else {
            let dominant = [("low", b.low), ("medium", b.medium), ("high", b.high)].max { $0.1 < $1.1 }!.0
            var t = d.isToday ? String(localized: "Most of your scored time today was \(dominant) stress.")
                              : String(localized: "Most of the scored time this day was \(dominant) stress.")
            var best: (start: Date, count: Int)?, run: (start: Date, count: Int)?
            for h in d.hours {
                if let l = h.level, l >= DaytimeStress.highBandFloor {
                    run = run.map { ($0.start, $0.count + 1) } ?? (h.start, 1)
                    if (run?.count ?? 0) > (best?.count ?? 0) { best = run }
                } else { run = nil }
            }
            if let best {
                t += " " + String(localized: "The longest high stretch began at \(AppClock.hourMinuteFormatter().string(from: best.start)) and lasted \(String(localized: "\(best.count) hours")).")
            } else {
                t += " " + String(localized: "Nothing reached high.")
            }
            if let peak = d.hours.filter({ $0.level != nil }).max(by: { $0.level! < $1.level! }), let l = peak.level {
                t += String(localized: " Peak \(l.formatted(.number.precision(.fractionLength(1)))) at \(AppClock.hourMinuteFormatter().string(from: peak.start)).")
            }
            text = t
        }
        return Text(text.noopLocalized)
            .font(NoopHTMLFont.sans(NoopType.subhead)).foregroundStyle(NoopHTMLColor.inkSoft)
            .lineSpacing(4).fixedSize(horizontal: false, vertical: true)
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: NoopRadius.panel, style: .continuous)
                    .fill(LinearGradient(colors: [tone.opacity(0.12), NoopHTMLColor.card], startPoint: .topLeading, endPoint: .bottomTrailing))
            )
            .overlay(RoundedRectangle(cornerRadius: NoopRadius.panel, style: .continuous)
                .strokeBorder(LinearGradient(colors: [NoopStressPalette.low.opacity(0.5), NoopStressPalette.medium.opacity(0.4),
                                                      NoopStressPalette.high.opacity(0.5)],
                                             startPoint: .leading, endPoint: .trailing), lineWidth: 0.8))
    }

    private func splitCard(_ d: NoopStressDay) -> some View {
        card {
            VStack(alignment: .leading, spacing: 16) {
                label("Where it sat")
                splitRow("Whole day", symbol: "circle.lefthalf.filled", tint: NoopHTMLColor.inkSoft, d.bands)
                splitRow("Awake", symbol: "sun.max.fill", tint: NoopHTMLColor.warm, d.bands(asleep: false))
                splitRow("Asleep", symbol: "moon.fill", tint: NoopHTMLColor.nightLight, d.bands(asleep: true),
                         note: d.sleep == nil ? String(localized: "No night recorded this day") : nil)
            }
        }
    }

    private func splitRow(_ title: String, symbol: String, tint: Color, _ b: NoopStressBands, note: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: symbol).font(.system(size: 12, weight: .semibold)).foregroundStyle(tint)
                    .frame(width: 24, height: 24).background(Circle().fill(tint.opacity(0.14)))
                Text(title.noopLocalized).font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink)
                Spacer()
                Text(note ?? (b.scored > 0 ? String(localized: "\(NoopRestRecord.duration(Double(b.scored))) scored") : String(localized: "nothing scored")))
                    .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.faint).monospacedDigit()
            }
            bandBar(b, dim: false)
            if b.scored > 0 {
                HStack(spacing: 0) {
                    ForEach([("Low", b.low, NoopStressPalette.low), ("Medium", b.medium, NoopStressPalette.medium), ("High", b.high, NoopStressPalette.high)],
                            id: \.0) { name, minutes, color in
                        HStack(spacing: 5) {
                            RoundedRectangle(cornerRadius: 2, style: .continuous).fill(color).frame(width: 7, height: 7)
                            Text(NoopStressSheet.clock(minutes)).font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold))
                                .monospacedDigit().foregroundStyle(minutes > 0 ? NoopHTMLColor.inkSoft : NoopHTMLColor.faint)
                            Text(name.noopLocalized).font(NoopHTMLFont.sans(NoopType.eyebrow)).foregroundStyle(NoopHTMLColor.faint)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
        }
    }

    private func comparisonCard(_ d: NoopStressDay) -> some View {
        let today = d.bands
        return card {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    label(d.isToday ? "Today" : "This day")
                    Text("vs a typical \(weekday)")
                        .font(NoopHTMLFont.sans(NoopType.caption))
                        .foregroundStyle(NoopHTMLColor.faint)
                }
                bandBar(today, dim: false)
                if let typical = report.typical { bandBar(typical, dim: true) }
                HStack(alignment: .top, spacing: 0) {
                    column("Low", today.low, report.typical?.low, NoopStressPalette.low, higherIsBetter: true)
                    column("Medium", today.medium, report.typical?.medium, NoopStressPalette.medium, higherIsBetter: nil)
                    column("High", today.high, report.typical?.high, NoopStressPalette.high, higherIsBetter: false)
                }
                Text(report.typical != nil
                     ? (report.typicalDays == 1
                        ? String(localized: "Upper bar this day, lower bar the \(weekday) before, whole day.")
                        : String(localized: "Upper bar this day, lower bar the average of the \(report.typicalDays) \(weekday)s before it, whole days."))
                     : report.loaded
                        ? String(localized: "No earlier \(weekday) has enough scored hours yet. The comparison appears once one does.")
                        : String(localized: "Reading the \(NoopStressReport.weeksBack) \(weekday)s before…"))
                    .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.faint)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func bandBar(_ b: NoopStressBands, dim: Bool) -> some View {
        GeometryReader { proxy in
            let total = CGFloat(max(b.scored, 1))
            HStack(spacing: 3) {
                ForEach([(b.low, NoopStressPalette.low), (b.medium, NoopStressPalette.medium), (b.high, NoopStressPalette.high)],
                        id: \.1.description) { minutes, color in
                    if minutes > 0 {
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(color.opacity(dim ? 0.38 : 1))
                            .frame(width: max(6, (proxy.size.width - 6) * CGFloat(minutes) / total))
                    }
                }
                if b.scored == 0 {
                    RoundedRectangle(cornerRadius: 4, style: .continuous).fill(Color.white.opacity(0.06))
                }
            }
        }
        .frame(height: dim ? 7 : 12)
    }

    private func column(_ name: String, _ minutes: Int, _ typical: Int?, _ color: Color, higherIsBetter: Bool?) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(NoopStressSheet.clock(minutes))
                .font(NoopHTMLFont.outfit(NoopType.title3)).monospacedDigit().foregroundStyle(NoopHTMLColor.ink)
            if let typical, typical > 0 {
                let delta = Double(minutes - typical) / Double(typical)
                let good = higherIsBetter.map { $0 == (delta >= 0) }
                HStack(spacing: 3) {
                    Image(systemName: delta >= 0 ? "arrowtriangle.up.fill" : "arrowtriangle.down.fill").font(.system(size: 7))
                    Text("\(Int(abs(delta * 100).rounded()))%").font(NoopHTMLFont.sans(NoopType.eyebrow, weight: .semibold)).monospacedDigit()
                }
                .foregroundStyle(good == nil ? NoopHTMLColor.inkSoft : good! ? Color(hex: 0x8FE3B4) : NoopStressPalette.high)
                .padding(.horizontal, 6).frame(minHeight: 20)
                .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
            HStack(spacing: 5) {
                RoundedRectangle(cornerRadius: 2, style: .continuous).fill(color).frame(width: 8, height: 8)
                Text(name.noopLocalized.noopCaps).font(NoopHTMLFont.sans(NoopType.eyebrow, weight: .semibold)).noopCapsTracking(0.8)
                    .foregroundStyle(NoopHTMLColor.copy)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    static func clock(_ minutes: Int) -> String { String(format: "%d:%02d", minutes / 60, minutes % 60) }

    @ViewBuilder private var overnightCard: some View {
        if let m = report.overnight {
            card {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        label("Coming into today")
                        Spacer()
                        Text("\(m.score.formatted(.number.precision(.fractionLength(1)))) \u{00B7} \(NoopStressPalette.name(m.score))")
                            .font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold))
                            .foregroundStyle(NoopStressPalette.color(m.score))
                            .padding(.horizontal, 9).frame(minHeight: 24)
                            .background(NoopStressPalette.color(m.score).opacity(0.13), in: Capsule())
                    }
                    Text(m.explanation.noopLocalized)
                        .font(NoopHTMLFont.sans(NoopType.footnote)).foregroundStyle(NoopHTMLColor.inkSoft)
                        .lineSpacing(3).fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 0) {
                        overnightStat("Resting pulse", m.rhrToday.map { "\($0)" }, "bpm",
                                      m.rhrDelta.map { String(format: "%+.0f vs normal".noopLocalized, locale: AppLanguage.activeLocale, $0) })
                        overnightStat("HRV", m.hrvToday.map { String(format: "%.0f", locale: AppLanguage.activeLocale, $0) }, "ms",
                                      m.hrvDelta.map { String(format: "%+.0f vs normal".noopLocalized, locale: AppLanguage.activeLocale, $0) })
                        overnightStat("Calm days", m.calmTimeValue, nil, m.calmTimeCaption)
                    }
                    if m.sparkValues.count >= 3 {
                        VStack(alignment: .leading, spacing: 5) {
                            Chart {
                                ForEach(Array(m.sparkValues.enumerated()), id: \.offset) { i, v in
                                    BarMark(x: .value("Night", i), y: .value("Stress", v), width: .fixed(9))
                                        .foregroundStyle(NoopStressPalette.color(v).opacity(i == m.sparkValues.count - 1 ? 1 : 0.55))
                                        .cornerRadius(3)
                                }
                            }
                            .chartYScale(domain: 0...3)
                            .chartXAxis(.hidden).chartYAxis(.hidden)
                            .noopChart(x: Int.self, snap: Array(m.sparkValues.indices)) { i in
                                m.sparkValues.indices.contains(i)
                                    ? NoopChartReadout(value: NoopStressPalette.name(m.sparkValues[i]),
                                                       detail: i == m.sparkValues.count - 1 ? "Last night"
                                                           : String(localized: "\(m.sparkValues.count - 1 - i) nights ago"))
                                    : nil
                            }
                            .frame(height: 46)
                            Text("Last \(m.sparkValues.count) nights").font(NoopHTMLFont.sans(NoopType.eyebrow)).foregroundStyle(NoopHTMLColor.faint)
                        }
                    }
                }
            }
        }
    }

    private func overnightStat(_ name: String, _ value: String?, _ unit: String?, _ note: String?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(name.noopLocalized).font(NoopHTMLFont.sans(NoopType.eyebrow)).foregroundStyle(NoopHTMLColor.copy)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value ?? "\u{2014}").font(NoopHTMLFont.outfit(NoopType.title3)).monospacedDigit().foregroundStyle(NoopHTMLColor.ink)
                if let unit, value != nil { Text(unit.noopLocalized).font(NoopHTMLFont.sans(NoopType.eyebrow)).foregroundStyle(NoopHTMLColor.faint) }
            }
            if let note { Text(note.noopLocalized).font(NoopHTMLFont.sans(NoopType.eyebrow)).foregroundStyle(NoopHTMLColor.faint).lineLimit(1).minimumScaleFactor(0.8) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func breatheCard(_ open: @escaping () -> Void) -> some View {
        Button {
            dismiss()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: open)
        } label: {
            HStack(spacing: 14) {
                Circle()
                    .fill(RadialGradient(colors: [NoopHTMLColor.blueLight, NoopHTMLColor.blue.opacity(0.4)],
                                         center: .center, startRadius: 2, endRadius: 22))
                    .frame(width: 40, height: 40)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Bring it down").font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink)
                    Text("Breathe with the orb: four in, four held, four out, four held.")
                        .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 4)
                NoopFixedChevron(direction: .right, color: NoopHTMLColor.chevronDim)
            }
            .padding(16)
            .background(NoopHTMLColor.blue.opacity(0.08), in: RoundedRectangle(cornerRadius: NoopRadius.panel, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: NoopRadius.panel, style: .continuous).strokeBorder(NoopHTMLColor.blue.opacity(0.24), lineWidth: 0.5))
        }
        .buttonStyle(NoopHTMLPressStyle())
    }

    private var methodNote: String {
        let d = day
        var t = (d?.personal ?? personal)
            ? String(localized: "Each waking hour's heart rate is compared with your own calm daytime level over the last 30 days.")
            : String(localized: "There isn't enough history for your own baseline yet, so each waking hour is compared with that day's calmest waking hours. It switches to your 30-day baseline on its own once it has the days.")
        t += " " + String(localized: "Sleep is scored and drawn, but never used as the calm reference. Hours you were moving are left out, because exertion is not stress")
        let moving = d?.bands.moving ?? 0
        t += moving > 0 ? String(localized: " (\(NoopRestRecord.duration(Double(moving))) of moving that day).") : "."
        t += " " + String(localized: "Coming into today reads last night's resting pulse and HRV against your 30-day normal. Estimates, not a diagnosis.")
        return t
    }

    private func segments(_ d: NoopStressDay) -> [[(time: Date, level: Double)]] {
        var out: [[(time: Date, level: Double)]] = [[]]
        for p in d.timeline {
            if let level = p.level { out[out.count - 1].append((p.time, level)) }
            else if !(out.last ?? []).isEmpty { out.append([]) }
        }
        return out.filter { !$0.isEmpty }
    }

    private func movingSpans(_ d: NoopStressDay) -> [(start: Date, end: Date)] {
        let half = TimeInterval(DaytimeStress.bucketSeconds / 4)
        var out: [(start: Date, end: Date)] = []
        for p in d.timeline where p.masked && p.level == nil {
            if d.sessions.contains(where: { p.time >= $0.start && p.time <= $0.end }) { continue }
            let from = p.time.addingTimeInterval(-half), to = p.time.addingTimeInterval(half)
            if let last = out.last, from.timeIntervalSince(last.end) <= 60 { out[out.count - 1].end = to } else { out.append((from, to)) }
        }
        return out
    }

    private func chartStart(_ d: NoopStressDay) -> Date {
        let first = d.timeline.first(where: { $0.level != nil })?.time.addingTimeInterval(-1800)
        return [d.sleep?.start, first].compactMap { $0 }.min() ?? d.start
    }

    private func chartEnd(_ d: NoopStressDay) -> Date {
        d.isToday ? Date() : (d.timeline.last(where: { $0.level != nil })?.time.addingTimeInterval(1800)).map { min($0, d.end) } ?? d.end
    }

    private func chartKey(_ d: NoopStressDay) -> some View {
        HStack(spacing: 12) {
            if d.sleep != nil { keyItem(NoopHTMLColor.night, "Asleep") }
            if !d.sessions.isEmpty { keyItem(NoopHTMLColor.warm, "Workout") }
            if !movingSpans(d).isEmpty { keyItem(NoopStressPalette.high.opacity(0.45), "Moving, left out") }
            HStack(spacing: 5) {
                Rectangle().fill(.clear).frame(width: 14, height: 1)
                    .overlay(Rectangle().stroke(Color.white.opacity(0.35), style: StrokeStyle(lineWidth: 1, dash: [2, 2])))
                Text("No reading").font(NoopHTMLFont.sans(NoopType.eyebrow)).foregroundStyle(NoopHTMLColor.faint)
            }
            Spacer(minLength: 0)
        }
    }

    private func keyItem(_ color: Color, _ text: String) -> some View {
        HStack(spacing: 5) {
            RoundedRectangle(cornerRadius: 2, style: .continuous).fill(color.opacity(0.7)).frame(width: 8, height: 8)
            Text(text.noopLocalized).font(NoopHTMLFont.sans(NoopType.eyebrow)).foregroundStyle(NoopHTMLColor.faint)
        }
    }

    private func chart(_ d: NoopStressDay) -> some View {
        let start = chartStart(d), end = max(chartEnd(d), start.addingTimeInterval(3600))
        return NoopChartZoomReader { zoom in Chart {
            if let sleep = d.sleep, sleep.end > start {
                bandMarks(from: max(sleep.start, start), to: min(sleep.end, end), tint: NoopHTMLColor.night, symbol: "moon.fill")
            }
            ForEach(Array(d.sessions.enumerated()), id: \.offset) { _, s in
                bandMarks(from: s.start, to: max(s.end, s.start.addingTimeInterval(600)), tint: NoopHTMLColor.warm,
                          symbol: NoopFitnessCardioLive.symbol(for: s.sport))
            }
            ForEach(Array(movingSpans(d).enumerated()), id: \.offset) { _, m in
                RectangleMark(xStart: .value("From", m.start), xEnd: .value("To", m.end), yStart: .value("Floor", 0), yEnd: .value("Top", 3))
                    .foregroundStyle(NoopStressPalette.high.opacity(0.07))
            }
            let runs = segments(d)
            ForEach(Array(runs.enumerated()), id: \.offset) { index, seg in
                ForEach(Array(seg.enumerated()), id: \.offset) { _, p in
                    LineMark(x: .value("Time", p.time), y: .value("Stress", p.level), series: .value("Run", "run\(index)"))
                        .interpolationMethod(.monotone)
                        .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                        .foregroundStyle(Self.levelGradient(seg.map(\.level)))
                }
            }

            ForEach(Array(runs.indices.dropFirst()), id: \.self) { k in
                if let a = runs[k - 1].last, let b = runs[k].first {
                    ForEach([a, b], id: \.time) { p in
                        LineMark(x: .value("Time", p.time), y: .value("Stress", p.level), series: .value("Run", "gap\(k)"))
                            .foregroundStyle(NoopChartGaps.bridgeStyle)
                            .lineStyle(NoopChartGaps.bridgeStroke)
                    }
                }
            }
        }
        .padding(.top, 22)
        .chartXScale(domain: start...end)
        .chartYScale(domain: 0...3)
        .chartYAxis {
            AxisMarks(position: .leading, values: [0, 1, 2, 3]) { v in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5)).foregroundStyle(Color.white.opacity(0.06))
                AxisValueLabel { Text("\(v.as(Int.self) ?? 0).0") }
                    .font(NoopHTMLFont.sans(NoopType.eyebrow)).foregroundStyle(NoopHTMLColor.faint)
            }
        }
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: NoopChartAxis.ticks(4, zoom))) { _ in
                AxisValueLabel(format: .dateTime.hour()).font(NoopHTMLFont.sans(NoopType.eyebrow)).foregroundStyle(NoopHTMLColor.faint)
            }
        }
        }

        .noopChart(x: Date.self, snap: d.timeline.compactMap { $0.level == nil ? nil : $0.time }) { t in
            guard let p = d.timeline.first(where: { $0.time == t }), let level = p.level else { return nil }
            return NoopChartReadout(value: "\(level.formatted(.number.precision(.fractionLength(1)))) · \(NoopStressPalette.name(level))",
                                    detail: AppClock.hourMinuteFormatter().string(from: t), y: level, tint: NoopStressPalette.color(level))
        }
    }

    static func levelGradient(_ levels: [Double]) -> LinearGradient {
        let lo = levels.min() ?? 0, hi = levels.max() ?? 3
        let span = max(hi - lo, 0.001)
        func at(_ level: Double) -> Double { min(1, max(0, (hi - level) / span)) }
        let stops: [Gradient.Stop] = [
            .init(color: NoopStressPalette.color(hi), location: 0),
            .init(color: NoopStressPalette.high, location: at(DaytimeStress.highBandFloor)),
            .init(color: NoopStressPalette.medium, location: at(DaytimeStress.highBandFloor - 0.001)),
            .init(color: NoopStressPalette.medium, location: at(1)),
            .init(color: NoopStressPalette.low, location: at(0.999)),
            .init(color: NoopStressPalette.color(lo), location: 1),
        ].sorted { $0.location < $1.location }
        return LinearGradient(stops: stops, startPoint: .top, endPoint: .bottom)
    }

    @ChartContentBuilder
    private func bandMarks(from: Date, to: Date, tint: Color, symbol: String) -> some ChartContent {
        RectangleMark(xStart: .value("From", from), xEnd: .value("To", to), yStart: .value("Floor", 0), yEnd: .value("Top", 3))
            .foregroundStyle(LinearGradient(colors: [tint.opacity(0.22), tint.opacity(0.04)], startPoint: .top, endPoint: .bottom))
        RectangleMark(xStart: .value("From", from), xEnd: .value("To", to), yStart: .value("Edge", 2.96), yEnd: .value("Top", 3))
            .foregroundStyle(tint.opacity(0.9))
            .annotation(position: .top, alignment: .center, spacing: 5) {
                Image(systemName: symbol).font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(tint == NoopHTMLColor.night ? NoopHTMLColor.nightLight : tint)
            }
    }
}

struct NoopStressGauge: View {
    let level: Double?
    let updated: Date?
    let comparison: String?

    var note: String? = nil

    private static let sweep = 240.0
    private static let startAngle = 150.0
    private let size: CGFloat = 230
    private let line: CGFloat = 14

    private func angle(_ v: Double) -> Double { Self.startAngle + Self.sweep * min(max(v, 0), 3) / 3 }

    var body: some View {
        ZStack {
            ForEach(0..<3, id: \.self) { band in
                let from = Double(band), to = Double(band + 1)
                let color = [NoopStressPalette.low, NoopStressPalette.medium, NoopStressPalette.high][band]
                arc(from: from + (band == 0 ? 0 : 0.04), to: to - (band == 2 ? 0 : 0.04))
                    .stroke(color.opacity(0.16), style: StrokeStyle(lineWidth: line, lineCap: .round))
                if let level, level > from {
                    arc(from: from + (band == 0 ? 0 : 0.04), to: min(level, to - (band == 2 ? 0 : 0.04)))
                        .stroke(color, style: StrokeStyle(lineWidth: line, lineCap: .round))
                        .shadow(color: color.opacity(level < to ? 0.7 : 0.25), radius: level < to ? 9 : 3)
                }
            }
            ForEach(0...6, id: \.self) { i in
                let a = angle(Double(i) / 2) * .pi / 180
                let r1 = size / 2 + line / 2 + 5, r2 = r1 + (i % 2 == 0 ? 7 : 4)
                Path { p in
                    p.move(to: CGPoint(x: size / 2 + cos(a) * r1, y: size / 2 + sin(a) * r1))
                    p.addLine(to: CGPoint(x: size / 2 + cos(a) * r2, y: size / 2 + sin(a) * r2))
                }
                .stroke(Color.white.opacity(i % 2 == 0 ? 0.35 : 0.18), lineWidth: 1.2)
            }
            if let level {
                let a = angle(level) * .pi / 180
                let r = size / 2
                Circle()
                    .fill(NoopHTMLColor.ink)
                    .frame(width: line - 4, height: line - 4)
                    .shadow(color: .black.opacity(0.5), radius: 2)
                    .position(x: size / 2 + cos(a) * r, y: size / 2 + sin(a) * r)
            }
            VStack(spacing: 2) {
                Text(level.map { $0.formatted(.number.precision(.fractionLength(1))) } ?? "\u{2014}")
                    .font(NoopHTMLFont.outfit(58, weight: .light)).monospacedDigit()
                    .foregroundStyle(NoopHTMLColor.ink)
                if let level {
                    Text(NoopStressPalette.name(level).uppercased())
                        .font(NoopHTMLFont.sans(NoopType.footnote, weight: .bold)).noopCapsTracking(2)
                        .foregroundStyle(NoopStressPalette.color(level))
                }
                Text(note ?? updated.map { "Updated \(AppClock.hourMinuteFormatter().string(from: $0))" } ?? "No scored hour yet today")
                    .font(NoopHTMLFont.sans(NoopType.eyebrow)).foregroundStyle(NoopHTMLColor.faint)
                    .padding(.top, 2)
            }
            .offset(y: 6)
            HStack {
                Text("0")
                Spacer()
                Text("3")
            }
            .font(NoopHTMLFont.sans(NoopType.eyebrow, weight: .semibold)).foregroundStyle(NoopHTMLColor.faint)
            .frame(width: size * 0.62)
            .offset(y: size * 0.42)
        }
        .frame(width: size, height: size)
        .padding(.bottom, -size * 0.06)
        .overlay(alignment: .bottom) {
            if let comparison {
                Text(comparison.noopLocalized)
                    .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.inkSoft)
                    .padding(.horizontal, 12).frame(minHeight: 28)
                    .background(Color.white.opacity(0.06), in: Capsule())
                    .offset(y: 30)
            }
        }
        .padding(.bottom, comparison == nil ? 0 : 30)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(level.map { String(localized: "Stress \($0.formatted(.number.precision(.fractionLength(1)))) of 3, \(NoopStressPalette.name($0))") } ?? String(localized: "No stress score yet"))
    }

    private func arc(from: Double, to: Double) -> Path {
        Path { p in
            p.addArc(center: CGPoint(x: size / 2, y: size / 2), radius: size / 2,
                     startAngle: .degrees(angle(from)), endAngle: .degrees(angle(to)), clockwise: false)
        }
    }
}

struct NoopSidewaysSwipeModifier: ViewModifier {
    let onSwipe: (CGFloat) -> Void

    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content.gesture(NoopHorizontalPan(onEnded: { dx in if abs(dx) > 50 { onSwipe(dx) } }))
        } else {
            content.simultaneousGesture(DragGesture(minimumDistance: 24).onEnded { v in
                guard abs(v.translation.width) > abs(v.translation.height), abs(v.translation.width) > 50 else { return }
                onSwipe(v.translation.width)
            })
        }
    }
}
#endif
