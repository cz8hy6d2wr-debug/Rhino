#if os(iOS)
import SwiftUI
import MapKit
import StrandAnalytics
import StrandFitness
import StrandImport
import WhoopStore

struct NoopYearRecap {
    struct Sport: Identifiable {
        let name: String
        let sessions: Int
        let seconds: Double
        let meters: Double
        var id: String { name }
    }
    struct Effort {
        let entry: NoopBestEffortsStore.Entry

        let fasterBy: Double?
    }
    struct Lift {
        let exercise: String
        let kg: Double
        let reps: Int?
        let date: Date
    }
    struct LiftGain {
        let exercise: String
        let fromKg: Double
        let toKg: Double
        let date: Date
    }
    struct Exercise {
        let name: String
        let kg: Double
        let sets: Int
    }
    struct Hard {
        let title: String
        let date: Date
        let strain: Double
        let startTs: Int
        let endTs: Int
        let avgHr: Int?
    }
    struct Change {
        let from: Double
        let to: Double

        let months: [Double?]
    }
    struct Gear {
        let name: String
        let kind: NoopGearStore.Kind
        let meters: Double
    }
    enum Personality: String {
        case builder, explorer, engine, metronome, allRounder

        var title: String {
            switch self {
            case .builder: "The Builder"
            case .explorer: "The Explorer"
            case .engine: "The Engine"
            case .metronome: "The Metronome"
            case .allRounder: "The All-rounder"
            }
        }
        var line: String {
            switch self {
            case .builder: "The bar was your home. You came back to it, added weight, and built something that lasts."
            case .explorer: "You trained by going places. New streets, longer loops, a map that kept growing."
            case .engine: "Cardio, again and again. Your heart did the work, and it got better at it."
            case .metronome: "Week after week, without missing. Consistency like yours is the rarest strength."
            case .allRounder: "A bit of everything, and good at all of it. No single sport could hold you."
            }
        }
        var symbol: String {
            switch self {
            case .builder: "figure.strengthtraining.traditional"
            case .explorer: "map.fill"
            case .engine: "bolt.heart.fill"
            case .metronome: "metronome.fill"
            case .allRounder: "circle.hexagongrid.fill"
            }
        }
        var tint: Color {
            switch self {
            case .builder: NoopHTMLColor.volt
            case .explorer: NoopHTMLColor.warm
            case .engine: NoopHTMLColor.blue
            case .metronome: NoopHTMLColor.night
            case .allRounder: NoopHTMLColor.blush
            }
        }
    }

    let year: Int
    let sessions: Int
    let days: Int
    let seconds: Double
    let meters: Double
    let kcal: Double
    let sports: [Sport]
    let months: [Double]

    let dayMinutes: [Date: Double]
    let streakWeeks: Int
    let favouriteWeekday: Int?
    let hours24: [Int]
    let timeOfDay: String?
    let lastYear: (hours: Double, meters: Double, sessions: Int)?
    let efforts: [Effort]
    let climbM: Double
    let biggestClimb: (title: String, date: Date, m: Double)?
    let routes: [NoopHeatmapStore.Route]
    let longestRoute: NoopHeatmapStore.Route?
    let liftedKg: Double
    let sets: Int
    let heaviest: Lift?
    let topExercises: [Exercise]
    let liftGains: [LiftGain]
    let muscleSets: [FitnessMuscleGroup: Double]
    let hardest: Hard?
    let zoneMinutes: [Double]
    let zoneNames: [String]
    let restingHr: Change?
    let hrv: Change?
    let steps: Int
    let gear: Gear?
    let personality: Personality

    var hours: Double { seconds / 3600 }
    var bestMonth: Int? {
        guard let max = months.max(), max > 0 else { return nil }
        return months.firstIndex(of: max)
    }
    var distanceSports: [Sport] { sports.filter { $0.meters >= 1000 }.sorted { $0.meters > $1.meters } }

    @MainActor
    static func make(history h: NoopFitnessHistory, year: Int, repo: Repository) async -> NoopYearRecap? {
        let cal = Calendar.current
        guard let start = cal.date(from: DateComponents(year: year, month: 1, day: 1)),
              let end = cal.date(byAdding: .year, value: 1, to: start),
              let lastStart = cal.date(byAdding: .year, value: -1, to: start) else { return nil }
        let span = DateInterval(start: start, end: min(end, Date()))
        let counted: (NoopFitnessSession) -> Bool = { !$0.detected || $0.kind == .strength || $0.durationS >= 20 * 60 }
        let sessions = h.sessions.filter { span.contains($0.start) && counted($0) }
        guard !sessions.isEmpty else { return nil }
        let summary = NoopFitnessReport.summary(h, DateInterval(start: start, end: end))

        var bySport: [String: (Int, Double, Double)] = [:]
        var months = [Double](repeating: 0, count: 12)
        var dayMinutes: [Date: Double] = [:]
        var weekdays: [Int: Int] = [:]
        var hours24 = [Int](repeating: 0, count: 24)
        for s in sessions {
            let name = s.kind == .strength ? "Strength" : WorkoutSource.displaySport(s.title)
            let v = bySport[name] ?? (0, 0, 0)
            bySport[name] = (v.0 + 1, v.1 + s.durationS, v.2 + (s.row?.distanceM ?? 0))
            months[cal.component(.month, from: s.start) - 1] += s.durationS
            dayMinutes[cal.startOfDay(for: s.start), default: 0] += s.durationS / 60
            weekdays[cal.component(.weekday, from: s.start), default: 0] += 1
            hours24[cal.component(.hour, from: s.start)] += 1
        }
        let sports = bySport.map { Sport(name: $0.key, sessions: $0.value.0, seconds: $0.value.1, meters: $0.value.2) }
            .sorted { $0.seconds > $1.seconds }
        let peakHour = hours24.indices.max { hours24[$0] < hours24[$1] } ?? 12
        let timeOfDay = peakHour < 9 ? "An early riser" : peakHour < 17 ? "A daytime mover" : peakHour < 21 ? "An evening regular" : "A night owl"

        let rows = await NoopWorkoutList.rows(repo)
        let lastRows = rows.filter {
            let d = Date(timeIntervalSince1970: TimeInterval($0.startTs))
            return d >= lastStart && d < start
                && (WorkoutSource.classify($0.source) != .detected || ($0.durationS ?? 0) >= 20 * 60)
        }
        let lastYear: (Double, Double, Int)? = lastRows.count >= 5
            ? (lastRows.reduce(0) { $0 + ($1.durationS ?? Double($1.endTs - $1.startTs)) } / 3600,
               lastRows.reduce(0) { $0 + ($1.distanceM ?? 0) }, lastRows.count)
            : nil

        let bests = NoopBestEffortsStore.shared
        var efforts: [Effort] = []
        for family in BestEfforts.Family.allCases {
            for d in family.distances {
                let all = bests.top(family, d)
                guard let top = all.first, cal.component(.year, from: top.date) == year else { continue }
                let before = all.filter { $0.date < start }.map(\.seconds).min()
                efforts.append(Effort(entry: top, fasterBy: before.map { $0 - top.seconds }))
            }
        }

        let routes = NoopHeatmapStore.shared.routes.filter { cal.component(.year, from: $0.date) == year }
        var climb = 0.0
        var biggest: (String, Date, Double)?
        for r in routes {
            var m = 0.0
            if r.row.source == WorkoutSource.stravaSource, let note = r.row.notes,
               let range = note.range(of: #"\d+ m climbed"#, options: .regularExpression) {
                m = Double(note[range].split(separator: " ").first ?? "") ?? 0
            } else if let points = RouteStore.loadWithPoints(startTs: r.row.startTs, sport: r.row.sport)?.points {
                let baro = points.compactMap(\.baroM)
                if baro.count >= 2 { m = ElevationProfile.climb(barometric: baro).gainM }
            }
            climb += m
            if m > (biggest?.2 ?? 0) { biggest = (r.title, r.date, m) }
        }

        let sets = h.scoredSets.map(\.set).filter { span.contains($0.date) }
        let heaviestSet = sets.filter { ($0.weightKg ?? 0) > 0 }.max { ($0.weightKg ?? 0) < ($1.weightKg ?? 0) }
        var volume: [String: (Double, Int)] = [:]
        for s in sets {
            let v = volume[s.exerciseId] ?? (0, 0)
            volume[s.exerciseId] = (v.0 + StrengthTotals.volumeKg(s, bodyMassKg: h.bodyMassKg), v.1 + 1)
        }
        let topExercises = volume.map { Exercise(name: $0.key, kg: $0.value.0, sets: $0.value.1) }
            .sorted { $0.kg > $1.kg }.prefix(5)
        var gains: [LiftGain] = []
        if let store = await repo.storeHandle() {
            for ex in topExercises {
                let history = (try? await store.liftExerciseHistory(deviceId: repo.deviceId, exercise: ex.name)) ?? []
                let startTs = Int(start.timeIntervalSince1970), endTs = Int(end.timeIntervalSince1970)
                let before = history.filter { $0.sessionStartTs < startTs && !$0.set.isWarmup }.compactMap(\.set.weightKg).max()
                let during = history.filter { $0.sessionStartTs >= startTs && $0.sessionStartTs < endTs && !$0.set.isWarmup }
                guard let from = before, let best = during.max(by: { ($0.set.weightKg ?? 0) < ($1.set.weightKg ?? 0) }),
                      let to = best.set.weightKg, to > from else { continue }
                gains.append(LiftGain(exercise: ex.name, fromKg: from, toKg: to,
                                      date: Date(timeIntervalSince1970: TimeInterval(best.sessionStartTs))))
            }
        }

        let workouts = h.workouts.filter { span.contains($0.start) }
        let hardest = workouts.filter { ($0.effort ?? 0) > 0 }.max { ($0.effort ?? 0) < ($1.effort ?? 0) }
        var zones = [Double](repeating: 0, count: max(5, workouts.first?.zoneMinutes.count ?? 5))
        for w in workouts { for (i, m) in w.zoneMinutes.enumerated() where i < zones.count { zones[i] += m } }

        let daily = repo.days.compactMap { d -> (Date, DailyMetric)? in
            guard let date = Repository.dayKeyDate(d.day), span.contains(date) else { return nil }
            return (date, d)
        }.sorted { $0.0 < $1.0 }
        func change(_ value: (DailyMetric) -> Double?) -> Change? {
            let values = daily.compactMap { d in value(d.1).map { (d.0, $0) } }
            guard values.count >= 40, let first = values.first?.0, let last = values.last?.0,
                  last.timeIntervalSince(first) > 90 * 86_400 else { return nil }
            let early = values.filter { $0.0 < first.addingTimeInterval(30 * 86_400) }.map(\.1)
            let late = values.filter { $0.0 > last.addingTimeInterval(-30 * 86_400) }.map(\.1)
            guard early.count >= 10, late.count >= 10 else { return nil }
            let monthly = (1...12).map { m -> Double? in
                let inMonth = values.filter { cal.component(.month, from: $0.0) == m }.map(\.1)
                return inMonth.count >= 5 ? inMonth.reduce(0, +) / Double(inMonth.count) : nil
            }
            return Change(from: early.reduce(0, +) / Double(early.count), to: late.reduce(0, +) / Double(late.count), months: monthly)
        }

        let gearStore = NoopGearStore.shared
        var gearMeters: [UUID: Double] = [:]
        for r in rows where cal.component(.year, from: Date(timeIntervalSince1970: TimeInterval(r.startTs))) == year {
            if let g = gearStore.gear(for: r), let m = r.distanceM { gearMeters[g.id, default: 0] += m }
        }
        let topGear = gearMeters.max { $0.value < $1.value }.flatMap { best in
            gearStore.gear.first { $0.id == best.key }.map { Gear(name: $0.name, kind: $0.kind, meters: best.value) }
        }

        let total = max(1, sessions.reduce(0) { $0 + $1.durationS })
        let strengthShare = (bySport["Strength"]?.1 ?? 0) / total
        let personality: Personality =
            summary.bestStreak >= 26 ? .metronome
            : strengthShare >= 0.5 ? .builder
            : routes.count >= 30 ? .explorer
            : strengthShare <= 0.2 && sessions.count >= 40 ? .engine
            : .allRounder

        return NoopYearRecap(
            year: year, sessions: sessions.count, days: dayMinutes.count,
            seconds: sessions.reduce(0) { $0 + $1.durationS },
            meters: sessions.reduce(0) { $0 + ($1.row?.distanceM ?? 0) },
            kcal: sessions.reduce(0) { $0 + ($1.kcal ?? 0) },
            sports: sports, months: months, dayMinutes: dayMinutes, streakWeeks: summary.bestStreak,
            favouriteWeekday: weekdays.max { $0.value < $1.value }?.key, hours24: hours24, timeOfDay: timeOfDay,
            lastYear: lastYear, efforts: efforts, climbM: climb, biggestClimb: biggest,
            routes: routes, longestRoute: routes.max { $0.meters < $1.meters },
            liftedKg: summary.volumeKg, sets: summary.sets,
            heaviest: heaviestSet.map { Lift(exercise: $0.exerciseId, kg: $0.weightKg ?? 0, reps: $0.reps, date: $0.date) },
            topExercises: Array(topExercises), liftGains: gains.sorted { $0.toKg - $0.fromKg > $1.toKg - $1.fromKg },
            muscleSets: StrengthTotals.setsPerGroup(sets),
            hardest: hardest.map { Hard(title: $0.isStrength ? "Strength" : WorkoutSource.displaySport($0.title), date: $0.start,
                                        strain: $0.effort ?? 0, startTs: $0.startTs, endTs: $0.endTs, avgHr: $0.averageHeartRate) },
            zoneMinutes: zones, zoneNames: h.zoneNames,
            restingHr: change { $0.restingHr.map(Double.init) }, hrv: change(\.avgHrv),
            steps: daily.reduce(0) { $0 + ($1.1.steps ?? 0) },
            gear: topGear, personality: personality)
    }
}

enum NoopYearPage: Hashable {
    case opener, grid, versus, time
    case map, longest, efforts, climb
    case heaviest, exercises, gains, muscles, tonnage
    case hardest, zones, body
    case rhythm, gear, personality
    case finale

    static func pages(for r: NoopYearRecap) -> [NoopYearPage] {
        var out: [NoopYearPage] = [.opener, .grid]
        if r.lastYear != nil { out.append(.versus) }
        out.append(.time)
        if r.meters >= 5_000 || r.routes.count >= 3 { out.append(.map) }
        if let l = r.longestRoute, l.line.count >= 10 { out.append(.longest) }
        if !r.efforts.isEmpty { out.append(.efforts) }
        if r.climbM >= 50 { out.append(.climb) }
        if let h = r.heaviest, h.kg >= 10 { out.append(.heaviest) }
        if r.topExercises.count >= 3 { out.append(.exercises) }
        if !r.liftGains.isEmpty { out.append(.gains) }
        if r.muscleSets.values.reduce(0, +) >= 20 { out.append(.muscles) }
        if r.liftedKg >= 500 { out.append(.tonnage) }
        if r.hardest != nil { out.append(.hardest) }
        if r.zoneMinutes.reduce(0, +) >= 60 { out.append(.zones) }
        if r.restingHr != nil || r.hrv != nil { out.append(.body) }
        out.append(.rhythm)
        if r.gear != nil { out.append(.gear) }
        out.append(contentsOf: [.personality, .finale])
        return out
    }

    func tint(_ r: NoopYearRecap) -> Color {
        switch self {
        case .opener, .finale, .versus: NoopHTMLColor.blueLight
        case .grid, .time: NoopHTMLColor.blue
        case .map, .longest: NoopHTMLColor.warm
        case .efforts: NoopHTMLColor.gold
        case .climb: NoopHTMLColor.amber
        case .heaviest, .exercises, .gains, .muscles, .tonnage: NoopHTMLColor.volt
        case .hardest, .zones: NoopHTMLColor.red
        case .body: NoopHTMLColor.green
        case .rhythm: NoopHTMLColor.night
        case .gear: NoopHTMLColor.blueLight
        case .personality: r.personality.tint
        }
    }

    var chapter: String {
        switch self {
        case .opener: "Year in sport"
        case .grid, .versus, .time: "Your year"
        case .map, .longest, .efforts, .climb: "Ground covered"
        case .heaviest, .exercises, .gains, .muscles, .tonnage: "Strength"
        case .hardest, .zones, .body: "Effort and heart"
        case .rhythm, .gear, .personality: "Your style"
        case .finale: "Your year"
        }
    }
}

struct NoopYearInSportView: View {
    let recap: NoopYearRecap
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var index = 0
    @State private var progress = 0.0
    @State private var paused = false
    @State private var dragY: CGFloat = 0

    private var pages: [NoopYearPage] { NoopYearPage.pages(for: recap) }
    private var page: NoopYearPage { pages[min(index, pages.count - 1)] }
    private static let pageSeconds = 7.0

    var body: some View {
        ZStack {
            NoopHTMLColor.canvas.ignoresSafeArea()
            RadialGradient(colors: [page.tint(recap).opacity(0.36), page.tint(recap).opacity(0.0)],
                           center: UnitPoint(x: 0.5, y: 0.2), startRadius: 10, endRadius: 540)
                .ignoresSafeArea()
                .animation(NoopMotion.driftLonger, value: index)
                .allowsHitTesting(false)
            NoopYearPageView(page: page, recap: recap, onDone: { dismiss() }, paused: $paused)
                .id(index)
                .transition(reduceMotion ? .opacity : .asymmetric(insertion: .opacity.combined(with: .scale(scale: 0.98)),
                                                                   removal: .opacity))
            if page != .finale { tapZones }
            VStack(spacing: 14) {
                segments
                HStack {
                    Text(page.chapter.noopLocalized)
                        .font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold))
                        .foregroundStyle(NoopHTMLColor.copy)
                        .contentTransition(.opacity)
                        .animation(NoopMotion.swap, value: page.chapter)
                    Spacer()
                    NoopCloseButton(label: "Close") { dismiss() }
                }
                Spacer()
            }
            .padding(.horizontal, NoopSpace.l)
            .padding(.top, 6)
        }
        .offset(y: max(0, dragY))
        .scaleEffect(1 - min(0.06, max(0, dragY) / 3000))
        .gesture(DragGesture(minimumDistance: 20).onChanged { v in
            if v.translation.height > 0, abs(v.translation.height) > abs(v.translation.width) { dragY = v.translation.height; paused = true }
        }.onEnded { v in
            if v.translation.height > 140 { dismiss() } else {
                withAnimation(.spring(duration: 0.35, bounce: 0.2)) { dragY = 0 }
                paused = false
            }
        })

        .onChange(of: index) { _, _ in NoopHaptics.play(page == .finale ? .welcome : .pageTurn) }
        .task(id: index) { await run() }
        .statusBarHidden()
        .accessibilityAction(named: "Next page") { go(1) }
        .accessibilityAction(named: "Previous page") { go(-1) }
    }

    private var segments: some View {
        HStack(spacing: 3) {
            ForEach(pages.indices, id: \.self) { i in
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.18))
                        Capsule().fill(NoopHTMLColor.ink)
                            .frame(width: geo.size.width * (i < index ? 1 : i == index ? progress : 0))
                    }
                }
                .frame(height: 3)
            }
        }
        .padding(.top, 8)
        .accessibilityHidden(true)
    }

    private var tapZones: some View {
        HStack(spacing: 0) {
            Color.clear.contentShape(Rectangle()).onTapGesture { go(-1) }
            Color.clear.contentShape(Rectangle()).onTapGesture { go(1) }
        }
        .padding(.top, 90)
        .onLongPressGesture(minimumDuration: 0.25, perform: {}, onPressingChanged: { paused = $0 })
        .accessibilityHidden(true)
    }

    private func go(_ step: Int) {
        let next = index + step
        guard next >= 0 else { progress = 0; return }
        guard next < pages.count else { return }
        withAnimation(reduceMotion ? NoopMotion.arrive : NoopMotion.swap) { index = next }
    }

    private func run() async {
        progress = 0
        guard page != .finale else { progress = 1; return }
        var elapsed = 0.0
        while elapsed < Self.pageSeconds {
            try? await Task.sleep(nanoseconds: 50_000_000)
            if Task.isCancelled { return }
            if !paused {
                elapsed += 0.05
                progress = min(1, elapsed / Self.pageSeconds)
            }
        }
        go(1)
    }
}

struct NoopYearPageView: View {
    let page: NoopYearPage
    let recap: NoopYearRecap
    let onDone: () -> Void
    @Binding var paused: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false

    private var tint: Color { page.tint(recap) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Spacer(minLength: 112)
            content
            Spacer(minLength: 36)
        }
        .padding(.horizontal, NoopSpace.xl)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .onAppear {
            if reduceMotion { shown = true } else { withAnimation(NoopMotion.drift) { shown = true } }
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var content: some View {
        switch page {
        case .opener: opener
        case .grid: grid
        case .versus: versus
        case .time: time
        case .map: map
        case .longest: longest
        case .efforts: efforts
        case .climb: climb
        case .heaviest: heaviest
        case .exercises: exercises
        case .gains: gains
        case .muscles: muscles
        case .tonnage: tonnage
        case .hardest: NoopYearHardestPage(recap: recap, tint: tint, shown: shown)
        case .zones: zones
        case .body: bodyPage
        case .rhythm: rhythm
        case .gear: gearPage
        case .personality: personality
        case .finale: NoopYearFinale(recap: recap, onDone: onDone)
        }
    }

    private func eyebrow(_ text: String) -> some View {
        Text(text.noopLocalized.noopCaps)
            .font(NoopHTMLFont.sans(NoopType.eyebrow, weight: .semibold))
            .noopCapsTracking(1.6)
            .foregroundStyle(tint)
            .padding(.bottom, 14)
            .modifier(Rise(shown: shown, order: 0))
    }

    private func big(_ value: Double, unit: String, format: @escaping (Double) -> String = { "\(Int($0.rounded()).formatted())" }) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            NoopCountingText(value: shown || reduceMotion ? value : 0, format: format)
                .font(NoopHTMLFont.outfit(NoopType.display, weight: .light))
                .tracking(-2)
                .foregroundStyle(NoopHTMLColor.ink)
                .minimumScaleFactor(0.45)
                .lineLimit(1)
                .animation(reduceMotion ? nil : .smooth(duration: 1.3).delay(0.15), value: shown)
            Text(unit.noopLocalized)
                .font(NoopHTMLFont.outfit(NoopType.title2))
                .foregroundStyle(NoopHTMLColor.copy)
        }
        .modifier(Rise(shown: shown, order: 1))
    }

    private func headline(_ text: String, order: Int = 1) -> some View {
        Text(text.noopLocalized)
            .font(NoopHTMLFont.outfit(NoopType.title1))
            .tracking(-0.8)
            .foregroundStyle(NoopHTMLColor.ink)
            .fixedSize(horizontal: false, vertical: true)
            .modifier(Rise(shown: shown, order: order))
    }

    private func line(_ text: String, order: Int = 2) -> some View {
        Text(text.noopLocalized)
            .font(NoopHTMLFont.sans(NoopType.body))
            .foregroundStyle(NoopHTMLColor.copy)
            .lineSpacing(4)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, 10)
            .modifier(Rise(shown: shown, order: order))
    }

    private func km(_ m: Double) -> String { String(localized: "\(Int((m / 1000).rounded()).formatted()) km") }

    private var opener: some View {
        VStack(alignment: .leading, spacing: 0) {
            eyebrow("Year in sport")
            Text(String(recap.year))
                .font(NoopHTMLFont.outfit(NoopType.display * 1.55, weight: .light))
                .tracking(-5)
                .foregroundStyle(LinearGradient(colors: [NoopHTMLColor.ink, NoopHTMLColor.blueLight],
                                                startPoint: .topLeading, endPoint: .bottomTrailing))
                .minimumScaleFactor(0.5)
                .lineLimit(1)
                .modifier(Rise(shown: shown, order: 1))
            line(Calendar.current.component(.year, from: Date()) > recap.year
                 ? String(localized: "\(recap.sessions.formatted()) sessions, \(recap.days) days you moved. Here is the year, chapter by chapter.")
                 : String(localized: "\(recap.sessions.formatted()) sessions, \(recap.days) days you moved. Here is your year, chapter by chapter."))
        }
    }

    private var grid: some View {
        VStack(alignment: .leading, spacing: 0) {
            eyebrow("Every day")
            headline(String(localized: "\(recap.days) days you showed up."))
            line(recap.streakWeeks >= 2 ? String(localized: "Your longest run: \(recap.streakWeeks) weeks without a week off.") : String(localized: "Each square is a day; the brighter, the longer you trained."))
            NoopYearGrid(year: recap.year, minutes: recap.dayMinutes, tint: tint, shown: shown || reduceMotion)
                .padding(.top, 30)
                .accessibilityHidden(true)
        }
    }

    private var versus: some View {
        let last = recap.lastYear!
        var rows: [(String, Double, Double)] = [("Hours", recap.hours, last.hours), ("Sessions", Double(recap.sessions), Double(last.sessions))]
        if recap.meters >= 1000 || last.meters >= 1000 { rows.append(("Kilometres", recap.meters / 1000, last.meters / 1000)) }
        let hoursChange = last.hours > 0 ? (recap.hours - last.hours) / last.hours : 0
        return VStack(alignment: .leading, spacing: 0) {
            eyebrow(String(localized: "Against \(String(recap.year - 1))"))
            headline(hoursChange >= 0.05 ? String(localized: "You did \(Int((hoursChange * 100).rounded())) % more than last year.")
                     : hoursChange <= -0.05 ? String(localized: "A lighter year than \(String(recap.year - 1)).")
                     : String(localized: "Right where you were last year."))
            VStack(spacing: 18) {
                ForEach(Array(rows.enumerated()), id: \.offset) { i, r in
                    let pct = r.2 > 0 ? (r.1 - r.2) / r.2 : 0
                    HStack(alignment: .firstTextBaseline) {
                        Text(r.0).font(NoopHTMLFont.sans(NoopType.footnote)).foregroundStyle(NoopHTMLColor.copy)
                            .frame(width: 96, alignment: .leading)
                        Text("\(Int(r.2.rounded()).formatted())").font(NoopHTMLFont.outfit(NoopType.title3)).foregroundStyle(NoopHTMLColor.faint).monospacedDigit()
                        Image(systemName: "arrow.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(NoopHTMLColor.faint)
                        Text("\(Int(r.1.rounded()).formatted())").font(NoopHTMLFont.outfit(NoopType.title2)).foregroundStyle(NoopHTMLColor.ink).monospacedDigit()
                        Spacer()
                        Text((pct >= 0 ? "+" : "") + "\(Int((pct * 100).rounded())) %")
                            .font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold))
                            .foregroundStyle(pct >= 0 ? NoopHTMLColor.green : NoopHTMLColor.warm)
                            .padding(.horizontal, 9).frame(minHeight: 24)
                            .background((pct >= 0 ? NoopHTMLColor.green : NoopHTMLColor.warm).opacity(0.14), in: Capsule())
                    }
                    .modifier(Rise(shown: shown, order: 2 + i))
                }
            }
            .padding(.top, 34)
        }
    }

    private var time: some View {
        VStack(alignment: .leading, spacing: 0) {
            eyebrow("Time")
            big(recap.hours, unit: String(localized: "hours"))
            line(String(localized: "of training across \(recap.sessions.formatted()) sessions")
                 + (recap.kcal >= 1000 ? String(localized: ", burning \(Int(recap.kcal.rounded()).formatted()) kcal.") : "."))
            if let best = recap.bestMonth {
                monthBars(best: best)
                    .padding(.top, 34)
                Text("\(Calendar.current.monthSymbols[best]) was your biggest month.")
                    .font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold))
                    .foregroundStyle(NoopHTMLColor.ink)
                    .padding(.top, 14)
                    .modifier(Rise(shown: shown, order: 4))
            }
        }
    }

    private func monthBars(best: Int) -> some View {
        let peak = max(1, recap.months.max() ?? 1)
        let names = Calendar.current.veryShortMonthSymbols
        return HStack(alignment: .bottom, spacing: 7) {
            ForEach(0..<12, id: \.self) { m in
                VStack(spacing: 8) {
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(m == best ? tint : Color.white.opacity(0.16))
                        .frame(height: shown ? max(4, 150 * recap.months[m] / peak) : 4)
                        .animation(reduceMotion ? nil : NoopMotion.driftLong.delay(0.35 + Double(m) * 0.04), value: shown)
                    Text(names[m])
                        .font(NoopHTMLFont.sans(NoopType.eyebrow, weight: m == best ? .semibold : .regular))
                        .foregroundStyle(m == best ? NoopHTMLColor.ink : NoopHTMLColor.faint)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .frame(height: 175, alignment: .bottom)
        .accessibilityHidden(true)
    }

    private var map: some View {
        VStack(alignment: .leading, spacing: 0) {
            eyebrow("Ground covered")
            big(recap.meters / 1000, unit: "km")
            if let region = NoopHeatmapStore.homeRegion(recap.routes) {
                Map(initialPosition: .region(region), interactionModes: []) { NoopHeatLayer(routes: recap.routes) }
                    .mapStyle(.standard(elevation: .flat, emphasis: .muted, pointsOfInterest: .excludingAll, showsTraffic: false))
                    .environment(\.colorScheme, .dark)
                    .frame(height: 250)
                    .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).strokeBorder(NoopHTMLColor.border, lineWidth: 0.5))
                    .allowsHitTesting(false)
                    .padding(.top, 22)
                    .modifier(Rise(shown: shown, order: 2))
                    .accessibilityHidden(true)
            }
            HStack(spacing: 0) {
                ForEach(Array(recap.distanceSports.prefix(3).enumerated()), id: \.offset) { i, s in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            NoopSportIcon(sport: s.name, size: 13, color: tint)
                            Text(s.name.noopLocalized).font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy).lineLimit(1)
                        }
                        Text(km(s.meters)).font(NoopHTMLFont.outfit(NoopType.title3)).foregroundStyle(NoopHTMLColor.ink).monospacedDigit()
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .modifier(Rise(shown: shown, order: 3 + i))
                }
            }
            .padding(.top, 20)
            line((recap.routes.isEmpty ? "" : String(localized: "\(recap.routes.count) routes. "))
                 + String(localized: "That's \(max(1, Int((recap.meters / 42_195).rounded()))) marathons' worth of ground."), order: 6)
        }
    }

    private var longest: some View {
        let r = recap.longestRoute!
        return VStack(alignment: .leading, spacing: 0) {
            eyebrow("Longest route")
            headline(km(r.meters) + ", " + r.date.formatted(.dateTime.day().month(.wide)) + ".")
            line(r.title)
            NoopRouteArt(lines: [r.line], tint: tint, drawn: shown || reduceMotion, width: 4)
                .frame(height: 320)
                .padding(.top, 26)
                .animation(reduceMotion ? nil : .easeInOut(duration: 2.2).delay(0.35), value: shown)
                .accessibilityHidden(true)
        }
    }

    private var efforts: some View {
        VStack(alignment: .leading, spacing: 0) {
            eyebrow("Best efforts")
            headline(recap.efforts.count == 1 ? String(localized: "A new best this year.") : String(localized: "\(recap.efforts.count) new bests this year."))
            VStack(spacing: 14) {
                ForEach(Array(recap.efforts.prefix(5).enumerated()), id: \.offset) { i, e in
                    HStack(spacing: 14) {
                        NoopEffortMedal(rank: 1)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(e.entry.family == .run ? String(localized: "Run · \(e.entry.distance.name)") : String(localized: "Ride · \(e.entry.distance.name)"))
                                .font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink)
                            Text(e.fasterBy.map { String(localized: "\(NoopEffortText.clock($0)) faster than before") } ?? e.entry.date.formatted(.dateTime.day().month(.wide)))
                                .font(NoopHTMLFont.sans(NoopType.caption))
                                .foregroundStyle(e.fasterBy == nil ? NoopHTMLColor.faint : NoopHTMLColor.green)
                        }
                        Spacer()
                        Text(NoopEffortText.clock(e.entry.seconds))
                            .font(NoopHTMLFont.outfit(NoopType.title3)).foregroundStyle(NoopHTMLColor.ink).monospacedDigit()
                    }
                    .modifier(Rise(shown: shown, order: 2 + i))
                }
            }
            .padding(.top, 30)
        }
    }

    private var climb: some View {
        let everest = recap.climbM / 8_848.86
        return VStack(alignment: .leading, spacing: 0) {
            eyebrow("Climb")
            big(recap.climbM, unit: "m")
            line(everest >= 1 ? String(localized: "climbed. Everest \(String(format: "%.1f", locale: AppLanguage.activeLocale, everest)) times over.")
                              : String(localized: "climbed. \(Int((everest * 100).rounded())) % of the way up Everest."))
            NoopYearMountain(fill: shown ? min(1, everest) : 0, tint: tint)
                .frame(height: 150)
                .padding(.top, 30)
                .animation(reduceMotion ? nil : .smooth(duration: 1.4).delay(0.35), value: shown)
                .accessibilityHidden(true)
            if let b = recap.biggestClimb, b.m >= 30 {
                line(String(localized: "Biggest in one go: \(Int(b.m.rounded())) m, \(b.title.noopLocalized), \(b.date.formatted(.dateTime.day().month(.abbreviated)))."), order: 4)
            }
        }
    }

    private var heaviest: some View {
        let h = recap.heaviest!
        return VStack(alignment: .leading, spacing: 0) {
            eyebrow("Heaviest lift")
            big(h.kg, unit: "kg", format: { $0 >= 100 || $0.truncatingRemainder(dividingBy: 1) < 0.05 ? "\(Int($0.rounded()))" : String(format: "%.1f", locale: AppLanguage.activeLocale, $0) })
            line("\(h.exercise)" + (h.reps.map { " × \($0)" } ?? "") + ", " + h.date.formatted(.dateTime.day().month(.wide)) + ".")
            NoopYearBarbell(kg: h.kg, loaded: shown || reduceMotion)
                .frame(height: 150)
                .padding(.top, 34)
                .accessibilityHidden(true)
        }
    }

    private var exercises: some View {
        let top = recap.topExercises
        let lead = max(1, top.first?.kg ?? 1)
        return VStack(alignment: .leading, spacing: 0) {
            eyebrow("Your exercises")
            headline(String(localized: "\(top[0].name) was your lift."))
            line(String(localized: "\(NoopYearText.tonnes(top[0].kg)) moved across \(top[0].sets) sets."))
            VStack(spacing: 14) {
                ForEach(Array(top.enumerated()), id: \.offset) { i, e in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 6) {
                            if i == 0 {
                                Image(systemName: "crown.fill").font(.system(size: 12, weight: .semibold)).foregroundStyle(tint)
                            }
                            Text(e.name.noopLocalized).font(NoopHTMLFont.sans(NoopType.footnote, weight: i == 0 ? .semibold : .medium))
                                .foregroundStyle(NoopHTMLColor.ink).lineLimit(1)
                            Spacer()
                            Text(NoopYearText.tonnes(e.kg))
                                .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy).monospacedDigit()
                        }
                        GeometryReader { geo in
                            Capsule().fill(i == 0 ? tint : Color.white.opacity(0.22))
                                .frame(width: shown ? max(6, geo.size.width * e.kg / lead) : 6)
                                .animation(reduceMotion ? nil : NoopMotion.driftLonger.delay(0.35 + Double(i) * 0.07), value: shown)
                        }
                        .frame(height: 6)
                    }
                    .modifier(Rise(shown: shown, order: 3 + i))
                }
            }
            .padding(.top, 30)
        }
    }

    private var gains: some View {
        VStack(alignment: .leading, spacing: 0) {
            eyebrow("Stronger")
            headline(recap.liftGains.count == 1 ? String(localized: "One lift went up.") : String(localized: "\(recap.liftGains.count) lifts went up."))
            VStack(spacing: 16) {
                ForEach(Array(recap.liftGains.prefix(5).enumerated()), id: \.offset) { i, g in
                    HStack(alignment: .center, spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(g.exercise.noopLocalized).font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink).lineLimit(1)
                            Text("from \(NoopYearText.kg(g.fromKg)) · \(g.date.formatted(.dateTime.day().month(.abbreviated)))")
                                .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.faint)
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 2) {
                            Text(NoopYearText.kg(g.toKg)).font(NoopHTMLFont.outfit(NoopType.title3)).foregroundStyle(NoopHTMLColor.ink).monospacedDigit()
                            Text("+" + NoopYearText.kg(g.toKg - g.fromKg))
                                .font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold)).foregroundStyle(tint).monospacedDigit()
                        }
                    }
                    .modifier(Rise(shown: shown, order: 2 + i))
                }
            }
            .padding(.top, 30)
        }
    }

    private var muscles: some View {
        let sets = recap.muscleSets
        let top = max(1, sets.values.max() ?? 1)
        let leader = sets.max { $0.value < $1.value }?.key
        return VStack(alignment: .leading, spacing: 0) {
            eyebrow("Muscles")
            headline(leader.map { String(localized: "\($0.title) did the most work.") } ?? String(localized: "Every muscle worked."))
            line(String(localized: "\(Int(sets.values.reduce(0, +).rounded()).formatted()) working sets across \(sets.filter { $0.value >= 1 }.count) muscle groups."))
            NoopFitnessBodyMap(color: { g in
                let v = (sets[g] ?? 0) / top
                return v <= 0 ? Color.white.opacity(0.08) : tint.opacity(shown || reduceMotion ? 0.18 + 0.82 * v : 0.08)
            })
            .frame(height: 290)
            .frame(maxWidth: .infinity)
            .padding(.top, 24)
            .animation(reduceMotion ? nil : .smooth(duration: 1.2).delay(0.35), value: shown)
            .accessibilityHidden(true)
        }
    }

    private var tonnage: some View {
        let t = recap.liftedKg / 1000
        let comparison = t >= 150 ? "the weight of a blue whale"
            : t >= 40 ? String(localized: "more than \(Int((t / 6).rounded())) elephants")
            : t >= 10 ? String(localized: "about \(Int((t / 1.5).rounded())) cars")
            : String(localized: "about \(Int((recap.liftedKg / 80).rounded())) people")
        return VStack(alignment: .leading, spacing: 0) {
            eyebrow("Tonnage")
            big(recap.liftedKg, unit: "kg")
            line(String(localized: "lifted across \(recap.sets.formatted()) working sets. That's \(comparison)."))
        }
    }

    private var zones: some View {
        let total = max(1, recap.zoneMinutes.reduce(0, +))
        let colors = NoopSessionHeart.zoneColors
        let offset = recap.zoneMinutes.count >= colors.count ? 0 : 1
        let hard = recap.zoneMinutes.suffix(2).reduce(0, +)
        return VStack(alignment: .leading, spacing: 0) {
            eyebrow("Heart-rate zones")
            headline(String(localized: "\(NoopYearText.hours(hard * 60)) in your top zones."))
            line(String(localized: "Of \(NoopYearText.hours(total * 60)) with your heart rate up, here is where it sat."))
            HStack(spacing: 24) {
                ZStack {
                    ForEach(recap.zoneMinutes.indices, id: \.self) { i in
                        let from = recap.zoneMinutes.prefix(i).reduce(0, +) / total
                        let to = from + recap.zoneMinutes[i] / total
                        Circle()
                            .trim(from: from, to: shown || reduceMotion ? to : from)
                            .stroke(colors[min(colors.count - 1, i + offset)], style: StrokeStyle(lineWidth: 18, lineCap: .butt))
                            .rotationEffect(.degrees(-90))
                            .animation(reduceMotion ? nil : NoopMotion.drift.delay(0.3 + Double(i) * 0.18), value: shown)
                    }
                }
                .frame(width: 150, height: 150)
                VStack(alignment: .leading, spacing: 9) {
                    ForEach(recap.zoneMinutes.indices.reversed(), id: \.self) { i in
                        HStack(spacing: 8) {
                            Circle().fill(colors[min(colors.count - 1, i + offset)]).frame(width: 8, height: 8)
                            Text(i < recap.zoneNames.count ? recap.zoneNames[i] : String(localized: "Zone \(i + 1)"))
                                .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy).lineLimit(1)
                            Spacer(minLength: 4)
                            Text("\(Int((recap.zoneMinutes[i] / total * 100).rounded())) %")
                                .font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink).monospacedDigit()
                        }
                    }
                }
            }
            .padding(.top, 30)
            .modifier(Rise(shown: shown, order: 3))
            .accessibilityHidden(true)
        }
    }

    private var bodyPage: some View {
        VStack(alignment: .leading, spacing: 0) {
            eyebrow("Your body")
            if let r = recap.restingHr {
                let fell = r.from - r.to
                headline(fell >= 1 ? String(localized: "Your resting heart rate fell \(Int(fell.rounded())) bpm.")
                         : fell <= -1 ? String(localized: "Your resting heart rate rose \(Int((-fell).rounded())) bpm.") : String(localized: "Your resting heart rate held steady."))
            } else if let h = recap.hrv {
                headline(h.to > h.from ? "Your HRV rose this year." : "Your HRV through the year.")
            }
            VStack(spacing: 22) {
                if let r = recap.restingHr { change("Resting heart rate", r, unit: "bpm", lowerIsBetter: true, order: 2) }
                if let h = recap.hrv { change("Heart rate variability", h, unit: "ms", lowerIsBetter: false, order: 3) }
            }
            .padding(.top, 30)
            line("Your first month of the year against your latest, measured every night by the strap.", order: 4)
        }
    }

    private func change(_ title: String, _ c: NoopYearRecap.Change, unit: String, lowerIsBetter: Bool, order: Int) -> some View {
        let better = lowerIsBetter ? c.to < c.from : c.to > c.from
        return VStack(alignment: .leading, spacing: 8) {
            Text(title.noopLocalized).font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("\(Int(c.from.rounded()))").font(NoopHTMLFont.outfit(NoopType.title2)).foregroundStyle(NoopHTMLColor.faint).monospacedDigit()
                Image(systemName: "arrow.right").font(.system(size: 14, weight: .semibold)).foregroundStyle(NoopHTMLColor.faint)
                Text("\(Int(c.to.rounded()))").font(NoopHTMLFont.outfit(NoopType.title1)).foregroundStyle(NoopHTMLColor.ink).monospacedDigit()
                Text(unit.noopLocalized).font(NoopHTMLFont.sans(NoopType.footnote)).foregroundStyle(NoopHTMLColor.copy)
                Spacer()
                NoopYearSpark(values: c.months, tint: better ? NoopHTMLColor.green : NoopHTMLColor.warm, drawn: shown || reduceMotion)
                    .frame(width: 110, height: 38)
                    .animation(reduceMotion ? nil : .easeInOut(duration: 1.1).delay(0.4), value: shown)
            }
        }
        .modifier(Rise(shown: shown, order: order))
    }

    private var rhythm: some View {
        VStack(alignment: .leading, spacing: 0) {
            eyebrow("Your rhythm")
            headline((recap.timeOfDay ?? "Always moving") + ".")
            if let day = recap.favouriteWeekday {
                line(String(localized: "\(Calendar.current.weekdaySymbols[day - 1])s were your day to train."))
            }
            NoopYearClock(hours: recap.hours24, tint: tint, shown: shown || reduceMotion)
                .frame(width: 250, height: 250)
                .frame(maxWidth: .infinity)
                .padding(.top, 26)
                .accessibilityHidden(true)
        }
    }

    private var gearPage: some View {
        let g = recap.gear!
        return VStack(alignment: .leading, spacing: 0) {
            eyebrow("Gear")
            Image(systemName: g.kind.symbol)
                .font(.system(size: 50, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 104, height: 104)
                .background(tint.opacity(0.14), in: Circle())
                .padding(.bottom, 22)
                .modifier(Rise(shown: shown, order: 1))
            headline(String(localized: "\(g.name.noopLocalized) carried you \(km(g.meters))."), order: 2)
            line(g.kind == .shoes ? "Your most worn pair of the year." : "Your bike of the year.", order: 3)
        }
    }

    private var personality: some View {
        let p = recap.personality
        return VStack(alignment: .leading, spacing: 0) {
            eyebrow("Your training personality")
            Image(systemName: p.symbol)
                .font(.system(size: 64, weight: .semibold))
                .foregroundStyle(LinearGradient(colors: [p.tint, NoopHTMLColor.ink], startPoint: .bottomLeading, endPoint: .topTrailing))
                .frame(width: 140, height: 140)
                .background(p.tint.opacity(0.16), in: Circle())
                .overlay(Circle().strokeBorder(p.tint.opacity(0.4), lineWidth: 1))
                .scaleEffect(shown || reduceMotion ? 1 : 0.86)
                .opacity(shown || reduceMotion ? 1 : 0)
                .animation(reduceMotion ? nil : .bouncy(duration: 0.6, extraBounce: 0.1).delay(0.2), value: shown)
                .padding(.bottom, 26)
            Text(p.title.noopLocalized)
                .font(NoopHTMLFont.outfit(NoopType.display * 0.62))
                .tracking(-1.2)
                .foregroundStyle(NoopHTMLColor.ink)
                .modifier(Rise(shown: shown, order: 2))
            line(p.line, order: 3)
        }
    }
}

private struct Rise: ViewModifier {
    let shown: Bool
    let order: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .offset(y: shown || reduceMotion ? 0 : 14)
            .animation(reduceMotion ? NoopMotion.fade : .smooth(duration: 0.55).delay(0.05 + Double(order) * 0.08), value: shown)
    }
}

struct NoopCountingText: View, Animatable {
    var value: Double
    let format: (Double) -> String
    var animatableData: Double {
        get { value }
        set { value = newValue }
    }
    var body: some View { Text(format(value)).monospacedDigit() }
}

struct NoopYearGrid: View {
    let year: Int
    let minutes: [Date: Double]
    let tint: Color
    let shown: Bool

    private static let levels: [Double] = [0, 0.32, 0.52, 0.78, 1]

    var body: some View {
        let cal = Calendar.current
        let start = cal.date(from: DateComponents(year: year, month: 1, day: 1)) ?? Date()
        let values = minutes.values.sorted()
        let lead = (cal.component(.weekday, from: start) + 5) % 7
        VStack(alignment: .leading, spacing: 14) {
            ForEach([0, 26], id: \.self) { first in
                let count = first == 0 ? 26 : 27
                GeometryReader { geo in
                    let gap: CGFloat = 2.5
                    let size = (geo.size.width - gap * CGFloat(count - 1)) / CGFloat(count)
                    HStack(alignment: .top, spacing: gap) {
                        ForEach(0..<count, id: \.self) { c in
                            let week = first + c
                            VStack(spacing: gap) {
                                ForEach(0..<7, id: \.self) { r in
                                    cell(cal: cal, start: start, offset: week * 7 + r - lead, values: values, size: size)
                                }
                            }
                            .opacity(shown ? 1 : 0)
                            .animation(NoopMotion.fadeMid.delay(0.4 + Double(week) * 0.018), value: shown)
                        }
                    }
                }
                .aspectRatio(CGFloat(count) / 7, contentMode: .fit)
            }
            HStack(spacing: 5) {
                Text("Less").font(NoopHTMLFont.sans(NoopType.eyebrow)).foregroundStyle(NoopHTMLColor.faint)
                ForEach(0..<5, id: \.self) { l in
                    RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                        .fill(l == 0 ? Color.white.opacity(0.06) : tint.opacity(Self.levels[l]))
                        .frame(width: 10, height: 10)
                }
                Text("More").font(NoopHTMLFont.sans(NoopType.eyebrow)).foregroundStyle(NoopHTMLColor.faint)
            }
        }
    }

    private func cell(cal: Calendar, start: Date, offset: Int, values: [Double], size: CGFloat) -> some View {
        let day = cal.date(byAdding: .day, value: offset, to: start) ?? start
        let inYear = cal.component(.year, from: day) == year && day <= Date()
        let m = minutes[cal.startOfDay(for: day)] ?? 0
        var level = -1
        if inYear {
            if m <= 0 || values.isEmpty { level = 0 } else {
                let rank = Double(values.firstIndex { $0 >= m } ?? values.count - 1) / Double(max(1, values.count - 1))
                level = rank < 0.25 ? 1 : rank < 0.5 ? 2 : rank < 0.8 ? 3 : 4
            }
        }
        return RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
            .fill(level < 0 ? Color.clear : level == 0 ? Color.white.opacity(0.06) : tint.opacity(Self.levels[level]))
            .frame(width: size, height: size)
    }
}

struct NoopRouteArt: View {
    let lines: [[CLLocationCoordinate2D]]
    let tint: Color
    let drawn: Bool
    var width: CGFloat = 2

    var body: some View {
        GeometryReader { geo in
            let path = Self.path(lines, in: geo.size)
            ZStack {
                path.trim(from: 0, to: drawn ? 1 : 0)
                    .stroke(tint.opacity(0.25), style: StrokeStyle(lineWidth: width * 4, lineCap: .round, lineJoin: .round))
                    .blur(radius: 6)
                path.trim(from: 0, to: drawn ? 1 : 0)
                    .stroke(LinearGradient(colors: [NoopHTMLColor.ink, tint], startPoint: .topLeading, endPoint: .bottomTrailing),
                            style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
            }
        }
    }

    static func path(_ lines: [[CLLocationCoordinate2D]], in size: CGSize) -> Path {
        let all = lines.flatMap { $0 }
        guard !all.isEmpty else { return Path() }
        let k = cos((all.map(\.latitude).reduce(0, +) / Double(all.count)) * .pi / 180)
        let xs = all.map { $0.longitude * k }, ys = all.map(\.latitude)
        let minX = xs.min() ?? 0, maxX = xs.max() ?? 1, minY = ys.min() ?? 0, maxY = ys.max() ?? 1
        let scale = min(size.width / max(1e-9, maxX - minX), size.height / max(1e-9, maxY - minY)) * 0.92
        let ox = (size.width - (maxX - minX) * scale) / 2, oy = (size.height - (maxY - minY) * scale) / 2
        func point(_ c: CLLocationCoordinate2D) -> CGPoint {
            CGPoint(x: ox + (c.longitude * k - minX) * scale, y: oy + (maxY - c.latitude) * scale)
        }
        return Path { p in
            for line in lines {
                guard let first = line.first else { continue }
                p.move(to: point(first))
                for c in line.dropFirst() { p.addLine(to: point(c)) }
            }
        }
    }
}

struct NoopYearBarbell: View {
    let kg: Double
    let loaded: Bool

    private struct Plate { let kg: Double; let color: Color; let h: CGFloat; let w: CGFloat }

    private static let plates: [Plate] = [
        Plate(kg: 25, color: NoopHTMLColor.red, h: 1.0, w: 15), Plate(kg: 20, color: NoopHTMLColor.blue, h: 1.0, w: 13),
        Plate(kg: 15, color: NoopHTMLColor.warm, h: 0.9, w: 12), Plate(kg: 10, color: NoopHTMLColor.green, h: 0.78, w: 10),
        Plate(kg: 5, color: NoopHTMLColor.ink, h: 0.6, w: 8), Plate(kg: 2.5, color: NoopHTMLColor.red, h: 0.46, w: 6),
        Plate(kg: 1.25, color: NoopHTMLColor.inkSoft, h: 0.38, w: 5)]

    private var side: [Plate] {
        var left = max(0, (kg - 20) / 2)
        var out: [Plate] = []
        for p in Self.plates {
            while left + 0.001 >= p.kg, out.count < 7 { out.append(p); left -= p.kg }
        }
        return out
    }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Capsule().fill(Color.white.opacity(0.5)).frame(height: 7)
                HStack(spacing: 0) {
                    Rectangle().fill(Color.white.opacity(0.7)).frame(width: 10, height: 26)
                    plates(height: geo.size.height, mirrored: false)
                    Spacer()
                    plates(height: geo.size.height, mirrored: true)
                    Rectangle().fill(Color.white.opacity(0.7)).frame(width: 10, height: 26)
                }
                .padding(.horizontal, 18)
            }
        }
    }

    private func plates(height: CGFloat, mirrored: Bool) -> some View {
        let list = side
        let ordered = mirrored ? list : list.reversed()
        return HStack(spacing: 2) {
            ForEach(ordered.indices, id: \.self) { i in
                let p = ordered[i]
                let order = mirrored ? i : ordered.count - 1 - i
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .fill(p.color)
                    .frame(width: p.w, height: height * p.h)
                    .offset(x: loaded ? 0 : (mirrored ? 90 : -90))
                    .opacity(loaded ? 1 : 0)
                    .animation(.smooth(duration: 0.45).delay(0.45 + Double(order) * 0.1), value: loaded)
            }
        }
    }
}

struct NoopYearMountain: View, Animatable {
    var fill: Double
    let tint: Color
    var animatableData: Double {
        get { fill }
        set { fill = newValue }
    }

    var body: some View {
        GeometryReader { geo in
            let shape = MountainShape()
            ZStack(alignment: .bottom) {
                shape.fill(Color.white.opacity(0.07))
                Rectangle()
                    .fill(LinearGradient(colors: [tint, tint.opacity(0.55)], startPoint: .top, endPoint: .bottom))
                    .frame(height: geo.size.height * fill)
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .mask(shape)
                shape.stroke(Color.white.opacity(0.22), lineWidth: 1)
            }
        }
    }

    private struct MountainShape: Shape {
        func path(in r: CGRect) -> Path {
            var p = Path()
            p.move(to: CGPoint(x: r.minX, y: r.maxY))
            p.addLine(to: CGPoint(x: r.width * 0.22, y: r.height * 0.52))
            p.addLine(to: CGPoint(x: r.width * 0.33, y: r.height * 0.64))
            p.addLine(to: CGPoint(x: r.width * 0.52, y: r.minY))
            p.addLine(to: CGPoint(x: r.width * 0.64, y: r.height * 0.3))
            p.addLine(to: CGPoint(x: r.width * 0.74, y: r.height * 0.22))
            p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
            p.closeSubpath()
            return p
        }
    }
}

struct NoopYearClock: View {
    let hours: [Int]
    let tint: Color
    let shown: Bool

    var body: some View {
        GeometryReader { geo in
            let r = min(geo.size.width, geo.size.height) / 2
            let inner = r * 0.5
            let reach = r - inner - 26
            let peak = Double(max(1, hours.max() ?? 1))
            let best = hours.indices.max { hours[$0] < hours[$1] }
            ZStack {
                Circle().stroke(Color.white.opacity(0.1), lineWidth: 1).frame(width: inner * 2, height: inner * 2)
                ForEach(0..<24, id: \.self) { h in

                    let share = hours[h] == 0 ? 0 : max(0.14, (Double(hours[h]) / peak).squareRoot())
                    let length = shown ? reach * share : 0
                    Capsule()
                        .fill(h == best ? tint : Color.white.opacity(hours[h] == 0 ? 0 : 0.32))
                        .frame(width: 7, height: max(3, length))
                        .offset(y: -(inner + 4 + max(3, length) / 2))
                        .rotationEffect(.degrees(Double(h) / 24 * 360))
                        .animation(NoopMotion.driftLong.delay(0.3 + Double(h) * 0.025), value: shown)
                    Circle()
                        .fill(Color.white.opacity(0.18))
                        .frame(width: 3, height: 3)
                        .offset(y: -inner)
                        .rotationEffect(.degrees(Double(h) / 24 * 360))
                }
                ForEach([0, 6, 12, 18], id: \.self) { h in
                    let angle = Double(h) / 24 * 2 * .pi
                    Text(String(format: "%02d", h))
                        .font(NoopHTMLFont.sans(NoopType.eyebrow, weight: .semibold))
                        .foregroundStyle(NoopHTMLColor.faint)
                        .offset(x: sin(angle) * (r - 9), y: -cos(angle) * (r - 9))
                }
                if let best {
                    VStack(spacing: 0) {
                        Text(String(format: "%02d:00", best))
                            .font(NoopHTMLFont.outfit(NoopType.title3))
                            .foregroundStyle(NoopHTMLColor.ink)
                            .monospacedDigit()
                        Text("busiest")
                            .font(NoopHTMLFont.sans(NoopType.eyebrow))
                            .foregroundStyle(NoopHTMLColor.copy)
                    }
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
    }
}

struct NoopYearSpark: View {
    let values: [Double?]
    let tint: Color
    let drawn: Bool

    var body: some View {
        GeometryReader { geo in
            let points = values.enumerated().compactMap { i, v in v.map { (i, $0) } }
            let lo = points.map(\.1).min() ?? 0, hi = points.map(\.1).max() ?? 1
            let pts = points.map { i, v in
                CGPoint(x: geo.size.width * CGFloat(i) / 11,
                        y: 3 + (geo.size.height - 6) * (1 - CGFloat(hi > lo ? (v - lo) / (hi - lo) : 0.5)))
            }
            if pts.count >= 3 {
                Path { p in
                    p.move(to: pts[0])
                    for i in 1..<pts.count {
                        let a = pts[i - 1], b = pts[i]
                        let mid = CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
                        p.addQuadCurve(to: mid, control: a)
                        if i == pts.count - 1 { p.addQuadCurve(to: b, control: mid) }
                    }
                }
                .trim(from: 0, to: drawn ? 1 : 0)
                .stroke(tint, style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
                Circle().fill(tint).frame(width: 6, height: 6).position(pts[pts.count - 1]).opacity(drawn ? 1 : 0)
            }
        }
    }
}

struct NoopYearHardestPage: View {
    let recap: NoopYearRecap
    let tint: Color
    let shown: Bool
    @Environment(Repository.self) private var repo
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var samples: [Double] = []
    @State private var traced = false

    var body: some View {
        let h = recap.hardest!
        VStack(alignment: .leading, spacing: 0) {
            Text("HARDEST SESSION")
                .font(NoopHTMLFont.sans(NoopType.eyebrow, weight: .semibold)).noopCapsTracking(1.6).foregroundStyle(tint)
                .padding(.bottom, 14)
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                NoopCountingText(value: shown || reduceMotion ? h.strain : 0, format: { String(format: "%.1f", locale: AppLanguage.activeLocale, $0) })
                    .font(NoopHTMLFont.outfit(NoopType.display, weight: .light)).tracking(-2)
                    .foregroundStyle(NoopHTMLColor.ink)
                    .animation(reduceMotion ? nil : .smooth(duration: 1.3).delay(0.15), value: shown)
                Text("strain").font(NoopHTMLFont.outfit(NoopType.title2)).foregroundStyle(NoopHTMLColor.copy)
            }
            Text("\(h.title), \(h.date.formatted(.dateTime.weekday(.wide).day().month(.wide)))"
                 + (h.avgHr.map { String(localized: ", averaging \($0) bpm.") } ?? "."))
                .font(NoopHTMLFont.sans(NoopType.body)).foregroundStyle(NoopHTMLColor.copy)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 10)
            if samples.count >= 10 {
                curve
                    .frame(height: 170)
                    .padding(.top, 30)
                    .transition(.opacity)
            }
        }
        .task {
            let raw = await repo.hrSamples(from: h.startTs, to: h.endTs, limit: 6000)
            let step = max(1, raw.count / 120)
            let thinned = stride(from: 0, to: raw.count, by: step).map { i -> Double in
                let window = raw[i..<min(raw.count, i + step)]
                return Double(window.map(\.bpm).reduce(0, +)) / Double(window.count)
            }
            samples = thinned
            if reduceMotion { traced = true } else { withAnimation(.easeInOut(duration: 1.8).delay(0.2)) { traced = true } }
        }
    }

    private var curve: some View {
        GeometryReader { geo in
            let lo = (samples.min() ?? 60) - 5, hi = (samples.max() ?? 180) + 5
            let pts = samples.enumerated().map { i, v in
                CGPoint(x: geo.size.width * CGFloat(i) / CGFloat(max(1, samples.count - 1)),
                        y: geo.size.height * (1 - CGFloat((v - lo) / max(1, hi - lo))))
            }
            ZStack {
                Path { p in
                    guard let f = pts.first, let l = pts.last else { return }
                    p.move(to: CGPoint(x: f.x, y: geo.size.height))
                    for pt in pts { p.addLine(to: pt) }
                    p.addLine(to: CGPoint(x: l.x, y: geo.size.height))
                }
                .fill(LinearGradient(colors: [tint.opacity(0.28), .clear], startPoint: .top, endPoint: .bottom))
                .opacity(traced ? 1 : 0)
                Path { p in
                    guard let f = pts.first else { return }
                    p.move(to: f)
                    for pt in pts.dropFirst() { p.addLine(to: pt) }
                }
                .trim(from: 0, to: traced ? 1 : 0)
                .stroke(tint, style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
            }
        }
    }
}

struct NoopYearFinale: View {
    let recap: NoopYearRecap
    let onDone: () -> Void
    @State private var selection = 0
    @State private var images: [Int: Image] = [:]

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("SHARE YOUR YEAR")
                .font(NoopHTMLFont.sans(NoopType.eyebrow, weight: .semibold)).noopCapsTracking(1.6).foregroundStyle(NoopHTMLColor.blueLight)
            TabView(selection: $selection) {
                ForEach(0..<3, id: \.self) { i in
                    NoopYearPoster(recap: recap, style: i)
                        .aspectRatio(9 / 16, contentMode: .fit)
                        .tag(i)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .frame(height: 480)
            HStack(spacing: 7) {
                ForEach(0..<3, id: \.self) { i in
                    Capsule().fill(i == selection ? NoopHTMLColor.ink : Color.white.opacity(0.25))
                        .frame(width: i == selection ? 18 : 7, height: 7)
                }
            }
            .frame(maxWidth: .infinity)
            .animation(NoopMotion.swap, value: selection)
            .accessibilityHidden(true)
            HStack(spacing: 10) {
                if let image = images[selection] {
                    ShareLink(item: image, preview: SharePreview("My \(String(recap.year)) in sport", image: image)) {
                        Label("Share", systemImage: "square.and.arrow.up")
                            .font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold))
                            .foregroundStyle(NoopHTMLColor.blueInk)
                            .frame(maxWidth: .infinity, minHeight: 52)
                            .background(NoopHTMLColor.blueLight, in: Capsule())
                    }
                    .buttonStyle(NoopHTMLPressStyle())
                }
                NoopActionButton(title: "Done", variant: .secondary, action: onDone)
            }
        }
        .task {
            for i in 0..<3 {
                let renderer = ImageRenderer(content: NoopYearPoster(recap: recap, style: i).frame(width: 360, height: 640))
                renderer.scale = 3
                if let ui = renderer.uiImage { images[i] = Image(uiImage: ui) }
            }
        }
    }
}

struct NoopYearPoster: View {
    let recap: NoopYearRecap
    let style: Int

    var body: some View {
        ZStack(alignment: .topLeading) {
            NoopHTMLColor.canvas
            RadialGradient(colors: [accent.opacity(0.35), .clear], center: .top, startRadius: 10, endRadius: 520)
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 6) {
                    Image(systemName: "waveform.path.ecg").font(.system(size: 12, weight: .semibold))
                    Text("Rhino · \(String(recap.year))").font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold))
                }
                .foregroundStyle(NoopHTMLColor.copy)
                Spacer(minLength: 16)
                switch style {
                case 1: mapPoster
                case 2: personalityPoster
                default: statsPoster
                }
                Spacer(minLength: 16)
                Text("MY YEAR IN SPORT")
                    .font(NoopHTMLFont.sans(NoopType.eyebrow, weight: .semibold)).noopCapsTracking(1.6).foregroundStyle(accent)
            }
            .padding(24)
        }
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).strokeBorder(NoopHTMLColor.border, lineWidth: 0.5))
    }

    private var accent: Color {
        switch style {
        case 1: NoopHTMLColor.warm
        case 2: recap.personality.tint
        default: NoopHTMLColor.blueLight
        }
    }

    private var statsPoster: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(String(recap.year))
                .font(NoopHTMLFont.outfit(NoopType.display, weight: .light)).tracking(-2).foregroundStyle(NoopHTMLColor.ink)
            LazyVGrid(columns: [GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading)],
                      alignment: .leading, spacing: 14) {
                stat("Hours", "\(Int(recap.hours.rounded()).formatted())")
                stat("Sessions", recap.sessions.formatted())
                if recap.meters >= 1000 { stat("Kilometres", "\(Int((recap.meters / 1000).rounded()).formatted())") }
                if recap.liftedKg >= 1000 { stat("Tonnes lifted", "\(Int((recap.liftedKg / 1000).rounded()).formatted())") }
                if recap.climbM >= 50 { stat("Metres climbed", "\(Int(recap.climbM.rounded()).formatted())") }
                if recap.streakWeeks >= 2 { stat("Longest streak", String(localized: "\(recap.streakWeeks) wk")) }
                if let top = recap.sports.first { stat("Top sport", top.name) }
                if let h = recap.heaviest, h.kg >= 10 { stat("Heaviest lift", NoopYearText.kg(h.kg)) }
            }
        }
    }

    private var mapPoster: some View {
        VStack(alignment: .leading, spacing: 14) {
            if recap.routes.isEmpty {
                NoopYearGrid(year: recap.year, minutes: recap.dayMinutes, tint: accent, shown: true)
            } else {
                NoopRouteArt(lines: recap.routes.map(\.line), tint: accent, drawn: true, width: 1.4)
                    .frame(height: 280)
            }
            Text(recap.routes.isEmpty ? String(localized: "\(recap.days) days moved")
                 : String(localized: "\(Int((recap.meters / 1000).rounded()).formatted()) km · \(recap.routes.count) routes"))
                .font(NoopHTMLFont.outfit(NoopType.title2)).foregroundStyle(NoopHTMLColor.ink)
        }
    }

    private var personalityPoster: some View {
        let p = recap.personality
        return VStack(alignment: .leading, spacing: 14) {
            Image(systemName: p.symbol)
                .font(.system(size: 50, weight: .semibold))
                .foregroundStyle(p.tint)
                .frame(width: 104, height: 104)
                .background(p.tint.opacity(0.16), in: Circle())
            Text(p.title.noopLocalized).font(NoopHTMLFont.outfit(NoopType.title1)).tracking(-1).foregroundStyle(NoopHTMLColor.ink)
            Text(p.line.noopLocalized).font(NoopHTMLFont.sans(NoopType.footnote)).foregroundStyle(NoopHTMLColor.copy)
                .fixedSize(horizontal: false, vertical: true)
            Text("\(Int(recap.hours.rounded())) hours · \(recap.sessions) sessions")
                .font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink)
        }
    }

    private func stat(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value.noopLocalized).font(NoopHTMLFont.outfit(NoopType.title2)).foregroundStyle(NoopHTMLColor.ink)
                .monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
            Text(label.noopLocalized).font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
        }
    }
}

enum NoopYearText {
    static func hours(_ seconds: Double) -> String {
        let h = seconds / 3600
        return h >= 10 ? String(localized: "\(Int(h.rounded())) hours") : h >= 1 ? String(localized: "\(h.formatted(.number.precision(.fractionLength(1)).locale(AppLanguage.activeLocale))) hours") : String(localized: "\(Int((seconds / 60).rounded())) minutes")
    }

    static func kg(_ v: Double) -> String {
        if UnitPrefs.massSystem == .imperial { return "\(Int(UnitFormatter.kgToPounds(v).rounded()).formatted()) lb" }
        return abs(v.truncatingRemainder(dividingBy: 1)) < 0.05 ? String(localized: "\(Int(v.rounded())) kg") : String(format: "%.1f kg".noopLocalized, locale: AppLanguage.activeLocale, v)
    }

    static func tonnes(_ kg: Double) -> String {
        kg >= 10_000 ? "\(Int((kg / 1000).rounded()).formatted()) t" : String(format: "%.1f t".noopLocalized, locale: AppLanguage.activeLocale, kg / 1000)
    }
}

struct NoopYearInSportCard: View {
    let history: NoopFitnessHistory
    @Environment(Repository.self) private var repo
    @State private var recap: NoopYearRecap?
    @State private var open = false

    @Namespace private var zoom

    private var year: Int { Calendar.current.component(.year, from: Date()) }

    static var inSeason: Bool {
        let c = Calendar.current.dateComponents([.month, .day], from: Date())
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--noop-year-in-sport") { return true }
        #endif
        return c.month == 12 && (c.day ?? 0) >= 20
    }

    var body: some View {

        VStack(spacing: 0) {
            if let recap, recap.sessions >= 5 {
                Button { open = true } label: {
                    HStack(spacing: 13) {
                        Text(String(recap.year).suffix(2))
                            .font(NoopHTMLFont.outfit(NoopType.body, weight: .semibold))
                            .foregroundStyle(NoopHTMLColor.blueInk)
                            .frame(width: 40, height: 40)
                            .background(LinearGradient(colors: [NoopHTMLColor.blueLight, NoopHTMLColor.blue],
                                                       startPoint: .topLeading, endPoint: .bottomTrailing), in: Circle())
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Your \(String(recap.year)) in sport")
                                .font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink)
                            Text("\(NoopYearText.hours(recap.seconds)) · \(recap.sessions) sessions · until 31 December")
                                .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(NoopHTMLColor.chevronDim)
                    }
                    .padding(.horizontal, 14).padding(.vertical, 12)
                    .background(LinearGradient(colors: [NoopHTMLColor.blueLight.opacity(0.12), NoopHTMLColor.card],
                                               startPoint: .leading, endPoint: .trailing),
                                in: RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous).strokeBorder(NoopHTMLColor.blueLight.opacity(0.2), lineWidth: 0.6))
                }
                .buttonStyle(NoopHTMLPressStyle())
                .zoomSource(id: "year", namespace: zoom)
                .padding(.bottom, 22)
                .transition(.opacity)
            }
        }
        .task(id: history.sessions.count) {
            guard Self.inSeason else { recap = nil; return }
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("--noop-lift-sample") { await Self.storeLiftSample(repo: repo) }
            #endif
            await NoopBestEffortsStore.shared.refresh(repo: repo)
            await NoopHeatmapStore.shared.refresh(repo: repo)
            await NoopGearStore.shared.refresh(repo: repo)
            recap = await NoopYearRecap.make(history: history, year: year, repo: repo)
            #if DEBUG

            if ProcessInfo.processInfo.arguments.contains("--noop-year-in-sport"), recap != nil { open = true }
            #endif
        }
        .fullScreenCover(isPresented: $open) {
            if let recap { NoopYearInSportView(recap: recap).environment(repo).zoomDestination(id: "year", namespace: zoom) }
        }
    }
    #if DEBUG

    static func storeLiftSample(repo: Repository) async {
        guard let store = await repo.storeHandle(), !UserDefaults.standard.bool(forKey: "noop.debug.liftSample") else { return }
        let lifts: [(String, LiftMuscle, Double, Double)] = [("Bench Press", .chest, 70, 92.5), ("Squat", .quads, 90, 125),
                                                            ("Deadlift", .hamstrings, 110, 150), ("Overhead Press", .frontDelts, 40, 55),
                                                            ("Barbell Row", .lats, 60, 80)]
        let now = Int(Date().timeIntervalSince1970)
        for n in 0..<46 {
            let daysAgo = n < 40 ? 290 - n * 7 : 330 + (n - 40) * 6
            let start = now - daysAgo * 86_400 + 18 * 3600
            let progress = n < 40 ? Double(n) / 39 : 0
            let id = "debug-lift-\(n)"
            var rows: [LiftSetRow] = []
            var ord = 0
            for (name, muscle, from, to) in lifts where (n + ord) % 5 != 4 {
                let kg = ((from + (to - from) * progress) / 2.5).rounded() * 2.5
                for set in 0..<4 {
                    rows.append(LiftSetRow(id: "\(id)-\(ord)", deviceId: repo.deviceId, sessionId: id, ord: ord, exercise: name,
                                           primaryMuscle: muscle, secondaryMuscles: [], setIndex: set, weightKg: kg, reps: 5,
                                           rpe: nil, isWarmup: false, startTs: nil, endTs: nil, restSec: nil, note: nil, setKind: nil))
                    ord += 1
                }
            }
            _ = try? await store.upsertLiftSessions([LiftSessionRow(
                id: id, deviceId: repo.deviceId, startTs: start, endTs: start + 3_600, sport: LiftingImporter.sport,
                programId: nil, programName: n % 2 == 0 ? "Push day" : "Pull day", sessionRpe: nil, note: nil)])
            _ = try? await store.replaceLiftSessionSets(sessionId: id, rows: rows)
            try? await store.upsertWorkouts([WorkoutRow(
                startTs: start, endTs: start + 3_600, sport: LiftingImporter.sport, source: LiftingImporter.sourceId,
                durationS: 3_600, energyKcal: 320, avgHr: 118, maxHr: 158, strain: nil, distanceM: nil, zonesJSON: nil,
                notes: nil, steps: nil)], deviceId: LiftingImporter.sourceId)
        }
        UserDefaults.standard.set(true, forKey: "noop.debug.liftSample")
        NoopFitnessModel.markChanged()
        await repo.refresh()
    }
    #endif
}
#endif
