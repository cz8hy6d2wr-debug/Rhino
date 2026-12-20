import SwiftUI
import WhoopStore

enum NoopPageTimelineKind {
    case sleep, recovery, strain

    var title: String {
        switch self {
        case .sleep: "Sleep timeline"
        case .recovery: "Recovery timeline"
        case .strain: "Strain timeline"
        }
    }

    fileprivate var span: LogTimeline.Span.Kind { self == .strain ? .workout : .sleep }
    fileprivate var readsEveningBefore: Bool { self != .strain }

    private static let sleepItems: Set<String> = [
        "coffee", "tea", "energyDrink", "lateCaffeine", "alcohol", "lateMeal", "magnesium", "melatonin",
        "sleepMeds", "sleepInterruption", "nap", "intimacy", "tobacco", "cannabis", "cbd", "mindfulness",
        "breathing", "sauna", "hotTub", "stress",
    ]
    private static let strainItems: Set<String> = [
        "sauna", "hotTub", "iceBath", "coldShower", "stretching", "massage", "percussion", "compression",
        "physio", "injury", "protein", "creatine", "electrolytes",
    ]

    fileprivate func wants(_ item: LogItem) -> Bool {
        switch self {
        case .sleep:
            return item.group == .sleepSetup || Self.sleepItems.contains(item.id)
        case .recovery:
            if item.id == "mood" || item.id == "weight" { return false }
            return [.recovery, .supplements, .health, .medicines, .substances, .custom].contains(item.group)
                || ["alcohol", "nap", "lateMeal", "lateCaffeine"].contains(item.id)
        case .strain:
            return Self.strainItems.contains(item.id)
        }
    }
}

struct NoopPageTimeline: View {
    let kind: NoopPageTimelineKind

    let day: String
    var navigation: NoopNavigation
    @Environment(Repository.self) private var repo

    private struct Event: Identifiable, Equatable {
        let id: String
        let time: Int
        let symbol: String
        let tint: Color
        let title: String
        let detail: String?
        var picture: String? = nil
    }

    @State private var read: [Event]?
    @MainActor private static var lastRead: [String: [Event]] = [:]
    private var readKey: String { "\(kind.title)|\(day)" }
    private var events: [Event] { read ?? Self.lastRead[readKey] ?? [] }
    private let shown = 4

    var body: some View {
        VStack(alignment: .leading, spacing: NoopSpace.s) {
            VStack(alignment: .leading, spacing: 2) {
                Text(kind.title.noopLocalized)
                    .font(NoopHTMLFont.sans(NoopType.body, weight: .semibold))
                    .foregroundStyle(NoopHTMLColor.ink)
                Text(events.count == 1 ? String(localized: "1 event") : String(localized: "\(events.count) events"))
                    .font(NoopHTMLFont.sans(NoopType.caption))
                    .foregroundStyle(NoopHTMLColor.copy)
                    .monospacedDigit()
                    .contentTransition(.numericText(value: Double(events.count)))
            }
            VStack(spacing: NoopSpace.m) {
                if events.isEmpty {
                    empty
                } else {
                    ForEach(events.prefix(shown)) { row($0) }
                }
                NoopActionButton(title: events.count > shown ? String(localized: "View all \(events.count)") : String(localized: "View timeline"),
                                 variant: .secondary, size: .medium, action: open)
            }
            .padding(NoopSpace.m)
            .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous).strokeBorder(NoopHTMLColor.border, lineWidth: 0.5))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .task(id: "\(day)|\(repo.refreshSeq)|\(navigation.workoutRevision)|\(navigation.journalRevision)|\(navigation.logRevision)") { await reload() }
    }

    private var empty: some View {
        HStack(spacing: 12) {
            Circle().fill(Color.white.opacity(0.05)).frame(width: 42, height: 42)
            Text("No events")
                .font(NoopHTMLFont.sans(NoopType.subhead, weight: .medium))
                .foregroundStyle(NoopHTMLColor.copy)
            Spacer(minLength: 0)
        }
    }

    private func row(_ event: Event) -> some View {
        Button(action: open) {
            HStack(spacing: 12) {
                NoopLogTile(symbol: event.symbol, tint: event.tint, side: 42, picture: event.picture)
                VStack(alignment: .leading, spacing: 1) {
                    Text(clock(event.time))
                        .font(NoopHTMLFont.sans(NoopType.eyebrow, weight: .medium))
                        .foregroundStyle(NoopHTMLColor.faint)
                        .monospacedDigit()
                    Text(event.title.noopLocalized)
                        .font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold))
                        .foregroundStyle(NoopHTMLColor.ink)
                    if let detail = event.detail {
                        Text(detail.noopLocalized)
                            .font(NoopHTMLFont.sans(NoopType.caption))
                            .foregroundStyle(NoopHTMLColor.copy)
                            .monospacedDigit()
                    }
                }
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(NoopHTMLColor.faint)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(NoopHTMLPressStyle())
    }

    private var dayStart: Int {
        Int((Repository.dayKeyDate(day) ?? Calendar.current.startOfDay(for: Date())).timeIntervalSince1970)
    }

    private func clock(_ ts: Int) -> String {
        ts < dayStart ? String(localized: "Day before, \(NoopLogDisplay.clock(ts))") : NoopLogDisplay.clock(ts)
    }

    private func open() {
        navigation.journalDay = day
        navigation.push(.journal)
    }

    private func reload() async {
        let start = dayStart
        let previous = Repository.localDayKey(Date(timeIntervalSince1970: TimeInterval(start - 43_200)))

        let from = kind.readsEveningBefore ? start - 43_200 : start
        let rows = await repo.logEntries(from: kind.readsEveningBefore ? previous : day, to: day)
            .filter { row in
                guard let at = row.start, at >= from, at < start + 86_400, row.answer != false else { return false }
                return kind.wants(NoopLogDisplay.item(row.item))
            }
            .sorted { ($0.start ?? 0) < ($1.start ?? 0) }
        let logged = LogTimeline.stacks(rows).compactMap { stack -> Event? in
            guard let row = stack.first, let at = row.start else { return nil }
            let item = NoopLogDisplay.item(row.item)
            let value = NoopLogDisplay.value(row)
            return Event(id: row.id, time: at, symbol: item.symbol, tint: item.tint,
                         title: { let name = row.item == FoodLog.item ? (row.note ?? item.name) : item.name
                                  return stack.count > 1 ? "\(name) ×\(stack.count)" : name }(), detail: value,
                         picture: item.picture)
        }
        let spans = await NoopLogDisplay.spans(repo: repo, dayStart: start).filter { $0.kind == kind.span }
        let sessions = spans.map { span -> Event in
            let length = LogTimeline.hoursMinutes(span.duration)
            let isNap = span.kind == .sleep && span.duration < 3 * 3600
            let symbol = span.sport.map { NoopFitnessCardioLive.symbol(for: span.strength ? NoopSportIcon.strength : $0) } ?? span.symbol
            return Event(id: span.id, time: span.began ?? span.start, symbol: symbol, tint: NoopLogDisplay.tint(span),
                         title: span.kind == .sleep ? (isNap ? String(localized: "Nap") : String(localized: "Primary sleep")) : span.title,
                         detail: [length, span.detail].compactMap { $0 }.joined(separator: " · "))
        }
        let fresh = (logged + sessions).sorted { $0.time > $1.time }
        Self.lastRead[readKey] = fresh
        if fresh == events, read == nil { read = fresh; return }
        noopWithAnimation(NoopMotion.settle) { read = fresh }
    }
}
