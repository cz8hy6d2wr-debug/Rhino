#if os(iOS)
import SwiftUI
import StrandAnalytics
import WhoopStore

struct NoopLastNightSheet: View {
    static let skippedKey = "noop.morningCheckIn.skippedDay"

    static func isDue(_ night: NoopRestRecord.Night?, now: Date = Date()) -> Bool {
        #if DEBUG
        if CommandLine.arguments.contains("--noop-morning-checkin") {
            return night != nil && UserDefaults.standard.string(forKey: skippedKey) != night?.dayKey
        }
        #endif
        guard let night, Calendar.current.isDate(night.endDate, inSameDayAs: now),
              now.timeIntervalSince(night.endDate) >= 600, Calendar.current.component(.hour, from: now) < 20,
              UserDefaults.standard.string(forKey: skippedKey) != night.dayKey else { return false }
        return MorningCheckIns.answer(for: night.dayKey) == nil
    }

    static func close(_ night: NoopRestRecord.Night) {
        UserDefaults.standard.set(night.dayKey, forKey: skippedKey)
        NotificationCenter.default.post(name: .noopLastNightClosed, object: nil)
    }

    enum Feel: String, CaseIterable, Identifiable {
        case rough, okay, rested
        var id: String { rawValue }
        var label: String {
            switch self {
            case .rough: "Rough"
            case .okay: "Okay"
            case .rested: "Rested"
            }
        }

        var color: Color {
            switch self {
            case .rough: NoopHTMLColor.warm
            case .okay: Color(hex: 0x6F7FE8)
            case .rested: NoopHTMLColor.green
            }
        }

        var smile: CGFloat {
            switch self {
            case .rough: -1
            case .okay: 0
            case .rested: 1
            }
        }
    }

    let night: NoopRestRecord.Night
    let onClose: () -> Void

    @Environment(Repository.self) private var repo
    @AppStorage(NoopJournalPrefs.enabledKey) private var enabledRaw = ""
    @AppStorage(NoopJournalPrefs.nightCustomsKey) private var nightCustomsRaw = ""
    @StateObject private var customs = JournalCatalogStore()

    @State private var feel: Feel?

    @State private var answers: [String: NoopJournalAnswer] = [:]
    @State private var stored: [String: NoopJournalAnswer] = [:]

    @State private var before: [String: NoopJournalAnswer] = [:]

    @State private var fromLog: Set<String> = []
    @State private var customizing = false
    @State private var saving = false

    @State private var fullDay: Bool?
    @State private var fullDayStored: Bool?
    @State private var ateYesterday = false

    private let moon = Color(hex: 0x6F7FE8)
    private let sun = NoopHTMLColor.warm

    private var mood: Color { feel?.color ?? moon }
    private let calendar = Calendar.current

    private var nightDay: String {
        Repository.localDayKey(calendar.date(byAdding: .day, value: -1, to: night.endDate) ?? night.endDate)
    }

    private var dayBefore: String {
        Repository.localDayKey(calendar.date(byAdding: .day, value: -2, to: night.endDate) ?? night.endDate)
    }

    private var items: [LogItem] {
        let nightCustoms = Set(nightCustomsRaw.split(separator: "\n").map(String.init))
        return NoopJournalPrefs.ids(enabledRaw)
            .compactMap { NoopJournalPrefs.item(id: $0, nightCustoms: nightCustoms, customs: customs.items) }
            .filter { $0.when == .night && $0.kind != .scale && !LogCatalog.automatic.contains($0.id)
                && !LogBook.ownedElsewhere.contains($0.id) }
    }

    private var sameAsBefore: [(LogItem, NoopJournalAnswer)] {
        items.compactMap { item in
            guard (answers[item.id] ?? .none) == .none, let a = before[item.id], a != .none else { return nil }
            return (item, a)
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: NoopSpace.l) {
                header
                nightCard
                faces
                if items.isEmpty { emptyCard } else { questions }
                if ateYesterday { fullDayRow }
                editRow
            }
            .padding(.horizontal, NoopSpace.l)
            .padding(.top, NoopSpace.s)
            .padding(.bottom, NoopSpace.l)
        }
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .bottom) { footer }
        .task { await load() }
        .sheet(isPresented: $customizing) {
            NoopJournalCustomizeSheet(enabledRaw: $enabledRaw, nightCustomsRaw: $nightCustomsRaw, customs: customs)
                .noopSheet()
        }
    }

    private var header: some View {
        ZStack(alignment: .topTrailing) {
            VStack(spacing: NoopSpace.xxs) {
                Text("Last night")
                    .font(NoopHTMLFont.sans(NoopType.title2, weight: .semibold))
                    .foregroundStyle(NoopHTMLColor.ink)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, NoopSpace.xxl)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            Button("Skip") {
                NoopHaptics.play(.cancel)
                onClose()
            }
            .font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold))
            .foregroundStyle(NoopHTMLColor.inkSoft)
            .buttonStyle(.plain)
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
        }
    }

    private var nightCard: some View {
        let end = night.endDate
        let start = night.bed?.fellAsleep ?? night.span?.lowerBound ?? end.addingTimeInterval(-night.asleepMin * 60)
        let clock = AppClock.hourMinuteFormatter()
        return VStack(spacing: NoopSpace.s) {
            HStack {
                Label(clock.string(from: start), systemImage: "moon.fill")
                    .foregroundStyle(moon)
                Spacer()
                Text(NoopRestRecord.duration(night.asleepMin))
                    .font(NoopHTMLFont.outfit(NoopType.title3, weight: .light)).monospacedDigit()
                    .foregroundStyle(NoopHTMLColor.ink)
                Spacer()
                Label(clock.string(from: end), systemImage: "sun.max.fill")
                    .labelStyle(TrailingIconLabelStyle())
                    .foregroundStyle(sun)
            }
            .font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold)).monospacedDigit()
            Capsule()
                .fill(LinearGradient(colors: [moon, Color(hex: 0x9A7FD8), sun], startPoint: .leading, endPoint: .trailing))
                .frame(height: 6)
        }
        .padding(NoopSpace.m)
        .background(RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous)
            .fill(LinearGradient(colors: [moon.opacity(0.16), NoopHTMLColor.card, sun.opacity(0.10)],
                                 startPoint: .leading, endPoint: .trailing)))
        .overlay(RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous).strokeBorder(moon.opacity(0.22), lineWidth: 0.5))
        .accessibilityElement(children: .combine)
        .accessibilityLabel(String(localized: "Asleep \(NoopRestRecord.duration(night.asleepMin)), \(night.asleepWindow)"))
    }

    private var faces: some View {
        VStack(alignment: .leading, spacing: NoopSpace.xs) {
            Text("How did you sleep?")
                .font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold))
                .foregroundStyle(NoopHTMLColor.ink)
            HStack(spacing: NoopSpace.xs) {
                ForEach(Feel.allCases) { option in
                    let on = feel == option
                    Button {
                        noopWithAnimation(NoopMotion.swap) { feel = on ? nil : option }
                    } label: {
                        VStack(spacing: 6) {
                            NoopFace(smile: option.smile, filled: on, tint: on ? option.color : option.color.opacity(0.7))
                                .frame(width: 34, height: 34)
                            Text(option.label.noopLocalized)
                                .font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold))
                                .foregroundStyle(on ? NoopHTMLColor.ink : NoopHTMLColor.inkSoft)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, NoopSpace.s)
                        .background(RoundedRectangle(cornerRadius: NoopRadius.panel - 6, style: .continuous)
                            .fill(on ? AnyShapeStyle(LinearGradient(colors: [option.color.opacity(0.30), option.color.opacity(0.12)],
                                                                    startPoint: .top, endPoint: .bottom))
                                     : AnyShapeStyle(option.color.opacity(0.06))))
                        .overlay(RoundedRectangle(cornerRadius: NoopRadius.panel - 6, style: .continuous)
                            .strokeBorder(on ? option.color.opacity(0.5) : .clear, lineWidth: 1))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(NoopHTMLPressStyle())
                    .sensoryFeedback(.selection, trigger: on)
                    .accessibilityLabel(option.label.noopLocalized)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
        }
        .padding(NoopSpace.s)
        .background(RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous)
            .fill(LinearGradient(colors: [mood.opacity(0.10), NoopHTMLColor.card], startPoint: .top, endPoint: .bottom)))
        .overlay(RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous).strokeBorder(mood.opacity(0.2), lineWidth: 0.5))
    }

    private var questions: some View {
        VStack(spacing: NoopSpace.xs) {
            ForEach(items) { row($0) }
        }
    }

    private func row(_ item: LogItem) -> some View {
        let a = answers[item.id] ?? .none
        return HStack(spacing: NoopSpace.s) {
            NoopLogIcon(item: item, size: 17)
                .frame(width: 34, height: 34)
                .background(item.tint.opacity(0.18), in: Circle())
            Text(item.name.noopLocalized)
                .font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold))
                .foregroundStyle(NoopHTMLColor.ink)
                .lineLimit(2)
                .minimumScaleFactor(0.85)
            Spacer(minLength: NoopSpace.xxs)
            if fromLog.contains(item.id) {
                Image(systemName: "sparkles")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(item.tint)
                    .accessibilityLabel("From your food log".noopLocalized)
                    .transition(.opacity)
            }
            if item.kind == .count, case .count(let n) = a, n > 0 {
                counter(item, n)
            } else {
                choice(item, a)
            }
        }
        .padding(.horizontal, NoopSpace.s)
        .frame(minHeight: 62)
        .background(RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous)
            .fill(LinearGradient(colors: [item.tint.opacity(a == .none ? 0.07 : 0.14), NoopHTMLColor.card],
                                 startPoint: .leading, endPoint: .trailing)))
        .overlay(RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous)
            .strokeBorder(a == .none ? NoopHTMLColor.border : item.tint.opacity(0.3), lineWidth: 0.5))
        .accessibilityElement(children: .contain)
    }

    private enum Choice: Hashable { case no, open, yes }

    private func choice(_ item: LogItem, _ a: NoopJournalAnswer) -> some View {
        let current: Choice = a == .no ? .no : (a == .yes ? .yes : .open)
        return NoopTabs(options: [("No", Choice.no), ("Not answered", .open), ("Yes", .yes)],
                        selection: Binding(get: { current }, set: { next in
                            switch next {
                            case .no: set(item, current == .no ? .none : .no)
                            case .open: set(item, .none)
                            case .yes: set(item, item.kind == .count ? .count(1) : (current == .yes ? .none : .yes))
                            }
                        }),
                        symbols: [.no: "xmark", .open: "minus", .yes: "checkmark"],
                        tints: [.no: NoopHTMLColor.inkSoft, .open: NoopHTMLColor.faint, .yes: item.tint])
            .frame(width: 132)
    }

    private func counter(_ item: LogItem, _ n: Int) -> some View {
        HStack(spacing: NoopSpace.xs) {
            NoopIconButton(systemImage: "minus", size: .small, label: "Fewer") {
                set(item, n > 1 ? .count(n - 1) : .none)
            }
            Text("\(n)")
                .font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold))
                .monospacedDigit()
                .contentTransition(.numericText(value: Double(n)))
                .foregroundStyle(item.tint)
                .frame(minWidth: 22)
                .accessibilityHidden(true)
            NoopIconButton(systemImage: "plus", size: .small, label: "More") {
                set(item, .count(min(30, n + 1)))
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityValue("\(n)")
    }

    private var fullDayRow: some View {
        let tint = NoopIntakeTone.food
        let current: Choice = fullDay == true ? .yes : fullDay == false ? .no : .open
        return HStack(spacing: NoopSpace.s) {
            Image(systemName: "fork.knife")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 34, height: 34)
                .background(tint.opacity(0.18), in: Circle())
            Text("Logged everything you ate yesterday?")
                .font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold))
                .foregroundStyle(NoopHTMLColor.ink)
                .lineLimit(2)
                .minimumScaleFactor(0.85)
            Spacer(minLength: NoopSpace.xxs)
            NoopTabs(options: [("No", Choice.no), ("Not answered", .open), ("Yes", .yes)],
                     selection: Binding(get: { current }, set: { next in
                         noopWithAnimation(NoopMotion.swap) {
                             switch next {
                             case .no: fullDay = current == .no ? nil : false
                             case .open: fullDay = nil
                             case .yes: fullDay = current == .yes ? nil : true
                             }
                         }
                     }),
                     symbols: [.no: "xmark", .open: "minus", .yes: "checkmark"],
                     tints: [.no: NoopHTMLColor.inkSoft, .open: NoopHTMLColor.faint, .yes: tint])
                .frame(width: 132)
        }
        .padding(.horizontal, NoopSpace.s)
        .frame(minHeight: 62)
        .background(RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous)
            .fill(LinearGradient(colors: [tint.opacity(fullDay == nil ? 0.07 : 0.14), NoopHTMLColor.card],
                                 startPoint: .leading, endPoint: .trailing)))
        .overlay(RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous)
            .strokeBorder(fullDay == nil ? NoopHTMLColor.border : tint.opacity(0.3), lineWidth: 0.5))
        .accessibilityElement(children: .contain)
    }

    private var emptyCard: some View {
        Text("Nothing to ask about your nights yet. Choose what you want to note, like alcohol, a late meal or a shared bed.")
            .font(NoopHTMLFont.sans(NoopType.footnote))
            .foregroundStyle(NoopHTMLColor.inkSoft)
            .fixedSize(horizontal: false, vertical: true)
            .padding(NoopSpace.m)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous))
    }

    private var editRow: some View {
        Button { customizing = true } label: {
            Label("Choose questions", systemImage: "slider.horizontal.3")
                .font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold))
                .foregroundStyle(NoopHTMLColor.inkSoft)
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(NoopHTMLPressStyle())
    }

    private var footer: some View {
        let fill = sameAsBefore
        return VStack(spacing: NoopSpace.xs) {
            if !fill.isEmpty {
                NoopActionButton(title: "Same as last time", systemImage: "doc.on.doc", variant: .secondary,
                                 enabled: !saving) {
                    for (item, a) in fill { answers[item.id] = a }
                    Task { await save(copied: Set(fill.map(\.0.id))) }
                }
                .transition(.opacity)
            }
            NoopActionButton(title: "Save", enabled: !saving) { Task { await save(copied: []) } }
                .environment(\.noopAccent, NoopAccent(fill: mood))
                .noopAnimation(NoopMotion.swap, value: feel)
        }
        .padding(.horizontal, NoopSpace.l)
        .padding(.top, NoopSpace.s)
        .padding(.bottom, NoopSpace.s)
        .background(NoopHTMLColor.canvas.opacity(0.94))
        .noopAnimation(NoopMotion.swap, value: fill.isEmpty)
    }

    private func set(_ item: LogItem, _ next: NoopJournalAnswer) {
        noopWithAnimation(NoopMotion.swap) {
            answers[item.id] = next
            fromLog.remove(item.id)
        }
    }

    private func load() async {
        let rows = await repo.logEntries(from: dayBefore, to: nightDay)
        var now: [String: NoopJournalAnswer] = [:], prior: [String: NoopJournalAnswer] = [:]
        for item in items {
            now[item.id] = NoopJournalPrefs.answer(item, in: rows.filter { $0.day == nightDay && $0.item == item.id })
            prior[item.id] = NoopJournalPrefs.answer(item, in: rows.filter { $0.day == dayBefore && $0.item == item.id })
        }
        stored = now
        before = prior

        let sleep = Int((night.bed?.fellAsleep ?? night.span?.lowerBound
                         ?? night.endDate.addingTimeInterval(-night.asleepMin * 60)).timeIntervalSince1970)
        let days = await repo.foodDays(from: nightDay, to: night.dayKey)
        ateYesterday = !(days[nightDay]?.foods.isEmpty ?? true)
        fullDayStored = (try? await repo.storeHandle()?.foodDayMarks(deviceId: repo.deviceId, from: nightDay, to: nightDay))?[nightDay]
        fullDay = fullDayStored
        let foods = days.values.flatMap(\.foods).compactMap { entry, food -> LastNightPrefill.Food? in
            guard let start = entry.start else { return nil }
            return .init(start: start, kcal: food.nutrients.kcal, alcoholG: food.nutrients[.alcohol] ?? 0)
        }
        var logged: Set<String> = []
        if (now["alcohol"] ?? .none) == .none, items.contains(where: { $0.id == "alcohol" }),
           let drinks = LastNightPrefill.drinks(foods, sleep: sleep) {
            now["alcohol"] = .count(drinks)
            logged.insert("alcohol")
        }
        if (now["lateMeal"] ?? .none) == .none, items.contains(where: { $0.id == "lateMeal" }),
           LastNightPrefill.lateMeal(foods, sleep: sleep) {
            now["lateMeal"] = .yes
            logged.insert("lateMeal")
        }
        answers = now
        fromLog = logged
    }

    private func save(copied: Set<String>) async {
        guard !saving else { return }
        saving = true
        if let feel { MorningCheckIns.set(feel.rawValue, day: night.dayKey, asleepMin: Int(night.asleepMin.rounded())) }
        for item in items {
            let a = answers[item.id] ?? .none
            guard a != .none, a != (stored[item.id] ?? .none) else { continue }
            await LogBook.$source.withValue(copied.contains(item.id) ? .copy : .journal) {
                switch a {
                case .yes:
                    await repo.saveJournalAnswer(day: nightDay, question: item.question, answeredYes: true)
                case .no:
                    await repo.saveJournalAnswer(day: nightDay, question: item.question, answeredYes: false)
                case .count(let n):
                    await repo.saveJournalNumeric(day: nightDay, question: item.question, value: Double(n))
                case .none, .score:
                    break
                }
            }
        }
        if fullDay != fullDayStored {
            try? await repo.storeHandle()?.setFoodDayComplete(deviceId: repo.deviceId, day: nightDay, complete: fullDay)
            NoopMaintenance.forget()
        }
        NoopHaptics.play(.save)
        onClose()
    }
}

private struct TrailingIconLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 6) { configuration.title; configuration.icon }
    }
}

private struct NoopFace: View {
    let smile: CGFloat
    let filled: Bool
    let tint: Color

    var body: some View {
        Canvas { ctx, size in
            let r = min(size.width, size.height) / 2 - 1
            let c = CGPoint(x: size.width / 2, y: size.height / 2)
            let ring = Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2))
            if filled { ctx.fill(ring, with: .color(tint)) }
            ctx.stroke(ring, with: .color(tint), lineWidth: 1.6)
            let ink: Color = filled ? NoopHTMLColor.canvas : tint
            for dx in [-0.34, 0.34] {
                let e = CGPoint(x: c.x + r * dx, y: c.y - r * 0.22)
                ctx.fill(Path(ellipseIn: CGRect(x: e.x - 1.8, y: e.y - 1.8, width: 3.6, height: 3.6)), with: .color(ink))
            }
            var mouth = Path()
            let y = c.y + r * 0.34 - smile * r * 0.06
            mouth.move(to: CGPoint(x: c.x - r * 0.38, y: y))
            mouth.addQuadCurve(to: CGPoint(x: c.x + r * 0.38, y: y), control: CGPoint(x: c.x, y: y + smile * r * 0.36))
            ctx.stroke(mouth, with: .color(ink), style: StrokeStyle(lineWidth: 1.8, lineCap: .round))
        }
        .accessibilityHidden(true)
    }
}
#endif
