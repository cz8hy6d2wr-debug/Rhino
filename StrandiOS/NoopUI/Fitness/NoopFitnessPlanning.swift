#if os(iOS)
import SwiftUI
import UserNotifications
import WhoopStore
import StrandTraining

@MainActor
final class NoopFitnessSettings: ObservableObject {
    enum Section: String, CaseIterable, Codable, Identifiable {
        case week, activity, routines, sports, bests, segments, heatmap, gear, load, cardio, strength, totals, effortWeek, tally
        var id: String { rawValue }

        var onByDefault: Bool { ![.totals, .effortWeek, .segments].contains(self) }
        static var standard: [Section] { allCases.filter(\.onByDefault) }
        var title: String {
            switch self {
            case .week: "This week"
            case .activity: "Activity"
            case .routines: "Routines"
            case .sports: "Cardio and sports"
            case .bests: "Best efforts"
            case .segments: "Segments"
            case .heatmap: "Your map"
            case .gear: "Gear"
            case .load: "Training load"
            case .cardio: "Cardio"
            case .strength: "Strength"
            case .totals: "Totals"
            case .effortWeek: "Strain, last seven days"
            case .tally: "Tally"
            }
        }
        var cards: [Card] {
            switch self {
            case .cardio: [.activeTime, .activeEnergy, .vo2, .recovery, .focus, .zones]
            case .strength: [.sets, .volume, .balance, .freshness]
            default: []
            }
        }
    }

    enum Card: String, CaseIterable, Codable {
        case activeTime, activeEnergy, vo2, recovery, focus, zones, sets, volume, freshness, balance
        var title: String {
            switch self {
            case .activeTime: "Active time"
            case .activeEnergy: "Active energy"
            case .vo2: "VO₂ max"
            case .recovery: "Heart rate recovery"
            case .focus: "Cardio focus"
            case .zones: "Heart rate zones"
            case .sets: "Working sets"
            case .volume: "Volume"
            case .freshness: "Muscle freshness"
            case .balance: "Strength balance"
            }
        }
    }

    typealias Plan = RoutineScheduleEntry

    @Published var routineToast: String?
    @Published var sections: [Section] { didSet { save() } }
    @Published var hidden: Set<Card> { didSet { save() } }
    @Published var plans: [Plan] { didSet { save() } }

    private let defaults: UserDefaults
    private static let key = "fitness.settings.v1"

    private struct Stored: Codable {
        var sections: [Section]
        var hidden: [Card]
        var plans: [Plan]

        init(sections: [Section], hidden: [Card], plans: [Plan]) {
            self.sections = sections
            self.hidden = hidden
            self.plans = plans
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            sections = try c.decode([String].self, forKey: .sections).compactMap(Section.init(rawValue:))
            hidden = try c.decode([Card].self, forKey: .hidden)
            plans = try c.decode([Plan].self, forKey: .plans)
        }
    }

    static weak var live: NoopFitnessSettings?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let stored = defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(Stored.self, from: $0) }

        var order = stored?.sections ?? Section.allCases
        for (index, section) in Section.allCases.enumerated() where !order.contains(section) {
            let before = Section.allCases[..<index].last { order.contains($0) }
            order.insert(section, at: before.flatMap { order.firstIndex(of: $0) }.map { $0 + 1 } ?? 0)
        }
        sections = order
        hidden = Set(stored?.hidden ?? [])
        plans = stored?.plans ?? []
        if defaults === UserDefaults.standard { Self.live = self }
    }

    func isShown(_ c: Card) -> Bool { !hidden.contains(c) }

    func plans(on day: Date) -> [Plan] {
        plans.filter { Calendar.current.isDate($0.date, inSameDayAs: day) }.sorted { $0.date < $1.date }
    }

    func schedule(routineID: String, name: String, at date: Date) {
        plans.append(Plan(routineID: routineID, routineName: name, date: date))
    }

    func schedule(routineID: String, name: String, dates: [Date], includesTime: Bool = true) {
        plans += dates.map { Plan(routineID: routineID, routineName: name, date: $0, includesTime: includesTime) }
    }

    func remove(_ plan: Plan) { plans.removeAll { $0.id == plan.id } }

    func removeUpcoming(routineID: String) {
        plans.removeAll { $0.routineID == routineID && $0.isUpcoming(asOf: Date()) }
    }

    private func save() {
        let s = Stored(sections: sections, hidden: Array(hidden), plans: plans)
        if let d = try? JSONEncoder().encode(s) { defaults.set(d, forKey: Self.key) }
    }
}

struct NoopFitnessEditScreen: View {
    var navigation: NoopNavigation
    @ObservedObject var layout: NoopFitnessSettings
    @AppStorage(LiftSessionController.restAlertsKey) private var restAlerts = true
    @State private var notificationsAllowed = true

    private static func notificationsAllowed() async -> Bool {
        let status = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
        return status == .authorized || status == .provisional || status == .ephemeral
    }
    @AppStorage(LiftSessionController.autoScrollKey) private var autoScroll = true
    @AppStorage(LiftPlanItem.defaultRestKey) private var defaultRest = 120
    @AppStorage(LiftSessionController.warmupRestKey) private var warmupRest = 60
    @AppStorage(LiftSessionController.barKgKey) private var barKg = 20.0
    @AppStorage(UnitPrefs.systemKey) private var unitSystemRaw = UnitSystem.metric.rawValue

    var body: some View {
        NoopFitnessPage(navigation: navigation, title: "Edit Fitness",
                        subtitle: "Move sections up or down, and switch off the cards you do not need.") {
            VStack(spacing: 10) {
                ForEach(Array(layout.sections.enumerated()), id: \.element) { i, section in
                    NoopFitnessPanel {
                        HStack {
                            Text(section.title.noopLocalized).font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink)
                            Spacer()
                            move(.up, enabled: i > 0) { swap(i, i - 1) }
                            move(.down, enabled: i < layout.sections.count - 1) { swap(i, i + 1) }
                        }
                        ForEach(section.cards, id: \.self) { card in
                            NoopToggleRow(title: card.title, isOn: Binding(
                                get: { layout.isShown(card) },
                                set: { on in if on { layout.hidden.remove(card) } else { layout.hidden.insert(card) } }))
                        }
                    }
                }
                NoopFitnessPanel(label: "Lifting") {
                    restRow("Rest between sets", subtitle: "For an exercise added without its own rest. Each routine line keeps the rest it was given.",
                            value: $defaultRest, options: [60, 90, 120, 150, 180, 240, 300])
                    restRow("Rest after a warm-up set", subtitle: "Warm-up sets are light; the long rest is for the working sets.",
                            value: $warmupRest, options: [30, 45, 60, 90, 120])
                    HStack(alignment: .center, spacing: NoopSpace.s) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Bar").font(NoopHTMLFont.sans(NoopType.footnote, weight: .medium)).foregroundStyle(NoopHTMLColor.ink)
                            Text("The plates shown above the number pad are worked out for this bar.")
                                .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer()
                        Picker("Bar", selection: $barKg) {
                            ForEach([20.0, 15.0, 10.0], id: \.self) { kg in
                                Text(unitSystemRaw == UnitSystem.imperial.rawValue
                                     ? (kg == 20 ? "45 lb" : kg == 15 ? "35 lb" : "25 lb") : String(localized: "\(Int(kg)) kg")).tag(kg)
                            }
                        }
                        .pickerStyle(.menu).tint(NoopHTMLColor.inkSoft)
                    }
                    .frame(minHeight: 44)
                    NoopToggleRow(title: "Alert when rest ends",
                                  subtitle: restAlerts && !notificationsAllowed
                                      ? "Notifications are off for Noop, so only the sound plays, with Noop open."
                                      : "A notification at the end of each rest, for a phone in a pocket. With Noop open it only sounds.",
                                  isOn: $restAlerts)
                        .task { notificationsAllowed = await Self.notificationsAllowed() }
                        .onChange(of: restAlerts) { _, on in
                            guard on else { return }
                            LiftSessionController.askForRestAlertsIfUndecided()
                            Task {
                                try? await Task.sleep(for: .seconds(1))
                                notificationsAllowed = await Self.notificationsAllowed()
                            }
                        }
                    NoopToggleRow(title: "Follow the session",
                                  subtitle: "When the next set is on another exercise, such as the other half of a superset, scroll it into view.",
                                  isOn: $autoScroll)
                }
                Button {
                    layout.sections = NoopFitnessSettings.Section.standard
                    layout.hidden = []
                } label: {
                    Text("Reset to the standard layout")
                        .font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold)).foregroundStyle(NoopHTMLColor.blueLight)
                        .frame(maxWidth: .infinity).frame(minHeight: 46)
                }
                .buttonStyle(NoopHTMLPressStyle())
            }
        }
    }

    private func swap(_ a: Int, _ b: Int) {
        noopWithAnimation(NoopMotion.swap) { layout.sections.swapAt(a, b) }
    }

    private func restRow(_ title: String, subtitle: String, value: Binding<Int>, options: [Int]) -> some View {
        HStack(alignment: .center, spacing: NoopSpace.s) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title.noopLocalized).font(NoopHTMLFont.sans(NoopType.footnote, weight: .medium)).foregroundStyle(NoopHTMLColor.ink)
                Text(subtitle.noopLocalized).font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            Picker(title, selection: value) {
                ForEach(options, id: \.self) { Text(LiftFormat.duration($0)).tag($0) }
            }
            .pickerStyle(.menu).tint(NoopHTMLColor.inkSoft)
        }
        .frame(minHeight: 44)
    }

    private enum Way { case up, down }

    private func move(_ way: Way, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            NoopFixedChevron(direction: .right, color: enabled ? NoopHTMLColor.inkSoft : NoopHTMLColor.chevronDim)
                .rotationEffect(.degrees(way == .up ? -90 : 90))
                .frame(width: 44, height: 40)
                .background(Color.white.opacity(enabled ? 0.06 : 0.02), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(NoopHTMLPressStyle())
        .disabled(!enabled)
        .accessibilityLabel(way == .up ? "Move up" : "Move down")
    }
}

struct NoopFitnessRoutineScreen: View {
    var navigation: NoopNavigation
    @ObservedObject var fitness: NoopFitnessModel
    @Environment(Repository.self) private var repo
    @EnvironmentObject private var settings: NoopFitnessSettings
    @EnvironmentObject private var live: LiftSessionController
    @Environment(AppModel.self) private var app
    @Environment(ProfileStore.self) private var profile
    @State private var deleting = false
    @State private var error: String?
    @State private var program: LiftProgramRow?
    @State private var items: [LiftProgramItemRow] = []
    @State private var scheduling = false
    @State private var rescheduling = false
    @State private var when = Calendar.current.date(bySettingHour: 18, minute: 0, second: 0,
                                                     of: Date().addingTimeInterval(86_400)) ?? Date()
    @State private var refusal: NoopRunningSession?

    @State private var detail: NoopFitnessExerciseChoice?

    var body: some View {
        NoopScreen(topInset: 56) {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    NoopBackHeader(label: "Fitness") { navigation.back(or: .fitness) }
                    Spacer()
                    Menu {
                        Button("Edit") { navigation.push(.fitnessRoutineEdit) }
                        if NoopAISwitches.companionOn {
                            Button("Change with Svea", systemImage: "sparkles") { changeWithSvea() }
                        }
                        Button("Duplicate") { Task { await duplicate() } }
                        Button("Delete", role: .destructive) { deleting = true }
                    } label: { Image(systemName: "ellipsis").frame(width: 44, height: 44) }
                }
                .padding(.bottom, 18)

                VStack(spacing: 6) {
                    NoopSportIcon(sport: NoopSportIcon.strength, size: 23, color: NoopHTMLColor.volt)
                        .frame(width: 52, height: 52)
                        .background(NoopHTMLColor.volt.opacity(0.10), in: Circle())
                        .overlay(Circle().strokeBorder(NoopHTMLColor.volt.opacity(0.5), style: StrokeStyle(lineWidth: 1.2, dash: [3, 3])))
                    Text("Strength").font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold)).foregroundStyle(NoopHTMLColor.volt)
                    Text(program?.name ?? "Routine").font(NoopHTMLFont.outfit(NoopType.title2)).foregroundStyle(NoopHTMLColor.ink)
                    Text("\(String(localized: "\(exerciseCount) exercises")) · \(String(localized: "\(setCount) sets"))")
                        .font(NoopHTMLFont.sans(NoopType.footnote)).foregroundStyle(NoopHTMLColor.copy)
                }
                .frame(maxWidth: .infinity)

                .background(alignment: .top) {
                    Ellipse()
                        .fill(RadialGradient(colors: [NoopHTMLColor.volt.opacity(0.20), NoopHTMLColor.volt.opacity(0)],
                                             center: .center, startRadius: 0, endRadius: 170))
                        .frame(width: 420, height: 300)
                        .offset(y: -110)
                        .blur(radius: 24)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
                .padding(.bottom, 20)

                HStack(spacing: 10) {
                    Button { scheduling = true } label: {
                        Text("Schedule")
                            .font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink)
                            .frame(maxWidth: .infinity).frame(minHeight: 52)
                            .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: NoopRadius.button, style: .continuous))
                    }
                    .buttonStyle(NoopHTMLPressStyle())
                    Button { Task { await start() } } label: {
                        HStack(spacing: 8) {
                            NoopCanonicalGlyph(name: .play, size: 15, color: NoopHTMLColor.voltInk)
                            Text("Start").font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold))
                        }
                        .foregroundStyle(NoopHTMLColor.voltInk)
                        .frame(maxWidth: .infinity).frame(minHeight: 52)
                        .background(NoopHTMLColor.volt, in: RoundedRectangle(cornerRadius: NoopRadius.button, style: .continuous))
                    }
                    .buttonStyle(NoopHTMLPressStyle())
                    .disabled(items.isEmpty)
                    .opacity(items.isEmpty ? 0.5 : 1)
                }
                .padding(.bottom, 22)
                if let id = navigation.fitnessRoutineID {
                    NoopFitnessRoutineProgress(routineID: id).padding(.bottom, 22)
                }

                VStack(spacing: 10) {
                    ForEach(items, id: \.id) { item in exerciseCard(item) }
                }

                if let error { Text(error.noopLocalized).foregroundStyle(NoopHTMLColor.red) }
                if let refusal {
                    Text("\(refusal.name) is still running. Finish it before starting another session.")
                        .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.volt)
                        .padding(.top, 12)
                }

                let upcoming = settings.plans.filter { $0.routineID == navigation.fitnessRoutineID && $0.isUpcoming(asOf: Date()) }
                    .sorted { $0.date < $1.date }
                if !upcoming.isEmpty {
                    NoopFitnessScheduleSummary(
                        upcoming: upcoming,
                        remove: { p in settings.remove(p) },
                        restore: { p in settings.plans.append(p) },
                        stopRepeating: {
                            guard let id = navigation.fitnessRoutineID else { return }
                            noopWithAnimation(NoopMotion.swap) { settings.removeUpcoming(routineID: id) }
                        },
                        edit: { rescheduling = true; scheduling = true })
                }

            }
        }
        .alert("Delete this routine?", isPresented: $deleting) {
            Button("Cancel", role: .cancel) {}
            Button("Delete", role: .destructive) { Task { await delete() } }
        } message: { Text("Your logged sessions will be kept.") }
        .task(id: "\(navigation.fitnessRoutineID ?? "")-\(repo.refreshSeq)") { await load() }
        .sheet(item: $detail) { NoopFitnessExerciseDetail(choice: $0).noopSheet() }
        .sheet(isPresented: $scheduling, onDismiss: { rescheduling = false }) {
            NoopFitnessPlanSheet(routines: [.init(id: program?.id ?? "", name: program?.name ?? "Routine",
                                                  exercises: exerciseCount, sets: setCount)],
                                 fixedRoutineID: navigation.fitnessRoutineID,
                                 replacing: rescheduling ? settings.plans.filter {
                                     $0.routineID == navigation.fitnessRoutineID && $0.isUpcoming(asOf: Date())
                                 }.sorted { $0.date < $1.date } : [])
                .environmentObject(settings)
                .noopSheet([.height(600), .large])
        }
    }

    private var exerciseCount: Int { Set(items.map(\.exercise)).count }

    private func changeWithSvea() {
        let name = program?.name ?? String(localized: "Routine")
        let lines = items.sorted { $0.ord < $1.ord }.map { item -> String in
            let reps = item.targetRepsLow.map { low in item.targetRepsHigh.map { $0 != low ? "\(low)–\($0)" : "\(low)" } ?? "\(low)" }
            return "• \(item.exercise): \(item.targetSets ?? 1) sets" + (reps.map { " of \($0) reps" } ?? "")
        }
        let screen = CoachScreenContext(label: name, text: "Strength routine \"\(name)\":\n" + lines.joined(separator: "\n"))
        NotificationCenter.default.post(name: .noopChangeWithSvea, object: screen,
                                        userInfo: ["seed": String(localized: "Change this routine: ")])
    }
    private var setCount: Int { items.reduce(0) { $0 + ($1.targetSets ?? 1) } }

    private func exerciseCard(_ item: LiftProgramItemRow) -> some View {
        let plan = item.planJSON.flatMap { $0.data(using: .utf8) }.flatMap { try? JSONDecoder().decode(RoutineExercise.self, from: $0) }
        let sets = plan?.sets ?? (0..<max(1, item.targetSets ?? 1)).map { _ in
            RoutineSetPlan(targetWeightKg: item.targetWeightKg, repsMin: item.targetRepsLow, repsMax: item.targetRepsHigh)
        }
        return NoopFitnessPanel {
            HStack(spacing: 13) {
                if let choice = NoopFitnessExerciseChoice.lookup(item.exercise) {
                    Button { detail = choice } label: { NoopExerciseMedia(choice: choice, thumbnail: true, tile: 60) }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text("About \(item.exercise.noopLocalized)"))
                } else {
                    NoopSportIcon(sport: NoopSportIcon.strength, size: 20, color: NoopHTMLColor.volt)
                        .frame(width: 60, height: 60)
                        .background(NoopHTMLColor.volt.opacity(0.12), in: RoundedRectangle(cornerRadius: NoopRadius.button, style: .continuous))
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.exercise.noopLocalized).font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink)
                    Text("\(sets.count) sets · \(LiftFormat.duration(plan?.restSeconds ?? item.restSec ?? 120)) rest")
                        .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
                }
            }
            NoopExerciseNoteRow(exercise: item.exercise)
            ForEach(Array(sets.enumerated()), id: \.element.id) { index, set in
                HStack(spacing: 8) {
                    Text("\(index + 1)").frame(width: 30)
                    cell(LiftFormat.weight(set.targetWeightKg, system: UnitPrefs.massSystem))
                    cell(set.targetDurationS.map { "\($0)s" } ?? set.repsMin.map { low in
                        if let high = set.repsMax, high != low { return String(localized: "\(low)–\(high) reps") }
                        return String(localized: "\(low) reps")
                    } ?? "—")
                    cell(NoopRestFormat.clock(set.restSeconds ?? plan?.restSeconds ?? item.restSec ?? 120))
                }
            }
        }
    }

    private func duplicate() async {
        guard let program, let store = await repo.storeHandle() else { return }
        do {
            let now = Int(Date().timeIntervalSince1970)
            var copy = program
            copy.id = "routine-\(UUID().uuidString)"
            copy.name += String(localized: " copy")
            copy.createdAt = now; copy.updatedAt = now; copy.archived = false
            var groups: [UUID: UUID] = [:]
            let copied = try items.map { item in
                var result = item
                result.id = UUID().uuidString; result.programId = copy.id
                if let data = item.planJSON?.data(using: .utf8), let plan = try? JSONDecoder().decode(RoutineExercise.self, from: data) {
                    var fresh = RoutineEditing.duplicate(.init(title: "", exercises: [plan]), title: "", now: now).exercises[0]
                    if let group = plan.supersetId {
                        let next = groups[group] ?? UUID(); groups[group] = next; fresh.supersetId = next
                    }
                    result.id = fresh.id.uuidString
                    result.planJSON = String(decoding: try JSONEncoder().encode(fresh), as: UTF8.self)
                }
                return result
            }
            try await store.saveLiftProgram(copy, items: copied)
            NoopFitnessModel.markChanged()
            await repo.refresh(); await fitness.load(repo: repo, profile: profile)
            navigation.fitnessRoutineID = copy.id
            await load()
        } catch { self.error = "The routine could not be duplicated. Try again." }
    }

    private func delete() async {
        guard var program, let store = await repo.storeHandle() else { return }
        do {
            program.archived = true
            program.updatedAt = Int(Date().timeIntervalSince1970)
            try await store.saveLiftProgram(program, items: items)
            settings.removeUpcoming(routineID: program.id)
            settings.routineToast = "Routine deleted"
            NoopFitnessModel.markChanged()
            await repo.refresh(); await fitness.load(repo: repo, profile: profile)
            navigation.fitnessRoutineID = nil
            navigation.reset(to: .fitness)
        } catch { self.error = "The routine could not be deleted. Try again." }
    }

    private func cell(_ t: String) -> some View {
        Text(t.noopLocalized).font(NoopHTMLFont.sans(NoopType.footnote)).foregroundStyle(NoopHTMLColor.ink)
            .frame(maxWidth: .infinity).frame(minHeight: 40)
            .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func load() async {
        guard let id = navigation.fitnessRoutineID, let store = await repo.storeHandle() else { return }
        program = ((try? await store.liftPrograms(deviceId: repo.deviceId, includeArchived: true)) ?? []).first { $0.id == id }
        items = ((try? await store.liftProgramItems(programId: id)) ?? []).sorted { $0.ord < $1.ord }
    }

    private func start() async {
        guard let id = navigation.fitnessRoutineID, !items.isEmpty else { return }
        if let blocked = await NoopFitnessRoutineStarter.start(routineID: id, repo: repo, live: live, app: app,
                                                               navigation: navigation) {
            noopWithAnimation(NoopMotion.swap) { refusal = blocked }
        }
    }
}

#endif
