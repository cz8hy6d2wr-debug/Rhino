#if os(iOS)
import SwiftUI
import UserNotifications
import WhoopStore

@MainActor
final class NoopGearStore: ObservableObject {
    static let shared = NoopGearStore()

    enum Kind: String, Codable, CaseIterable, Identifiable {
        case shoes, bike
        var id: String { rawValue }
        var title: String { self == .shoes ? "Shoes" : "Bike" }
        var symbol: String { self == .shoes ? "shoe.2.fill" : "bicycle" }
    }

    enum Use: String, Codable, CaseIterable, Identifiable {
        case running, walking, cycling
        var id: String { rawValue }
        var title: String {
            switch self {
            case .running: "Running"
            case .walking: "Walking"
            case .cycling: "Cycling"
            }
        }
        static func of(_ sport: String) -> Use? {
            let s = sport.lowercased()
            if s.contains("run") || s.contains("jog") { return .running }
            if s.contains("walk") || s.contains("hik") { return .walking }
            if s.contains("cycl") || s.contains("ride") || s.contains("bik") { return .cycling }
            return nil
        }
    }

    struct Gear: Codable, Identifiable, Equatable {
        var id = UUID()
        var kind: Kind
        var name: String

        var startM: Double = 0

        var limitM: Double?
        var defaults: Set<Use> = []
        var addedAt = Date()
        var retiredAt: Date?

        var warned = false
    }

    @Published private(set) var gear: [Gear] = []

    @Published private(set) var picks: [String: String] = [:]

    @Published private(set) var distance: [UUID: Double] = [:]
    @Published private(set) var sessions: [UUID: Int] = [:]
    @Published private(set) var loaded = false

    static let none = "none"
    private let d = UserDefaults.standard
    private enum K {
        static let gear = "noop.gear.list"
        static let picks = "noop.gear.picks"
    }

    var active: [Gear] { gear.filter { $0.retiredAt == nil } }
    var retired: [Gear] { gear.filter { $0.retiredAt != nil } }

    private init() {
        if let data = d.data(forKey: K.gear), let list = try? JSONDecoder().decode([Gear].self, from: data) { gear = list }
        picks = (d.dictionary(forKey: K.picks) as? [String: String]) ?? [:]
    }

    static func key(_ row: WorkoutRow) -> String { "\(row.startTs)|\(row.sport)" }

    func gear(for row: WorkoutRow) -> Gear? {
        if let pick = picks[Self.key(row)] {
            return pick == Self.none ? nil : gear.first { $0.id.uuidString == pick }
        }
        guard let use = Use.of(row.sport) else { return nil }
        let date = Date(timeIntervalSince1970: TimeInterval(row.startTs))
        return gear.first { g in
            g.defaults.contains(use) && date >= g.addedAt && (g.retiredAt.map { date < $0 } ?? true)
        }
    }

    func choices(for row: WorkoutRow) -> [Gear] {
        guard let use = Use.of(row.sport) else { return [] }
        let kind: Kind = use == .cycling ? .bike : .shoes
        return active.filter { $0.kind == kind }
    }

    func pick(_ gear: Gear?, for row: WorkoutRow, repo: Repository) {
        picks[Self.key(row)] = gear?.id.uuidString ?? Self.none
        d.set(picks, forKey: K.picks)
        Task { await refresh(repo: repo) }
    }

    func save(_ item: Gear, repo: Repository) {
        var item = item
        item.name = item.name.trimmingCharacters(in: .whitespacesAndNewlines)

        for i in gear.indices where gear[i].id != item.id && gear[i].kind == item.kind {
            gear[i].defaults.subtract(item.defaults)
        }
        if let i = gear.firstIndex(where: { $0.id == item.id }) { gear[i] = item } else { gear.append(item) }
        persist()
        Task { await refresh(repo: repo) }
    }

    func retire(_ item: Gear, _ retire: Bool, repo: Repository) {
        guard let i = gear.firstIndex(where: { $0.id == item.id }) else { return }
        gear[i].retiredAt = retire ? Date() : nil
        if retire { gear[i].defaults = [] }
        persist()
        Task { await refresh(repo: repo) }
    }

    func delete(_ item: Gear, repo: Repository) {
        gear.removeAll { $0.id == item.id }
        picks = picks.filter { $0.value != item.id.uuidString }
        d.set(picks, forKey: K.picks)
        persist()
        Task { await refresh(repo: repo) }
    }

    func total(_ g: Gear) -> Double { g.startM + (distance[g.id] ?? 0) }

    func fraction(_ g: Gear) -> Double? {
        guard let limit = g.limitM, limit > 0 else { return nil }
        return total(g) / limit
    }

    func refresh(repo: Repository) async {
        let rows = await NoopWorkoutList.rows(repo)
        var meters: [UUID: Double] = [:], counts: [UUID: Int] = [:]
        for row in rows {
            guard let g = gear(for: row), let m = row.distanceM, m > 0 else { continue }
            meters[g.id, default: 0] += m
            counts[g.id, default: 0] += 1
        }
        distance = meters
        sessions = counts
        loaded = true
        await remindIfWorn()
    }

    private func remindIfWorn() async {
        var changed = false
        for i in gear.indices where gear[i].retiredAt == nil && !gear[i].warned {
            guard let limit = gear[i].limitM, total(gear[i]) >= limit else { continue }
            gear[i].warned = true
            changed = true
            let center = UNUserNotificationCenter.current()
            guard await center.notificationSettings().authorizationStatus == .authorized else { continue }
            let content = UNMutableNotificationContent()
            let km = Int((total(gear[i]) / 1000).rounded())
            content.title = gear[i].kind == .shoes ? "Time for a new pair?" : "Time for a service?"
            content.opens("fitness")
            content.body = gear[i].kind == .shoes
                ? String(localized: "\(gear[i].name) have run \(km) km, past the \(Int(limit / 1000)) km you set.")
                : String(localized: "\(gear[i].name) has ridden \(km) km, past the \(Int(limit / 1000)) km you set.")
            try? await center.add(UNNotificationRequest(identifier: "noop.gear.\(gear[i].id.uuidString)",
                                                        content: content, trigger: nil))
        }
        if changed { persist() }
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(gear) { d.set(data, forKey: K.gear) }
    }
}

enum NoopGearText {
    static func distance(_ m: Double, imperial: Bool) -> String {
        let v = imperial ? m / 1609.344 : m / 1000
        let unit = imperial ? "mi" : "km"
        return v >= 10 ? "\(Int(v.rounded()).formatted()) \(unit)" : String(format: "%.1f \(unit)", locale: AppLanguage.activeLocale, v)
    }

    static func tone(_ fraction: Double?) -> Color {
        guard let f = fraction else { return NoopHTMLColor.blueLight }
        return f >= 1 ? NoopHTMLColor.amber : f >= 0.8 ? NoopHTMLColor.warm : NoopHTMLColor.blueLight
    }
}

struct NoopFitnessGearSection: View {
    @Environment(Repository.self) private var repo
    @ObservedObject private var store = NoopGearStore.shared
    @AppStorage(UnitPrefs.systemKey) private var unitSystemRaw = UnitSystem.metric.rawValue
    @AppStorage(UnitPrefs.distanceSystemKey) private var distanceSystemRaw = ""
    @State private var editing: NoopGearStore.Gear?
    @State private var showRetired = false

    private var imperial: Bool {
        UnitPrefs.resolveDistance(system: UnitSystem(rawValue: unitSystemRaw) ?? .metric, override: distanceSystemRaw) == .imperial
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if store.active.isEmpty {
                Button { editing = NoopGearStore.Gear(kind: .shoes, name: "", limitM: 700_000, defaults: [.running]) } label: {
                    HStack(spacing: 13) {
                        Image(systemName: "shoe.2.fill")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(NoopHTMLColor.blueLight)
                            .frame(width: 44, height: 44)
                            .background(NoopHTMLColor.blueLight.opacity(0.14), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Add your shoes or bike")
                                .font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink)
                            Text("Each run, walk or ride adds its distance, and Noop says when a pair is worn out.")
                                .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "plus").font(.system(size: 14, weight: .semibold)).foregroundStyle(NoopHTMLColor.inkSoft)
                    }
                    .padding(16)
                    .overlay(RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous)
                        .strokeBorder(NoopHTMLColor.borderStrong, style: StrokeStyle(lineWidth: 1, dash: [5, 4])))
                    .contentShape(Rectangle())
                }
                .buttonStyle(NoopHTMLPressStyle())
            } else {
                ForEach(store.active) { g in
                    Button { editing = g } label: { NoopGearCard(gear: g, imperial: imperial) }
                        .buttonStyle(NoopHTMLPressStyle())
                }
                HStack {
                    NoopActionButton(title: "Add gear", systemImage: "plus", variant: .plain, size: .small, fullWidth: false) {
                        editing = NoopGearStore.Gear(kind: .shoes, name: "", limitM: 700_000,
                                                     defaults: store.active.contains { $0.defaults.contains(.running) } ? [] : [.running])
                    }
                    Spacer()
                    if !store.retired.isEmpty {
                        NoopActionButton(title: showRetired ? String(localized: "Hide retired") : String(localized: "Retired (\(store.retired.count))"),
                                         variant: .plain, size: .small, fullWidth: false) {
                            noopWithAnimation(NoopMotion.swap) { showRetired.toggle() }
                        }
                    }
                }
            }
            if showRetired {
                ForEach(store.retired) { g in
                    Button { editing = g } label: { NoopGearCard(gear: g, imperial: imperial).opacity(0.55) }
                        .buttonStyle(NoopHTMLPressStyle())
                        .transition(.opacity)
                }
            }
        }
        .padding(.bottom, 22)
        .task {
            #if DEBUG

            if ProcessInfo.processInfo.arguments.contains("--noop-gear-sample"), store.gear.isEmpty {
                store.save(.init(kind: .shoes, name: "Pegasus 41", startM: 212_000, limitM: 700_000, defaults: [.running]), repo: repo)
                store.save(.init(kind: .shoes, name: "Novablast 5", startM: 655_000, limitM: 700_000, defaults: [.walking]), repo: repo)
                store.save(.init(kind: .bike, name: "Canyon Endurace", startM: 1_840_000, defaults: [.cycling]), repo: repo)
            }
            #endif
            await store.refresh(repo: repo)
        }
        .sheet(item: $editing) { g in NoopGearSheet(gear: g, isNew: !store.gear.contains { $0.id == g.id }).noopSheet() }
    }
}

struct NoopGearCard: View {
    let gear: NoopGearStore.Gear
    let imperial: Bool
    @ObservedObject private var store = NoopGearStore.shared

    var body: some View {
        let fraction = store.fraction(gear)
        let tone = NoopGearText.tone(fraction)
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 13) {
                Image(systemName: gear.kind.symbol)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(tone)
                    .frame(width: 44, height: 44)
                    .background(tone.opacity(0.14), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text((gear.name.isEmpty ? gear.kind.title : gear.name).noopLocalized)
                        .font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold))
                        .foregroundStyle(NoopHTMLColor.ink)
                        .lineLimit(1)
                    Text(subtitle.noopLocalized)
                        .font(NoopHTMLFont.sans(NoopType.caption))
                        .foregroundStyle(NoopHTMLColor.copy)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                if let f = fraction, f >= 1, gear.retiredAt == nil {
                    Text(gear.kind == .shoes ? "Time to replace" : "Service due")
                        .font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold))
                        .foregroundStyle(NoopHTMLColor.amber)
                        .padding(.horizontal, 9).frame(minHeight: 24)
                        .background(NoopHTMLColor.amber.opacity(0.14), in: Capsule())
                }
            }
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(NoopGearText.distance(store.total(gear), imperial: imperial))
                    .font(NoopHTMLFont.outfit(NoopType.title3))
                    .foregroundStyle(NoopHTMLColor.ink)
                    .monospacedDigit()
                    .contentTransition(.numericText(value: store.total(gear)))
                if let limit = gear.limitM {
                    Text("of \(NoopGearText.distance(limit, imperial: imperial))")
                        .font(NoopHTMLFont.sans(NoopType.caption))
                        .foregroundStyle(NoopHTMLColor.copy)
                }
                Spacer()
                if let f = fraction, f < 1, let limit = gear.limitM {
                    Text("\(NoopGearText.distance(limit - store.total(gear), imperial: imperial)) left")
                        .font(NoopHTMLFont.sans(NoopType.caption))
                        .foregroundStyle(NoopHTMLColor.faint)
                        .monospacedDigit()
                }
            }
            if let f = fraction {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.07))
                        Capsule().fill(tone).frame(width: max(6, geo.size.width * min(1, f)))
                    }
                }
                .frame(height: 6)
                .noopAnimation(.smooth(duration: 0.5), value: f)
            }
        }
        .padding(16)
        .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.panel, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: NoopRadius.panel, style: .continuous).strokeBorder(NoopHTMLColor.border, lineWidth: 0.5))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText.noopLocalized)
        .accessibilityAddTraits(.isButton)
    }

    private var subtitle: String {
        if let retired = gear.retiredAt { return "Retired " + retired.formatted(.dateTime.month(.abbreviated).year()) }
        let count = store.sessions[gear.id] ?? 0
        let uses = gear.defaults.sorted { $0.rawValue < $1.rawValue }.map { $0.title.lowercased() }
        let sessions = count == 0 ? String(localized: "No sessions yet") : count == 1 ? String(localized: "1 session") : String(localized: "\(count) sessions")
        return uses.isEmpty ? sessions : String(localized: "\(sessions) · default for \(uses.formatted(.list(type: .and).locale(AppLanguage.activeLocale)))")
    }

    private var accessibilityText: String {
        var line = "\(gear.name.isEmpty ? gear.kind.title : gear.name), \(NoopGearText.distance(store.total(gear), imperial: imperial))"
        if let limit = gear.limitM { line += String(localized: " of \(NoopGearText.distance(limit, imperial: imperial))") }
        return line
    }
}

struct NoopGearSheet: View {
    @State var gear: NoopGearStore.Gear
    let isNew: Bool
    @Environment(Repository.self) private var repo
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var store = NoopGearStore.shared
    @State private var startKm: Double = 0
    @State private var hasLimit = true
    @State private var limitKm: Double = 700
    @State private var confirmDelete = false
    @FocusState private var nameFocused: Bool

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: NoopSpace.l) {
                NoopSheetHeader(title: isNew ? "Add gear" : "Gear") { dismiss() }

                HStack(spacing: 8) {
                    ForEach(NoopGearStore.Kind.allCases) { k in
                        NoopChip(title: k.title, systemImage: k.symbol, isOn: gear.kind == k, size: .medium) {
                            noopWithAnimation(NoopMotion.swap) {
                                gear.kind = k
                                gear.defaults = k == .bike ? [.cycling] : [.running]
                                hasLimit = k == .shoes
                            }
                        }
                    }
                }

                field("Name") {
                    TextField(gear.kind == .shoes ? "Pegasus 41" : "Road bike", text: $gear.name)
                        .font(NoopHTMLFont.sans(NoopType.subhead))
                        .foregroundStyle(NoopHTMLColor.ink)
                        .focused($nameFocused)
                        .submitLabel(.done)
                }

                field(gear.kind == .shoes ? "Distance already on them" : "Distance already on it") {
                    HStack {
                        TextField("0", value: $startKm, format: .number.precision(.fractionLength(0...1)))
                            .keyboardType(.decimalPad)
                            .font(NoopHTMLFont.sans(NoopType.subhead))
                            .foregroundStyle(NoopHTMLColor.ink)
                        Text("km").font(NoopHTMLFont.sans(NoopType.subhead)).foregroundStyle(NoopHTMLColor.copy)
                    }
                }

                VStack(alignment: .leading, spacing: NoopSpace.s) {
                    NoopToggleRow(title: gear.kind == .shoes ? "Remind me to replace them" : "Remind me to service it",
                                  subtitle: gear.kind == .shoes ? "Most running shoes are worn out between 500 and 900 km." : nil,
                                  isOn: $hasLimit)
                    if hasLimit {
                        HStack {
                            Text("At").font(NoopHTMLFont.sans(NoopType.footnote)).foregroundStyle(NoopHTMLColor.copy)
                            Slider(value: $limitKm, in: gear.kind == .shoes ? 300...1200 : 1000...10000,
                                   step: gear.kind == .shoes ? 50 : 500)
                                .tint(NoopHTMLColor.blueLight)
                            Text("\(Int(limitKm)) km")
                                .font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold))
                                .foregroundStyle(NoopHTMLColor.ink)
                                .monospacedDigit()
                                .frame(minWidth: 76, alignment: .trailing)
                                .contentTransition(.numericText(value: limitKm))
                        }
                        .sensoryFeedback(.selection, trigger: limitKm)
                        .transition(.opacity)
                    }
                }
                .padding(NoopSpace.m)
                .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous))

                VStack(alignment: .leading, spacing: NoopSpace.s) {
                    NoopSectionLabel("Use by default for")
                    HStack(spacing: 8) {
                        ForEach(gear.kind == .bike ? [NoopGearStore.Use.cycling] : [.running, .walking]) { u in
                            NoopChip(title: u.title, isOn: gear.defaults.contains(u)) {
                                noopWithAnimation(NoopMotion.swap) {
                                    if gear.defaults.contains(u) { gear.defaults.remove(u) } else { gear.defaults.insert(u) }
                                }
                            }
                        }
                    }
                    Text(gear.kind == .shoes ? "New sessions of that sport use this pair. Change any session on its own screen." : "New sessions of that sport use this bike. Change any session on its own screen.")
                        .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.faint)
                        .fixedSize(horizontal: false, vertical: true)
                }

                NoopActionButton(title: isNew ? "Add" : "Save", systemImage: "checkmark",
                                 enabled: !gear.name.trimmingCharacters(in: .whitespaces).isEmpty) {
                    gear.startM = startKm * 1000
                    gear.limitM = hasLimit ? limitKm * 1000 : nil
                    if let limit = gear.limitM, store.total(gear) < limit { gear.warned = false }
                    store.save(gear, repo: repo)
                    dismiss()
                }

                if !isNew {
                    HStack {
                        NoopActionButton(title: gear.retiredAt == nil ? "Retire" : "Bring back", variant: .secondary, size: .medium) {
                            store.retire(gear, gear.retiredAt == nil, repo: repo)
                            dismiss()
                        }
                        NoopActionButton(title: "Delete", variant: .destructive, size: .medium) { confirmDelete = true }
                    }
                }
            }
            .padding(.horizontal, NoopSpace.l)
            .padding(.bottom, NoopSpace.xxl)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(NoopCanvasFill())
        .onAppear {
            startKm = (gear.startM / 1000 * 10).rounded() / 10
            hasLimit = gear.limitM != nil
            limitKm = (gear.limitM ?? (gear.kind == .shoes ? 700_000 : 5_000_000)) / 1000
            if isNew { nameFocused = true }
        }
        .confirmationDialog(String(localized: "Delete \(gear.name)?"), isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) { store.delete(gear, repo: repo); dismiss() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Its distance and which sessions used it are forgotten. Retire it instead to keep the history.")
        }
    }

    private func field<Content: View>(_ label: String, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: NoopSpace.xs) {
            NoopSectionLabel(label)
            content()
                .padding(.horizontal, NoopSpace.m)
                .frame(height: 52)
                .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: NoopRadius.control, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: NoopRadius.control, style: .continuous).strokeBorder(NoopHTMLColor.border, lineWidth: 0.5))
        }
    }
}

struct NoopSessionGearRow: View {
    let row: WorkoutRow
    @Environment(Repository.self) private var repo
    @ObservedObject private var store = NoopGearStore.shared

    var body: some View {
        let choices = store.choices(for: row)
        if !choices.isEmpty {
            let current = store.gear(for: row)
            Menu {
                ForEach(choices) { g in
                    Button { store.pick(g, for: row, repo: repo) } label: {
                        if current?.id == g.id { Label(g.name, systemImage: "checkmark") } else { Text(g.name.noopLocalized) }
                    }
                }
                Divider()
                Button { store.pick(nil, for: row, repo: repo) } label: {
                    if current == nil { Label("No gear", systemImage: "checkmark") } else { Text("No gear") }
                }
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: (current?.kind ?? (NoopGearStore.Use.of(row.sport) == .cycling ? .bike : .shoes)).symbol)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(NoopHTMLColor.copy)
                        .frame(width: 22)
                    Text(current?.kind == .bike || NoopGearStore.Use.of(row.sport) == .cycling ? "Bike" : "Shoes")
                        .font(NoopHTMLFont.sans(NoopType.subhead))
                        .foregroundStyle(NoopHTMLColor.copy)
                    Spacer()
                    Text(current?.name ?? "None")
                        .font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold))
                        .foregroundStyle(current == nil ? NoopHTMLColor.faint : NoopHTMLColor.ink)
                        .lineLimit(1)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(NoopHTMLColor.chevronDim)
                }
                .padding(.horizontal, 18)
                .frame(minHeight: 56)
                .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.panel, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: NoopRadius.panel, style: .continuous).strokeBorder(NoopHTMLColor.border, lineWidth: 0.5))
                .contentShape(Rectangle())
            }
            .sensoryFeedback(.selection, trigger: current?.id)
            .accessibilityLabel("Gear, \(current?.name ?? String(localized: "none"))")
        }
    }
}
#endif
