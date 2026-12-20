#if os(iOS)
import SwiftUI
import WhoopStore
import StrandAnalytics
import StrandFitness

@MainActor
final class NoopGoalsStore: ObservableObject {
    static let shared = NoopGoalsStore()

    struct Pause: Codable, Equatable, Identifiable {
        var start: Date
        var end: Date
        var id: Date { start }
    }

    struct GoalReading: Identifiable, Equatable {
        let goal: PeriodGoal
        let progress: PeriodGoal.Progress
        var id: String { goal.id }
    }

    struct WeekRecap: Equatable {
        let interval: DateInterval
        let goals: [GoalReading]
        let daysKept: Int
        let trainedDays: Int
    }

    @Published private(set) var goals: [PeriodGoal] { didSet { save() } }
    @Published var restPerWeek: Int { didSet { save(); rebuild() } }
    @Published private(set) var pauses: [Pause] { didSet { save() } }

    @Published private(set) var challenge: StreakChallenge? { didSet { save() } }

    @Published private(set) var challengeEnd: ChallengeEnd? { didSet { save() } }

    @Published private(set) var legChoice: [Int]? { didSet { save() } }

    @Published private(set) var reachedLeg: StreakChallenge? { didSet { save() } }

    @Published private(set) var chests: [RewardChest] { didSet { save() } }

    @Published private(set) var owned: [String] { didSet { save() } }

    @Published private(set) var freezeBank: [Date] { didSet { save() } }

    @Published private(set) var questWeek: WeeklyQuests.Week? { didSet { save() } }
    private var questOutcomes: [WeeklyQuests.Outcome] { didSet { save() } }

    @Published private(set) var goalsOn: Bool { didSet { save() } }
    @Published private(set) var streaksOn: Bool { didSet { save() } }

    private var startDay: Date? { didSet { save() } }

    private var questsFrom: Date? { didSet { save() } }

    private var chestsFrom: Date? { didSet { save() } }

    @Published private(set) var waterLeg: StreakChallenge? { didSet { save() } }
    private var waterLegBroke: Bool { didSet { save() } }

    @Published private(set) var streak: ActivityStreak.Reading?

    @Published private(set) var waterStreak: ActivityStreak.Reading?

    @Published private(set) var water: [HydrationHistoryDay] = []
    @Published private(set) var readings: [GoalReading] = []
    @Published private(set) var recap: WeekRecap?

    @Published private(set) var quests: [QuestReading] = []
    @Published private(set) var sessions: [PeriodGoal.Session] = []

    @Published private(set) var sports: [String] = []
    @Published private(set) var loaded = false

    static let freezesPerMonth = 1

    static var cal: Calendar { var c = Calendar.current; c.firstWeekday = 2; return c }

    private let defaults: UserDefaults
    private let replaced: () -> Bool
    nonisolated private static let key = "noop.goals.v1"
    private var lowRecovery: Set<Date> = []
    private var builtSeq: Int?

    private var refreshedSlot: Int?
    private var climbCache: [Int: Double] = [:]
    private var nights: [WeeklyQuests.Night] = []
    private var questDays: [WeeklyQuests.Day] = []

    private var nightsKey: String?

    private var cycleNights = NoopCycleDay.Nights([])

    private struct Stored: Codable {
        var goals: [PeriodGoal]
        var restPerWeek: Int
        var pauses: [Pause]
        var challenge: StreakChallenge?
        var challengeEnd: ChallengeEnd?
        var legChoice: [Int]?
        var reachedLeg: StreakChallenge?
        var chests: [RewardChest]?
        var owned: [String]?
        var freezeBank: [Date]?
        var questWeek: WeeklyQuests.Week?
        var questOutcomes: [WeeklyQuests.Outcome]?
        var startDay: Date?
        var questsFrom: Date?
        var chestsFrom: Date?
        var goalsOn: Bool?
        var streaksOn: Bool?
        var waterLeg: StreakChallenge?
        var waterLegBroke: Bool?
    }

    struct QuestReading: Identifiable, Equatable {
        let quest: WeeklyQuests.Quest
        let done: Double
        var complete: Bool { WeeklyQuests.isComplete(quest, done: done) }
        var fraction: Double { quest.target > 0 ? min(1, done / quest.target) : 0 }
        var id: Int { quest.id }
    }

    enum ChallengeEnd: Codable, Equatable {
        case reached(Int)
        case broken(target: Int, at: Int)
    }

    init(defaults: UserDefaults = .standard, replaced: (() -> Bool)? = nil) {
        self.defaults = defaults
        self.replaced = replaced ?? { defaults === UserDefaults.standard && LiveStoreReplacement.landed }
        let stored = defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(Stored.self, from: $0) }
        goals = stored?.goals ?? []
        restPerWeek = stored?.restPerWeek ?? 2
        pauses = stored?.pauses ?? []
        challenge = stored?.challenge
        challengeEnd = stored?.challengeEnd
        legChoice = stored?.legChoice
        reachedLeg = stored?.reachedLeg
        chests = stored?.chests ?? []
        owned = stored?.owned ?? []
        freezeBank = stored?.freezeBank ?? []
        questWeek = stored?.questWeek
        questOutcomes = stored?.questOutcomes ?? []
        startDay = stored?.startDay
        questsFrom = stored?.questsFrom
        chestsFrom = stored?.chestsFrom
        goalsOn = stored?.goalsOn ?? false
        streaksOn = stored?.streaksOn ?? false
        waterLeg = stored?.waterLeg
        waterLegBroke = stored?.waterLegBroke ?? false
        if stored != nil, stored?.goalsOn == nil {

            challenge = nil; challengeEnd = nil; legChoice = nil; reachedLeg = nil
            chests = []; owned = []; freezeBank = []; questWeek = nil; questOutcomes = []
            for key in [Self.seenStreakKey, Self.landedDayKey, Self.celebratedKey, Self.presentedKey] {
                defaults.removeObject(forKey: key)
            }
            save()
        }
        if goalsOn, questsFrom == nil {

            questsFrom = Date()
            if streaksOn { chestsFrom = Date() }
            chests.removeAll { $0.openedAt == nil && ($0.id.hasPrefix("q-") || $0.id.hasPrefix("qa-")) }
            save()
        }
        #if DEBUG

        let history = CommandLine.arguments.contains("--noop-goals-history")
        if history || CommandLine.arguments.contains("--noop-goals-on") { goalsOn = true }
        if history || CommandLine.arguments.contains("--noop-streaks-on") {
            goalsOn = true; streaksOn = true; startDay = history ? .distantPast : Self.cal.startOfDay(for: Date())
            chestsFrom = history ? .distantPast : chestsFrom ?? Date()
        }
        if goalsOn { questsFrom = history ? .distantPast : questsFrom ?? Date() }
        if CommandLine.arguments.contains("--noop-quests-reset") { questWeek = nil; questOutcomes = [] }
        if CommandLine.arguments.contains("--noop-challenge-reset") {
            challenge = nil; challengeEnd = nil; legChoice = nil; reachedLeg = nil
        }
        if CommandLine.arguments.contains("--noop-rewards-reset") {
            chests = []; owned = []; freezeBank = []
            defaults.removeObject(forKey: Self.presentedKey)
        }

        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--noop-chest") {
            let name = args.dropFirst(i + 1).first ?? "rare"
            let tier = RewardChest.Tier.allCases.first { "\($0)" == name } ?? .rare
            chests.append(RewardChest(id: "debug-\(UUID().uuidString)", tier: tier, reason: "A test chest", earnedAt: Date()))
        }

        if args.contains("--noop-own-all") { owned = NoopFlameSkin.catalog.map(\.id) + NoopCollectible.all.map(\.id) }
        if CommandLine.arguments.contains("--noop-goals-sample"), goals.isEmpty {
            goals = [PeriodGoal(period: .week, metric: .distance, sport: "Running", target: 25_000),
                     PeriodGoal(period: .month, metric: .sessions, sport: nil, target: 16),
                     PeriodGoal(period: .year, metric: .time, sport: nil, target: 200 * 3600)]
        }
        #endif
    }

    private var frozen: Bool { replaced() }

    private func save() {
        guard !frozen else { return }
        let s = Stored(goals: goals, restPerWeek: restPerWeek, pauses: pauses, challenge: challenge,
                       challengeEnd: challengeEnd, legChoice: legChoice, reachedLeg: reachedLeg, chests: chests, owned: owned,
                       freezeBank: freezeBank, questWeek: questWeek, questOutcomes: questOutcomes, startDay: startDay,
                       questsFrom: questsFrom, chestsFrom: chestsFrom,
                       goalsOn: goalsOn, streaksOn: streaksOn, waterLeg: waterLeg, waterLegBroke: waterLegBroke)
        if let data = try? JSONEncoder().encode(s) { defaults.set(data, forKey: Self.key) }
    }

    nonisolated static let storageKey = key
    nonisolated static let celebratedStorageKey = celebratedKey
    nonisolated static let seenStreakStorageKey = seenStreakKey
    nonisolated static let seenDayStorageKey = seenDayKey
    nonisolated static let presentedStorageKey = presentedKey
    nonisolated static let goalMarksStorageKey = goalMarksKey

    nonisolated static func merged(phone: Data?, backup: Data) -> Data? {
        let decoder = JSONDecoder()
        guard let theirs = try? decoder.decode(Stored.self, from: backup) else { return phone }
        guard let phone, let ours = try? decoder.decode(Stored.self, from: phone) else { return backup }
        func start(_ s: Stored) -> Date { s.streaksOn == true ? s.startDay ?? .distantFuture : .distantFuture }
        let theyLead = start(theirs) < start(ours) || (start(theirs) == start(ours) && ours.goalsOn != true)
        var m = theyLead ? theirs : ours

        let mine = Set(ours.goals.map { "\($0.period) \($0.metric) \($0.sport ?? "")" })
        m.goals = ours.goals + theirs.goals.filter { g in
            !ours.goals.contains { $0.id == g.id } && !mine.contains("\(g.period) \(g.metric) \(g.sport ?? "")")
        }
        m.pauses = Dictionary((ours.pauses + theirs.pauses).map { ($0.start, $0) },
                              uniquingKeysWith: { $0.end >= $1.end ? $0 : $1 }).values.sorted { $0.start < $1.start }
        m.freezeBank = Set((ours.freezeBank ?? []) + (theirs.freezeBank ?? [])).sorted()

        m.chests = Dictionary(((ours.chests ?? []) + (theirs.chests ?? [])).map { ($0.id, $0) },
                              uniquingKeysWith: { $0.openedAt != nil ? $0 : $1 })
            .values.sorted { ($0.earnedAt, $0.id) < ($1.earnedAt, $1.id) }
        let theirOwned = theirs.owned ?? []
        m.owned = theirOwned + (ours.owned ?? []).filter { !theirOwned.contains($0) }
        m.questWeek = ours.questWeek ?? theirs.questWeek
        var outcomes = ours.questOutcomes ?? []
        for o in theirs.questOutcomes ?? [] {
            if let i = outcomes.firstIndex(where: { $0.weekStart == o.weekStart && $0.tier == o.tier }) {
                outcomes[i].done = outcomes[i].done || o.done
            } else {
                outcomes.append(o)
            }
        }
        m.questOutcomes = outcomes.sorted { $0.weekStart < $1.weekStart }
        m.questsFrom = [ours.questsFrom, theirs.questsFrom].compactMap { $0 }.min()
        m.goalsOn = ours.goalsOn == true || theirs.goalsOn == true
        m.streaksOn = ours.streaksOn == true || theirs.streaksOn == true
        return try? JSONEncoder().encode(m)
    }

    func setGoals(_ on: Bool) {
        guard on != goalsOn else { return }
        if !on { setStreaks(false) }
        questsFrom = on ? Date() : nil
        goalsOn = on
        builtSeq = nil
        rebuild()
    }

    func setStreaks(_ on: Bool) {
        guard !frozen, on != streaksOn, goalsOn || !on else { return }
        challenge = nil; challengeEnd = nil; legChoice = nil; reachedLeg = nil
        waterLeg = nil; waterLegBroke = false
        for key in [Self.seenStreakKey, Self.seenDayKey, Self.landedDayKey, Self.celebratedKey] {
            defaults.removeObject(forKey: key)
        }
        startDay = on ? Self.cal.startOfDay(for: Date()) : nil
        chestsFrom = on ? Date() : nil
        streaksOn = on
        rebuild()
    }

    func upsert(_ goal: PeriodGoal) {
        if let i = goals.firstIndex(where: { $0.id == goal.id }) { goals[i] = goal } else { goals.append(goal) }
        rebuild()
    }

    func remove(_ id: String) {
        goals.removeAll { $0.id == id }
        rebuild()
    }

    var activePause: Pause? {
        let today = Self.cal.startOfDay(for: Date())
        return pauses.first { $0.start <= today && today <= $0.end }
    }

    static let pauseBackDays = 2

    func pause(from start: Date = Date(), through end: Date) {
        let cal = Self.cal
        let today = cal.startOfDay(for: Date())
        let earliest = cal.date(byAdding: .day, value: -Self.pauseBackDays, to: today) ?? today
        let first = min(today, max(earliest, cal.startOfDay(for: start)))
        let last = min(cal.startOfDay(for: end), cal.date(byAdding: .day, value: 89, to: first) ?? end)
        pauses.removeAll { $0.end >= today }
        pauses.append(Pause(start: first, end: max(today, last)))
        rebuild()

        if !frozen, first < today, let r = streak {
            let reached = ActivityStreak.milestones.last { $0 <= r.current } ?? 0
            defaults.set(max(reached, defaults.integer(forKey: Self.celebratedKey)), forKey: Self.celebratedKey)
            defaults.set(r.current, forKey: Self.seenStreakKey)
        }
    }

    func resume() {
        let cal = Self.cal
        let today = cal.startOfDay(for: Date())
        guard let yesterday = cal.date(byAdding: .day, value: -1, to: today) else { return }
        pauses = pauses.compactMap { p in
            guard p.end >= today else { return p }
            return p.start <= yesterday ? Pause(start: p.start, end: yesterday) : nil
        }
        rebuild()
    }

    var challengeState: StreakChallenge.State? {
        guard let challenge, let streak else { return nil }
        return challenge.state(streak, calendar: Self.cal)
    }

    var legDone: Int {
        if case let .active(done)? = challengeState { return done }
        return streak?.current ?? 0
    }

    private func enrollChallenge(_ r: ActivityStreak.Reading) {
        guard loaded, challenge == nil else { return }
        var afterBreak = false
        if case .broken? = challengeEnd { afterBreak = true }
        let leg = StreakChallenge.leg(for: r.current, afterBreak: afterBreak)
        challenge = StreakChallenge(base: leg.base, target: leg.target, reading: r, now: Date())
    }

    func chooseLeg(_ target: Int) {
        guard let options = legChoice, options.contains(target) else { return }
        challenge?.target = target
        legChoice = nil
        reachedLeg = nil
        if case .reached? = challengeEnd { challengeEnd = nil }
    }

    var legShown: (leg: StreakChallenge, done: Int)? {
        if let reachedLeg, legChoice != nil { return (reachedLeg, reachedLeg.target) }
        return challenge.map { ($0, legDone) }
    }

    private func settleChallenge(_ r: ActivityStreak.Reading) {
        defer { enrollChallenge(r) }
        guard let c = challenge else { return }

        if let since = r.since, r.current > 0,
           since < (c.runStart ?? Self.cal.startOfDay(for: c.acceptedAt)) {
            challenge = nil
            return
        }
        switch c.state(r, calendar: Self.cal) {
        case .complete:
            award(id: "ch-\(Int(c.acceptedAt.timeIntervalSince1970))-\(c.target)",
                  tier: RewardChest.tier(forLeg: c.legStart, target: c.target), reason: "Day \(c.target)")

            let options = StreakChallenge.options(after: c.target)
            challenge = StreakChallenge(base: c.target, target: options[1], reading: r, now: Date())
            legChoice = options
            reachedLeg = c
            challengeEnd = .reached(c.target)
        case .broken:
            challenge = nil
            legChoice = nil
            reachedLeg = nil
            challengeEnd = .broken(target: c.target, at: max(c.startCount, c.peak ?? 0))
        case let .active(done):
            if done > (c.peak ?? 0) { challenge?.peak = done }

            if done > 0, case .broken? = challengeEnd { challengeEnd = nil }
        }
    }

    static func waterReading(_ water: [HydrationHistoryDay], from start: Date?, paused: Set<Date>, today: Date) -> ActivityStreak.Reading {
        let hit = Set(water.filter { $0.hit && $0.date >= (start ?? .distantFuture) }.map(\.date))
        return ActivityStreak.reading(ActivityStreak.Input(trained: hit, paused: paused, restPerWeek: 0,
                                                           freezesPerMonth: freezesPerMonth), today: today, calendar: cal)
    }

    private func settleWaterLeg(_ r: ActivityStreak.Reading) {
        if let c = waterLeg {

            let stale = r.current > 0 && (r.since ?? .distantFuture) < (c.runStart ?? Self.cal.startOfDay(for: c.acceptedAt))
            switch stale ? .broken : c.state(r, calendar: Self.cal) {
            case .complete:
                award(id: "wl-\(Int(c.acceptedAt.timeIntervalSince1970))-\(c.target)",
                      tier: RewardChest.tier(forLeg: c.legStart, target: c.target), reason: String(localized: "Water day \(c.target)"))
                waterLeg = StreakChallenge(base: c.target, target: StreakChallenge.options(after: c.target)[0], reading: r, now: Date())
                return
            case .broken:
                waterLeg = nil
                if !stale { waterLegBroke = true }
            case let .active(done):
                if done > (c.peak ?? 0) { waterLeg?.peak = done }
                if done > 0, waterLegBroke { waterLegBroke = false }
                return
            }
        }
        let leg = StreakChallenge.leg(for: r.current, afterBreak: waterLegBroke)
        waterLeg = StreakChallenge(base: leg.base, target: leg.target, reading: r, now: Date())
    }

    static func withWater(_ days: [WeeklyQuests.Day], _ water: [HydrationHistoryDay]) -> [WeeklyQuests.Day] {
        var byDate = Dictionary(water.filter(\.logged).map { (cal.startOfDay(for: $0.date), $0.share) }, uniquingKeysWith: { a, _ in a })
        var out = days.map { d -> WeeklyQuests.Day in
            var d = d
            if let w = byDate.removeValue(forKey: d.date) { d.water = w }
            return d
        }
        out += byDate.map { WeeklyQuests.Day(date: $0.key, strain: nil, steps: nil, water: $0.value) }
        return out.sorted { $0.date < $1.date }
    }

    func grant(_ ids: [String]) {
        for id in ids where !owned.contains(id) { owned.append(id) }
    }

    var ownedFlames: Int { owned.filter { id in NoopFlameSkin.catalog.contains { $0.id == id } }.count }

    var ownedCollectibles: Int { owned.filter { id in NoopCollectible.offered.contains { $0.id == id } }.count }

    var unopened: [RewardChest] { chests.filter { $0.openedAt == nil } }

    nonisolated private static let presentedKey = "noop.chests.presented"

    func chestToPresent() -> RewardChest? {
        guard streaksOn else { return nil }
        let seen = Set(defaults.stringArray(forKey: Self.presentedKey) ?? [])
        return unopened.first { !seen.contains($0.id) }
    }

    func markPresented(_ id: String) {
        guard !frozen else { return }
        var seen = defaults.stringArray(forKey: Self.presentedKey) ?? []
        if !seen.contains(id) { seen.append(id); defaults.set(seen, forKey: Self.presentedKey) }
    }

    @discardableResult
    func open(_ id: String) -> Reward? {
        guard let i = chests.firstIndex(where: { $0.id == id }) else { return nil }
        if let done = chests[i].reward { return done }
        var reward = ChestRoll.roll(chests[i], catalog: NoopFlameSkin.catalog.map(\.item) + NoopCollectible.inChests.map(\.item), owned: Set(owned),
                                    freezesHeld: streak?.freezesBanked ?? 0)
        #if DEBUG

        let args = CommandLine.arguments
        if let f = args.firstIndex(of: "--noop-chest-reward"), f + 1 < args.count { reward = .item(args[f + 1]) }
        #endif
        switch reward {
        case let .freeze(n): freezeBank += Array(repeating: Self.cal.startOfDay(for: Date()), count: n)
        case let .item(item): if !owned.contains(item) { owned.append(item) }
        }
        chests[i].openedAt = Date()
        chests[i].reward = reward
        markPresented(id)
        rebuild()

        NoopCompanionPublish.publish(trainedToday: false)
        return reward
    }

    private func award(id: String, tier: RewardChest.Tier, reason: String) {
        guard !chests.contains(where: { $0.id == id }) else { return }
        chests.append(RewardChest(id: id, tier: tier, reason: reason, earnedAt: Date()))
    }

    nonisolated private static let celebratedKey = "noop.goals.celebrated"

    func pendingMilestone() -> Int? {
        guard !frozen else { return nil }
        guard let current = streak?.current, loaded else { return nil }
        let reached = ActivityStreak.milestones.last { $0 <= current } ?? 0
        guard defaults.object(forKey: Self.celebratedKey) != nil else {
            defaults.set(reached, forKey: Self.celebratedKey)
            return nil
        }
        #if DEBUG
        if CommandLine.arguments.contains("--noop-streak-milestone"), current > 0, !debugCelebrated {
            return reached > 0 ? reached : 7
        }
        #endif
        let done = defaults.integer(forKey: Self.celebratedKey)
        if reached < done { defaults.set(reached, forKey: Self.celebratedKey); return nil }

        if reached > done, case .reached(reached)? = challengeEnd {
            defaults.set(reached, forKey: Self.celebratedKey)
            return nil
        }
        return reached > done ? reached : nil
    }

    #if DEBUG
    private var debugCelebrated = false
    #endif

    func markCelebrated(_ n: Int) {
        guard !frozen else { return }
        #if DEBUG
        debugCelebrated = true
        #endif
        defaults.set(max(n, defaults.integer(forKey: Self.celebratedKey)), forKey: Self.celebratedKey)

        if let current = streak?.current { defaults.set(current, forKey: Self.seenStreakKey) }
    }

    func streakGrewUnseen() -> Bool {
        guard let r = streak, let seen = defaults.object(forKey: Self.seenStreakKey) as? Int else { return false }
        return r.current > seen
    }

    enum Moment: Equatable {

        case streakUp(from: Int)
        case goalReached
        case ahead

        case frozen
    }

    nonisolated private static let seenStreakKey = "noop.goals.seenStreak"
    nonisolated private static let seenDayKey = "noop.goals.seenStreakDay"
    private static let landedDayKey = "noop.goals.landedDay"
    nonisolated private static let goalMarksKey = "noop.goals.moments"
    private static let freezeFeltKey = "noop.goals.freezeFelt"
    private static let freezeFirstReadKey = "noop.goals.freezeFirstRead"

    private func setIfChanged(_ value: Any, forKey key: String) {
        if let old = defaults.object(forKey: key) as? NSObject, old.isEqual(value) { return }
        defaults.set(value, forKey: key)
    }

    func nextMoment() -> Moment? {
        guard !frozen else { return nil }
        guard loaded else { return nil }
        var moment: Moment?

        if let r = streak {
        let seen = defaults.object(forKey: Self.seenStreakKey) as? Int

        let today = cycleNights.day(for: Date())
        let sameDay = defaults.string(forKey: Self.seenDayKey) == today
        setIfChanged(sameDay ? max(seen ?? 0, r.current) : r.current, forKey: Self.seenStreakKey)
        setIfChanged(today, forKey: Self.seenDayKey)

        if let seen, r.todayCover == .trained, r.current > 0, defaults.string(forKey: Self.landedDayKey) != today {
            setIfChanged(today, forKey: Self.landedDayKey)
            moment = .streakUp(from: min(seen, r.current - 1))
        }
        }

        let marks = defaults.dictionary(forKey: Self.goalMarksKey) as? [String: String] ?? [:]
        var fresh: [String: String] = [:]
        for reading in readings {
            let p = reading.progress
            let period = Int(p.interval.start.timeIntervalSince1970)
            let now = "\(period)|\(p.complete ? 1 : 0)|\(p.ahead > 0 ? 1 : 0)"
            fresh[reading.goal.id] = now
            guard let old = marks[reading.goal.id] else { continue }
            let before = old.split(separator: "|")
            guard before.count == 3, Int(before[0]) == period else { continue }
            let pending: Moment? = p.complete && before[1] == "0" ? .goalReached
                : !p.complete && p.ahead > 0 && before[2] == "0" ? .ahead : nil

            fresh[reading.goal.id] = "\(period)|\(p.complete || before[1] == "1" ? 1 : 0)|\(p.ahead > 0 || before[2] == "1" ? 1 : 0)"
            guard let pending else { continue }
            if moment == nil { moment = pending } else { fresh[reading.goal.id] = old }
        }
        setIfChanged(fresh, forKey: Self.goalMarksKey)

        guard let r = streak else { return moment }
        let firstRead = defaults.object(forKey: Self.freezeFirstReadKey) == nil
        setIfChanged(true, forKey: Self.freezeFirstReadKey)

        let month = Self.cal.dateComponents([.year, .month], from: Date())
        let monthTag = "\(month.year ?? 0)-\(month.month ?? 0)"
        if r.current > 0, r.freezesLeftThisMonth < Self.freezesPerMonth,
           defaults.string(forKey: Self.freezeFeltKey) != monthTag, firstRead || moment == nil {
            setIfChanged(monthTag, forKey: Self.freezeFeltKey)
            if !firstRead { moment = .frozen }
        }
        return moment
    }

    func refresh(repo: Repository, now: Date = Date()) async {
        guard goalsOn else { return }
        let seq = NoopWorkoutList.seq(repo)

        let slot = Int(now.timeIntervalSince1970 / 300)
        if loaded, builtSeq == seq, refreshedSlot == slot { return }
        refreshedSlot = slot
        cycleNights = NoopCycleDay.Nights(repo.sleeps)
        await refreshNights(repo: repo)
        await readWater(repo: repo)
        if builtSeq == seq, loaded { rebuild(now: now); return }
        let rows = await NoopWorkoutList.rows(repo)
        builtSeq = seq
        let needsClimb = goals.contains { $0.metric == .climb }
        let climbOf: ((WorkoutRow) -> Double)? = needsClimb ? { [unowned self] row in self.climb(row) } : nil
        sessions = Self.sessions(rows, climb: climbOf)

        if let n = NoopFitnessModel.debugHistoryDays {
            let cutoff = now.addingTimeInterval(-Double(n) * 86_400)
            sessions = sessions.filter { $0.start >= cutoff }
        }
        lowRecovery = Self.lowRecoveryDays(repo.days)
        #if DEBUG

        if CommandLine.arguments.contains("--noop-hard-week"), let week = Self.cal.dateInterval(of: .weekOfYear, for: Date()) {
            for back in [7, 6, 5] {
                if let d = Self.cal.date(byAdding: .day, value: -back, to: week.start) { lowRecovery.insert(d) }
            }
        }
        #endif
        let since = Date().addingTimeInterval(-183 * 86_400)
        var counts: [String: Int] = [:]
        for s in sessions where s.start >= since { counts[s.sport, default: 0] += 1 }
        sports = counts.sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }.map(\.key)
        rebuild(now: now)
        loaded = true
    }

    func refreshWater(repo: Repository) async {
        guard goalsOn else { return }
        await readWater(repo: repo)
        rebuild()
    }

    private func readWater(repo: Repository) async {
        water = await repo.hydrationHistory(days: 63, sex: AppModel.shared?.profile.sex ?? "")
    }

    func refreshForClimb(repo: Repository) async {
        builtSeq = nil
        await refresh(repo: repo)
    }

    private func rebuild(now: Date = Date()) {
        guard goalsOn else {
            streak = nil; readings = []; recap = nil; quests = []; waterStreak = nil
            return
        }
        let cal = Self.cal
        var paused = Set<Date>()

        let today = cycleNights.dayStart(for: now)
        for p in pauses {
            var d = cal.startOfDay(for: p.start)
            while d <= min(p.end, today) {
                paused.insert(d)
                guard let n = cal.date(byAdding: .day, value: 1, to: d) else { break }
                d = n
            }
        }
        let trained = Set(sessions.filter { $0.start >= startDay ?? .distantFuture }.map { cycleNights.dayStart(for: $0.start) })
        let input = ActivityStreak.Input(trained: trained, lowRecovery: lowRecovery, paused: paused,
                                         restPerWeek: restPerWeek, freezesPerMonth: Self.freezesPerMonth,
                                         earnedFreezes: freezeBank)
        let reading = streaksOn ? ActivityStreak.reading(input, today: today, calendar: cal) : nil
        streak = reading
        if let reading, loaded || !sessions.isEmpty { settleChallenge(reading) }
        waterStreak = streaksOn ? Self.waterReading(water, from: startDay, paused: paused, today: NoopCycleDay.dayStart(for: now)) : nil
        if let waterStreak, !water.isEmpty { settleWaterLeg(waterStreak) }
        readings = goals.map { GoalReading(goal: $0, progress: $0.progress(sessions, now: now, calendar: cal)) }

        let weekday = cal.component(.weekday, from: now)
        let dayInWeek = (weekday - cal.firstWeekday + 7) % 7
        if dayInWeek <= 1, let thisWeek = cal.dateInterval(of: .weekOfYear, for: now),
           let lastDay = cal.date(byAdding: .day, value: -1, to: thisWeek.start),
           let last = cal.dateInterval(of: .weekOfYear, for: lastDay),
           !(reading?.days.isEmpty ?? true) || !goals.isEmpty {
            let inWeek = (reading?.days ?? []).filter { last.contains($0.date) }
            let weekGoals = goals.filter { $0.period == .week }
                .map { GoalReading(goal: $0, progress: $0.progress(sessions, in: last, now: now, calendar: cal)) }
            let kept = inWeek.filter { $0.day.counts || $0.day == .paused || $0.day == .frozen }.count
            recap = WeekRecap(interval: last, goals: weekGoals, daysKept: kept,
                              trainedDays: inWeek.filter { $0.day == .trained }.count)

            if loaded, streaksOn, inWeek.count == 7, inWeek.allSatisfy({ $0.day.counts }) {
                award(id: "pw-\(Int(last.start.timeIntervalSince1970))", tier: .rare, reason: "A perfect week")
            }
        } else {
            recap = nil
        }
        if loaded || !sessions.isEmpty { rebuildQuests(now: now) }
    }

    private var questInputs: WeeklyQuests.Inputs {
        WeeklyQuests.Inputs(sessions: sessions, liftSport: NoopSportIcon.strength, nights: nights, days: Self.withWater(questDays, water),
                            lowRecovery: lowRecovery)
    }

    private func questInputs(since from: Date) -> WeeklyQuests.Inputs {
        var i = questInputs
        i.sessions = i.sessions.filter { $0.start >= from }
        i.nights = i.nights.filter { $0.onset >= from }
        i.days = i.days.filter { $0.date >= from }
        return i
    }

    private func rebuildQuests(now: Date) {
        let cal = Self.cal
        let inputs = questInputs
        let counted = questInputs(since: questsFrom ?? .distantFuture)
        guard let thisWeek = cal.dateInterval(of: .weekOfYear, for: now) else { return }
        var week = questWeek
        if week?.start != thisWeek.start {
            if let old = week { questOutcomes = Array((questOutcomes + WeeklyQuests.outcomes(of: old, inputs: counted, calendar: cal)).suffix(60)) }
            week = WeeklyQuests.plan(inputs, now: now, previous: week, outcomes: questOutcomes,
                                     firstEver: questWeek == nil && questOutcomes.isEmpty, calendar: cal)
        }
        guard var week else { return }

        if week.starter, !week.swapUsed {
            let personal = WeeklyQuests.plan(inputs, now: now, previous: nil, outcomes: questOutcomes,
                                             firstEver: questOutcomes.isEmpty, calendar: cal)
            if !personal.starter { week = personal }
        }
        week = WeeklyQuests.eased(week, inputs: inputs, now: now, calendar: cal)
        if week != questWeek { questWeek = week }
        quests = week.quests.map { QuestReading(quest: $0, done: WeeklyQuests.done($0, weekStart: week.start, inputs: counted, calendar: cal)) }

        guard loaded, streaksOn, let startDay, let chestsFrom else { return }
        let earning = questInputs(since: chestsFrom)
        let paying = week.quests.map { QuestReading(quest: $0, done: WeeklyQuests.done($0, weekStart: week.start, inputs: earning, calendar: cal)) }
        let stamp = Int(week.start.timeIntervalSince1970)
        for r in paying where r.complete {
            award(id: "q-\(stamp)-\(r.quest.tier.rawValue)", tier: Self.chestTier(r.quest.tier),
                  reason: String(localized: "\(NoopQuestText.medal(r.quest.tier)) quest: \(NoopQuestText.title(r.quest))"))
        }
        if paying.count == 3, paying.allSatisfy(\.complete) {

            award(id: "qa-\(stamp)", tier: WeeklyQuests.allThreeChest(weekStart: week.start), reason: "All three quests this week")
        }
        if let lastDay = cal.date(byAdding: .day, value: -1, to: thisWeek.start),
           let last = cal.dateInterval(of: .weekOfYear, for: lastDay),
           SurpriseChest.isHardWeek(last, lowRecovery: lowRecovery.filter { $0 >= startDay }, sessions: earning.sessions) {
            award(id: "hw-\(Int(last.start.timeIntervalSince1970))", tier: SurpriseChest.tier(weekStart: last.start),
                  reason: "A hard week, and you still showed up")
        }
    }

    static func chestTier(_ t: WeeklyQuests.Tier) -> RewardChest.Tier {
        switch t {
        case .bronze: .common
        case .silver: .rare
        case .gold: .epic
        }
    }

    func swapQuest(_ tier: WeeklyQuests.Tier) {
        guard let week = questWeek, !week.swapUsed else { return }
        questWeek = WeeklyQuests.swap(week, tier: tier, inputs: questInputs, outcomes: questOutcomes, now: Date(), calendar: Self.cal)
        rebuildQuests(now: Date())
    }

    var canSwapQuest: Bool { questWeek.map { !$0.swapUsed } ?? false }

    private func refreshNights(repo: Repository) async {
        let key = repo.days.last.map { "\($0.day)|\($0.totalSleepMin ?? -1)|\($0.steps ?? -1)|\(repo.days.count)" }
        guard key != nightsKey else { return }
        nightsKey = key
        let fmt = NoopMetricSheet.dayFormatter
        var asleepByDay: [String: Double] = [:]
        questDays = repo.days.suffix(80).compactMap { d in
            if let m = d.totalSleepMin { asleepByDay[d.day] = m }
            guard let date = fmt.date(from: d.day) else { return nil }
            return WeeklyQuests.Day(date: Self.cal.startOfDay(for: date), strain: d.strain, steps: d.steps)
        }
        let blocks = await repo.allSleepSessions(days: 80)
        nights = blocks.compactMap { b in
            let start = b.effectiveStartTs
            guard b.endTs > start else { return nil }
            let end = Date(timeIntervalSince1970: TimeInterval(b.endTs))
            let span = Double(b.endTs - start) / 60

            let total = asleepByDay[fmt.string(from: end)].map { min($0, span) } ?? span * 0.92
            return WeeklyQuests.Night(onset: Date(timeIntervalSince1970: TimeInterval(start)), asleepMin: span >= 180 ? total : span)
        }
    }

    static func sessions(_ rows: [WorkoutRow], climb: ((WorkoutRow) -> Double)?) -> [PeriodGoal.Session] {
        let now = Int(Date().timeIntervalSince1970)
        return rows.compactMap { r in
            let duration = r.durationS ?? Double(r.endTs - r.startTs)
            guard r.startTs <= now, duration > 0,
                  WorkoutSource.classify(r.source) != .detected || duration >= 20 * 60 else { return nil }
            return PeriodGoal.Session(start: Date(timeIntervalSince1970: TimeInterval(r.startTs)), durationS: duration,
                                      distanceM: r.distanceM ?? 0, climbM: climb?(r) ?? 0, sport: sportName(r.sport))
        }
    }

    static func sportName(_ sport: String) -> String {
        CardioModality.of(sport: sport) == .strength ? NoopSportIcon.strength : WorkoutSource.displaySport(sport)
    }

    private func climb(_ r: WorkoutRow) -> Double {
        if let cached = climbCache[r.startTs] { return cached }
        var m = 0.0
        if r.source == WorkoutSource.stravaSource, let note = r.notes,
           let range = note.range(of: #"\d+ m climbed"#, options: .regularExpression) {
            m = Double(note[range].split(separator: " ").first ?? "") ?? 0
        } else if r.distanceM ?? 0 > 0, let points = RouteStore.loadWithPoints(startTs: r.startTs, sport: r.sport)?.points {
            let baro = points.compactMap(\.baroM)
            if baro.count >= 2 { m = ElevationProfile.climb(barometric: baro).gainM }
        }
        climbCache[r.startTs] = m
        return m
    }

    static func lowRecoveryDays(_ days: [DailyMetric]) -> Set<Date> {
        var out = Set<Date>()
        for d in days {
            if let r = d.recovery, r < 34, let date = NoopMetricSheet.dayFormatter.date(from: d.day) {
                out.insert(Self.cal.startOfDay(for: date))
            }
        }
        if let hrv = NoopHRVReadiness.build(days: days) {
            for n in hrv.nights where NoopHRVReadinessCard.tier(n) == .suppressed {
                out.insert(Self.cal.startOfDay(for: n.date))
            }
        }
        return out
    }
}

enum NoopGoalsText {
    static func amount(_ v: Double, _ metric: PeriodGoal.Metric, unit: Bool = true) -> String {
        switch metric {
        case .distance:
            let km = v / 1000

            let s = km >= 100 || abs(km - km.rounded()) < 0.05 ? String(format: "%.0f", locale: AppLanguage.activeLocale, km) : String(format: "%.1f", locale: AppLanguage.activeLocale, km)
            return unit ? String(localized: "\(s) km") : s
        case .time:
            let m = Int((v / 60).rounded())
            if m < 60 { return unit ? String(localized: "\(m) min") : "\(m)" }
            let h = m / 60, r = m % 60

            if h >= 10 { let whole = Int((v / 3600).rounded()); return unit ? "\(whole) h" : "\(whole)" }
            return r == 0 ? String(localized: "\(h) h") : String(localized: "\(h) h \(r) min")
        case .climb:
            let s = Int(v.rounded()).formatted()
            return unit ? "\(s) m" : s
        case .sessions:
            let n = Int(v.rounded())
            return unit ? (n == 1 ? String(localized: "1 session") : String(localized: "\(n) sessions")) : "\(n)"
        }
    }

    static func unit(_ v: Double, _ metric: PeriodGoal.Metric) -> String {
        switch metric {
        case .distance: "km"
        case .time: ""
        case .climb: "m"
        case .sessions: Int(v.rounded()) == 1 ? String(localized: "session") : String(localized: "sessions")
        }
    }

    static func metric(_ m: PeriodGoal.Metric) -> String {
        switch m {
        case .distance: "Distance"
        case .time: "Time"
        case .climb: "Climb"
        case .sessions: "Sessions"
        }
    }

    static func period(_ p: PeriodGoal.Period) -> String {
        switch p {
        case .week: "This week"
        case .month: "This month"
        case .year: "This year"
        }
    }

    static func per(_ p: PeriodGoal.Period) -> String {
        switch p {
        case .week: "a week"
        case .month: "a month"
        case .year: "a year"
        }
    }

    static func title(_ g: PeriodGoal) -> String {
        let verb: String
        switch g.sport {
        case nil: verb = g.metric == .sessions ? "Train" : g.metric == .climb ? "Climb" : "Move"
        case "Running": verb = "Run"
        case "Cycling": verb = String(localized: "Ride")
        case "Walking": verb = String(localized: "Walk")
        case "Swimming": verb = String(localized: "Swim")
        case "Hiking": verb = String(localized: "Hike")
        case "Rowing": verb = String(localized: "Row")
        case NoopSportIcon.strength?: verb = "Lift"
        case let s?: verb = s
        }
        let what = g.metric == .sessions
            ? (Int(g.target) == 1 ? String(localized: "once") : String(localized: "\(Int(g.target)) times"))
            : g.metric == .climb && g.sport != nil ? String(localized: "\(amount(g.target, .climb)) up") : amount(g.target, g.metric)
        return "\(verb) \(what) \(per(g.period))"
    }

    static func verdict(_ r: NoopGoalsStore.GoalReading) -> (text: String, tone: Tone) {
        let p = r.progress, m = r.goal.metric
        if p.complete {
            let over = p.done - p.target
            return (over >= (m == .sessions ? 1 : p.target * 0.05) ? String(localized: "Done, \(amount(over, m)) over") : String(localized: "Done"), .good)
        }
        let slack = m == .sessions ? 0.5 : p.target * 0.03
        if p.ahead > slack { return (String(localized: "\(amount(p.ahead, m)) ahead of pace"), .good) }
        if p.ahead >= -slack { return ("On pace", .neutral) }
        if p.daysLeft <= 1 { return (String(localized: "\(amount(p.remaining, m)) to go today"), .behind) }
        if m == .sessions {
            let need = Int(p.remaining.rounded(.up))
            return (String(localized: "\(need) more in \(p.daysLeft) days"), .behind)
        }
        return (String(localized: "\(amount(-p.ahead, m)) behind · \(amount(p.perDay, m)) a day"), .behind)
    }

    enum Tone { case good, neutral, behind }

    static func tone(_ t: Tone) -> Color {
        switch t {
        case .good: NoopHTMLColor.green
        case .neutral: NoopHTMLColor.inkSoft
        case .behind: NoopHTMLColor.warm
        }
    }

    static func streakLine(_ r: ActivityStreak.Reading, pause: NoopGoalsStore.Pause?) -> (text: String, warn: Bool) {
        if let pause, r.todayCover == .paused {
            return (String(localized: "Paused until \(pause.end.formatted(.dateTime.weekday(.wide).day().month(.abbreviated))). The count waits for you."), false)
        }
        if r.current == 0 { return ("Train today to start a streak.", false) }
        switch r.todayCover {
        case .trained: return ("Today is done. Your streak is safe.", false)
        case .earnedRest: return ("Recovery is low, so today counts as rest.", false)
        case .rest: return (r.restLeftThisWeek == 1 ? "Your last free rest day this week covers today if you need it." : "A free rest day covers today if you need it.", false)
        case .freeze: return ("No rest days left this week. Your monthly freeze would cover today.", false)
        case .paused: return ("Paused. The count waits for you.", false)
        case .none: return ("Train today to keep it. It ends at midnight.", true)
        }
    }

    static func isRecord(_ r: ActivityStreak.Reading) -> Bool {
        guard r.current >= 3, r.current == r.longest, let since = r.since else { return false }
        var best = 0, run = 0
        for d in r.days where d.date < since {
            switch d.day {
            case .trained, .earnedRest, .rest: run += 1; best = max(best, run)
            case .paused, .frozen: break
            case .missed, .idle, .pending: run = 0
            }
        }
        return best > 0 && r.current > best
    }

    @MainActor static func dayLine(_ r: ActivityStreak.Reading) -> String {
        let n = r.current
        if n == 1 { return "Day one." }
        if isRecord(r) { return "Further than ever." }
        if n == 2 { return "Two in a row." }
        let week = NoopGoalsStore.cal.dateInterval(of: .weekOfYear, for: Date())
        let kept = week.map { w in r.days.filter { w.contains($0.date) && $0.day.counts }.count } ?? 0
        if kept == 7 { return "A perfect week." }
        let lines = [
            "Today counts.",
            "Another day kept.",
            "You showed up.",
            "Rest well.",
            "One more on the chain.",
        ]
        return lines[n % lines.count]
    }

    @MainActor static func cardLine(_ line: (text: String, warn: Bool), store: NoopGoalsStore) -> String {
        guard !line.warn, let c = store.challenge, case let .active(done)? = store.challengeState else { return line.text }
        let left = max(0, c.target - done)
        let toGo = left == 1 ? String(localized: "1 day to go") : String(localized: "\(left) days to go")
        return "\(String(localized: "\(c.target)-day challenge")) · \(toGo)"
    }

    static func milestoneLine(_ n: Int) -> String {
        switch n {
        case 7: "A full week. The first seven days are the hardest, and they are behind you."
        case 14: "Two weeks. This is how habits start."
        case 30: "A month of showing up."
        case 50: "Fifty days. Most people never get here."
        case 100: "One hundred days. This is who you are now."
        case 365: "A whole year, without breaking once."
        default: n % 365 == 0 ? String(localized: "\(n / 365) years in a row.") : String(localized: "\(n) days in a row. Keep it going.")
        }
    }
}
#endif
