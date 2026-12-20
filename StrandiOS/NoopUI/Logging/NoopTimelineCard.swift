import SwiftUI
import WhoopStore

struct NoopTimelineCard: View {
    var navigation: NoopNavigation

    var daysBack = 0
    @Environment(Repository.self) private var repo

    @State private var rows: [LogEntryRow] = []
    @State private var spans: [LogTimeline.Span] = []

    @State private var foods: [String: FoodLogRow] = [:]
    @AppStorage(NoopFood.key) private var foodOn = true

    private var dayDate: Date {
        if daysBack == 0 { return NoopCycleDay.date(NoopCycleDay.today(repo)) ?? Calendar.current.startOfDay(for: Date()) }
        return Calendar.current.date(byAdding: .day, value: -daysBack, to: Calendar.current.startOfDay(for: Date())) ?? Date()
    }
    private var dayStart: Int { Int(dayDate.timeIntervalSince1970) }
    private var today: String { Repository.localDayKey(dayDate) }

    private var timed: [LogEntryRow] {
        rows.filter { $0.start != nil && $0.answer != false && !LogCatalog.automatic.contains($0.item) }
    }

    private var latest: [[LogEntryRow]] {
        LogTimeline.stacks(timed.filter { $0.item != FoodLog.item }.sorted { ($0.start ?? 0) > ($1.start ?? 0) })
    }

    private var meals: [[LogEntryRow]] {
        var out: [[LogEntryRow]] = []
        for food in timed.filter({ $0.item == FoodLog.item }).sorted(by: { ($0.start ?? 0) < ($1.start ?? 0) }) {
            if let last = out.last?.last?.start, (food.start ?? 0) - last <= LogTimeline.mealWindow {
                out[out.count - 1].append(food)
            } else {
                out.append([food])
            }
        }
        return out
    }

    private enum LatestEvent: Identifiable {
        case logged([LogEntryRow])
        case meal([LogEntryRow])
        case session(LogTimeline.Span)
        var id: String {
            switch self {
            case .logged(let stack): stack.first?.id ?? ""
            case .meal(let foods): "meal-" + (foods.first?.id ?? "")
            case .session(let span): span.id
            }
        }
        var time: Int {
            switch self {
            case .logged(let stack): stack.first?.start ?? 0
            case .meal(let foods): foods.last?.start ?? 0
            case .session(let span): span.start
            }
        }
    }

    private var latestEvents: [LatestEvent] {
        let sessions = spans.filter { $0.kind == .workout }.map(LatestEvent.session)
        let all = latest.map(LatestEvent.logged) + (foodOn ? meals : []).map(LatestEvent.meal) + sessions
        return Array(all.sorted { $0.time > $1.time }.prefix(3))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: NoopSpace.s) {
            HStack {
                NoopSectionLabel("Timeline")
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(NoopHTMLColor.faint)
            }
            if latestEvents.isEmpty {
                Text(daysBack == 0 ? "Nothing logged yet today." : "Nothing logged this day.")
                    .font(NoopHTMLFont.sans(NoopType.caption))
                    .foregroundStyle(NoopHTMLColor.copy)
            } else {

                VStack(spacing: 0) {
                    ForEach(Array(latestEvents.enumerated()), id: \.element.id) { index, event in
                        if index > 0 { Rectangle().fill(NoopHTMLColor.border).frame(height: 0.5) }
                        switch event {
                        case .logged(let stack): if let row = stack.first { line(row, stack: stack) }
                        case .meal(let foods): mealLine(foods)
                        case .session(let span): sessionLine(span)
                        }
                    }
                }
            }
            NoopActionButton(title: "View timeline", variant: .secondary, size: .medium) { navigation.push(.journal) }
        }
        .padding(NoopSpace.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous)
            .fill(LinearGradient(colors: [Color.white.opacity(0.075), Color.white.opacity(0.045)], startPoint: .top, endPoint: .bottom)))
        .overlay(RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous).strokeBorder(NoopHTMLColor.borderStrong, lineWidth: 0.5))
        .contentShape(RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous))
        .onTapGesture { navigation.push(.journal) }
        .accessibilityAction(named: "Open the Timeline") { navigation.push(.journal) }
        .task(id: "\(daysBack)|\(repo.refreshSeq)|\(navigation.workoutRevision)|\(navigation.journalRevision)|\(navigation.logRevision)") { await reload() }
    }

    private func sessionLine(_ span: LogTimeline.Span) -> some View {
        entry(time: span.start, title: span.title.noopLocalized,
              detail: [LogTimeline.hoursMinutes(span.duration), span.detail].compactMap { $0 }.joined(separator: " · ")) {
            NoopLogTile(symbol: NoopFitnessCardioLive.symbol(for: span.strength ? NoopSportIcon.strength : (span.sport ?? "")),
                        tint: NoopLogDisplay.tint(span))
        }
    }

    private func line(_ row: LogEntryRow, stack: [LogEntryRow]) -> some View {
        let item = NoopLogDisplay.item(row.item)
        let repeats = stack.count

        var total = row
        if repeats > 1, row.unit == "ml" || row.unit == "mg" { total.amount = stack.compactMap(\.amount).reduce(0, +) }
        return entry(time: row.start ?? dayStart, title: item.name.noopLocalized + (repeats > 1 ? " ×\(repeats)" : ""),
                     detail: NoopLogDisplay.value(total)?.noopLocalized) {
            NoopLogTile(symbol: item.symbol, tint: item.tint, picture: item.picture)
        }
    }

    private func mealLine(_ group: [LogEntryRow]) -> some View {
        let start = group.first?.start ?? dayStart
        let title = group.count == 1 ? NoopLogDisplay.name(group[0])
            : FoodLog.mealName(at: Date(timeIntervalSince1970: TimeInterval(start))).noopLocalized
        let total = Nutrients.total(group.compactMap { foods[$0.id]?.nutrients })

        let main = group.max { ($0.amount ?? 0) < ($1.amount ?? 0) }
        return entry(time: start, title: title, detail: nil, macros: total) {
            NoopFoodIcon(id: main.flatMap { foods[$0.id]?.foodId }, name: main?.note ?? "", size: 36)
        }
    }

    private func entry<Icon: View>(time: Int, title: String, detail: String?, macros: Nutrients? = nil,
                                   @ViewBuilder icon: () -> Icon) -> some View {
        HStack(spacing: 12) {
            icon()
            VStack(alignment: .leading, spacing: 2) {
                Text(NoopLogDisplay.clock(time))
                    .font(NoopHTMLFont.sans(NoopType.eyebrow, weight: .medium))
                    .foregroundStyle(NoopHTMLColor.faint)
                    .monospacedDigit()
                Text(title)
                    .font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold))
                    .foregroundStyle(NoopHTMLColor.ink)
                if let food = macros {

                    NoopMacroLine(kcal: food[.energy] ?? food.energyFromMacros, nutrients: food)
                } else if let detail, !detail.isEmpty {
                    Text(detail)
                        .font(NoopHTMLFont.sans(NoopType.caption))
                        .foregroundStyle(NoopHTMLColor.copy)
                        .monospacedDigit()
                }
            }
            .lineLimit(1)
            Spacer(minLength: 0)
        }
        .padding(.vertical, 10)
        .accessibilityElement(children: .combine)
    }

    private func reload() async {
        let fresh = await repo.logEntries(day: today)
        let food = await repo.foodDay(today)
        foods = Dictionary(food.foods.map { ($0.entry.id, $0.food) }, uniquingKeysWith: { a, _ in a })
        noopWithAnimation(NoopMotion.settle) { rows = fresh }
        spans = await NoopLogDisplay.spans(repo: repo, dayStart: dayStart,
                                           through: daysBack == 0 ? Int(Date().timeIntervalSince1970) : nil)
    }
}
