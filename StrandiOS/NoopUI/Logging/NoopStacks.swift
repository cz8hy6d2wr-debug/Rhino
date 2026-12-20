#if os(iOS)
import SwiftUI
import WhoopStore
import UserNotifications

@MainActor
final class NoopStacksStore: ObservableObject {
    static let shared = NoopStacksStore()

    enum Slot: String, Codable, CaseIterable, Identifiable {
        case morning, midday, evening
        var id: String { rawValue }
        var title: String { rawValue.capitalized }
        var defaultMinute: Int {
            switch self {
            case .morning: 7 * 60
            case .midday: 13 * 60
            case .evening: 21 * 60
            }
        }
    }

    struct Item: Codable, Identifiable, Equatable {
        var id = UUID().uuidString

        var item: String
        var dose: String
        var slot: Slot
        var name: String { LogCatalog.item(id: item)?.name ?? item }
    }

    private struct Stored: Codable {
        var items: [Item]
        var minutes: [String: Int]
        var remind: Bool
        var afterWake: Bool

        var followUp: Bool?
    }

    static let doses = ["1 capsule", "2 capsules", "1 scoop", "2 scoops", "5 g", "10 g", "1,000 IU", "1 tablet"]

    static let afterWakeMinutes = 15

    static let followUpHours = 3

    @Published private(set) var items: [Item]
    @Published private(set) var minutes: [String: Int]
    @Published private(set) var remind: Bool

    @Published private(set) var takenRows: [LogEntryRow] = []
    @Published private(set) var afterWake: Bool

    @Published private(set) var followUp: Bool

    private static let key = "noop.stacks.v1"
    private static let wakeKey = "noop.stacks.wokeAt"
    private let defaults = UserDefaults.standard

    private var takenToday: Set<String> = []

    private init() {
        let s = defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(Stored.self, from: $0) }
        items = s?.items ?? []
        minutes = s?.minutes ?? [:]
        remind = s?.remind ?? false
        afterWake = s?.afterWake ?? false
        followUp = s?.followUp ?? true
    }

    private func save() {
        let s = Stored(items: items, minutes: minutes, remind: remind, afterWake: afterWake, followUp: followUp)
        if let data = try? JSONEncoder().encode(s) { defaults.set(data, forKey: Self.key) }
        schedule()
        Self.publishWidget()
    }

    func taken(_ item: Item) -> Bool { takenRows.contains { $0.item == item.item } }
    var takenCount: Int { items.filter(taken).count }

    func reload(repo: Repository) async {

        let today = NoopCycleDay.today(repo)
        let fresh = await repo.logEntries(day: today).filter { row in items.contains { $0.item == row.item } }

        guard fresh.map(\.id) != takenRows.map(\.id) else { return }
        noopWithAnimation(NoopMotion.quick) { takenRows = fresh }
        noteTaken(Set(fresh.map(\.item)))
    }

    func toggle(_ item: Item, repo: Repository, navigation: NoopNavigation?) async {
        if taken(item) {
            NoopHaptics.play(.tick)
            for row in takenRows where row.item == item.item { _ = await repo.deleteLogEntry(row) }
        } else {
            NoopHaptics.play(.add)
            _ = await repo.addLogEntry(item: item.item, day: NoopCycleDay.today(repo),
                                       start: Int(Date().timeIntervalSince1970), answer: true, note: item.dose)
        }
        navigation?.journalRevision += 1
        await reload(repo: repo)
        Self.publishWidget()
    }

    func takeAll(_ group: [Item], repo: Repository, navigation: NoopNavigation) async {
        let day = NoopCycleDay.today(repo)
        let now = Int(Date().timeIntervalSince1970)
        NoopHaptics.play(.add)
        for item in group where !taken(item) {
            _ = await repo.addLogEntry(item: item.item, day: day, start: now, answer: true, note: item.dose)
        }
        navigation.journalRevision += 1
        await reload(repo: repo)
        Self.publishWidget()
    }

    static func publishWidget() {
        Task { @MainActor in
            if let model = AppModel.shared { await WidgetPanelsPublisher.publish(from: model, force: true) }
        }
    }

    func minute(_ slot: Slot) -> Int { minutes[slot.rawValue] ?? slot.defaultMinute }

    func add(_ item: Item) { items.append(item); save() }
    func remove(_ id: String) { items.removeAll { $0.id == id }; save() }
    func setMinute(_ slot: Slot, _ m: Int) { minutes[slot.rawValue] = m; save() }
    func setAfterWake(_ on: Bool) { afterWake = on; save() }
    func setFollowUp(_ on: Bool) {
        followUp = on
        save()
        if on { UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in } }
    }

    func setRemind(_ on: Bool) {
        remind = on
        save()
        if on { UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in } }
    }

    func noteTaken(_ ids: Set<String>) {
        guard ids != takenToday else { return }
        takenToday = ids
        schedule()
        Self.publishWidget()
    }

    func wokeUp(at woke: Date) {
        guard afterWake || followUp else { return }
        if let known = defaults.object(forKey: Self.wakeKey) as? Date, Calendar.current.isDate(known, inSameDayAs: woke) { return }
        defaults.set(woke, forKey: Self.wakeKey)
        schedule()
    }

    private func schedule(now: Date = Date()) {
        let center = UNUserNotificationCenter.current()
        let cal = Calendar.current
        let ids = (0..<3).flatMap { day in Slot.allCases.map { "noop.stacks.\($0.rawValue).\(day)" } + ["noop.stacks.followup.\(day)"] }
        center.removePendingNotificationRequests(withIdentifiers: ids)
        scheduleFollowUp(now: now)
        guard remind else { return }
        let woke = defaults.object(forKey: Self.wakeKey) as? Date
        for day in 0..<3 {
            guard let date = cal.date(byAdding: .day, value: day, to: cal.startOfDay(for: now)) else { continue }
            for slot in Slot.allCases {
                let due = items.filter { $0.slot == slot && (day > 0 || !takenToday.contains($0.item)) }
                guard !due.isEmpty else { continue }
                var at = date.addingTimeInterval(TimeInterval(minute(slot) * 60))
                if day == 0, slot == .morning, afterWake, let woke, cal.isDate(woke, inSameDayAs: now) {
                    at = woke.addingTimeInterval(TimeInterval(Self.afterWakeMinutes * 60))

                    if at <= now, now.timeIntervalSince(woke) < 2 * 3600 { at = now.addingTimeInterval(60) }
                }
                guard at > now else { continue }
                let content = UNMutableNotificationContent()
                content.title = String(localized: "\(slot.title) stack")
                content.body = due.map(\.name).joined(separator: ", ")
                content.sound = .default
                content.interruptionLevel = .active
                let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, at.timeIntervalSince(now)), repeats: false)
                center.add(UNNotificationRequest(identifier: "noop.stacks.\(slot.rawValue).\(day)", content: content, trigger: trigger))
            }
        }
    }

    private func scheduleFollowUp(now: Date) {
        guard followUp else { return }
        let center = UNUserNotificationCenter.current()
        let cal = Calendar.current
        let woke = defaults.object(forKey: Self.wakeKey) as? Date
        let wakeMinute = woke.map { cal.component(.hour, from: $0) * 60 + cal.component(.minute, from: $0) } ?? minute(.morning)
        for day in 0..<3 {
            guard let date = cal.date(byAdding: .day, value: day, to: cal.startOfDay(for: now)) else { continue }
            let due = items.filter { $0.slot == .morning && (day > 0 || !takenToday.contains($0.item)) }
            let at: Date
            if day == 0 {
                guard let woke, cal.isDate(woke, inSameDayAs: now) else { continue }
                at = woke.addingTimeInterval(TimeInterval(Self.followUpHours * 3600))
            } else {
                at = date.addingTimeInterval(TimeInterval((wakeMinute + Self.followUpHours * 60) * 60))
            }
            guard !due.isEmpty, at > now else { continue }
            let content = UNMutableNotificationContent()
            content.title = String(localized: "Your morning stack is still waiting")
            content.body = due.map(\.name).joined(separator: ", ")
            content.sound = .default
            content.interruptionLevel = .active
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, at.timeIntervalSince(now)), repeats: false)
            center.add(UNNotificationRequest(identifier: "noop.stacks.followup.\(day)", content: content, trigger: trigger))
        }
    }
}

struct NoopStacksCard: View {
    var navigation: NoopNavigation

    var day: String? = nil
    @ObservedObject private var store = NoopStacksStore.shared

    @State private var pastRows: [LogEntryRow] = []
    @Environment(Repository.self) private var repo
    @State private var editing = false

    @State private var picked: NoopStacksStore.Slot?

    @State private var allBurst: NoopCelebration?

    private var filled: [NoopStacksStore.Slot] {
        NoopStacksStore.Slot.allCases.filter { slot in store.items.contains { $0.slot == slot } }
    }
    private var done: Bool { !store.items.isEmpty && takenCount == store.items.count }

    var body: some View {
        TimelineView(.everyMinute) { context in
            let shown = picked.flatMap { filled.contains($0) ? $0 : nil } ?? dueSlot(now: context.date)
            VStack(alignment: .leading, spacing: NoopSpace.s) {
                header(shown)
                if store.items.isEmpty {
                    emptyShelf
                } else {
                    if filled.count > 1, let shown {
                        NoopTabs(options: filled.map { (tabLabel($0), $0) },
                                 selection: Binding(get: { shown }, set: { picked = $0 }),
                                 tints: Dictionary(uniqueKeysWithValues: filled.map { ($0, NoopHTMLColor.warm) }))
                    }
                    if let shown {
                        NoopCapsuleShelf(items: store.items.filter { $0.slot == shown },
                                         taken: { isTaken($0) },
                                         toggle: { item in Task { await toggle(item) } })
                    }
                }
            }

            .fixedSize(horizontal: false, vertical: true)
            .modifier(NoopToneCard(tone: NoopHTMLColor.warm, strength: done ? 0.2 : 0.12))

            .noopCelebrate(allBurst, in: RoundedRectangle(cornerRadius: NoopRadius.panel, style: .continuous))
            .onChange(of: done) { was, now in
                if now, !was { allBurst = .init(symbol: "checkmark.circle.fill", tint: NoopHTMLColor.warm, count: 5, sweep: true) }
            }
        }
        .sensoryFeedback(.success, trigger: done) { was, isDone in !was && isDone }
        .task(id: "\(repo.refreshSeq)|\(navigation.journalRevision)|\(store.items.count)|\(day ?? "")") {
            if let day {
                pastRows = await repo.logEntries(day: day).filter { row in store.items.contains { $0.item == row.item } }
            } else {
                await store.reload(repo: repo)
            }
        }
        .sheet(isPresented: $editing) { NoopStacksSheet(navigation: navigation).noopSheet() }
    }

    private func header(_ shown: NoopStacksStore.Slot?) -> some View {
        let group = shown.map { slot in store.items.filter { $0.slot == slot } } ?? []
        let left = group.filter { !isTaken($0) }
        return HStack(spacing: NoopSpace.xs) {
            Button { editing = true } label: {
                HStack(spacing: NoopSpace.xs) {
                    Image(systemName: "pills.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(NoopHTMLColor.warm)
                        .frame(width: 28, height: 28)
                        .background(NoopHTMLColor.warm.opacity(0.16), in: Circle())
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Stacks")
                            .font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold))
                            .foregroundStyle(NoopHTMLColor.ink)
                        Text(summary(left: left.count))
                            .font(NoopHTMLFont.sans(NoopType.caption, weight: done ? .semibold : .regular))
                            .foregroundStyle(done ? NoopHTMLColor.warm : NoopHTMLColor.copy)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(NoopHTMLPressStyle())
            .accessibilityLabel("Edit stacks")
            if left.count > 1 {
                Button {
                    Task {
                        if day == nil { await store.takeAll(group, repo: repo, navigation: navigation) }
                        else { for item in group where !isTaken(item) { await toggle(item) } }
                    }
                } label: {
                    Text("Take all")
                        .font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold))
                        .foregroundStyle(NoopHTMLColor.warm)
                        .padding(.horizontal, 12)
                        .frame(height: 30)
                        .background(NoopHTMLColor.warm.opacity(0.14), in: Capsule())
                        .noopHitTarget()
                }
                .buttonStyle(NoopHTMLPressStyle())
            } else {
                Button { editing = true } label: {
                    Image(systemName: store.items.isEmpty ? "plus" : "chevron.right")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(NoopHTMLColor.faint)
                        .noopHitTarget()
                }
                .buttonStyle(NoopHTMLPressStyle())
                .accessibilityLabel(store.items.isEmpty ? "Add a supplement" : "Edit stacks")
            }
        }
    }

    private func summary(left: Int) -> String {
        if store.items.isEmpty { return String(localized: "Add what you take, and tick it off each day") }
        if done { return day == nil ? String(localized: "All taken today") : String(localized: "All taken that day") }
        if day != nil { return String(localized: "\(store.items.count - takenCount) not ticked that day") }
        let rest = store.items.count - takenCount
        return left > 0 ? String(localized: "\(rest) left today") : String(localized: "This one's done \u{00B7} \(rest) left today")
    }

    private func tabLabel(_ slot: NoopStacksStore.Slot) -> String {
        let all = store.items.filter { $0.slot == slot }
        return all.allSatisfy(isTaken) ? "\(slot.title.noopLocalized) \u{2713}" : slot.title.noopLocalized
    }

    private var emptyShelf: some View {
        Button { editing = true } label: {
            HStack(alignment: .bottom, spacing: NoopSpace.s) {
                ForEach(0..<3, id: \.self) { i in
                    Capsule()
                        .strokeBorder(NoopHTMLColor.warm.opacity(0.45), style: StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
                        .frame(width: 22, height: 54)
                        .rotationEffect(.degrees(Double(i - 1) * 8))
                }
                Spacer(minLength: 0)
            }
            .padding(.top, NoopSpace.xs)
            .contentShape(Rectangle())
        }
        .buttonStyle(NoopHTMLPressStyle())
        .accessibilityLabel("Add a supplement")
    }

    private func left(in slot: NoopStacksStore.Slot) -> Int {
        store.items.filter { $0.slot == slot && !isTaken($0) }.count
    }

    private func minuteNow(_ now: Date) -> Int {
        let c = Calendar.current.dateComponents([.hour, .minute], from: now)
        return (c.hour ?? 0) * 60 + (c.minute ?? 0)
    }

    private func dueSlot(now: Date) -> NoopStacksStore.Slot? {
        let open = filled.filter { left(in: $0) > 0 }
        let m = minuteNow(now)
        return open.last { store.minute($0) <= m } ?? open.first ?? filled.last
    }

    private func isTaken(_ item: NoopStacksStore.Item) -> Bool {
        day == nil ? store.taken(item) : pastRows.contains { $0.item == item.item && $0.answer != false }
    }

    private var takenCount: Int { store.items.filter(isTaken).count }

    private func toggle(_ item: NoopStacksStore.Item) async {
        guard let day else { await store.toggle(item, repo: repo, navigation: navigation); return }
        if isTaken(item) {
            NoopHaptics.play(.tick)
            for row in pastRows where row.item == item.item { _ = await repo.deleteLogEntry(row) }
        } else {
            NoopHaptics.play(.add)
            _ = await repo.addLogEntry(item: item.item, day: day, start: nil, answer: true, note: item.dose)
        }
        navigation.journalRevision += 1
        pastRows = await repo.logEntries(day: day).filter { row in store.items.contains { $0.item == row.item } }
    }
}

struct NoopCapsuleShelf: View {
    let items: [NoopStacksStore.Item]
    let taken: (NoopStacksStore.Item) -> Bool
    let toggle: (NoopStacksStore.Item) -> Void
    var height: CGFloat = 58

    var add: (() -> Void)? = nil
    var remove: ((NoopStacksStore.Item) -> Void)? = nil

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var burst: (id: String, celebration: NoopCelebration)?

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 66), spacing: 0)], alignment: .leading, spacing: NoopSpace.m) {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                cell(item, index: index)
                    .noopCelebrate(burst?.id == item.id ? burst?.celebration : nil)
                    .contextMenu {
                        if let remove { Button("Remove", systemImage: "trash", role: .destructive) { remove(item) } }
                    }
            }
            if let add {
                Button(action: add) {
                    VStack(spacing: 6) {
                        ZStack(alignment: .bottom) {
                            Capsule().fill(Color.white.opacity(0.08)).frame(height: 3)
                            Capsule()
                                .strokeBorder(NoopHTMLColor.warm.opacity(0.5), style: StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
                                .frame(width: height * 0.4, height: height)
                                .overlay { Image(systemName: "plus").font(.system(size: 12, weight: .bold)).foregroundStyle(NoopHTMLColor.warm) }
                                .offset(y: -3)
                        }
                        .frame(height: height + 4)
                        Text("Add")
                            .font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold))
                            .foregroundStyle(NoopHTMLColor.warm)
                        Text(" ").font(NoopHTMLFont.sans(NoopType.eyebrow))
                    }
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(NoopHTMLPressStyle())
                .accessibilityLabel("Add a supplement")
            }
        }
    }

    private func cell(_ item: NoopStacksStore.Item, index: Int) -> some View {
        let on = taken(item)
        let lean: Double = index.isMultiple(of: 2) ? 90 : -90
        return Button {
            if !on { burst = (item.id, NoopCelebration(symbol: "pills.fill", tint: NoopHTMLColor.warm)) }
            toggle(item)
        } label: {
            VStack(spacing: 6) {
                ZStack(alignment: .bottom) {

                    Capsule().fill(Color.white.opacity(0.08)).frame(height: 3)
                    NoopCapsuleShape(color: NoopCapsuleColor.of(item.item), height: height)
                        .rotationEffect(.degrees(on && !reduceMotion ? lean : 0))

                        .offset(y: on && !reduceMotion ? (height - height * 0.4) / 2 - 3 : -3)
                        .opacity(on ? 0.45 : 1)
                        .overlay(alignment: .topTrailing) {
                            if on {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 9, weight: .heavy))
                                    .foregroundStyle(NoopHTMLColor.warmInk)
                                    .frame(width: 16, height: 16)
                                    .background(NoopHTMLColor.warm, in: Circle())
                                    .offset(x: 8, y: height * 0.35)
                                    .transition(.scale(scale: 0.6).combined(with: .opacity))
                            }
                        }
                }
                .frame(height: height + 4)
                .animation(.spring(duration: 0.45, bounce: 0.25).delay(Double(index) * 0.04), value: on)
                VStack(spacing: 1) {
                    Text(item.name.noopLocalized)
                        .font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold))
                        .foregroundStyle(on ? NoopHTMLColor.muted : NoopHTMLColor.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    Text(item.dose.noopLocalized)
                        .font(NoopHTMLFont.sans(NoopType.eyebrow))
                        .foregroundStyle(NoopHTMLColor.muted)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(NoopHTMLPressStyle())
        .sensoryFeedback(.impact(weight: .light), trigger: on)
        .accessibilityLabel("\(item.name), \(item.dose)")
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityHint(on ? "Taken. Tap to take it back." : "Tap when taken.")
    }
}

struct NoopCapsuleShape: View {
    let color: Color
    var height: CGFloat = 58

    var body: some View {
        VStack(spacing: 0) {
            Rectangle().fill(color)
            Rectangle().fill(Color.white.opacity(0.82)).overlay(color.opacity(0.28))
        }
        .overlay(alignment: .leading) {
            Capsule().fill(Color.white.opacity(0.28))
                .frame(width: height * 0.07)
                .padding(.vertical, height * 0.12)
                .padding(.leading, height * 0.07)
        }
        .clipShape(Capsule())
        .frame(width: height * 0.4, height: height)
        .accessibilityHidden(true)
    }
}

enum NoopCapsuleColor {
    private static let known: [String: Color] = [
        "fishOil": NoopHTMLColor.amber,
        "magnesium": NoopHTMLColor.night,
        "creatine": NoopHTMLColor.blueLight,
        "protein": NoopHTMLColor.warm,
    ]
    private static let palette: [Color] = [
        NoopHTMLColor.warm, NoopHTMLColor.aqua, NoopHTMLColor.blush, NoopHTMLColor.night,
        NoopHTMLColor.green, NoopHTMLColor.blueLight, NoopHTMLColor.volt, NoopHTMLColor.amber,
    ]

    static func of(_ id: String) -> Color {
        if let c = known[id] { return c }
        var h: UInt32 = 2_166_136_261
        for u in id.utf16 { h = (h ^ UInt32(u)) &* 16_777_619 }
        return palette[Int(h % UInt32(palette.count))]
    }
}

private struct NoopStacksRing: View {
    let taken: Int
    let total: Int

    var body: some View {
        ZStack {
            Circle().stroke(Color.white.opacity(0.1), lineWidth: 3)
            Circle()
                .trim(from: 0, to: total > 0 ? CGFloat(taken) / CGFloat(total) : 0)
                .stroke(NoopHTMLColor.warm, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .noopAnimation(NoopMotion.quick, value: taken)
            Image(systemName: total > 0 && taken == total ? "checkmark" : "pills.fill")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(NoopHTMLColor.warm)
                .contentTransition(.symbolEffect(.replace))
        }
        .frame(width: 38, height: 38)

        .shadow(color: NoopHTMLColor.warm.opacity(total > 0 && taken == total ? 0.55 : 0), radius: 8)
        .noopAnimation(NoopMotion.reveal, value: taken == total)
    }
}

struct NoopStacksSheet: View {
    var navigation: NoopNavigation
    @ObservedObject private var store = NoopStacksStore.shared
    @Environment(Repository.self) private var repo
    @Environment(\.dismiss) private var dismiss
    @State private var addingTo: NoopStacksStore.Slot?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: NoopSpace.l) {
                if store.items.isEmpty {
                    empty
                } else {
                    HStack(spacing: NoopSpace.s) {
                        NoopStacksRing(taken: store.takenCount, total: store.items.count)
                        Text("\(store.takenCount) of \(store.items.count) taken today")
                            .font(NoopHTMLFont.sans(NoopType.subhead, weight: .medium))
                            .foregroundStyle(NoopHTMLColor.ink)
                            .contentTransition(.numericText())
                    }
                    ForEach(NoopStacksStore.Slot.allCases) { shelf($0) }
                    remindersCard
                }
            }
            .padding(.horizontal, NoopSpace.l)
            .padding(.top, NoopSpace.s)
            .padding(.bottom, NoopSpace.xxl)
        }
        .scrollIndicators(.hidden)
        .noopSheetHeader { NoopSheetHeader(title: "Stacks") { dismiss() } }
        .background(NoopCanvasFill())
        .sheet(item: $addingTo) { NoopStackAddSheet(slot: $0).noopSheet() }
        .task(id: store.items.count) { await store.reload(repo: repo) }
    }

    private var empty: some View {
        VStack(spacing: NoopSpace.s) {
            Image(systemName: "pills.fill")
                .font(.system(size: 30, weight: .medium))
                .foregroundStyle(NoopHTMLColor.warm)
                .padding(.top, NoopSpace.xl)
            Text("What do you take?")
                .font(NoopHTMLFont.outfit(NoopType.title3))
                .foregroundStyle(NoopHTMLColor.ink)
            Text("Vitamins, creatine, anything you take regularly. Tick each off during the day, and it lands on your Timeline.")
                .font(NoopHTMLFont.sans(NoopType.footnote))
                .foregroundStyle(NoopHTMLColor.copy)
                .multilineTextAlignment(.center)
            NoopActionButton(title: "Add a supplement") { addingTo = .morning }
                .padding(.top, NoopSpace.s)
        }
        .frame(maxWidth: .infinity)
    }

    private func shelf(_ slot: NoopStacksStore.Slot) -> some View {
        let items = store.items.filter { $0.slot == slot }
        let taken = items.filter(store.taken).count
        return VStack(alignment: .leading, spacing: NoopSpace.s) {
            HStack(spacing: NoopSpace.xs) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(slot.title.noopLocalized)
                        .font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold))
                        .foregroundStyle(NoopHTMLColor.ink)
                    Text(items.isEmpty ? String(localized: "Nothing here yet") : String(localized: "\(taken) of \(items.count) taken"))
                        .font(NoopHTMLFont.sans(NoopType.caption))
                        .foregroundStyle(taken == items.count && !items.isEmpty ? NoopHTMLColor.warm : NoopHTMLColor.copy)
                }
                Spacer(minLength: 0)
                DatePicker(slot.title, selection: Binding(
                    get: { Calendar.current.startOfDay(for: Date()).addingTimeInterval(TimeInterval(store.minute(slot) * 60)) },
                    set: { d in
                        let c = Calendar.current.dateComponents([.hour, .minute], from: d)
                        store.setMinute(slot, (c.hour ?? 0) * 60 + (c.minute ?? 0))
                    }), displayedComponents: .hourAndMinute)
                    .labelsHidden()
                    .tint(NoopHTMLColor.warm)
            }
            NoopCapsuleShelf(items: items,
                             taken: { store.taken($0) },
                             toggle: { item in Task { await store.toggle(item, repo: repo, navigation: navigation) } },
                             add: { addingTo = slot },
                             remove: { store.remove($0.id) })
        }
        .modifier(NoopToneCard(tone: NoopHTMLColor.warm, strength: items.isEmpty ? 0 : 0.08))
    }

    private var remindersCard: some View {
        VStack(spacing: 0) {
            Toggle("Remind me at each time", isOn: Binding(get: { store.remind }, set: { store.setRemind($0) }))
                .frame(minHeight: 48)
            if store.remind {
                Divider().overlay(NoopHTMLColor.border)
                Toggle("Morning: \(NoopStacksStore.afterWakeMinutes) min after I wake", isOn: Binding(get: { store.afterWake }, set: { store.setAfterWake($0) }))
                    .frame(minHeight: 48)
            }
            Divider().overlay(NoopHTMLColor.border)
            Toggle("3 hours after I wake if the morning stack is missed", isOn: Binding(get: { store.followUp }, set: { store.setFollowUp($0) }))
                .frame(minHeight: 48)
        }
        .font(NoopHTMLFont.sans(NoopType.footnote))
        .foregroundStyle(NoopHTMLColor.ink)
        .tint(NoopHTMLColor.warm)
        .padding(.horizontal, NoopSpace.m)
        .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous))
    }
}

private struct NoopStackAddSheet: View {
    @ObservedObject private var store = NoopStacksStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var picked: LogItem?
    @State private var dose = NoopStacksStore.doses[0]
    @State private var slot: NoopStacksStore.Slot

    init(slot: NoopStacksStore.Slot) { _slot = State(initialValue: slot) }

    private var choices: [LogItem] {
        let have = Set(store.items.map(\.item))
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        return LogCatalog.items.filter { item in
            item.group == .supplements && !have.contains(item.id)
                && (q.isEmpty || item.name.lowercased().contains(q) || item.aliases.contains { $0.contains(q) })
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: NoopSpace.l) {
                if let picked {
                    Text(picked.name.noopLocalized).font(NoopHTMLFont.outfit(NoopType.title3)).foregroundStyle(NoopHTMLColor.ink)
                    VStack(alignment: .leading, spacing: NoopSpace.xs) {
                        NoopSectionLabel("How much")
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: NoopSpace.xs)], alignment: .leading, spacing: NoopSpace.xs) {
                            ForEach(NoopStacksStore.doses, id: \.self) { d in
                                NoopChip(title: d, isOn: dose == d) { dose = d }
                            }
                        }
                    }
                    VStack(alignment: .leading, spacing: NoopSpace.xs) {
                        NoopSectionLabel("When")
                        NoopTabs(options: NoopStacksStore.Slot.allCases.map { ($0.title, $0) }, selection: $slot)
                    }
                    NoopActionButton(title: "Add") {
                        store.add(.init(item: picked.id, dose: dose, slot: slot))
                        NoopHaptics.play(.add)
                        dismiss()
                    }
                } else {
                    TextField("Search supplements", text: $query)
                        .font(NoopHTMLFont.sans(NoopType.footnote))
                        .foregroundStyle(NoopHTMLColor.ink)
                        .padding(.horizontal, NoopSpace.m)
                        .frame(minHeight: 44)
                        .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.control, style: .continuous))
                    VStack(spacing: 0) {
                        ForEach(Array(choices.enumerated()), id: \.element.id) { i, item in
                            if i > 0 { Divider().overlay(NoopHTMLColor.border) }
                            Button { picked = item } label: {
                                HStack(spacing: NoopSpace.s) {
                                    Image(systemName: item.symbol).font(.system(size: 15, weight: .medium))
                                        .foregroundStyle(NoopHTMLColor.warm).frame(width: 22)
                                    Text(item.name.noopLocalized).font(NoopHTMLFont.sans(NoopType.footnote)).foregroundStyle(NoopHTMLColor.ink)
                                    Spacer(minLength: 0)
                                    NoopChevron()
                                }
                                .frame(minHeight: 48)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(NoopHTMLPressStyle())
                        }
                    }
                    .padding(.horizontal, NoopSpace.m)
                    .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous))
                }
            }
            .padding(.horizontal, NoopSpace.l)
            .padding(.top, NoopSpace.s)
            .padding(.bottom, NoopSpace.xxl)
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .noopSheetHeader { NoopSheetHeader(title: "Add a supplement") { dismiss() } }
        .background(NoopCanvasFill())
    }
}

struct NoopAlarmRow: View {
    var navigation: NoopNavigation

    var needMin: Double = 0

    var latencyMin: Double?
    @EnvironmentObject private var behavior: BehaviorStore
    @Environment(AppModel.self) private var model
    @AppStorage("alarm.lastWake") private var lastWakeRaw: Data = Data()
    @AppStorage("alarm.skippedWake") private var skippedRaw: Double = 0
    @AppStorage("alarm.oneOff") private var oneOffRaw: Double = 0
    @AppStorage("alarm.extraSchedules") private var extrasRaw: Data = Data()

    private static let radius: CGFloat = 22

    private static let windDown: TimeInterval = 3 * 3600

    var body: some View {
        let _ = (lastWakeRaw, skippedRaw, oneOffRaw, extrasRaw)
        Button {
            NoopHaptics.play(.tick)
            navigation.push(.alarm)
        } label: {
            TimelineView(.everyMinute) { context in
                card(now: context.date)
            }
        }
        .buttonStyle(NoopHTMLPressStyle())
    }

    @ViewBuilder
    private func card(now: Date) -> some View {
        let next = model.nextWakeAlarm
        if let wake = WakeSchedules.lastWake, let stopped = wake.stoppedAt,
           now >= stopped, now.timeIntervalSince(stopped) < 3 * 3600 {
            woke(wake, stopped: stopped, next: next, now: now)
        } else if let next, next > now {
            armed(next, now: now)
        } else {
            off
        }
    }

    private func armed(_ next: Date, now: Date) -> some View {
        let bed = bedtime(for: next, now: now)
                let warmth = bed.map { min(1, max(0, 1 - $0.lightsOut.timeIntervalSince(now) / Self.windDown)) } ?? 0
        let skipped = WakeSchedules.skipped.flatMap { $0 > now ? $0 : nil }
        return VStack(alignment: .leading, spacing: NoopSpace.s) {
            header(glyph: .alarm, tone: NoopHTMLColor.night, title: String(localized: "Next alarm"),
                   trailing: String(localized: "in \(NoopAlarmText.until(next, now: now))"))
            HStack(alignment: .firstTextBaseline, spacing: NoopSpace.xs) {
                NoopAlarmClock(date: next, size: NoopType.title1)
                    .contentTransition(.numericText())
                Text(NoopAlarmText.day(next, now: now))
                    .font(NoopHTMLFont.sans(NoopType.subhead))
                    .foregroundStyle(NoopHTMLColor.copy)
            }
            if let bed {
                NoopNightAhead(awake: bed.lightsOut.timeIntervalSince(now) / next.timeIntervalSince(now))
                bedLine(bed, next: next, now: now)
            }
            if let skipped {
                Text("Skipping \(Self.relative(skipped, now: now)) \(AppClock.hourMinute(skipped))")
                    .font(NoopHTMLFont.sans(NoopType.caption))
                    .foregroundStyle(NoopHTMLColor.muted)
                    .monospacedDigit()
            }
        }
        .modifier(NoopToneCard(tone: NoopHTMLColor.night, strength: 0.12 + 0.16 * warmth, radius: Self.radius))
        .accessibilityElement(children: .combine)
    }

    private func bedLine(_ bed: (lightsOut: Date, needMin: Double, lights: Bool), next: Date, now: Date) -> some View {
        let late = now >= bed.lightsOut
        let lead = late ? String(localized: "Past bedtime")
            : bed.lights ? String(localized: "Lights out by \(AppClock.hourMinute(bed.lightsOut))")
            : String(localized: "Asleep by \(AppClock.hourMinute(bed.lightsOut))")
        let tail = late ? String(localized: "\(NoopRestRecord.duration(next.timeIntervalSince(now) / 60)) left to sleep")
            : String(localized: "\(NoopRestRecord.duration(bed.needMin)) need")
        return HStack(spacing: NoopSpace.xs) {
            Text(lead)
                .font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold))
                .foregroundStyle(late ? NoopHTMLColor.nightLight : NoopHTMLColor.inkSoft)
            Spacer(minLength: 0)
            Text(tail)
                .font(NoopHTMLFont.sans(NoopType.caption))
                .foregroundStyle(NoopHTMLColor.copy)
        }
        .monospacedDigit()
    }

    private func woke(_ wake: WakeSchedules.WakeRecord, stopped: Date, next: Date?, now: Date) -> some View {
        let snoozes = wake.snoozes == 0 ? String(localized: "no snooze")
            : wake.snoozes == 1 ? String(localized: "1 snooze") : String(localized: "\(wake.snoozes) snoozes")
        let place: String = switch wake.stoppedOn {
        case "strap": String(localized: "Stopped on the strap")
        case "phone": String(localized: "Stopped on the phone")
        default: String(localized: "Stopped in Aura")
        }
        return VStack(alignment: .leading, spacing: NoopSpace.s) {
            header(glyph: nil, tone: NoopHTMLColor.warm, title: String(localized: "Good morning"), trailing: nil)
            HStack(alignment: .firstTextBaseline, spacing: NoopSpace.xs) {
                Text("Up at")
                    .font(NoopHTMLFont.sans(NoopType.subhead))
                    .foregroundStyle(NoopHTMLColor.copy)
                NoopAlarmClock(date: stopped, size: NoopType.title1)
            }
            HStack(spacing: NoopSpace.xs) {
                Text("\(place) \u{00B7} \(snoozes)")
                    .font(NoopHTMLFont.sans(NoopType.caption))
                    .foregroundStyle(NoopHTMLColor.copy)
                Spacer(minLength: 0)
                if let next {
                    Text("Next \(Self.relative(next, now: now)) \(AppClock.hourMinute(next))")
                        .font(NoopHTMLFont.sans(NoopType.caption))
                        .foregroundStyle(NoopHTMLColor.muted)
                }
            }
            .monospacedDigit()
        }
        .modifier(NoopToneCard(tone: NoopHTMLColor.warm, strength: 0.16, radius: Self.radius))
        .accessibilityElement(children: .combine)
    }

    private var off: some View {
        VStack(alignment: .leading, spacing: NoopSpace.xs) {
            header(glyph: .alarm, tone: NoopHTMLColor.faint, title: String(localized: "Alarm off"), trailing: nil)
            Text("Set one, and Aura counts your bedtime back from it.")
                .font(NoopHTMLFont.sans(NoopType.caption))
                .foregroundStyle(NoopHTMLColor.copy)
                .fixedSize(horizontal: false, vertical: true)
        }
        .modifier(NoopToneCard(tone: NoopHTMLColor.faint, strength: 0, radius: Self.radius))
        .accessibilityElement(children: .combine)
    }

    private func header(glyph: NoopCanonicalGlyphName?, tone: Color, title: String, trailing: String?) -> some View {
        HStack(spacing: NoopSpace.xs) {
            Group {
                if let glyph {
                    NoopCanonicalGlyph(name: glyph, size: 15, color: tone)
                } else {
                    Image(systemName: "sunrise.fill").font(.system(size: 13, weight: .semibold)).foregroundStyle(tone)
                }
            }
            .frame(width: 28, height: 28)
            .background(tone.opacity(0.16), in: Circle())
            Text(title)
                .font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold))
                .foregroundStyle(NoopHTMLColor.ink)
            Spacer(minLength: 0)
            if let trailing {
                Text(trailing)
                    .font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold))
                    .foregroundStyle(tone)
                    .monospacedDigit()
                    .contentTransition(.numericText())
            }
            NoopFixedChevron(direction: .right, color: NoopHTMLColor.chevronDim)
        }
    }

    private static func relative(_ date: Date, now: Date) -> String {
        let cal = Calendar.current
        let day = NoopAlarmText.day(date, now: now)
        let near = cal.isDate(date, inSameDayAs: now)
            || cal.date(byAdding: .day, value: 1, to: now).map { cal.isDate(date, inSameDayAs: $0) } == true
        return near ? day.localizedLowercase : day
    }

    private func bedtime(for next: Date, now: Date) -> (lightsOut: Date, needMin: Double, lights: Bool)? {
        guard needMin > 0, next.timeIntervalSince(now) < 24 * 3600 else { return nil }
        let back = (needMin + (latencyMin ?? 0)) * 60
        return (next.addingTimeInterval(-back), needMin, latencyMin != nil)
    }
}

private struct NoopNightAhead: View {

    let awake: Double

    var body: some View {
        GeometryReader { proxy in
            let split = proxy.size.width * min(1, max(0, awake))
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.07))
                Capsule()
                    .fill(LinearGradient(colors: [NoopHTMLColor.night.opacity(0.55), NoopHTMLColor.night],
                                         startPoint: .leading, endPoint: .trailing))
                    .frame(width: max(6, proxy.size.width - split))
                    .offset(x: min(split, proxy.size.width - 6))
                Circle().fill(NoopHTMLColor.ink).frame(width: 6, height: 6)
            }
        }
        .frame(height: 6)
        .accessibilityHidden(true)
    }
}

struct NoopToneCard: ViewModifier {
    let tone: Color
    let strength: Double
    var radius: CGFloat = 22

    var fill: Double = 0
    @Environment(\.noopSkyBehind) private var skyBehind

    func body(content: Content) -> some View {
        content
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .fill(LinearGradient(colors: [tone.opacity(strength), NoopHTMLColor.card(sky: skyBehind)],
                                             startPoint: .topLeading, endPoint: .bottomTrailing))
                    if fill > 0 {
                        GeometryReader { proxy in
                            Rectangle().fill(tone.opacity(0.08))
                                .frame(width: proxy.size.width * min(1, fill))
                        }
                        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
                    }
                }
            }
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(strength > 0 ? tone.opacity(min(0.35, strength + 0.1)) : NoopHTMLColor.border, lineWidth: 0.5))
            .contentShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
    }
}
#endif
