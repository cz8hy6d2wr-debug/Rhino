#if os(iOS)
import StrandFitness
import SwiftUI

extension AuraShareSubject {
    @MainActor
    static func build(origin: AuraShareOrigin, record: NoopDayRecord?, session: NoopShareContent? = nil,
                      week: AuraShareWeek? = nil, moment: String? = nil, now: Date = Date()) -> AuraShareSubject {
        var day: AuraShareDay?
        if let record, record.loaded {
            let d = AuraShareDay(date: now, rings: record.rings, stress: record.stressLevel,
                                 fitnessAge: record.fitnessAge?.value, chronoAge: record.fitnessAge?.chrono,
                                 heart: record.dayHR, look: NoopHeroFamily.page(of: origin))

            if d.hasAnyScore || d.heart.count >= 12 { day = d }
        }
        var streak: AuraShareStreak?
        if let r = NoopGoalsStore.shared.streak, r.current > 0 {
            let week = r.days.suffix(7).map { $0.day.counts }
            streak = AuraShareStreak(days: r.current, week: Array(repeating: false, count: max(0, 7 - week.count)) + week)
        }
        return AuraShareSubject(origin: origin, day: day, session: session, streak: streak, week: week,
                                moment: moment ?? defaultMoment(origin: origin, day: day, session: session, streak: streak,
                                                                week: week, now: now))
    }

    private static func defaultMoment(origin: AuraShareOrigin, day: AuraShareDay?, session: NoopShareContent?,
                                      streak: AuraShareStreak?, week: AuraShareWeek?, now: Date) -> String {
        switch origin {
        case .week:
            if let week, week.isReady { return String(localized: "Your week, \(week.range)") }
        case .session:

            if let session { return session.when }
        case .streak:
            if let k = streak?.days { return k == 1 ? String(localized: "1 day and counting") : String(localized: "\(k) days and counting") }
        case .sleep:
            if let m = day?.rings.sleepMinutes { return String(localized: "\(AuraShareText.duration(m)) asleep last night") }
        case .metric(let m) where m == .recovery:
            if let r = day?.rings.recovery { return String(localized: "Recovered \(Int(r.rounded()))% this morning") }
        default:
            break
        }
        return now.formatted(.dateTime.weekday(.wide).day().month(.wide))
    }
}

extension View {

    func auraShareSheet(isPresented: Binding<Bool>, subject: @escaping () -> AuraShareSubject) -> some View {
        sheet(isPresented: isPresented) {
            AuraShareSheet(subject: subject()).noopSheet()
        }
    }
}

struct AuraShareIconButton: View {
    let origin: AuraShareOrigin
    var session: NoopShareContent? = nil
    var size: NoopControlSize = .small
    @Environment(\.auraDayStore) private var dayStore
    @Environment(Repository.self) private var repo
    @State private var open = false

    var body: some View {
        NoopIconButton(systemImage: "square.and.arrow.up", size: size, label: "Share") { open = true }
            .auraShareSheet(isPresented: $open) {
                .build(origin: origin, record: dayStore?.record, session: session, week: AuraShareWeek.from(repo.days))
            }
    }
}
#endif
