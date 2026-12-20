import SwiftUI
import WhoopStore
import StrandAnalytics

enum NoopIntakeTone {

    static let food = NoopHTMLColor.aqua

    static let water = Color(hex: 0x3FD2F0)
    static let caffeine = Color(hex: 0xF0B45E)
    static let alcohol = Color(hex: 0xF27BA5)
    static let supplements = Color(hex: 0x5FE3A6)
    static let nights = Color(hex: 0x8E9BFF)

    static let fasting = Color(hex: 0xB58CFF)

    static let detox = Color(hex: 0x8BE07A)
}

struct NoopIntakeHeader: View {
    let symbol: String
    let tint: Color
    let title: String
    var detail: String? = nil
    var chevron = true

    var body: some View {
        HStack(spacing: 10) {
            NoopGlossDisc(symbol: symbol, tint: tint, size: 30)
            Text(title.noopLocalized).font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink)
                .lineLimit(1)
            Spacer(minLength: 4)
            if let detail {
                Text(detail).font(NoopHTMLFont.sans(NoopType.caption, weight: .medium)).foregroundStyle(NoopHTMLColor.muted)
                    .lineLimit(1)
            }
            if chevron {
                Image(systemName: "chevron.right").font(NoopHTMLFont.sans(NoopType.eyebrow, weight: .bold))
                    .foregroundStyle(NoopHTMLColor.chevronDim)
            }
        }
    }
}

struct NoopIntakeCard<Content: View>: View {
    let tint: Color
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: NoopSpace.s) { content }
            .padding(NoopSpace.cardPadding)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .modifier(NoopPremiumSurface(tint: tint))
    }
}

struct NoopIntakeRingsSlot: View {
    let score: Int?
    var scoreWord = ""
    let kcalLeft: Double
    let kcalFraction: Double
    let proteinLeft: Double
    let proteinFraction: Double
    let waterMl: Double
    let waterGoal: Double
    let caffeineMg: Double?
    let stacks: (taken: Int, total: Int)
    let drawn: Bool

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 14) {
                if let score {
                    NoopIntakeRing(value: "\(score)", word: scoreWord, label: "Food score",
                                   fraction: Double(score) / 100, tint: NoopRingTone.score, drawn: drawn, dial: true)
                }
                NoopIntakeRing(value: Int(abs(kcalLeft).rounded()).formatted(), word: kcalLeft >= 0 ? String(localized: "left") : String(localized: "over"),
                               label: "Calories", fraction: kcalFraction, tint: NoopRingTone.calories, drawn: drawn)
                NoopIntakeRing(value: String(localized: "\(Int(abs(proteinLeft).rounded()))g"), word: proteinLeft > 0 ? String(localized: "left") : String(localized: "met"),
                               label: "Protein", fraction: proteinFraction, tint: NoopMacroTone.color(.protein), drawn: drawn)
                NoopIntakeRing(value: String(localized: "\((waterMl / 1000).formatted(.number.precision(.fractionLength(1))))L"),
                               word: String(localized: "of \((waterGoal / 1000).formatted(.number.precision(.fractionLength(1))))"),
                               label: "Water", fraction: waterGoal > 0 ? waterMl / waterGoal : 0, tint: NoopRingTone.water, drawn: drawn)
                if let caffeineMg {
                    NoopIntakeRing(value: "\(Int(caffeineMg.rounded()))", word: "mg", label: "Caffeine",
                                   fraction: min(1, caffeineMg / 400), tint: NoopIntakeTone.caffeine, drawn: drawn)
                }
                if stacks.total > 0 {
                    NoopIntakeRing(value: "\(stacks.taken)/\(stacks.total)", word: String(localized: "taken"), label: String(localized: "Supplements"),
                                   fraction: Double(stacks.taken) / Double(stacks.total), tint: NoopIntakeTone.supplements, drawn: drawn)
                }
            }
            .padding(.horizontal, NoopSpace.gutter)
            .padding(.vertical, 6)
        }
        .padding(.horizontal, -NoopSpace.gutter)
    }
}

struct NoopIntakeFoodSlot: View {
    let eaten: Nutrients
    let targets: NutritionTargets
    let foods: [(entry: LogEntryRow, food: FoodLogRow)]
    let drawn: Bool

    var complete: Bool? = nil
    var markComplete: ((Bool) -> Void)? = nil
    let add: () -> Void
    let timeline: () -> Void

    private var kcal: Double { eaten[.energy] ?? eaten.energyFromMacros }

    var body: some View {
        Button(action: foods.isEmpty ? add : timeline) {
            NoopIntakeCard(tint: NoopIntakeTone.food) {
                NoopIntakeHeader(symbol: "fork.knife", tint: NoopIntakeTone.food, title: "Food",
                                 detail: foods.isEmpty ? nil : mealsLine)
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(Int(abs(targets.calories - kcal).rounded()).formatted())
                        .font(NoopHTMLFont.outfit200(52)).tracking(-1.8)
                        .foregroundStyle(LinearGradient(colors: [.white, Color.white.opacity(0.72)], startPoint: .top, endPoint: .bottom))
                        .monospacedDigit()
                        .contentTransition(.numericText(value: kcal))
                    Text(kcal <= targets.calories ? "kcal left of \(Int(targets.calories).formatted())" : "kcal over \(Int(targets.calories).formatted())")
                        .font(NoopHTMLFont.sans(NoopType.footnote))
                        .foregroundStyle(kcal <= targets.calories ? NoopHTMLColor.copy : NoopHTMLColor.warm)
                        .lineLimit(1).minimumScaleFactor(0.8)
                }
                HStack(spacing: NoopSpace.s) {
                    ForEach(Nutrient.macros, id: \.self) { n in macro(n) }
                }
                Rectangle().fill(NoopHTMLColor.border).frame(height: 1)
                if foods.isEmpty {
                    HStack {
                        Text("Nothing logged yet").font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
                        Spacer()
                        Label("Add food", systemImage: "plus").font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold))
                            .foregroundStyle(NoopIntakeTone.food)
                    }
                } else {
                    HStack(spacing: 8) {
                        HStack(spacing: -6) {
                            ForEach(Array(foods.suffix(4).enumerated()), id: \.offset) { _, item in
                                NoopFoodGroupTile(name: item.food.name, size: 26)
                                    .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.control, style: .continuous))
                            }
                        }
                        if let last = foods.compactMap(\.entry.start).max() {
                            Text("Last at \(Date(timeIntervalSince1970: TimeInterval(last)).formatted(date: .omitted, time: .shortened))")
                                .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 4)
                        Text("See on Timeline").font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold))
                            .foregroundStyle(NoopIntakeTone.food).lineLimit(1)
                    }
                    if let markComplete { completeRow(markComplete) }
                }
            }
        }
        .buttonStyle(NoopHTMLPressStyle())
    }

    private func completeRow(_ mark: @escaping (Bool) -> Void) -> some View {
        let on = complete == true
        return Button {
            NoopHaptics.play(on ? .cancel : .save)
            mark(!on)
        } label: {
            HStack(spacing: 10) {
                Image(systemName: on ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(on ? NoopIntakeTone.food : NoopHTMLColor.muted)
                    .contentTransition(.symbolEffect(.replace))
                VStack(alignment: .leading, spacing: 2) {
                    Text("I logged everything I ate").font(NoopHTMLFont.sans(NoopType.footnote, weight: .medium))
                        .foregroundStyle(NoopHTMLColor.ink)
                    Text(on ? "This day counts for your maintenance" : "Only full days measure your maintenance")
                        .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
                }
                Spacer(minLength: 0)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(NoopHTMLPressStyle())
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private var mealsLine: String {
        let meals = Set(foods.map { FoodLog.mealName(at: Date(timeIntervalSince1970: TimeInterval($0.entry.start ?? $0.entry.createdAt))) }).count
        return meals == 1 ? String(localized: "1 meal") : String(localized: "\(meals) meals")
    }

    private func macro(_ n: Nutrient) -> some View {
        let v = eaten[n] ?? 0, goal = max(1, targets.target(n) ?? 1)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text("\(Int(v.rounded()))").font(NoopHTMLFont.outfit(NoopType.title3, weight: .medium)).foregroundStyle(NoopHTMLColor.ink)
                    .contentTransition(.numericText(value: v))
                Text("/\(Int(goal.rounded())) g").font(NoopHTMLFont.sans(NoopType.eyebrow)).foregroundStyle(NoopHTMLColor.muted)
            }
            .monospacedDigit()
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.07))
                    Capsule().fill(NoopMacroTone.color(n)).frame(width: geo.size.width * (drawn ? min(1, v / goal) : 0))
                }
            }
            .frame(height: 5)
            Text(NoopMacroTone.name(n).noopLocalized).font(NoopHTMLFont.sans(NoopType.eyebrow, weight: .medium)).foregroundStyle(NoopHTMLColor.copy)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct NoopIntakeWaterSlot: View {

    @Environment(\.noopVisits) private var visits
    let day: String
    let goalMl: Double
    let open: () -> Void
    @Environment(Repository.self) private var repo
    @State private var totalMl: Double = 0
    @State private var drawn = false

    var body: some View {
        Button(action: open) {
            NoopIntakeCard(tint: NoopIntakeTone.water) {
                NoopIntakeHeader(symbol: "drop.fill", tint: NoopIntakeTone.water, title: "Water")
                HStack(alignment: .bottom, spacing: NoopSpace.s) {
                    ZStack(alignment: .bottom) {
                        NoopTumblerShape().fill(Color.white.opacity(0.06))
                        NoopTumblerShape()
                            .fill(LinearGradient(colors: [NoopHTMLColor.blueLight, NoopIntakeTone.water], startPoint: .top, endPoint: .bottom))
                            .mask(alignment: .bottom) { Rectangle().frame(height: 58 * (drawn ? fraction : 0)) }
                        NoopTumblerShape().stroke(Color.white.opacity(0.25), lineWidth: 1)
                    }
                    .frame(width: 44, height: 58)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(String(localized: "\(liters(totalMl)) L")).font(NoopHTMLFont.outfit(NoopType.title2, weight: .medium)).foregroundStyle(NoopHTMLColor.ink)
                            .monospacedDigit().contentTransition(.numericText(value: totalMl)).lineLimit(1).minimumScaleFactor(0.7)
                        Text("of \(liters(goalMl)) L").font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.muted)
                    }
                }
                HStack(spacing: 6) {
                    ForEach([250, 500], id: \.self) { ml in
                        Button { pour(ml) } label: {
                            Text("+\(ml)").font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold)).foregroundStyle(NoopHTMLColor.blueLight)
                                .frame(maxWidth: .infinity).frame(height: 36)
                                .background(NoopIntakeTone.water.opacity(0.16), in: Capsule())
                        }
                        .buttonStyle(NoopHTMLPressStyle())
                        .accessibilityLabel("Add \(ml) millilitres")
                    }
                }
            }
        }
        .buttonStyle(NoopHTMLPressStyle())
        .task(id: "\(day)-\(visits)") { await reload() }
        .sensoryFeedback(.impact(weight: .light), trigger: totalMl)
    }

    private var fraction: Double { goalMl > 0 ? min(1, totalMl / goalMl) : 0 }
    private func liters(_ ml: Double) -> String { (ml / 1000).formatted(.number.precision(.fractionLength(1))) }

    private func reload() async {
        let total = await repo.hydrationCountedTotal(day: day)
        if drawn {
            noopWithAnimation(NoopMotion.glide) { totalMl = total }
        } else {
            var still = Transaction(); still.disablesAnimations = true
            withTransaction(still) { totalMl = total; drawn = true }
        }
    }

    private func pour(_ ml: Int) {
        noopWithAnimation(NoopMotion.glide) { totalMl += Double(ml) }
        Task {
            _ = await repo.addLogEntry(item: "water", day: day, start: Int(Date().timeIntervalSince1970),
                                       amount: Double(ml), unit: "ml", source: .tap)
            await reload()
        }
    }
}

struct NoopIntakeAlcoholSlot: View {
    let drinks: Int
    let dryDays: Int
    let finding: String?

    var body: some View {
        NoopIntakeCard(tint: NoopIntakeTone.alcohol) {
            NoopIntakeHeader(symbol: "wineglass.fill", tint: NoopIntakeTone.alcohol, title: "Alcohol", chevron: false)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("\(drinks)").font(NoopHTMLFont.outfit(NoopType.title1, weight: .medium)).foregroundStyle(NoopHTMLColor.ink)
                    .contentTransition(.numericText(value: Double(drinks)))
                Text(drinks == 1 ? "drink" : "drinks").font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.muted)
            }
            Text(line).font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
    }

    private var line: String {
        if let finding { return finding }
        if drinks > 0 { return String(localized: "Logged today. Tonight's sleep will show what it did.") }
        if dryDays >= 2 { return String(localized: "Dry for \(dryDays) days.") }
        return String(localized: "None logged today.")
    }
}

struct NoopIntakeCaffeineSlot: View {

    let doses: [(hour: Double, mg: Double)]

    let unknown: Int
    let wake: Int
    let bedtime: Int
    let drawn: Bool

    private var cutoffMinute: Int { ((bedtime - LogTimeline.lateCaffeineLead) % 1440 + 1440) % 1440 }
    private var nowHour: Double {
        let c = Calendar.current.dateComponents([.hour, .minute], from: Date())
        return Double(c.hour ?? 0) + Double(c.minute ?? 0) / 60
    }

    private var bedHour: Double { Double(bedtime < wake ? bedtime + 1440 : bedtime) / 60 }
    private var total: Double { doses.reduce(0) { $0 + $1.mg } }
    private var atBed: Double {
        CaffeineDecay.totalRemainingMg(doses.map { (doseMg: $0.mg, hoursElapsed: max(0, bedHour - $0.hour)) })
    }

    var body: some View {
        NoopIntakeCard(tint: NoopIntakeTone.caffeine) {
            NoopIntakeHeader(symbol: "cup.and.saucer.fill", tint: NoopIntakeTone.caffeine, title: "Caffeine",
                             detail: countLine, chevron: false)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("\(Int(total.rounded()))").font(NoopHTMLFont.outfit(NoopType.title1, weight: .medium)).foregroundStyle(NoopHTMLColor.ink)
                    .monospacedDigit()
                Text("mg today").font(NoopHTMLFont.sans(NoopType.footnote)).foregroundStyle(NoopHTMLColor.copy)
                Spacer(minLength: 4)
                Label("Last by \(clock(cutoffMinute))", systemImage: "clock")
                    .font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold)).foregroundStyle(NoopIntakeTone.caffeine)
                    .lineLimit(1).minimumScaleFactor(0.8)
            }
            if !doses.isEmpty {
                NoopCaffeineCurve(doses: doses, now: min(bedHour, max(Double(wake) / 60, nowHour)), cutoff: Double(cutoffMinute) / 60,
                                  bedtime: bedHour, tint: NoopIntakeTone.caffeine, drawn: drawn, start: Double(wake) / 60)
                    .frame(height: 96)
                HStack {
                    Text(clock(wake)); Spacer(); Text("Bed \(clock(bedtime))")
                }
                .font(NoopHTMLFont.sans(NoopType.eyebrow)).foregroundStyle(NoopHTMLColor.muted)
                Text(atBed < 50 ? String(localized: "About \(Int(atBed.rounded())) mg will be left at bedtime. Under 50 mg leaves deep sleep alone.")
                                : String(localized: "About \(Int(atBed.rounded())) mg will still be in you at bedtime: enough to cut into deep sleep."))
                    .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text(unknown > 0 ? "Add an amount to a drink to see how long it stays with you."
                                 : "Your coffee, tea and energy drinks show here, with what is left by bedtime.")
                    .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var countLine: String? {
        let n = doses.count + unknown
        guard n > 0 else { return nil }
        return n == 1 ? String(localized: "1 drink") : String(localized: "\(n) drinks")
    }

    private func clock(_ minute: Int) -> String {
        var d = DateComponents(); d.hour = (minute / 60) % 24; d.minute = minute % 60
        return (Calendar.current.date(from: d) ?? Date()).formatted(date: .omitted, time: .shortened)
    }
}

struct NoopIntakeStacksSlot: View {

    @Environment(\.noopVisits) private var visits
    var navigation: NoopNavigation
    @Environment(Repository.self) private var repo
    @ObservedObject private var stacks = NoopStacksStore.shared
    @State private var editing = false

    var body: some View {
        NoopIntakeCard(tint: NoopIntakeTone.supplements) {
            Button { editing = true } label: {
                NoopIntakeHeader(symbol: "pills.fill", tint: NoopIntakeTone.supplements, title: "Supplements",
                                 detail: stacks.items.isEmpty ? nil : String(localized: "\(stacks.takenCount) of \(stacks.items.count)"))
            }
            .buttonStyle(NoopPlainHitStyle())
            if stacks.items.isEmpty {
                Text("Set up your stack once; tick each one off as you take it.")
                    .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
            } else {
                ForEach(stacks.items) { item in
                    let taken = stacks.taken(item)
                    Button { Task { await stacks.toggle(item, repo: repo, navigation: navigation) } } label: {
                        HStack(spacing: NoopSpace.s) {
                            Image(systemName: taken ? "checkmark.circle.fill" : "circle")
                                .font(NoopHTMLFont.sans(NoopType.body, weight: .medium))
                                .foregroundStyle(taken ? NoopIntakeTone.supplements : NoopHTMLColor.chevronDim)
                                .contentTransition(.symbolEffect(.replace))
                            Text(item.name.noopLocalized).font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold))
                                .foregroundStyle(taken ? NoopHTMLColor.ink : NoopHTMLColor.inkSoft).lineLimit(1)
                            if !item.dose.isEmpty {
                                Text(item.dose).font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.muted).lineLimit(1)
                            }
                            Spacer(minLength: 4)
                            Text(taken ? takenTime(item) : item.slot.title.noopLocalized)
                                .font(NoopHTMLFont.sans(NoopType.caption))
                                .foregroundStyle(taken ? NoopHTMLColor.muted : NoopIntakeTone.supplements)
                        }
                        .frame(minHeight: 40)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(NoopPlainHitStyle())
                    .sensoryFeedback(.selection, trigger: taken)
                }
            }
        }
        .task(id: visits) { await stacks.reload(repo: repo) }
        .sheet(isPresented: $editing) { NoopStacksSheet(navigation: navigation).noopSheet() }
    }

    private func takenTime(_ item: NoopStacksStore.Item) -> String {
        guard let ts = stacks.takenRows.first(where: { $0.item == item.item })?.start else { return "" }
        return Date(timeIntervalSince1970: TimeInterval(ts)).formatted(date: .omitted, time: .shortened)
    }
}

struct NoopIntakeNightsSlot: View {
    let report: FoodBodyReport

    var body: some View {
        NoopIntakeCard(tint: NoopIntakeTone.nights) {
            NoopIntakeHeader(symbol: "moon.stars.fill", tint: NoopIntakeTone.nights, title: "What moves your nights", chevron: false)
            if report.isLearning {
                Text("Log full days and Aura compares them with your sleep, HRV and recovery.")
                    .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: NoopSpace.s) {
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.white.opacity(0.08))
                            Capsule().fill(NoopIntakeTone.nights)
                                .frame(width: geo.size.width * min(1, Double(report.pairedDays) / Double(FoodBodyEngine.daysNeeded)))
                        }
                    }
                    .frame(height: 6)
                    Text("\(report.pairedDays) of \(FoodBodyEngine.daysNeeded) nights").font(NoopHTMLFont.sans(NoopType.caption))
                        .foregroundStyle(NoopHTMLColor.muted).monospacedDigit().fixedSize()
                }
            } else if report.findings.isEmpty {
                Text("Nothing you eat moves your nights yet, across \(report.pairedDays) logged days.")
                    .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
            } else {
                ForEach(Array(report.findings.prefix(4).enumerated()), id: \.offset) { _, f in
                    HStack(alignment: .firstTextBaseline) {
                        Text(f.habit.title.noopLocalized).font(NoopHTMLFont.sans(NoopType.footnote)).foregroundStyle(NoopHTMLColor.ink)
                        Spacer(minLength: 8)
                        Text(f.change.noopLocalized).font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold))
                            .foregroundStyle(f.effect.delta > 0 ? NoopIntakeTone.supplements : NoopIntakeTone.caffeine)
                            .multilineTextAlignment(.trailing)
                    }
                    .frame(minHeight: 30)
                }
            }
        }
    }
}

struct NoopIntakeRing: View {
    let value: String
    let word: String
    let label: String
    let fraction: Double
    let tint: Color
    let drawn: Bool

    var size: CGFloat = 76

    var dial = false

    var look: NoopRingLook? = nil

    private var line: CGFloat { size < 70 ? 5.5 : 7 }

    static let sweep = 300.0

    private var inset: CGFloat { size * 0.12 }

    static func shades(_ tint: Color) -> (start: Color, end: Color) {
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(tint).getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        let wrap = { (x: CGFloat) in x - floor(x) }
        return (Color(hue: wrap(h - 0.04), saturation: s * 0.72, brightness: min(1, b * 1.16)),
                Color(hue: wrap(h + 0.025), saturation: min(1, s * 1.1), brightness: b * 0.9))
    }

    var body: some View {
        let fill = drawn ? min(1, max(0, fraction)) : 0
        let shades = Self.shades(tint)
        VStack(spacing: 8) {
            ZStack {

                Circle()
                    .fill(LinearGradient(colors: [Color.white.opacity(0.085), Color.white.opacity(0.03)],
                                         startPoint: .top, endPoint: .bottom))
                    .overlay(Circle().strokeBorder(LinearGradient(colors: [Color.white.opacity(0.12), Color.white.opacity(0.0)],
                                                                  startPoint: .top, endPoint: .bottom), lineWidth: 0.75))
                    .shadow(color: .black.opacity(0.45), radius: 6, y: 3)
                Group {
                    if let look {
                        Circle().stroke(look.track, lineWidth: line)
                        if fill > 0 {
                            Circle()
                                .trim(from: 0, to: fill)
                                .stroke(AngularGradient(colors: look.arc, center: .center, startAngle: .degrees(-8),
                                                        endAngle: .degrees(360 * max(0.01, fill))),
                                        style: StrokeStyle(lineWidth: line, lineCap: .round))
                                .rotationEffect(.degrees(-90))
                                .shadow(color: (look.arc.last ?? tint).opacity(look.glow), radius: 5)
                        }
                    } else if dial {
                        NoopRingDial(fill: fill, start: shades.start, end: shades.end, tick: line)
                            .padding(-inset * 0.45)
                    } else {

                        let sweep = Self.sweep / 360
                        Circle().trim(from: 0, to: sweep)
                            .stroke(Color.white.opacity(0.07), style: StrokeStyle(lineWidth: line, lineCap: .round))
                            .rotationEffect(.degrees(90 + (360 - Self.sweep) / 2))
                        if fill > 0 {
                            Circle()
                                .trim(from: 0, to: fill * sweep)

                                .stroke(AngularGradient(colors: [shades.start, shades.end], center: .center,
                                                        startAngle: .degrees(-10), endAngle: .degrees(Self.sweep * max(0.01, fill))),
                                        style: StrokeStyle(lineWidth: line, lineCap: .round))
                                .rotationEffect(.degrees(90 + (360 - Self.sweep) / 2))
                                .shadow(color: shades.end.opacity(0.5), radius: 5)
                        }
                    }
                }
                .padding(inset)
                VStack(spacing: 0) {
                    Text(value).font(NoopHTMLFont.outfit(size < 70 ? NoopType.footnote : NoopType.subhead, weight: .semibold))
                        .foregroundStyle(NoopHTMLColor.ink)
                        .lineLimit(1).minimumScaleFactor(0.7)
                    if !word.isEmpty {
                        Text(word.noopLocalized).font(NoopHTMLFont.sans(11, weight: .medium)).foregroundStyle(dial ? AnyShapeStyle(shades.start) : AnyShapeStyle(NoopHTMLColor.muted))
                            .lineLimit(1).minimumScaleFactor(0.8)
                    }
                }
                .multilineTextAlignment(.center)
                .padding(.horizontal, inset + line + 2)
            }
            .frame(width: size, height: size)
            Text(label.noopLocalized).font(NoopHTMLFont.sans(NoopType.caption, weight: .medium)).foregroundStyle(NoopHTMLColor.copy)
        }
    }
}

struct NoopRingDial: View {
    let fill: Double
    let start: Color
    let end: Color
    let tick: CGFloat

    private let sweep = 300.0
    private var count: Int { 64 }

    var body: some View {
        GeometryReader { geo in
            let r = min(geo.size.width, geo.size.height) / 2
            let length = max(4, r * 0.17)
            ZStack {
                ForEach(0..<count, id: \.self) { i in
                    let at = Double(i) / Double(count - 1)
                    let lit = fill > 0 && at <= fill
                    Capsule()
                        .fill(lit ? Self.mix(start, end, at / max(fill, 0.01)) : Color.white.opacity(0.09))
                        .frame(width: r > 30 ? 1.5 : 1.1, height: length)
                        .offset(y: -(r - length / 2))
                        .rotationEffect(.degrees(180 + (360 - sweep) / 2 + sweep * at))
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .shadow(color: end.opacity(0.35), radius: 3)
        }
    }

    static func mix(_ a: Color, _ b: Color, _ t: Double) -> Color {
        let ua = UIColor(a), ub = UIColor(b)
        var (r1, g1, b1, a1): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
        var (r2, g2, b2, a2): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
        ua.getRed(&r1, green: &g1, blue: &b1, alpha: &a1); ub.getRed(&r2, green: &g2, blue: &b2, alpha: &a2)
        let k = CGFloat(min(1, max(0, t)))
        return Color(red: r1 + (r2 - r1) * k, green: g1 + (g2 - g1) * k, blue: b1 + (b2 - b1) * k)
    }
}

struct NoopRingLook {
    let track: Color
    let arc: [Color]
    var glow = 0.4

    @MainActor static func of(_ metric: NoopRingMetric, recovery: Double?, style: NoopRingStyle?) -> NoopRingLook? {
        guard let style else { return nil }
        switch style {
        case .dials:
            let colour: Color
            switch metric {
            case .recovery:
                let r = recovery ?? 0
                colour = r >= 67 ? Color(hex: 0x16EC06) : r >= 34 ? Color(hex: 0xFFDE00) : Color(hex: 0xFF0026)
            case .sleep: colour = Color(hex: 0x7FA6C4)
            case .strain: colour = Color(hex: 0x0093E7)
            }
            return NoopRingLook(track: Color(hex: 0x32383D), arc: [colour, colour], glow: 0)
        case .donuts:
            let pair: [Color]
            switch metric {
            case .recovery: pair = [Color(hex: 0xE6F27A), Color(hex: 0x9BD93A)]
            case .sleep: pair = [Color(hex: 0xB7C8FF), Color(hex: 0x5B52E0)]
            case .strain: pair = [Color(hex: 0xFFE3A3), Color(hex: 0xF5B451)]
            }
            return NoopRingLook(track: Color.black.opacity(0.32), arc: pair, glow: 0.6)
        case .gyro:
            let c: Color
            switch metric {
            case .recovery: c = Color(hex: 0x3DE6A5)
            case .strain: c = Color(hex: 0xFF9F5A)
            case .sleep: c = Color(hex: 0x8F9BFF)
            }
            return NoopRingLook(track: Color.white.opacity(0.07), arc: [c.opacity(0.7), c])
        case .living, .segmented:
            switch metric {
            case .recovery: return NoopRingLook(track: Color.white.opacity(0.06), arc: [Color(hex: 0x1FC98A), NoopRingValues.recoveryColor])
            case .strain: return NoopRingLook(track: Color.white.opacity(0.06), arc: [NoopRingValues.strainCool, NoopRingValues.strainHot])
            case .sleep: return NoopRingLook(track: Color.white.opacity(0.06), arc: [Color(hex: 0x6F7BFF), NoopRingValues.sleepColor])
            }
        }
    }
}

enum NoopRingTone {
    static let calories = Color(hex: 0xFF8A3D)
    static var water: Color { NoopIntakeTone.water }
    static let score = Color(hex: 0xB78CFF)
}

struct NoopTumblerShape: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        let inset = r.width * 0.14
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX - inset, y: r.maxY - 4))
        p.addQuadCurve(to: CGPoint(x: r.maxX - inset - 4, y: r.maxY), control: CGPoint(x: r.maxX - inset, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX + inset + 4, y: r.maxY))
        p.addQuadCurve(to: CGPoint(x: r.minX + inset, y: r.maxY - 4), control: CGPoint(x: r.minX + inset, y: r.maxY))
        p.closeSubpath()
        return p
    }
}

struct NoopCaffeineCurve: View {
    let doses: [(hour: Double, mg: Double)]
    let now: Double
    let cutoff: Double
    let bedtime: Double
    let tint: Color
    let drawn: Bool

    var start = 7.0

    private func level(_ h: Double) -> Double {
        doses.reduce(0) { sum, d in
            guard h > d.hour else { return sum }
            let t = h - d.hour
            let rise = min(1, t / 0.75)
            return sum + d.mg * rise * pow(0.5, max(0, t - 0.75) / 5)
        }
    }

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            let span = bedtime - start
            var peak = 0.0
            let _ = { var h = start; while h <= bedtime { peak = max(peak, level(h)); h += 0.25 } }()
            let top = max(150, peak * 1.25)
            let x = { (hour: Double) in CGFloat((hour - start) / span) * w }
            let y = { (mg: Double) in h - CGFloat(mg / top) * h }
            let curve = Path { p in
                p.move(to: CGPoint(x: 0, y: h))
                var hour = start
                while hour <= bedtime { p.addLine(to: CGPoint(x: x(hour), y: y(level(hour)))); hour += 0.1 }
                p.addLine(to: CGPoint(x: w, y: h))
                p.closeSubpath()
            }
            ZStack(alignment: .topLeading) {

                curve.fill(LinearGradient(colors: [tint.opacity(0.18), tint.opacity(0.03)], startPoint: .top, endPoint: .bottom))
                curve.fill(LinearGradient(colors: [tint.opacity(0.55), tint.opacity(0.12)], startPoint: .top, endPoint: .bottom))
                    .mask(alignment: .leading) { Rectangle().frame(width: drawn ? x(now) : 0) }

                let edge = Path { p in
                    var hour = start
                    p.move(to: CGPoint(x: 0, y: y(level(hour))))
                    while hour <= bedtime { p.addLine(to: CGPoint(x: x(hour), y: y(level(hour)))); hour += 0.1 }
                }
                edge.stroke(tint.opacity(0.35), style: StrokeStyle(lineWidth: 1.5, lineJoin: .round, dash: [2, 3]))
                edge.stroke(tint, style: StrokeStyle(lineWidth: 2, lineJoin: .round))
                    .shadow(color: tint.opacity(0.7), radius: 5)
                    .mask(alignment: .leading) { Rectangle().frame(width: drawn ? x(now) : 0) }

                Path { p in p.move(to: CGPoint(x: 0, y: y(50))); p.addLine(to: CGPoint(x: w, y: y(50))) }
                    .stroke(Color.white.opacity(0.18), style: StrokeStyle(lineWidth: 1, dash: [3, 4]))
                marker(x(cutoff), h, "Cut-off", tint)
                marker(x(now), h, "Now", NoopHTMLColor.ink)
                Rectangle().fill(NoopHTMLColor.night).frame(width: 2, height: h).offset(x: w - 2)
            }
        }
    }

    private func marker(_ x: CGFloat, _ h: CGFloat, _ label: String, _ tint: Color) -> some View {
        ZStack(alignment: .topLeading) {
            Rectangle().fill(tint.opacity(0.7)).frame(width: 1, height: h).offset(x: x)
            Text(label).font(NoopHTMLFont.sans(11, weight: .semibold)).foregroundStyle(tint).fixedSize()
                .offset(x: x + 4, y: 0)
        }
    }
}

struct NoopPremiumBackdrop: View {
    let tint: Color
    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(hex: 0x0E1413), Color(hex: 0x080B0B), Color(hex: 0x060808)],
                           startPoint: .top, endPoint: .bottom)
            RadialGradient(colors: [tint.opacity(0.22), .clear], center: UnitPoint(x: 0.25, y: -0.05), startRadius: 0, endRadius: 420)
            RadialGradient(colors: [Color(hex: 0x8E9BFF).opacity(0.08), .clear], center: UnitPoint(x: 1.0, y: 0.55), startRadius: 0, endRadius: 380)
        }
    }
}

struct NoopPremiumSurface: ViewModifier {
    let tint: Color

    @Environment(\.noopSkyBehind) private var skyBehind
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 26, style: .continuous)
        content
            .background {
                ZStack {
                    if skyBehind {
                        shape.fill(LinearGradient(colors: [Color.white.opacity(0.075), Color.white.opacity(0.045)], startPoint: .top, endPoint: .bottom))
                    } else {
                        shape.fill(LinearGradient(colors: [Color(hex: 0x1A2120), Color(hex: 0x111615)], startPoint: .top, endPoint: .bottom))
                    }
                    shape.fill(RadialGradient(colors: [tint.opacity(0.16), .clear], center: .topLeading, startRadius: 0, endRadius: 260))
                }
                .shadow(color: .black.opacity(skyBehind ? 0.18 : 0.55), radius: 22, y: 12)
            }
            .overlay {

                shape.strokeBorder(LinearGradient(colors: [Color.white.opacity(0.16), Color.white.opacity(0.04), Color.white.opacity(0.02)],
                                                  startPoint: .top, endPoint: .bottom), lineWidth: 1)
            }
    }
}

struct NoopGlossDisc: View {
    let symbol: String
    let tint: Color
    var size: CGFloat = 30
    var body: some View {
        ZStack {
            Circle().fill(LinearGradient(colors: [tint, tint.opacity(0.62)], startPoint: .top, endPoint: .bottom))
            Circle().fill(LinearGradient(colors: [Color.white.opacity(0.45), .clear], startPoint: .top, endPoint: .center))
                .padding(size * 0.08).blendMode(.plusLighter).opacity(0.6)
            Image(systemName: symbol)
                .font(.system(size: size * 0.46, weight: .bold))
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.25), radius: 1, y: 1)
        }
        .frame(width: size, height: size)
        .shadow(color: tint.opacity(0.45), radius: 8, y: 2)
    }
}
