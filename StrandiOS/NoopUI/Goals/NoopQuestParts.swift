#if os(iOS)
import SwiftUI
import StrandFitness

struct NoopQuestsSection: View {
    @ObservedObject private var store = NoopGoalsStore.shared
    @State private var swapping = false

    var body: some View {
        if !store.quests.isEmpty {
            VStack(alignment: .leading, spacing: NoopSpace.xs) {
                NoopSectionHeader(title: "This week's quests") {
                    Text(daysLeft.noopLocalized).font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold))
                        .foregroundStyle(NoopHTMLColor.copy).monospacedDigit()
                }
                VStack(spacing: 0) {
                    if store.quests.allSatisfy(\.complete) { allDone }
                    ForEach(Array(store.quests.enumerated()), id: \.element.id) { i, r in
                        if i > 0 || store.quests.allSatisfy(\.complete) {
                            Rectangle().fill(NoopHTMLColor.border).frame(height: 0.5).padding(.leading, 66)
                        }
                        NoopQuestRow(reading: r)
                    }
                    if store.canSwapQuest, store.quests.contains(where: { !$0.complete }) { swapFooter }
                }
                .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous).strokeBorder(NoopHTMLColor.border, lineWidth: 0.5))
                Text(store.questWeek?.starter == true
                     ? "First quests, the same for everyone. From your third week they come from your own weeks."
                     : "Picked from your last weeks. Finish one more than you usually do, and they grow with you.")
                    .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.muted)
                    .lineSpacing(2).fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 4).padding(.top, 2)
            }
            .confirmationDialog("Swap which quest?", isPresented: $swapping, titleVisibility: .visible) {
                ForEach(store.quests.filter { !$0.complete }) { r in
                    Button(NoopQuestText.title(r.quest)) {
                        noopWithAnimation(NoopMotion.swap) { store.swapQuest(r.quest.tier) }
                        NoopHaptics.play(.add)
                    }
                }
            } message: {
                Text("You get one swap a week. The new quest is the same tier.")
            }
        }
    }

    private var daysLeft: String {
        let cal = NoopGoalsStore.cal
        guard let week = cal.dateInterval(of: .weekOfYear, for: Date()) else { return "" }
        let left = max(1, cal.dateComponents([.day], from: cal.startOfDay(for: Date()), to: week.end).day ?? 1)
        return left == 1 ? String(localized: "Last day") : String(localized: "\(left) days left")
    }

    private var allDone: some View {
        HStack(spacing: NoopSpace.s) {
            HStack(spacing: -8) {
                ForEach(WeeklyQuests.Tier.allCases, id: \.self) { t in
                    NoopQuestMedal(tier: t, area: nil, complete: true, size: 26)
                }
            }
            VStack(alignment: .leading, spacing: 1) {
                Text("All three, done").font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink)
                Text(store.streaksOn ? "A big chest is waiting under Rewards. New quests on Monday." : "New quests on Monday.")
                    .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, NoopSpace.m).padding(.vertical, 12)
        .background(LinearGradient(colors: [NoopHTMLColor.gold.opacity(0.14), .clear], startPoint: .leading, endPoint: .trailing))
        .accessibilityElement(children: .combine)
    }

    private var swapFooter: some View {
        VStack(spacing: 0) {
            Rectangle().fill(NoopHTMLColor.border).frame(height: 0.5)
            Button { swapping = true } label: {
                HStack(spacing: 6) {
                    Image(systemName: "arrow.triangle.2.circlepath").font(.system(size: 12, weight: .bold))
                    Text("Swap one quest").font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold))
                    Spacer(minLength: 0)
                    Text("1 swap this week").font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.muted)
                }
                .foregroundStyle(NoopHTMLColor.inkSoft)
                .padding(.horizontal, NoopSpace.m).frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(NoopHTMLPressStyle())
        }
    }
}

struct NoopQuestRow: View {
    let reading: NoopGoalsStore.QuestReading

    var body: some View {
        let q = reading.quest
        let tone = NoopQuestText.colour(q.tier)
        let near = !reading.complete && NoopQuestText.oneStepLeft(reading)
        HStack(spacing: 12) {
            NoopQuestMedal(tier: q.tier, area: q.area, complete: reading.complete, size: 42)
            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(NoopQuestText.title(q))
                        .font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold))
                        .foregroundStyle(reading.complete ? NoopHTMLColor.inkSoft : NoopHTMLColor.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.07))
                        Capsule().fill(LinearGradient(colors: [tone.opacity(0.75), tone], startPoint: .leading, endPoint: .trailing))
                            .frame(width: reading.fraction > 0 ? max(6, geo.size.width * reading.fraction) : 0)
                    }
                }
                .frame(height: 5)
                .noopAnimation(NoopMotion.swap, value: reading.fraction)
                Text(NoopQuestText.status(reading))
                    .font(NoopHTMLFont.sans(NoopType.caption, weight: near ? .semibold : .regular))
                    .foregroundStyle(reading.complete ? NoopHTMLColor.green : near ? NoopHTMLColor.amber : NoopHTMLColor.copy)
                    .monospacedDigit()
                    .contentTransition(.numericText(value: reading.done))
                    .fixedSize(horizontal: false, vertical: true)
            }
            if NoopGoalsStore.shared.streaksOn {
            NoopChestArt(tier: NoopGoalsStore.chestTier(q.tier), size: 30)
                .frame(width: 34, height: 34)
                .saturation(reading.complete ? 1 : 0.15)
                .opacity(reading.complete ? 1 : 0.55)
                .overlay(alignment: .bottomTrailing) {
                    if reading.complete {
                        Image(systemName: "checkmark.circle.fill").font(.system(size: 13, weight: .bold))
                            .foregroundStyle(NoopHTMLColor.green).background(Circle().fill(NoopHTMLColor.card))
                            .offset(x: 3, y: 3)
                    }
                }
            }
        }
        .padding(.horizontal, NoopSpace.m).padding(.vertical, 13)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(NoopQuestText.medal(q.tier)) quest. \(NoopQuestText.title(q)). \(NoopQuestText.status(reading)).")
    }
}

struct NoopQuestMedal: View {
    let tier: WeeklyQuests.Tier
    let area: WeeklyQuests.Area?
    let complete: Bool
    var size: CGFloat = 42

    var body: some View {
        let tone = NoopQuestText.colour(tier)
        ZStack {
            Circle().fill(complete
                          ? AnyShapeStyle(LinearGradient(colors: [tone, tone.opacity(0.62)], startPoint: .topLeading, endPoint: .bottomTrailing))
                          : AnyShapeStyle(tone.opacity(0.13)))
            Circle().strokeBorder(tone.opacity(complete ? 0.9 : 0.45), lineWidth: size * 0.045)
            Image(systemName: complete || area == nil ? "checkmark" : NoopQuestText.symbol(area!))
                .font(.system(size: size * 0.4, weight: .bold))
                .foregroundStyle(complete ? NoopHTMLColor.canvas : tone)
                .contentTransition(.symbolEffect(.replace))
        }
        .frame(width: size, height: size)
        .shadow(color: complete ? tone.opacity(0.45) : .clear, radius: size * 0.18)
        .accessibilityHidden(true)
    }
}

enum NoopQuestText {
    static func medal(_ t: WeeklyQuests.Tier) -> String {
        switch t {
        case .bronze: "Bronze"
        case .silver: "Silver"
        case .gold: "Gold"
        }
    }

    static func colour(_ t: WeeklyQuests.Tier) -> Color {
        switch t {
        case .bronze: Color(hex: 0xD08B57)
        case .silver: Color(hex: 0xC5D0DB)
        case .gold: NoopHTMLColor.gold
        }
    }

    static func symbol(_ a: WeeklyQuests.Area) -> String {
        switch a {
        case .move: "figure.run"
        case .strength: "dumbbell.fill"
        case .sleep: "moon.stars.fill"
        case .recover: "leaf.fill"
        case .hydrate: "drop.fill"
        }
    }

    static func title(_ q: WeeklyQuests.Quest) -> String {
        let n = Int(q.target.rounded())
        switch q.kind {
        case .sessions: return n == 1 ? String(localized: "Train once") : String(localized: "Train \(n) times")
        case .minutes: return String(localized: "Train for \(NoopGoalsText.amount(q.target, .time))")
        case let .distance(sport): return "\(verb(sport)) \(NoopGoalsText.amount(q.target, .distance))"
        case .lifts: return n == 1 ? String(localized: "Lift once") : String(localized: "Lift \(n) times")
        case let .earlyNights(by): return String(localized: "Asleep by \(clock(by)) on \(nights(n))")
        case let .longNights(minutes): return String(localized: "Sleep \(NoopGoalsText.amount(Double(minutes * 60), .time)) on \(nights(n))")
        case let .stepDays(steps): return String(localized: "\(steps.formatted()) steps on \(n == 1 ? "1 day" : "\(n) days")")
        case .easyAfterHard: return n == 1 ? String(localized: "Follow a hard day with an easy one") : String(localized: "Follow \(n) hard days with easy ones")
        case .waterDays: return n == 1 ? String(localized: "Hit your water on 1 day") : String(localized: "Hit your water on \(n) days")
        }
    }

    @MainActor static func status(_ r: NoopGoalsStore.QuestReading) -> String {
        let q = r.quest
        if r.complete {
            return NoopGoalsStore.shared.streaksOn ? String(localized: "Done. The \(medal(q.tier).lowercased()) chest is yours.") : "Done."
        }
        let progress = String(localized: "\(amount(r.done, q.kind)) of \(amount(q.target, q.kind))")
        if q.eased { return String(localized: "\(progress) · eased, your body asked for rest") }
        if oneStepLeft(r) { return "\(progress) · \(remainingLine(r))" }
        if q.comeback { return String(localized: "\(progress) · back to your usual") }
        return progress
    }

    static func oneStepLeft(_ r: NoopGoalsStore.QuestReading) -> Bool {
        let left = r.quest.target - r.done

        guard r.done > 0 else { return false }
        switch r.quest.kind {
        case .minutes, .distance: return left > 0 && left <= r.quest.target * 0.15
        default: return left > 0 && left <= 1
        }
    }

    private static func remainingLine(_ r: NoopGoalsStore.QuestReading) -> String {
        let left = r.quest.target - r.done
        switch r.quest.kind {
        case .sessions: return "one more session"
        case .lifts: return "one more lift"
        case .minutes: return String(localized: "\(NoopGoalsText.amount(left, .time)) to go")
        case .distance: return String(localized: "\(NoopGoalsText.amount(left, .distance)) to go")
        case .earlyNights, .longNights: return "one more night"
        case .stepDays: return "one more day"
        case .easyAfterHard: return "one more easy day"
        case .waterDays: return "one more water day"
        }
    }

    private static func amount(_ v: Double, _ k: WeeklyQuests.Kind) -> String {
        switch k {
        case .minutes: NoopGoalsText.amount(v, .time)
        case .distance: NoopGoalsText.amount(v, .distance)
        default: "\(Int(v.rounded()))"
        }
    }

    private static func nights(_ n: Int) -> String { n == 1 ? String(localized: "1 night") : String(localized: "\(n) nights") }

    static func clock(_ minuteAfterSix: Int) -> String {
        let cal = Calendar.current
        let six = cal.date(bySettingHour: 18, minute: 0, second: 0, of: Date()) ?? Date()
        return six.addingTimeInterval(TimeInterval(minuteAfterSix * 60)).formatted(.dateTime.hour().minute())
    }

    private static func verb(_ sport: String) -> String {
        switch sport {
        case "Running": "Run"
        case "Cycling": String(localized: "Ride")
        case "Walking": String(localized: "Walk")
        case "Swimming": String(localized: "Swim")
        case "Hiking": String(localized: "Hike")
        case "Rowing": String(localized: "Row")
        default: sport
        }
    }
}
#endif
