import SwiftUI
import WhoopStore

enum NoopJournalPrefs {
    static let enabledKey = "noop.journal.items"
    static let nightCustomsKey = "noop.journal.nightCustoms"

    static func ids(_ raw: String) -> [String] {
        raw.isEmpty ? LogCatalog.defaultEnabled : raw.split(separator: "\n").map(String.init)
    }

    static func encode(_ ids: [String]) -> String { ids.joined(separator: "\n") }

    static func item(id: String, nightCustoms: Set<String>, customs: [JournalCatalogItem]) -> LogItem? {
        if let known = LogCatalog.item(id: id) { return known }
        guard id.hasPrefix("q:") else { return nil }
        let question = String(id.dropFirst(2))
        let numeric = customs.first { $0.canonical == question }.map { if case .numeric = $0.kind { true } else { false } } ?? false
        let base = LogCatalog.custom(question: question, numeric: numeric)
        guard nightCustoms.contains(id) else { return base }
        return LogItem(id: base.id, name: base.name, symbol: base.symbol, group: .custom, when: .night,
                       kind: base.kind, aliases: [], questions: base.questions)
    }

    static func answer(_ item: LogItem, in rows: [LogEntryRow]) -> NoopJournalAnswer {
        switch item.kind {
        case .count:

            let taps = rows.filter { $0.answer != false }.reduce(0) { $0 + LogBook.weight($1) }
            if taps > 0 { return .count(Int(taps.rounded())) }
            return rows.contains { $0.answer == false } ? .no : .none
        case .scale:
            return rows.first?.amount.map { .score(Int($0.rounded())) } ?? .none
        case .yesNo, .amount:
            guard let a = rows.first(where: { $0.answer != nil })?.answer else { return .none }
            return a ? .yes : .no
        }
    }
}

extension LogItem.Group {
    var tint: Color {
        switch self {
        case .drinks: Color(hex: 0x35C2FF)
        case .food: Color(hex: 0xFFB454)
        case .supplements: Color(hex: 0x5BE49B)
        case .recovery: Color(hex: 0x2FD8B4)
        case .sleepSetup: Color(hex: 0x9AA8FF)
        case .health: Color(hex: 0xFF9DB0)
        case .medicines: Color(hex: 0xB28DF0)
        case .substances: NoopHTMLColor.faint
        case .lightAndBody: NoopHTMLColor.volt
        case .tally: Color(hex: 0xFF8A5B)
        case .custom: NoopHTMLColor.inkSoft
        }
    }
}

extension LogItem {

    var tint: Color {
        switch id {
        case "water": Color(hex: 0x35C2FF)
        case "coffee", "lateCaffeine": Color(hex: 0xE8A566)
        case "tea": Color(hex: 0x9BD86A)
        case "energyDrink": Color(hex: 0xFFD23F)
        case "alcohol": Color(hex: 0xFF5C8A)
        case "electrolytes": Color(hex: 0x4DE3C2)
        case "addedSugar": Color(hex: 0xFF8FC7)
        case "dairy": Color(hex: 0xF3EBD8)
        case "meal": Color(hex: 0xFF9142)
        case "lateMeal": Color(hex: 0xFFB454)
        case "sauna": Color(hex: 0xFF5A36)
        case "iceBath", "coldShower": Color(hex: 0x7FE3FF)
        case "hotTub": Color(hex: 0xFF7E5F)
        case "stretching": Color(hex: 0x5BE49B)
        case "breathing", "mindfulness": Color(hex: 0x8C9EFF)
        case "nap": Color(hex: 0xA9B4FF)
        case "intimacy": Color(hex: 0xFF4F7B)
        case "morningSun", "daylight": Color(hex: 0xFFD54A)
        case "magnesium": Color(hex: 0xB78CFF)
        case "creatine": Color(hex: 0x6CF0B0)
        case "fishOil": Color(hex: 0xFFC36B)
        case "vitaminD": Color(hex: 0xFFE066)
        case "deviceInBed": Color(hex: 0x8FA2FF)
        case "stress": Color(hex: 0xFF7A59)
        case "sick", "fever": Color(hex: 0xFF8A80)
        case _ where Tally.isTally(id): Tally.exercise(itemID: id).map { Color(hex: UInt32($0.hue)) } ?? group.tint
        case _ where NoopLogActivity.isRoutine(self): NoopHTMLColor.volt
        case _ where NoopLogActivity.isSport(self): NoopHTMLColor.blue

        case _ where group == .custom: NoopLogPalette.tint(colorKey, name: name)
        default: group.tint
        }
    }
}

enum NoopJournalAnswer: Equatable {
    case none, no, yes
    case count(Int)
    case score(Int)
}

struct NoopJournalScreen: View {
    var navigation: NoopNavigation
    @Environment(Repository.self) private var repo
    @AppStorage(NoopJournalPrefs.enabledKey) private var enabledRaw = ""
    @AppStorage(NoopJournalPrefs.nightCustomsKey) private var nightCustomsRaw = ""
    @StateObject private var customs = JournalCatalogStore()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var day = Repository.localDayKey(Date())
    @State private var entries: [LogEntryRow] = []
    @State private var dayProgress: [String: Double] = [:]
    @State private var pending: [String: NoopJournalAnswer] = [:]
    @State private var customizing = false

    @State private var unfolded: Set<String> = []

    @State private var lingering: String?
    @State private var streak = 0
    @State private var face = "Timeline"

    private let calendar = Calendar.current

    var body: some View {
        VStack(spacing: NoopSpace.s) {
            topBar
            if face == "Timeline" {
                NoopDayBoard(day: $day, today: today, navigation: navigation, changed: logChanged) { label, action in
                    showTimelineUndo(NoopTimelineUndo(label: label, action: action))
                }
            } else {
                NoopScreen(topInset: 4) {
                    VStack(alignment: .leading, spacing: NoopSpace.l) {
                        VStack(alignment: .leading, spacing: NoopSpace.l) {
                            header
                            NoopJournalWeekStrip(selected: day, today: today, progress: dayProgress) { pick in
                                unfolded = []
                                noopWithAnimation(NoopMotion.swap) { day = pick }
                            } move: { pick in
                                unfolded = []
                                noopWithAnimation(NoopMotion.swap) { day = pick }
                            }
                        }
                        .contentShape(Rectangle())
                        .gesture(daySwipe)
                        if let fill = sameAsYesterday {
                            sameAsYesterdayButton(fill)
                        }
                        ForEach(sections, id: \.title) { section in
                            sectionView(section)
                        }
                        customizeRow
                    }
                }
            }
        }
        .padding(.top, 56)
        .overlayPreferenceValue(NoopTimelineBarKey.self, alignment: .bottom) { bar in
            if let bar {
                bar.padding(.horizontal, NoopSpace.l)
                    .padding(.bottom, 112)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .task(id: day) { await reload() }
        .onAppear {
            if day == Repository.localDayKey(Date()) { day = today }
            if let start = navigation.journalDay { day = start; navigation.journalDay = nil }
            if navigation.journalOpensOnAnswers { face = "Journal"; navigation.journalOpensOnAnswers = false }
        }
        .sheet(isPresented: $customizing) {
            NoopJournalCustomizeSheet(enabledRaw: $enabledRaw, nightCustomsRaw: $nightCustomsRaw, customs: customs)
                .noopSheet()
        }
    }

    private var today: String { NoopCycleDay.today(repo) }
    private func shifted(_ key: String, by days: Int) -> String {
        guard let date = Repository.dayKeyDate(key),
              let moved = calendar.date(byAdding: .day, value: days, to: date) else { return key }
        return Repository.localDayKey(moved)
    }

    private var nightCustoms: Set<String> { Set(nightCustomsRaw.split(separator: "\n").map(String.init)) }

    private var tracked: [LogItem] {
        var ids = NoopJournalPrefs.ids(enabledRaw)
        for e in entries where !ids.contains(e.item) && !LogBook.ownedElsewhere.contains(e.item) { ids.append(e.item) }
        return ids.compactMap(item(id:)).filter { !LogBook.ownedElsewhere.contains($0.id) && !LogCatalog.automatic.contains($0.id) }
    }

    private func item(id: String) -> LogItem? {
        NoopJournalPrefs.item(id: id, nightCustoms: nightCustoms, customs: customs.items)
    }

    struct Section {
        let title: String
        let day: String
        let items: [LogItem]
    }

    private var sections: [Section] {
        let dayItems = tracked.filter { $0.when == .day }
        let nightItems = tracked.filter { $0.when == .night }
        var out: [Section] = []
        if day == today {
            let morning = calendar.component(.hour, from: Date()) < 12
            if morning { out.append(Section(title: "Last night", day: shifted(day, by: -1), items: nightItems)) }
            out.append(Section(title: "Today", day: day, items: dayItems))
            if !morning { out.append(Section(title: "Tonight", day: day, items: nightItems)) }
        } else {
            out.append(Section(title: "That day", day: day, items: dayItems))
            out.append(Section(title: "That night", day: day, items: nightItems))
        }
        return out.filter { !$0.items.isEmpty }
    }

    private func answer(_ item: LogItem, on day: String) -> NoopJournalAnswer {
        if let p = pending["\(day)|\(item.id)"] { return p }
        return NoopJournalPrefs.answer(item, in: entries.filter { $0.day == day && $0.item == item.id })
    }

    private func source(_ item: LogItem, on day: String) -> String? {
        let rows = entries.filter { $0.day == day && $0.item == item.id }
        if rows.contains(where: { $0.source == LogBook.Source.svea.rawValue }) { return "From Svea" }
        if rows.contains(where: { $0.source == LogBook.Source.copy.rawValue }) { return "Same as the day before" }
        return nil
    }

    private func reload() async {

        let rows = await repo.logEntries(from: shifted(today, by: -60), to: shifted(day, by: 6))
        entries = rows.filter { $0.day >= shifted(day, by: -7) }
        pending = [:]
        let answered = rows.filter { !LogBook.ownedElsewhere.contains($0.item) }
        var items: [String: Set<String>] = [:]
        for row in answered { items[row.day, default: []].insert(row.item) }
        let total = max(1, tracked.count)
        dayProgress = items.mapValues { min(1, Double($0.count) / Double(total)) }

        var cursor = items[today] == nil ? shifted(today, by: -1) : today
        var run = 0
        while items[cursor] != nil { run += 1; cursor = shifted(cursor, by: -1) }
        streak = run
    }

    private var answeredCount: Int {
        sections.reduce(0) { sum, s in sum + s.items.filter { answer($0, on: s.day) != .none }.count }
    }
    private var totalCount: Int { sections.reduce(0) { $0 + $1.items.count } }

    private func answerRow(_ item: LogItem, in section: Section, to next: NoopJournalAnswer) {
        lingering = section.title
        Task {
            let wasDone = answeredCount == totalCount
            await set(item, on: section.day, to: next)
            if !wasDone, totalCount > 0, answeredCount == totalCount {

                NoopHaptics.play(.goalReached)
                navigation.journalCompleted += 1
            }
            try? await Task.sleep(for: .milliseconds(650))
            if lingering == section.title { noopWithAnimation(NoopMotion.settle) { lingering = nil } }
        }
    }

    private func set(_ item: LogItem, on day: String, to next: NoopJournalAnswer, source: LogBook.Source = .tap) async {
        pending["\(day)|\(item.id)"] = next
        await LogBook.$source.withValue(source) {
            switch next {
            case .none:
                if item.kind == .scale { await repo.clearMood(day: day) }
                for q in item.questions { await repo.clearJournalAnswer(day: day, question: q) }
            case .no:
                await repo.saveJournalAnswer(day: day, question: item.question, answeredYes: false)
            case .yes:
                await repo.saveJournalAnswer(day: day, question: item.question, answeredYes: true)
            case .count(let n):
                if n > 0 {
                    await repo.saveJournalNumeric(day: day, question: item.question, value: Double(n))
                } else {
                    for q in item.questions { await repo.clearJournalAnswer(day: day, question: q) }
                }
            case .score(let v):
                await repo.saveMood(day: day, value: v)
            }
        }
        navigation.journalRevision += 1
        await reload()
        if day == today {
            navigation.journalAnsweredToday = entries.filter { $0.day == today && !LogBook.ownedElsewhere.contains($0.item) }.count
        }
    }

    private struct Fill { let rows: [(LogItem, String, NoopJournalAnswer)] }

    private var sameAsYesterday: Fill? {
        var rows: [(LogItem, String, NoopJournalAnswer)] = []
        for section in sections {
            for item in section.items where answer(item, on: section.day) == .none {
                let before = answer(item, on: shifted(section.day, by: -1))
                if before != .none { rows.append((item, section.day, before)) }
            }
        }
        return rows.isEmpty ? nil : Fill(rows: rows)
    }

    private func sameAsYesterdayButton(_ fill: Fill) -> some View {
        Button {
            Task {
                for (item, d, a) in fill.rows { await set(item, on: d, to: a, source: .copy) }
                NoopHaptics.play(.save)
                showUndo(NoopJournalUndo(label: String(localized: "Filled \(fill.rows.count) from the day before"),
                                         rows: fill.rows.map { ($0.0, $0.1) }))
            }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "doc.on.doc")
                    .font(.system(size: 14, weight: .medium))
                Text("Same as the day before")
                    .font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold))
                Text("\(fill.rows.count)")
                    .font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(NoopHTMLColor.copy)
            }
            .foregroundStyle(NoopHTMLColor.ink)
            .frame(maxWidth: .infinity)
            .frame(minHeight: 48)
            .background(Color.white.opacity(0.07), in: Capsule())
        }
        .buttonStyle(NoopHTMLPressStyle())
    }

    private func showTimelineUndo(_ next: NoopTimelineUndo) {
        NoopToastCenter.shared.show(next.label.noopLocalized,
                                    actions: [.init(title: String(localized: "Undo")) { Task { await next.action() } }])
    }

    private func logChanged() {
        Task {
            await reload()
            navigation.logRevision += 1
            guard day == today else { return }
            navigation.journalAnsweredToday = entries.filter { $0.day == today && !LogBook.ownedElsewhere.contains($0.item) }.count
        }
    }

    private func showUndo(_ next: NoopJournalUndo) {
        NoopToastCenter.shared.show(next.label.noopLocalized,
                                    actions: [.init(title: String(localized: "Undo")) { Task { await runUndo(next) } }])
    }

    private func runUndo(_ u: NoopJournalUndo) async {
        for (item, d) in u.rows { await set(item, on: d, to: .none) }
        NoopHaptics.play(.cancel)
    }

    private var topBar: some View {
        HStack(spacing: NoopSpace.xs) {
            NoopBackButton { navigation.back(or: .today) }

            Button {
                guard face == "Timeline", day != today else { return }
                NoopHaptics.play(.tick)
                noopWithAnimation(NoopMotion.swap) { day = today }
            } label: {
                HStack(spacing: 5) {
                    Text(Repository.dayKeyDate(day)?.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()) ?? day)
                        .font(NoopHTMLFont.outfit(NoopType.subhead))
                        .foregroundStyle(NoopHTMLColor.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)

                    if face == "Timeline", day != today {
                        Image(systemName: "arrow.uturn.backward")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(NoopHTMLColor.blueLight)
                            .frame(width: 24, height: 24)
                            .background(NoopHTMLColor.blueLight.opacity(0.14), in: Circle())
                            .transition(.scale(scale: 0.6).combined(with: .opacity))
                            .accessibilityLabel("Back to today")
                    }
                }
                .frame(minHeight: 42)
                .contentShape(Rectangle())
            }
            .buttonStyle(NoopPlainHitStyle())
            .gesture(daySwipe)
            Spacer(minLength: 0)
            NoopFaceSwitch(selection: $face, badge: totalCount - answeredCount)
                .fixedSize()
        }
        .padding(.horizontal, NoopSpace.l)
    }

    private var header: some View { journalHeader }

    private var journalHeader: some View {
        let left = totalCount - answeredCount
        return HStack(alignment: .center, spacing: NoopSpace.m) {
            VStack(alignment: .leading, spacing: 6) {
                Text(dayLine.noopLocalized)
                    .font(NoopHTMLFont.sans(NoopType.footnote))
                    .foregroundStyle(NoopHTMLColor.copy)
                Group {
                    if totalCount == 0 { Text("Nothing tracked") }
                    else if left == 0 { Text("All done") }
                    else { Text("\(left) left") }
                }
                .font(NoopHTMLFont.outfit(NoopType.title1, weight: .light)).tracking(-0.9)
                .foregroundStyle(NoopHTMLColor.ink)
                .contentTransition(.numericText(value: Double(left)))
                if streak >= 2 {
                    HStack(spacing: 5) {
                        Image(systemName: "flame.fill").font(.system(size: 11))
                        Text("\(streak) days in a row")
                            .font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold))
                            .monospacedDigit()
                    }
                    .foregroundStyle(NoopHTMLColor.warm)
                    .padding(.horizontal, 10)
                    .frame(height: 26)
                    .background(NoopHTMLColor.warm.opacity(0.12), in: Capsule())
                    .padding(.top, 2)
                }
            }
            Spacer(minLength: 0)
            if totalCount > 0 { NoopJournalHeroRing(segments: ringSegments) }
        }
    }

    private var ringSegments: [NoopJournalHeroRing.Segment] {
        sections.flatMap { section in
            section.items.map { item in
                let a = answer(item, on: section.day)
                return NoopJournalHeroRing.Segment(id: "\(section.day)|\(item.id)", tint: a == .no ? NoopHTMLColor.inkSoft : item.tint,
                                                   answered: a != .none)
            }
        }
    }

    private var dayLine: String {
        let date = Repository.dayKeyDate(day)?.formatted(.dateTime.month(.wide).day()) ?? day
        if day == today { return String(localized: "Today, \(date)") }
        if day == shifted(today, by: -1) { return String(localized: "Yesterday, \(date)") }
        let weekday = Repository.dayKeyDate(day)?.formatted(.dateTime.weekday(.wide)) ?? ""
        return "\(weekday), \(date)"
    }

    @ViewBuilder private func sectionView(_ section: Section) -> some View {
        let done = section.items.filter { answer($0, on: section.day) != .none }.count
        let finished = done == section.items.count
        if finished, lingering != section.title, !unfolded.contains(section.title) {

            Button {
                noopWithAnimation(NoopMotion.settle) { _ = unfolded.insert(section.title) }
            } label: {
                HStack(spacing: 12) {
                    Text(section.title.noopLocalized)
                        .font(NoopHTMLFont.outfit(NoopType.subhead))
                        .foregroundStyle(NoopHTMLColor.ink)
                    Spacer(minLength: 0)
                    HStack(spacing: 8) {
                        ForEach(section.items.prefix(5)) { item in
                            NoopLogIcon(item: item, lit: answer(item, on: section.day) != .no, size: 14)
                                .frame(width: 18)
                        }
                        if section.items.count > 5 {
                            Text("+\(section.items.count - 5)")
                                .font(NoopHTMLFont.sans(NoopType.eyebrow, weight: .semibold))
                                .foregroundStyle(NoopHTMLColor.copy)
                        }
                    }
                    Image(systemName: "checkmark")
                        .font(.system(size: 10, weight: .heavy))
                        .foregroundStyle(NoopHTMLColor.canvas)
                        .frame(width: 20, height: 20)
                        .background(NoopHTMLColor.green, in: Circle())
                }
                .padding(.horizontal, NoopSpace.m)
                .frame(minHeight: 56)
                .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous))
            }
            .buttonStyle(NoopHTMLPressStyle())
            .accessibilityLabel("\(section.title), all \(section.items.count) answered. Open.")
            .transition(.opacity)
        } else {
            VStack(alignment: .leading, spacing: NoopSpace.s) {
                Text(section.title.noopLocalized)
                    .font(NoopHTMLFont.outfit(NoopType.body))
                    .foregroundStyle(NoopHTMLColor.ink)
                    .padding(.horizontal, 4)
                VStack(spacing: NoopSpace.xs) {
                    ForEach(section.items) { item in
                        NoopJournalRow(item: item, answer: answer(item, on: section.day),
                                       detail: source(item, on: section.day)) { next in
                            answerRow(item, in: section, to: next)
                        }
                    }
                }
            }
            .transition(.opacity)
        }
    }

    private var customizeRow: some View {
        Button { customizing = true } label: {
            Label("Customize", systemImage: "slider.horizontal.3")
                .font(NoopHTMLFont.sans(NoopType.footnote, weight: .medium))
                .foregroundStyle(NoopHTMLColor.copy)
                .frame(maxWidth: .infinity)
                .frame(minHeight: 44)
        }
        .buttonStyle(NoopHTMLPressStyle())
        .padding(.bottom, 120)
    }

    private var daySwipe: some Gesture {
        DragGesture(minimumDistance: 30)
            .onEnded { value in
                guard abs(value.translation.width) > abs(value.translation.height) * 1.6,
                      abs(value.translation.width) > 60 else { return }
                let next = shifted(day, by: value.translation.width < 0 ? 1 : -1)
                guard next <= today else { NoopHaptics.play(.edge); return }
                NoopHaptics.play(.tick)
                noopWithAnimation(NoopMotion.swap) { day = next }
            }
    }
}

struct NoopLogIcon: View {
    let item: LogItem
    var lit = true
    var size: CGFloat = 20
    var tint: Color?

    var picture = false

    var body: some View {
        if picture, let name = item.picture {
            Image(name).resizable().interpolation(.high).scaledToFit()
                .frame(width: size + 10, height: size + 10)
                .saturation(lit ? 1 : 0)
                .opacity(lit ? 1 : 0.55)
                .accessibilityHidden(true)
        } else {
            Image(systemName: item.symbol)
                .symbolVariant(lit ? .fill : .none)
                .font(.system(size: size, weight: .regular))
                .foregroundStyle(lit ? (tint ?? item.tint) : NoopHTMLColor.faint)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: size + 10, height: size + 10)
        }
    }
}

private struct NoopJournalRow: View {
    let item: LogItem
    let answer: NoopJournalAnswer
    let detail: String?
    let change: (NoopJournalAnswer) -> Void

    @State private var drag: CGFloat = 0
    @State private var horizontal: Bool?
    @State private var armed = false
    @State private var pop = 0
    private let threshold: CGFloat = 76

    private var isLit: Bool {
        switch answer {
        case .none, .no: false
        default: true
        }
    }
    private var canSwipe: Bool { item.kind != .scale }

    private var rowTint: Color {
        if case .score(let v) = answer { return NoopJournalScale.color(for: v) }
        return item.tint
    }

    var body: some View {
        ZStack {
            swipeBacking
            HStack(spacing: 12) {
                HStack(spacing: 12) {
                    NoopLogTile(symbol: item.symbol, tint: rowTint, dimmed: !isLit, picture: item.picture)
                        .symbolEffect(.bounce, value: pop)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(item.name.noopLocalized)
                            .font(NoopHTMLFont.sans(NoopType.subhead, weight: .medium))
                            .foregroundStyle(answer == .no ? NoopHTMLColor.faint : NoopHTMLColor.ink)
                            .lineLimit(2)
                            .minimumScaleFactor(0.85)
                        if let line = detail ?? scoreWord {
                            Text(line.noopLocalized)
                                .font(NoopHTMLFont.sans(NoopType.caption))
                                .foregroundStyle(NoopHTMLColor.copy)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
                .onTapGesture { quickAnswer() }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { quickAnswer() }
                control
            }
            .padding(.leading, NoopSpace.m)
            .padding(.trailing, 10)
            .frame(minHeight: 64)
            .background(NoopHTMLColor.card)
            .clipShape(RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous))
            .offset(x: drag)
        }
        .clipShape(RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous))
        .simultaneousGesture(canSwipe ? swipe : nil)
        .onChange(of: isLit) { _, lit in if lit { pop += 1 } }
    }

    private var swipeBacking: some View {
        ZStack {
            (drag > 0 ? item.tint : NoopHTMLColor.inkSoft).opacity(armed ? 0.9 : 0.25)
            HStack {
                if drag > 0 {
                    Image(systemName: item.kind == .count ? "plus" : "checkmark")
                    Spacer()
                } else {
                    Spacer()
                    Image(systemName: "xmark")
                }
            }
            .font(.system(size: 17, weight: .bold))
            .foregroundStyle(armed ? NoopHTMLColor.canvas : NoopHTMLColor.ink)
            .scaleEffect(armed ? 1.15 : 0.9)
            .padding(.horizontal, 24)
        }
        .opacity(drag == 0 ? 0 : 1)
        .animation(NoopMotion.overshoot, value: armed)
    }

    private var swipe: some Gesture {
        DragGesture(minimumDistance: 14)
            .onChanged { value in
                if horizontal == nil {
                    horizontal = abs(value.translation.width) > abs(value.translation.height) * 1.4
                }
                guard horizontal == true else { return }
                let w = value.translation.width

                drag = abs(w) < threshold ? w : (w < 0 ? -1 : 1) * (threshold + (abs(w) - threshold) * 0.3)
                let nowArmed = abs(w) >= threshold
                if nowArmed != armed {
                    armed = nowArmed
                    NoopHaptics.play(.tick)
                }
            }
            .onEnded { value in
                defer { horizontal = nil; armed = false }
                guard horizontal == true else { return }
                let projected = value.predictedEndTranslation.width
                let right = value.translation.width > 0
                let commit = armed || abs(projected) > threshold * 2
                noopWithAnimation(.spring(duration: 0.38, bounce: 0.22)) {
                    drag = 0
                    guard commit else { return }
                    if right {
                        if case .count(let n) = answer { change(.count(n + 1)) }
                        else { change(item.kind == .count ? .count(1) : .yes) }
                    } else {
                        change(.no)
                    }
                }
            }
    }

    private func quickAnswer() {
        noopWithAnimation(NoopMotion.settle) {
            switch item.kind {
            case .yesNo, .amount: change(answer == .yes ? .none : .yes)
            case .count:
                if case .count(let n) = answer { change(.count(n + 1)) } else { change(.count(1)) }
            case .scale: break
            }
        }
    }

    private var scoreWord: String? {
        guard case .score(let v) = answer else { return nil }
        return MoodStore.label(for: v)
    }

    @ViewBuilder private var control: some View {
        switch item.kind {
        case .count: NoopJournalCounter(item: item, answer: answer, change: change)
        case .scale: NoopJournalScale(item: item, answer: answer, change: change)
        case .yesNo, .amount: NoopJournalYesNo(item: item, answer: answer, change: change)
        }
    }
}

private struct NoopJournalMark: View {
    let symbol: String
    let on: Bool
    let fill: Color
    let label: String
    let action: () -> Void

    var body: some View {
        Button { noopWithAnimation(NoopMotion.overshoot, action) } label: {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(on ? NoopHTMLColor.canvas : NoopHTMLColor.faint)
                .frame(width: 40, height: 40)
                .background(on ? fill : Color.white.opacity(0.06), in: Circle())
                .scaleEffect(on ? 1 : 0.94)
                .frame(width: 44, height: 44)
                .contentShape(Circle())
        }
        .buttonStyle(NoopPlainHitStyle())
        .accessibilityLabel(label.noopLocalized)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

private struct NoopJournalYesNo: View {
    let item: LogItem
    let answer: NoopJournalAnswer
    let change: (NoopJournalAnswer) -> Void

    var body: some View {
        HStack(spacing: 2) {
            NoopJournalMark(symbol: "xmark", on: answer == .no, fill: NoopHTMLColor.inkSoft, label: String(localized: "\(item.name), no")) {
                change(answer == .no ? .none : .no)
            }
            NoopJournalMark(symbol: "checkmark", on: answer == .yes, fill: item.tint, label: String(localized: "\(item.name), yes")) {
                change(answer == .yes ? .none : .yes)
            }
        }
        .sensoryFeedback(.impact(weight: .light), trigger: answer)
    }
}

private struct NoopJournalCounter: View {
    let item: LogItem
    let answer: NoopJournalAnswer
    let change: (NoopJournalAnswer) -> Void

    private var count: Int { if case .count(let n) = answer { n } else { 0 } }

    var body: some View {
        HStack(spacing: 2) {
            if count > 0 {
                NoopJournalMark(symbol: "minus", on: false, fill: .clear, label: String(localized: "One less \(item.name.noopLocalized)")) {
                    change(.count(count - 1))
                }
                Text("\(count)")
                    .font(NoopHTMLFont.outfit(NoopType.body))
                    .foregroundStyle(NoopHTMLColor.ink)
                    .monospacedDigit()
                    .contentTransition(.numericText(value: Double(count)))
                    .frame(minWidth: 22)
            } else {
                NoopJournalMark(symbol: "xmark", on: answer == .no, fill: NoopHTMLColor.inkSoft, label: String(localized: "No \(item.name)")) {
                    change(answer == .no ? .none : .no)
                }
            }
            NoopJournalMark(symbol: "plus", on: count > 0, fill: item.tint, label: String(localized: "One more \(item.name.noopLocalized)")) {
                change(.count(count + 1))
            }
        }
        .sensoryFeedback(.impact(weight: .light), trigger: answer)
    }
}

private struct NoopJournalScale: View {
    let item: LogItem
    let answer: NoopJournalAnswer
    let change: (NoopJournalAnswer) -> Void

    private var value: Int { if case .score(let v) = answer { v } else { 0 } }

    static func color(for value: Int) -> Color {
        switch value {
        case ...2: NoopHTMLColor.amber
        case 3: NoopHTMLColor.warm
        default: NoopHTMLColor.green
        }
    }

    var body: some View {
        HStack(spacing: 0) {
            ForEach(1...5, id: \.self) { v in
                Button {
                    noopWithAnimation(NoopMotion.overshoot) { change(value == v ? .none : .score(v)) }
                } label: {
                    Capsule()
                        .fill(v <= value ? Self.color(for: value) : Color.white.opacity(0.1))
                        .frame(width: 22, height: 10)
                        .frame(width: 26, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(NoopPlainHitStyle())
                .accessibilityLabel("\(item.name), \(MoodStore.label(for: v))")
                .accessibilityAddTraits(value == v ? .isSelected : [])
            }
        }
        .sensoryFeedback(.selection, trigger: answer)
    }
}

struct NoopJournalHeroRing: View {
    struct Segment: Identifiable {
        let id: String
        let tint: Color
        let answered: Bool
    }
    let segments: [Segment]

    private var finished: Bool { segments.allSatisfy(\.answered) }
    private let width: CGFloat = 8

    var body: some View {
        ZStack {
            if finished {
                Circle().fill(NoopHTMLColor.green.opacity(0.22)).blur(radius: 18)
                    .transition(.opacity)
            }
            ForEach(Array(segments.enumerated()), id: \.element.id) { index, segment in
                let n = Double(segments.count)
                let gap = n > 1 ? min(0.02, 0.25 / n) + 0.022 : 0
                Circle()
                    .trim(from: Double(index) / n + gap / 2, to: Double(index + 1) / n - gap / 2)
                    .stroke(segment.answered ? segment.tint : Color.white.opacity(0.09),
                            style: StrokeStyle(lineWidth: width, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(NoopMotion.settle, value: segment.answered)
            }
            if finished {
                Image(systemName: "checkmark")
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(NoopHTMLColor.green)
                    .transition(.scale(scale: 0.9).combined(with: .opacity))
            } else {
                Text("\(segments.filter(\.answered).count)/\(segments.count)")
                    .font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold))
                    .foregroundStyle(NoopHTMLColor.copy)
                    .monospacedDigit()
            }
        }
        .frame(width: 92, height: 92)
        .scaleEffect(finished ? 1.04 : 1)
        .animation(.spring(duration: 0.5, bounce: 0.3), value: finished)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(finished ? String(localized: "All answered") : String(localized: "\(segments.filter(\.answered).count) of \(segments.count) answered"))
    }
}

private struct NoopJournalWeekStrip: View {
    let selected: String

    let today: String
    let progress: [String: Double]
    let pick: (String) -> Void

    let move: (String) -> Void
    @Namespace private var pill
    @State private var forward = false

    private var days: [Date] {

        let cal = Calendar.current
        let today = Repository.dayKeyDate(self.today) ?? cal.startOfDay(for: Date())
        let picked = Repository.dayKeyDate(selected) ?? today
        let back = max(0, cal.dateComponents([.day], from: picked, to: today).day ?? 0)
        let end = cal.date(byAdding: .day, value: -(back / 7) * 7, to: today) ?? today
        return (0..<7).reversed().compactMap { cal.date(byAdding: .day, value: -$0, to: end) }
    }

    var body: some View {
        HStack(spacing: 4) {
            ForEach(days, id: \.self) { date in
                let key = Repository.localDayKey(date)
                let isSelected = key == selected
                let isToday = key == today
                let filled = progress[key] ?? 0
                Button { pick(key) } label: {
                    VStack(spacing: 5) {
                        Text(date.formatted(.dateTime.weekday(.narrow)))
                            .font(NoopHTMLFont.sans(NoopType.eyebrow, weight: .medium))
                            .foregroundStyle(isSelected ? NoopHTMLColor.canvas.opacity(0.6) : isToday ? NoopHTMLColor.blueLight : NoopHTMLColor.muted)
                        Text("\(Calendar.current.component(.day, from: date))")
                            .font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(isSelected ? NoopHTMLColor.canvas : NoopHTMLColor.ink)
                        ZStack(alignment: .leading) {
                            Capsule().fill(isSelected ? NoopHTMLColor.canvas.opacity(0.15) : Color.white.opacity(0.09))
                            Capsule()
                                .fill(filled >= 1 ? NoopHTMLColor.green : isSelected ? NoopHTMLColor.canvas : NoopHTMLColor.blue)
                                .frame(width: 22 * filled)
                                .opacity(filled > 0 ? 1 : 0)
                        }
                        .frame(width: 22, height: 4)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 72)
                    .background {
                        if isSelected {
                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                .fill(NoopHTMLColor.ink)
                                .matchedGeometryEffect(id: "pill", in: pill)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(NoopPlainHitStyle())
                .accessibilityLabel(date.formatted(date: .complete, time: .omitted) + (filled > 0 ? ", logged" : ""))
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .id(days.first)
        .transition(.push(from: forward ? .trailing : .leading))
        .clipped()
        .contentShape(Rectangle())
        .highPriorityGesture(
            DragGesture(minimumDistance: 24).onEnded { value in
                guard abs(value.translation.width) > abs(value.translation.height) * 1.4 else { return }
                shiftWeek(forward: value.translation.width < 0)
            }
        )
        .accessibilityAction(named: "Previous week") { shiftWeek(forward: false) }
        .accessibilityAction(named: "Next week") { shiftWeek(forward: true) }
    }

    private func shiftWeek(forward next: Bool) {
        let cal = Calendar.current
        let today = Repository.dayKeyDate(self.today) ?? cal.startOfDay(for: Date())
        guard let date = Repository.dayKeyDate(selected),
              let moved = cal.date(byAdding: .day, value: next ? 7 : -7, to: date) else { return }
        let target = min(moved, today)
        guard target != date else { NoopHaptics.play(.edge); return }
        forward = next
        NoopHaptics.play(.tick)
        move(Repository.localDayKey(target))
    }
}

private struct NoopFaceSwitch: View {
    @Binding var selection: String

    var badge = 0
    @Namespace private var pill

    var body: some View {
        HStack(spacing: 0) {
            ForEach(["Timeline", "Journal"], id: \.self) { name in
                Button { noopWithAnimation(NoopMotion.settle) { selection = name } } label: {
                    HStack(spacing: 4) {
                        Text(name.noopLocalized)
                        if name == "Journal", badge > 0, selection != name {
                            Text("\(badge)")
                                .font(NoopHTMLFont.sans(11, weight: .bold))
                                .foregroundStyle(NoopHTMLColor.blueLight)
                                .monospacedDigit()
                        }
                    }
                    .font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold))
                    .foregroundStyle(selection == name ? NoopHTMLColor.canvas : NoopHTMLColor.copy)
                    .padding(.horizontal, 12)
                    .frame(height: 36)
                        .background {
                            if selection == name {
                                Capsule().fill(NoopHTMLColor.ink).matchedGeometryEffect(id: "pill", in: pill)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(NoopPlainHitStyle())
                .accessibilityAddTraits(selection == name ? .isSelected : [])
            }
        }
        .padding(3)
        .background(Color.white.opacity(0.07), in: Capsule())
        .sensoryFeedback(.selection, trigger: selection)
    }
}

struct NoopTimelineUndo {
    let id = UUID()
    let label: String
    let action: () async -> Void
}

struct NoopJournalUndo {
    let id = UUID()
    let label: String
    let rows: [(LogItem, String)]
}

