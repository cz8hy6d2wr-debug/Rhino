#if os(iOS)
import Biscuit
import SwiftUI
import WhoopStore

struct AuraShareDay: Equatable {
    var date: Date
    var rings: NoopRingValues

    var stress: Double?

    var fitnessAge: Double?
    var chronoAge: Int?

    var heart: [Double] = []

    var look: NoopHeroFamily? = nil

    var hasAnyScore: Bool { rings.recovery != nil || rings.strain != nil || rings.sleep != nil }
}

struct AuraShareStreak: Equatable {
    var days: Int

    var week: [Bool]
}

struct AuraShareWeek: Equatable {
    struct Day: Equatable {
        var date: Date
        var recovery: Double?

        var strain: Double?
        var sleepMinutes: Double?
        var hasAny: Bool { recovery != nil || strain != nil || sleepMinutes != nil }
    }

    var days: [Day]

    static let minScoredDays = 3
    var scoredDays: Int { days.filter(\.hasAny).count }
    var isReady: Bool { scoredDays >= Self.minScoredDays }

    var end: Date { days.last?.date ?? Date() }

    func mean(_ value: KeyPath<Day, Double?>) -> Double? {
        let v = days.compactMap { $0[keyPath: value] }
        return v.isEmpty ? nil : v.reduce(0, +) / Double(v.count)
    }

    var range: String {
        guard let first = days.first?.date else { return "" }
        let f = Date.FormatStyle.dateTime.day().month(.abbreviated)
        return "\(first.formatted(f)) – \(end.formatted(f))"
    }

    static func from(_ metrics: [DailyMetric], now: Date = Date(), calendar: Calendar = .current) -> AuraShareWeek {
        let today = calendar.startOfDay(for: now)

        let byDay = Dictionary(metrics.suffix(14).map { ($0.day, $0) }, uniquingKeysWith: { _, last in last })
        let days: [Day] = (0..<7).reversed().compactMap { back in
            guard let date = calendar.date(byAdding: .day, value: -back, to: today) else { return nil }
            let m = byDay[Repository.localDayKey(date)]
            return Day(date: date, recovery: m?.recovery, strain: m?.strain,
                       sleepMinutes: m?.totalSleepMin.flatMap { $0 > 0 ? $0 : nil })
        }
        let week = AuraShareWeek(days: days)
        #if DEBUG
        if CommandLine.arguments.contains("--aura-demo-week") { return .demo(ending: today, calendar: calendar) }

        if CommandLine.arguments.contains("--aura-thin-week") {
            var thin = AuraShareWeek.demo(ending: today, calendar: calendar)
            for i in 0..<6 { thin.days[i].recovery = nil; thin.days[i].strain = nil; thin.days[i].sleepMinutes = nil }
            return thin
        }
        #endif
        return week
    }

    #if DEBUG

    static func demo(ending: Date, calendar: Calendar = .current) -> AuraShareWeek {
        let r: [Double?] = [62, 71, 48, 83, 55, nil, 76], s: [Double?] = [44, 61, 72, 38, 55, 66, 41]
        let sl: [Double?] = [412, 455, 371, 488, nil, 402, 446]
        return AuraShareWeek(days: (0..<7).map { i in
            Day(date: calendar.date(byAdding: .day, value: i - 6, to: ending) ?? ending,
                recovery: r[i], strain: s[i], sleepMinutes: sl[i])
        })
    }
    #endif
}

struct AuraShareFood: Equatable {
    var date: Date
    var kcal: Double
    var goal: Double

    var macros: [(name: String, eaten: Double, target: Double)]

    var quality: Int?

    static func == (a: AuraShareFood, b: AuraShareFood) -> Bool {
        a.date == b.date && a.kcal == b.kcal && a.goal == b.goal && a.quality == b.quality
            && a.macros.map(\.eaten) == b.macros.map(\.eaten) && a.macros.map(\.target) == b.macros.map(\.target)
    }
}

enum AuraShareOrigin: Equatable {
    case food
    case week
    case today
    case session
    case sleep
    case metric(AuraShareMetric)
    case streak
}

enum AuraShareMetric: String, CaseIterable, Identifiable, Equatable {
    case recovery, strain, sleep, stress, age

    var id: String { rawValue }

    var label: String {
        switch self {
        case .recovery: "Recovery"
        case .strain: "Strain"
        case .sleep: "Sleep"
        case .stress: "Stress"
        case .age: "Aura Age"
        }
    }

    func tint(_ day: AuraShareDay?) -> Color {
        let family = day?.look ?? NoopHeroFamily.current, r = day?.rings
        switch self {
        case .recovery: return family.dayColor(.recovery, r?.recovery ?? 67)
        case .strain: return family.dayColor(.strain, r?.strain ?? 0)
        case .sleep: return family.dayColor(.sleep, r?.sleepMinutes ?? 0)
        case .stress: return NoopHTMLColor.warm
        case .age: return NoopHTMLColor.blush
        }
    }
}

extension NoopHeroFamily: Identifiable {
    var id: String { rawValue }

    var shareName: String {
        switch self {
        case .noop: "Aura"
        case .dials: "Dials"
        case .donut: "Donut"
        }
    }

    @MainActor static func page(of origin: AuraShareOrigin) -> NoopHeroFamily {
        let page: String
        switch origin {
        case .metric(.recovery): page = "recovery"
        case .metric(.strain): page = "strain"
        case .sleep, .metric(.sleep): page = "rest"
        default: return current
        }
        let saved = UserDefaults.standard.string(forKey: NoopPageLayout.orderKey(page)) ?? ""
        return forPage(saved.split(separator: ",").map(String.init))
    }
}

extension NoopRingStyle: CaseIterable, Identifiable {
    static var allCases: [NoopRingStyle] { [.gyro, .donuts, .dials, .living, .segmented] }
    var id: String { name }

    var name: String {
        switch self {
        case .gyro: "Gyro"
        case .donuts: "Donuts"
        case .dials: "Dials"
        case .living: "Living"
        case .segmented: "Segmented"
        }
    }

    @MainActor static var today: NoopRingStyle {
        let ids: [String: NoopRingStyle] = ["rings-gyro": .gyro, "rings-donuts": .donuts, "rings-dials": .dials,
                                            "rings": .living, "rings-segmented": .segmented]
        let order = (UserDefaults.standard.string(forKey: NoopPageLayout.orderKey("today")) ?? "").split(separator: ",")
        return order.lazy.compactMap { ids[String($0)] }.first ?? .gyro
    }

    @MainActor static var todayShown: NoopRingStyle? {
        let ids: [String: NoopRingStyle] = ["rings-gyro": .gyro, "rings-donuts": .donuts, "rings-dials": .dials,
                                            "rings": .living, "rings-segmented": .segmented]
        let order = (UserDefaults.standard.string(forKey: NoopPageLayout.orderKey("today")) ?? "").split(separator: ",")
        return order.lazy.compactMap { ids[String($0)] }.first
    }
}

struct AuraShareSubject {
    var origin: AuraShareOrigin
    var day: AuraShareDay?
    var session: NoopShareContent?
    var streak: AuraShareStreak?
    var week: AuraShareWeek? = nil
    var food: AuraShareFood? = nil

    var moment: String?

    var sessionIsStrength: Bool { session?.symbol.contains("strength") == true }
    var sessionHasRoute: Bool { (session?.route.count ?? 0) >= 2 }
}

enum AuraShareTemplate: String, CaseIterable, Identifiable {

    case ringsRow

    case ringsLine

    case hero

    case session

    case route

    case stack

    case sleepStrip

    case streak

    case note

    case heart

    case week

    case food

    var id: String { rawValue }

    var name: String {
        switch self {
        case .ringsRow: "Rings"
        case .ringsLine: "Line"
        case .hero: "Big number"
        case .session: "Session"
        case .route: "Route"
        case .stack: "Stack"
        case .sleepStrip: "Night"
        case .streak: "Streak"
        case .note: "Aura says"
        case .heart: "Heart"
        case .week: "Week"
        case .food: String(localized: "Plate")
        }
    }

    var group: String {
        switch self {
        case .ringsRow, .ringsLine, .hero, .note, .heart: "Today"
        case .session, .route, .stack: "Session"
        case .sleepStrip: "Sleep"
        case .streak: "Streak"
        case .week: "Week"
        case .food: "Food"
        }
    }

    func available(for s: AuraShareSubject) -> Bool {
        switch self {
        case .ringsRow, .ringsLine, .hero, .note: s.day != nil
        case .session, .stack: s.session != nil
        case .route: s.sessionHasRoute
        case .sleepStrip: s.day?.rings.sleepMinutes != nil
        case .streak: (s.streak?.days ?? 0) > 0
        case .heart: (s.day?.heart.count ?? 0) >= 12
        case .week: s.week?.isReady == true
        case .food: (s.food?.kcal ?? 0) > 0
        }
    }
}

enum AuraShareRanking {

    static func rank(_ s: AuraShareSubject) -> [AuraShareTemplate] {
        let order: [AuraShareTemplate]
        switch s.origin {
        case .food:
            order = [.food, .ringsRow, .ringsLine, .hero, .note, .heart, .week, .streak, .sleepStrip, .session, .stack, .route]
        case .week:
            order = [.week, .ringsRow, .ringsLine, .hero, .note, .heart, .streak, .sleepStrip, .session, .stack, .route]
        case .session:
            order = s.sessionHasRoute
                ? [.route, .session, .stack, .ringsLine, .ringsRow, .streak, .heart, .hero, .note, .sleepStrip, .week]
                : [.session, .stack, .ringsLine, .ringsRow, .heart, .streak, .hero, .note, .sleepStrip, .route, .week]
        case .today:
            order = [.ringsRow, .ringsLine, .hero, .note, .heart, .week, .streak, .sleepStrip, .session, .stack, .route]
        case .sleep:

            order = (s.day?.look ?? .noop) != .noop
                ? [.hero, .sleepStrip, .ringsRow, .ringsLine, .note, .heart, .week, .streak, .session, .stack, .route]
                : [.sleepStrip, .hero, .ringsRow, .ringsLine, .note, .heart, .week, .streak, .session, .stack, .route]
        case .metric:
            order = [.hero, .ringsRow, .ringsLine, .note, .heart, .week, .sleepStrip, .streak, .session, .stack, .route]
        case .streak:
            order = [.streak, .week, .ringsRow, .ringsLine, .hero, .note, .heart, .sleepStrip, .session, .stack, .route]
        }

        return (order.contains(.food) ? order : order + [.food]).filter { $0.available(for: s) }
    }

    static func heroMetric(_ s: AuraShareSubject) -> AuraShareMetric {
        if case .metric(let m) = s.origin { return m }
        if s.origin == .sleep { return .sleep }
        guard let r = s.day?.rings else { return .recovery }
        let scored: [(AuraShareMetric, Double)] = [
            r.recovery.map { (.recovery, $0 / 100) }, r.strain.map { (.strain, $0 / 100) }, r.sleep.map { (.sleep, $0) },
        ].compactMap { $0 }
        return scored.max { $0.1 < $1.1 }?.0 ?? .recovery
    }
}

enum AuraShareBackdrop: String, CaseIterable, Identifiable {
    case clear, aura, glow, light, map, photo

    var id: String { rawValue }

    var name: String {
        switch self {
        case .clear: "Clear"
        case .aura: "Aura"
        case .glow: "Glow"
        case .light: "Light"
        case .map: "Map"
        case .photo: "Photo"
        }
    }

    var symbol: String {
        switch self {
        case .clear: "square.dashed"
        case .aura: "circle.fill"
        case .glow: "sun.max.fill"
        case .light: "circle"
        case .map: "map.fill"
        case .photo: "photo"
        }
    }

    var isLight: Bool { self == .light }
}

enum AuraShareFormat: String, CaseIterable, Identifiable {
    case story, post

    var id: String { rawValue }
    var name: String { self == .story ? String(localized: "Story") : String(localized: "Post") }
    var size: CGSize { self == .story ? CGSize(width: 1080, height: 1920) : CGSize(width: 1080, height: 1350) }
}

enum AuraShareText {

    static func summary(_ s: AuraShareSubject) -> String {
        var lines: [String] = []
        if let session = s.session {
            lines.append("\(session.kind): \(session.title), \(session.when)")
            for f in session.figures { lines.append("- \(f.label): \(f.value)") }
        }
        if let d = s.day {
            let date = d.date.formatted(.dateTime.weekday(.wide).day().month(.wide))
            lines.append(String(localized: "Aura, \(date)"))
            if let r = d.rings.recovery { lines.append(String(localized: "- Recovery: \(Int(r.rounded()))%")) }
            if let st = d.rings.strain { lines.append(String(localized: "- Strain: \(noopStrainText(st))")) }
            if let m = d.rings.sleepMinutes { lines.append(String(localized: "- Sleep: \(duration(m))")) }
            if let sl = d.rings.sleep { lines.append(String(localized: "- Sleep score: \(Int((sl * 100).rounded()))%")) }
            if let st = d.stress { lines.append(String(localized: "- Stress: \(NoopDayRecord.stressNames[NoopDayRecord.stressStep(st)])")) }
        }
        if let k = s.streak?.days, k > 0 { lines.append("- Streak: \(k) day\(k == 1 ? "" : "s")") }
        if s.origin == .week, let w = s.week, w.isReady {
            lines.insert(String(localized: "Aura, week of \(w.range)"), at: 0)
            if let r = w.mean(\.recovery) { lines.insert(String(localized: "- Average recovery: \(Int(r.rounded()))%"), at: 1) }
            if let st = w.mean(\.strain) { lines.insert(String(localized: "- Average strain: \(noopStrainText(st))"), at: min(2, lines.count)) }
            if let m = w.mean(\.sleepMinutes) { lines.insert(String(localized: "- Average sleep: \(duration(m))"), at: min(3, lines.count)) }
        }
        lines.append("Measured with Aura.")
        return lines.joined(separator: "\n")
    }

    static func duration(_ minutes: Double) -> String {
        let m = Int(minutes.rounded())
        return NoopDurationText.short(minutes: m, padMinutes: true)
    }

    static func note(_ d: AuraShareDay) -> String {
        let r = d.rings.recovery, st = d.rings.strain
        switch (r, st) {
        case let (r?, st?) where r >= 67 && st >= 60: return "Fully charged and I used it."
        case let (r?, _) where r >= 67: return "Woke up ready for anything."
        case let (r?, st?) where r < 34 && st < 35: return "Low tank. Took it easy, on purpose."
        case let (r?, _) where r < 34: return "Running on reserves today."
        case let (_, st?) where st >= 70: return "Big day. Earned the rest."
        case (.some, _): return "Steady day, steady body."
        default:
            if let m = d.rings.sleepMinutes, m >= 450 { return "Slept like it was my job." }
            return "Just getting started today."
        }
    }

    static func mood(_ d: AuraShareDay) -> BiscuitMood {
        guard let r = d.rings.recovery else { return d.rings.sleepMinutes != nil ? .calm : .curious }
        if r >= 67 { return (d.rings.strain ?? 0) >= 60 ? .proud : .radiant }
        if r < 34 { return .sleepy }
        return .happy
    }
}
#endif
