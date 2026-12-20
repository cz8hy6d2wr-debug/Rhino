#if os(iOS)
import SwiftUI
import WhoopStore
import StrandTraining

struct NoopFitnessExerciseChoice: Identifiable, Equatable {
    let name: String
    let primary: LiftMuscle?
    let secondaries: [LiftMuscle]
    let equipment: String?
    let isYours: Bool
    var definition: TrainingExercise? = nil
    var id: String { definition?.id ?? (isYours ? "y:" : "c:") + name }

    static func choice(_ e: TrainingExercise, yours: Bool = false) -> Self {
        .init(name: e.title, primary: e.primaryMuscleId.flatMap(liftMuscle),
              secondaries: e.secondaryMuscleIds.compactMap(liftMuscle),
              equipment: e.equipmentIds.map { $0.replacingOccurrences(of: "-", with: " ").capitalized }.joined(separator: ", "),
              isYours: yours, definition: e)
    }

    static func choice(_ row: LiftExerciseRow) -> Self {
        if let json = row.definitionJSON, let data = json.data(using: .utf8),
           let definition = try? JSONDecoder().decode(TrainingExercise.self, from: data) {
            var choice = Self.choice(definition, yours: true)
            choice = .init(name: row.name, primary: row.primaryMuscle, secondaries: row.secondaryMuscles,
                           equipment: choice.equipment, isYours: true, definition: definition)
            return choice
        }
        let known = TrainingExerciseLibrary.all.first {
            NoopFitnessExercisePicker.fold($0.title) == NoopFitnessExercisePicker.fold(row.name)
        }
        return .init(name: row.name, primary: row.primaryMuscle, secondaries: row.secondaryMuscles,
                     equipment: known?.equipmentIds.joined(separator: ", "), isYours: true, definition: known)
    }

    var muscleLine: String { LiftMuscleSummary.line(primary: primary, secondaries: secondaries) }

    static func liftMuscle(_ catalogId: String) -> LiftMuscle? {
        switch catalogId {
        case "chest", "upper_chest", "lower_chest": .chest
        case "front_delts": .frontDelts
        case "side_delts": .sideDelts
        case "rear_delts", "rotator_cuff": .rearDelts
        case "triceps": .triceps
        case "biceps": .biceps
        case "forearms": .forearms
        case "lats": .lats
        case "upper_back", "rhomboids": .upperBack
        case "traps", "upper_traps", "lower_traps": .traps
        case "lower_back": .lowerBack
        case "abdominals", "upper_abs", "lower_abs", "serratus": .abs
        case "obliques": .obliques
        case "quadriceps", "inner_quadriceps", "outer_quadriceps": .quads
        case "hamstrings": .hamstrings
        case "glutes": .glutes
        case "adductors": .adductors
        case "abductors": .abductors
        case "calves", "tibialis": .calves
        case "neck": .neck
        default: nil
        }
    }

    static let catalogue = TrainingExerciseLibrary.all.map { choice($0) }
}

struct NoopFitnessExercisePicker: View {
    let yours: [LiftExerciseRow]
    var onPick: ((NoopFitnessExerciseChoice) -> Void)? = nil
    var onPickMany: (([NoopFitnessExerciseChoice]) -> Void)? = nil
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var selected: [NoopFitnessExerciseChoice] = []
    @State private var groups = Set<String>()
    @State private var equipment = Set<String>()
    @State private var filter: String?
    @State private var detail: NoopFitnessExerciseChoice?
    @State private var creating = false
    @State private var custom: [NoopFitnessExerciseChoice] = []

    static func fold(_ s: String) -> String {
        s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .replacingOccurrences(of: "-", with: " ").split(separator: " ").joined(separator: " ")
    }

    static func rank(_ name: String, _ q: String) -> Int? {
        let n = fold(name)
        if n.contains(q) { return (n == q ? 0 : n.hasPrefix(q) ? 1 : 2) * 1000 + n.count }

        let words = q.split(separator: " ")
        guard words.count > 1, words.allSatisfy({ n.contains($0) }) else { return nil }
        return 3000 + n.count
    }

    private static let catalogueNames: [String: [ExerciseSearch.Name]] = Dictionary(
        NoopFitnessExerciseChoice.catalogue.map { ($0.id, searchNames($0)) }, uniquingKeysWith: { a, _ in a })

    private static func searchNames(_ choice: NoopFitnessExerciseChoice) -> [ExerciseSearch.Name] {
        ([choice.name] + (choice.definition?.aliases ?? [])).map(ExerciseSearch.Name.init)
    }

    static func rank(_ choice: NoopFitnessExerciseChoice, _ q: ExerciseSearch.Query) -> Int? {
        let names = catalogueNames[choice.id] ?? searchNames(choice)
        if let definition = choice.definition { return ExerciseSearch.rank(definition, names, q) }
        return ExerciseSearch.score(names, q)
    }

    private var choices: [NoopFitnessExerciseChoice] {
        var seen = Set<String>()
        let all = custom + yours.map(NoopFitnessExerciseChoice.choice) + NoopFitnessExerciseChoice.catalogue
        return all.filter { seen.insert(Self.fold($0.name)).inserted }
    }

    private func passesFilters(_ c: NoopFitnessExerciseChoice) -> Bool {
        (groups.isEmpty || groups.contains(c.primary?.rawValue ?? ""))
            && (equipment.isEmpty || !equipment.isDisjoint(with: c.definition?.equipmentIds ?? []))
    }

    typealias Found = (named: [NoopFitnessExerciseChoice], muscle: [NoopFitnessExerciseChoice])

    @State private var found: Found = ([], [])

    @State private var foundQuery = ""

    private var searchKey: String {
        "\(query)|\(groups.sorted())|\(equipment.sorted())|\(custom.count)|\(yours.count)"
    }

    private func results(for text: String) -> Found {
        let all = choices.filter(passesFilters)
        guard let q = ExerciseSearch.query(text) else {
            return (all.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }, [])
        }
        let scored: [(choice: NoopFitnessExerciseChoice, rank: Int)] = all.compactMap { c in
            guard let rank = Self.rank(c, q) else { return nil }
            return (c, rank)
        }
        let named = scored.sorted { a, b in
            a.rank == b.rank ? a.choice.name.localizedStandardCompare(b.choice.name) == .orderedAscending : a.rank < b.rank
        }.map { $0.choice }
        guard !q.muscleIds.isEmpty else { return (named, []) }
        let shown = Set(named.map { $0.id })
        let muscle = all.filter { c in
            !shown.contains(c.id) && q.muscleIds.contains(c.definition?.primaryMuscleId ?? c.primary?.rawValue ?? "")
        }
        .sorted { a, b in
            (a.definition.map(ExerciseSearch.commonness) ?? 0) < (b.definition.map(ExerciseSearch.commonness) ?? 0)
        }
        return (named, Array(muscle.prefix(40)))
    }

    var body: some View {
        VStack(spacing: 12) {
            ScrollView {
                LazyVStack(spacing: 8) {
                    Button { creating = true } label: {
                        Label("Add custom exercise", systemImage: "plus").frame(maxWidth: .infinity, alignment: .leading).padding(14)
                    }
                    ForEach(found.named) { row($0) }
                    if !found.muscle.isEmpty {
                        NoopSectionLabel("Also trains \(foundQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())")
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.top, 12)
                        ForEach(found.muscle) { row($0) }
                    }
                    if found.named.isEmpty && found.muscle.isEmpty {
                        Text("No matching exercises").foregroundStyle(NoopHTMLColor.copy).padding()
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .task(id: searchKey) {

                if !query.isEmpty { try? await Task.sleep(nanoseconds: 120_000_000) }
                guard !Task.isCancelled else { return }
                let text = query
                found = results(for: text)
                foundQuery = text
            }

            .safeAreaInset(edge: .bottom) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").font(.system(size: 15)).foregroundStyle(NoopHTMLColor.muted)
                    TextField("Search exercises", text: $query)
                        .font(NoopHTMLFont.sans(NoopType.subhead))
                        .foregroundStyle(NoopHTMLColor.ink)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.search)
                    if !query.isEmpty {
                        Button { query = "" } label: {
                            Image(systemName: "xmark.circle.fill").font(.system(size: 15)).foregroundStyle(NoopHTMLColor.muted)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text("Clear search"))
                    }
                }
                .padding(.horizontal, 16)
                .frame(height: 48)
                .background(.ultraThinMaterial, in: Capsule())
                .overlay(Capsule().strokeBorder(NoopHTMLColor.border, lineWidth: 0.5))
                .padding(.bottom, NoopSpace.s)
            }
            .noopSheetHeader(inset: 0, top: 0) {
                VStack(spacing: 12) {
                    NoopSheetHeader(title: "Exercise library", closeLabel: "Cancel", close: { dismiss() }) {
                        NoopSheetAction(title: selected.isEmpty ? "Add" : "Add \(selected.count)", enabled: !selected.isEmpty) {
                            if let onPickMany { onPickMany(selected) }
                            else { selected.forEach { onPick?($0) } }
                            dismiss()
                        }
                    }
                    HStack {
                        Button(groups.isEmpty ? String(localized: "All groups") : String(localized: "Groups (\(groups.count))")) { filter = "groups" }
                        Button(equipment.isEmpty ? String(localized: "All equipment") : String(localized: "Equipment (\(equipment.count))")) { filter = "equipment" }
                        Spacer()
                    }.buttonStyle(.bordered)
                }
            }
        }

        .padding([.horizontal, .top], 20).font(NoopHTMLFont.sans(NoopType.subhead)).foregroundStyle(NoopHTMLColor.ink)
        .tint(NoopHTMLColor.volt).background(NoopCanvasFill())
        .sensoryFeedback(.selection, trigger: selected.count)
        .sheet(item: $detail) { NoopFitnessExerciseDetail(choice: $0).noopSheet() }
        .sheet(isPresented: Binding(get: { filter != nil }, set: { if !$0 { filter = nil } })) {
            if filter == "groups" {
                NoopFitnessChecklist(title: "Muscle groups", groups: Self.muscleGroups, bodyMap: true, selection: $groups)
            } else {
                NoopFitnessChecklist(title: "Equipment", groups: Self.equipmentGroups, selection: $equipment)
            }
        }
        .sheet(isPresented: $creating) {
            NoopFitnessCustomExercise { choice in
                custom.append(choice)
                if onPickMany == nil { selected = [choice] } else { selected.append(choice) }
            }.noopSheet()
        }
        .noopSheet()
    }

    private func row(_ choice: NoopFitnessExerciseChoice) -> some View {
        HStack(spacing: 10) {
            Button { detail = choice } label: { NoopExerciseMedia(choice: choice, thumbnail: true) }
                .buttonStyle(NoopHTMLPressStyle())
                .accessibilityHidden(true)
            Button { select(choice) } label: {
                VStack(alignment: .leading, spacing: 4) {
                    Text(choice.name.noopLocalized).font(NoopHTMLFont.sans(NoopType.subhead, weight: .medium)).foregroundStyle(NoopHTMLColor.ink)
                    Text((choice.equipment ?? choice.muscleLine).noopLocalized).font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
                }.frame(maxWidth: .infinity, alignment: .leading)
            }.buttonStyle(.plain)
            Button { detail = choice } label: { Image(systemName: "info.circle").frame(width: 44, height: 44) }
                .accessibilityLabel("About \(choice.name)")
            Button { select(choice) } label: {
                Image(systemName: selected.contains(where: { $0.id == choice.id }) ? "checkmark.circle.fill" : "plus")
                    .frame(width: 44, height: 44)
            }.accessibilityLabel(selected.contains(where: { $0.id == choice.id }) ? "Deselect \(choice.name)" : "Select \(choice.name)")
        }.padding(10).background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    static let muscleGroups: [NoopFitnessChecklist.OptionGroup] = [
        ("Chest and shoulders", [LiftMuscle.chest, .frontDelts, .sideDelts, .rearDelts]),
        ("Arms", [.biceps, .triceps, .forearms]),
        ("Back", [.lats, .upperBack, .traps, .lowerBack]),
        ("Core", [.abs, .obliques, .neck]),
        ("Legs", [.quads, .hamstrings, .glutes, .adductors, .abductors, .calves]),
    ].map { title, muscles in .init(title: title, options: muscles.map { ($0.rawValue, $0.displayName) }) }

    static let equipmentGroups: [NoopFitnessChecklist.OptionGroup] = {
        let kinds: [(String, [String])] = [
            ("Free weights", ["barbell", "ez-bar", "trap-bar", "dumbbell", "kettlebell", "plate", "sandbag", "medicine-ball", "macebell"]),
            ("Machines and cables", ["cable", "machine", "smith-machine", "sled"]),
            ("Bodyweight", ["bodyweight", "pull-up-bar", "dip-bar", "rings", "suspension-trainer"]),
            ("Accessories", ["band", "bench", "squat-rack", "box", "stability-ball", "bosu-ball", "ab-wheel", "rope",
                             "jump-rope", "weight-belt", "foam-roller", "massage-ball", "tire", "hammer"]),
        ]
        let named = Set(kinds.flatMap(\.1))
        let other = TrainingEquipmentCatalog.known.subtracting(named).sorted()
        let symbols = ["Free weights": "dumbbell.fill", "Machines and cables": "gearshape.2.fill",
                       "Bodyweight": "figure.strengthtraining.functional", "Accessories": "square.stack.3d.up.fill"]
        return (kinds + (other.isEmpty ? [] : [("Other", other)])).map { title, ids in
            .init(title: title, symbol: symbols[title], options: ids.filter(TrainingEquipmentCatalog.known.contains).map {
                ($0, $0.replacingOccurrences(of: "-", with: " ").capitalized)
            })
        }
    }()

    private func select(_ choice: NoopFitnessExerciseChoice) {
        withAnimation(.spring(response: 0.3)) {
            if selected.contains(where: { $0.id == choice.id }) { selected.removeAll { $0.id == choice.id } }
            else if onPickMany == nil { selected = [choice] }
            else { selected.append(choice) }
        }
    }
}

struct NoopFitnessRoutineEditor: View {
    var navigation: NoopNavigation
    @ObservedObject var fitness: NoopFitnessModel
    @Environment(Repository.self) private var repo
    @Environment(ProfileStore.self) private var profile
    @EnvironmentObject private var settings: NoopFitnessSettings
    @AppStorage(UnitPrefs.systemKey) private var unitSystemRaw = UnitSystem.metric.rawValue
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    struct Line: Identifiable, Equatable {
        var choice: NoopFitnessExerciseChoice
        var plan: RoutineExercise
        var pounds = false
        var id: UUID { plan.id }
    }
    struct History: Identifiable {
        let id = UUID()
        let lineID: UUID
        let date: Date
        let sets: [RoutineSetPlan]
    }

    @State private var name = ""
    @State private var lines: [Line] = []
    @State private var program: LiftProgramRow?
    @State private var vocabulary: [LiftExerciseRow] = []
    @State private var picking = false
    @State private var insertion: Int?
    @State private var replacement: UUID?

    @State private var backupFor: UUID?
    @State private var saving = false
    @State private var error: String?
    @State private var confirmDelete = false
    @State private var loaded = false
    @State private var planIt = false
    @State private var repeatPlan = NoopFitnessRepeatPlan()
    @State private var detail: NoopFitnessExerciseChoice?
    @State private var reorder = false
    @State private var progressionID: UUID?
    @State private var restID: UUID?
    @State private var repRangeID: UUID?
    @State private var repsLow = 6
    @State private var repsHigh = 10
    @State private var history: History?
    @State private var feedback = 0

    @FocusState private var focusedField: String?

    private var units: UnitSystem { UnitSystem(rawValue: unitSystemRaw) ?? .metric }
    private var isNew: Bool { navigation.fitnessRoutineID == nil }
    private var spring: Animation? { reduceMotion ? nil : .spring(response: 0.32, dampingFraction: 0.85) }
    private var typedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var suggestedName: String {
        var muscles: [String] = []
        for line in lines {
            guard let m = line.choice.primary?.displayName, !muscles.contains(m) else { continue }
            muscles.append(m)
        }
        if (1...2).contains(muscles.count) { return muscles.joined(separator: " & ") }
        if muscles.count > 2 { return "Full body" }
        return lines.first?.choice.name ?? "Routine"
    }
    private var canSave: Bool {
        !lines.isEmpty
            && (isNew || loaded) && lines.allSatisfy { line in
                !line.plan.sets.isEmpty && line.plan.sets.allSatisfy { set in
                    (set.targetWeightKg.map { $0.isFinite && $0 >= 0 } ?? true)
                        && (set.repsMin.map { $0 > 0 } ?? true)
                        && (set.targetDurationS.map { $0 > 0 } ?? true)
                        && (set.restSeconds.map { $0 >= 0 } ?? true)
                }
            } && (!planIt || (repeatPlan.isValid && !repeatPlan.dates.isEmpty))
    }

    var body: some View {
        NoopScreen(topInset: 56) {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    NoopBackHeader(label: isNew ? "Fitness" : "Routine") { navigation.back(or: .fitness) }
                    Spacer()
                    Menu {
                        Button("Reorder exercises") { reorder = true }.disabled(lines.count < 2)
                        if !isNew { Button("Delete routine", role: .destructive) { confirmDelete = true } }
                    } label: { Image(systemName: "ellipsis").frame(width: 44, height: 44) }
                }
                Text(isNew ? "New routine" : "Edit routine").font(NoopHTMLFont.sheetTitle)
                TextField(lines.isEmpty ? "Routine name" : suggestedName, text: $name)
                    .focused($focusedField, equals: "name").submitLabel(.done)
                    .font(NoopHTMLFont.sans(NoopType.body, weight: .medium)).padding(15)
                    .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.button, style: .continuous))
                if lines.isEmpty {
                    VStack(spacing: 16) {
                        Text("No exercises yet").font(NoopHTMLFont.sheetTitle)
                        Text("Choose movements to build your routine.").foregroundStyle(NoopHTMLColor.copy)
                        NoopActionButton(title: "Add exercises", systemImage: "plus", size: .medium, fullWidth: false) { openPicker() }
                    }.frame(maxWidth: .infinity).padding(.vertical, 36)
                }
                ForEach($lines) { $line in
                    lineCard($line)
                    if linkedToNext(line.id) {
                        Image(systemName: "link").foregroundStyle(NoopHTMLColor.volt).frame(maxWidth: .infinity)
                            .accessibilityLabel("Superset")
                    }
                }

                if isNew || !settings.plans.contains(where: {
                    $0.routineID == navigation.fitnessRoutineID && $0.isUpcoming(asOf: Date())
                }) {
                    NoopFitnessPanel {
                        NoopToggleRow(title: "Put it on the calendar", isOn: $planIt)
                        if planIt { NoopFitnessRepeatEditor(plan: $repeatPlan) }
                    }
                }
                if let error { Text(error.noopLocalized).foregroundStyle(NoopHTMLColor.red) }
            }
        }
        .font(NoopHTMLFont.sans(NoopType.subhead)).foregroundStyle(NoopHTMLColor.ink).tint(NoopHTMLColor.volt)
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom) {

            if focusedField == nil {
                HStack(spacing: 10) {
                    NoopActionButton(title: "Add exercise", variant: .secondary) { openPicker() }
                    NoopActionButton(title: saving ? "Saving…" : "Save", enabled: canSave && !saving) {
                        Task { await save() }
                    }
                }
                .padding(.horizontal, 20).padding(.top, 12)

                .padding(.bottom, 30)
                .background(LinearGradient(colors: [NoopHTMLColor.canvas.opacity(0), NoopHTMLColor.canvas],
                                           startPoint: .top, endPoint: .center).ignoresSafeArea())
            }
        }
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) { keypadBar }
        }
        .sensoryFeedback(.selection, trigger: feedback)
        .sheet(isPresented: $picking) {
            if backupFor != nil {

                NoopFitnessExercisePicker(yours: vocabulary, onPick: { add([$0]) }).noopSheet()
            } else {
                NoopFitnessExercisePicker(yours: vocabulary, onPickMany: { choices in add(choices) }).noopSheet()
            }
        }
        .sheet(item: $detail) { NoopFitnessExerciseDetail(choice: $0).noopSheet() }
        .sheet(isPresented: $reorder) { reorderSheet }
        .sheet(isPresented: Binding(get: { progressionID != nil }, set: { if !$0 { progressionID = nil } })) {
            if let index = lines.firstIndex(where: { $0.id == progressionID }) {
                NoopFitnessProgressionSheet(exercise: lines[index].choice.name, configuration: Binding(
                    get: { lines[index].plan.progression ?? .init() },
                    set: { lines[index].plan.progression = $0 }), done: { progressionID = nil })
                    .noopSheet([.large])
            }
        }
        .sheet(isPresented: Binding(get: { restID != nil }, set: { if !$0 { restID = nil } })) {
            if let index = lines.firstIndex(where: { $0.id == restID }) {
                NoopFitnessRestSheet(exercise: lines[index].choice.name, seconds: Binding(
                    get: { lines[index].plan.restSeconds },
                    set: { value in
                        lines[index].plan.restSeconds = value
                        for set in lines[index].plan.sets.indices { lines[index].plan.sets[set].restSeconds = value }
                    }), done: { restID = nil })
                .noopSheet([.height(400), .large])
            }
        }
        .sheet(isPresented: Binding(get: { repRangeID != nil }, set: { if !$0 { repRangeID = nil } })) {
            NoopFitnessRepRangeSheet(exercise: lines.first { $0.id == repRangeID }?.choice.name ?? "",
                                     low: $repsLow, high: $repsHigh) {
                if let index = lines.firstIndex(where: { $0.id == repRangeID }) {
                    for set in lines[index].plan.sets.indices {
                        lines[index].plan.sets[set].repsMin = repsLow
                        lines[index].plan.sets[set].repsMax = repsHigh
                    }
                }
                repRangeID = nil
            }
            .noopSheet([.height(430), .large])
        }
        .sheet(item: $history) { value in
            NoopFitnessLastTimeSheet(exercise: lines.first { $0.id == value.lineID }?.choice.name ?? "",
                                     date: value.date, sets: value.sets, units: units) {
                if let index = lines.firstIndex(where: { $0.id == value.lineID }) { lines[index].plan.sets = value.sets }
                history = nil
            }
            .noopSheet([.height(CGFloat(250 + min(value.sets.count, 8) * 41)), .large])
        }
        .alert("Delete this routine?", isPresented: $confirmDelete) {
            Button("Cancel", role: .cancel) {}
            Button("Delete", role: .destructive) { Task { await archive() } }
        } message: { Text("Your logged sessions will be kept.") }
        .task { await load() }
    }

    private func lineCard(_ line: Binding<Line>) -> some View {
        let value = line.wrappedValue
        let index = lines.firstIndex { $0.id == value.id } ?? 0
        let timed = value.choice.definition?.mode == .duration || value.choice.definition?.mode == .distanceDuration
        let bodyweight = Self.isBodyweight(value.choice)
        let setCount = value.plan.sets.count
        return NoopFitnessPanel {
            HStack {
                Button { detail = value.choice } label: {
                    HStack {
                        NoopExerciseMedia(choice: value.choice, thumbnail: true)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(value.choice.name.noopLocalized).font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold))
                                .foregroundStyle(NoopHTMLColor.ink)
                            Text("\(bodyweight ? String(localized: "Bodyweight") : (value.choice.equipment ?? value.choice.muscleLine).noopLocalized) · \(String(localized: "\(setCount) sets"))")
                                .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(NoopHTMLPressStyle())
                .accessibilityHint("Opens the exercise guide")
                Spacer(minLength: 0)
                Button { restID = value.id } label: { Image(systemName: "timer").frame(width: 44, height: 44) }.accessibilityLabel("Rest timer")
                Menu {
                    Section {
                        if !timed { Button { openRepRange(value) } label: { Label("Target rep range", systemImage: "arrow.left.and.right") } }
                        Button { restID = value.id } label: { Label("Rest timer", systemImage: "timer") }
                        Button { progressionID = value.id } label: { Label("Progression", systemImage: "chart.line.uptrend.xyaxis") }
                        Button { Task { await lastTime(value.id) } } label: { Label("Last time", systemImage: "clock.arrow.circlepath") }
                        Button { line.pounds.wrappedValue.toggle() } label: {
                            Label(value.pounds ? "Use kilograms" : "Use pounds", systemImage: "scalemass")
                        }
                    }
                    Section {
                        Button { replacement = value.id; picking = true } label: { Label("Replace", systemImage: "arrow.triangle.2.circlepath") }
                        Button { backupFor = value.id; replacement = nil; picking = true } label: {
                            Label(value.plan.backupExercise == nil ? "Add a backup" : "Change backup", systemImage: "arrow.left.arrow.right")
                        }
                        if value.plan.backupExercise != nil {
                            Button { withAnimation(spring) { line.plan.backupExercise.wrappedValue = nil; feedback += 1 } } label: {
                                Label("Remove backup", systemImage: "xmark.circle")
                            }
                        }
                        if value.plan.supersetId != nil {
                            Button { unlink(value.plan.supersetId) } label: { Label("Remove superset", systemImage: "link.badge.minus") }
                        } else {
                            Button { link(index) } label: { Label("Superset with next", systemImage: "link") }
                                .disabled(index + 1 >= lines.count)
                        }
                        Button { duplicate(index) } label: { Label("Duplicate", systemImage: "plus.square.on.square") }
                        Button { openPicker(at: index + 1) } label: { Label("Add exercise below", systemImage: "text.badge.plus") }
                    }
                    Section {
                        Button { move(index, by: -1) } label: { Label("Move up", systemImage: "arrow.up") }.disabled(index == 0)
                        Button { move(index, by: 1) } label: { Label("Move down", systemImage: "arrow.down") }.disabled(index == lines.count - 1)
                        Button { detail = value.choice } label: { Label("About this exercise", systemImage: "info.circle") }
                    }
                    Button(role: .destructive) {
                        withAnimation(spring) { lines.removeAll { $0.id == value.id }; normalizeGroups(); feedback += 1 }
                    } label: { Label("Remove exercise", systemImage: "trash") }
                } label: { Image(systemName: "ellipsis").frame(width: 44, height: 44) }
                    .accessibilityLabel("Exercise actions")
            }
            if let backup = value.plan.backupExercise {

                Button { backupFor = value.id; replacement = nil; picking = true } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.left.arrow.right").font(.system(size: 11, weight: .semibold))
                        Text("Backup").font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold))
                        Text(backup.noopLocalized).font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.ink)
                            .lineLimit(1)
                    }
                    .foregroundStyle(NoopHTMLColor.volt)
                    .padding(.horizontal, 10).frame(height: 28)
                    .background(NoopHTMLColor.volt.opacity(0.12), in: Capsule())
                }
                .buttonStyle(NoopHTMLPressStyle())
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityLabel("Backup exercise, \(backup)")
                .accessibilityHint("Picks another backup")
                .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .leading)))
            }
            HStack {
                Text("SET").frame(width: 30)
                Text(bodyweight ? (value.pounds ? "+LB" : "+KG") : (value.pounds ? "LB" : "KG")).frame(maxWidth: .infinity)
                Text(timed ? "TIME (s)" : "REPS").frame(maxWidth: .infinity)
                Text("REST").frame(maxWidth: .infinity)
            }.font(NoopHTMLFont.sans(NoopType.eyebrow, weight: .semibold)).noopCapsTracking(1).foregroundStyle(NoopHTMLColor.copy)
            ForEach(line.plan.sets) { set in
                let number = (value.plan.sets.firstIndex { $0.id == set.wrappedValue.id } ?? 0) + 1
                let id = set.wrappedValue.id.uuidString
                HStack(spacing: 8) {
                    Text("\(number)").font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold)).foregroundStyle(NoopHTMLColor.copy)
                        .frame(width: 30)
                    numberField("Weight", placeholder: bodyweight ? "BW" : "—", focus: id + ".w", value: Binding(get: {
                        set.wrappedValue.targetWeightKg.map { value.pounds ? $0 * 2.2046226218 : $0 }
                    }, set: { set.wrappedValue.targetWeightKg = $0.map { value.pounds ? $0 / 2.2046226218 : $0 } }))
                    if !timed, let low = set.wrappedValue.repsMin, let high = set.wrappedValue.repsMax, high > low {

                        Button { focusedField = nil; openRepRange(value) } label: {
                            Text("\(low)–\(high)").font(NoopHTMLFont.sans(NoopType.subhead, weight: .medium)).monospacedDigit()
                                .foregroundStyle(NoopHTMLColor.ink)
                                .frame(maxWidth: .infinity, minHeight: 40)
                                .background(NoopHTMLColor.cardRaised, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                        .buttonStyle(NoopHTMLPressStyle())
                        .accessibilityLabel("Reps, \(low) to \(high)")
                    } else {
                        integerField(timed ? "Seconds" : "Reps", focus: id + ".r", value: Binding(get: {
                            timed ? set.wrappedValue.targetDurationS : set.wrappedValue.repsMin
                        }, set: {
                            if timed { set.wrappedValue.targetDurationS = $0 }
                            else { set.wrappedValue.repsMin = $0; set.wrappedValue.repsMax = $0 }
                        }))
                    }
                    Button { focusedField = nil; restID = value.id } label: {
                        Text(NoopRestFormat.clock(set.wrappedValue.restSeconds ?? value.plan.restSeconds))
                            .font(NoopHTMLFont.sans(NoopType.subhead)).monospacedDigit().foregroundStyle(NoopHTMLColor.inkSoft)
                            .frame(maxWidth: .infinity, minHeight: 40)
                            .background(NoopHTMLColor.cardRaised, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .buttonStyle(NoopHTMLPressStyle())
                    .accessibilityLabel("Rest, \(NoopRestFormat.clock(set.wrappedValue.restSeconds ?? value.plan.restSeconds))")
                }
                .modifier(NoopSwipeToDelete { removeSet(set.wrappedValue.id, from: value.id) })
                .contextMenu { Button("Delete set", role: .destructive) { removeSet(set.wrappedValue.id, from: value.id) } }
                .accessibilityAction(named: "Delete set") { removeSet(set.wrappedValue.id, from: value.id) }
            }
            HStack {
                Button("Progression") { progressionID = value.id }
                Spacer()
                Button("Add set") {
                    withAnimation(spring) {
                        line.plan.sets.wrappedValue.append(copySet(value.plan.sets.last ?? .init()))
                        feedback += 1
                    }
                }
            }.padding(.top, 8)
            TextField("Note (optional)", text: Binding(get: { line.plan.note.wrappedValue ?? "" }, set: { line.plan.note.wrappedValue = $0 }))
                .padding(10).background(NoopHTMLColor.cardRaised, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
    }

    private func numberField(_ label: String, placeholder: String, focus: String, value: Binding<Double?>) -> some View {
        TextField(placeholder, value: value, format: .number.precision(.fractionLength(0...2)))
            .keyboardType(.decimalPad).multilineTextAlignment(.center).accessibilityLabel(label.noopLocalized)
            .font(NoopHTMLFont.sans(NoopType.subhead, weight: .medium)).monospacedDigit()
            .focused($focusedField, equals: focus)
            .frame(maxWidth: .infinity, minHeight: 40)
            .background(NoopHTMLColor.cardRaised, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(NoopHTMLColor.volt.opacity(focusedField == focus ? 0.7 : 0), lineWidth: 1))
    }

    private func integerField(_ label: String, focus: String, value: Binding<Int?>) -> some View {
        TextField("—", value: value, format: .number).keyboardType(.numberPad)
            .multilineTextAlignment(.center).accessibilityLabel(label.noopLocalized)
            .font(NoopHTMLFont.sans(NoopType.subhead, weight: .medium)).monospacedDigit()
            .focused($focusedField, equals: focus)
            .frame(maxWidth: .infinity, minHeight: 40)
            .background(NoopHTMLColor.cardRaised, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(NoopHTMLColor.volt.opacity(focusedField == focus ? 0.7 : 0), lineWidth: 1))
    }

    private func openRepRange(_ line: Line) {
        repsLow = min(100, max(1, line.plan.sets.first?.repsMin ?? 6))
        repsHigh = min(100, max(repsLow, line.plan.sets.first?.repsMax ?? 10))
        repRangeID = line.id
    }

    static func isBodyweight(_ choice: NoopFitnessExerciseChoice) -> Bool {
        switch choice.definition?.mode {
        case .bodyweightReps?, .weightedBodyweight?, .assistedBodyweight?: return true
        default: return false
        }
    }

    private var fieldOrder: [String] {
        lines.flatMap { line in line.plan.sets.flatMap { ["\($0.id.uuidString).w", "\($0.id.uuidString).r"] } }
    }

    @ViewBuilder
    private var keypadBar: some View {
        if let focus = focusedField, focus != "name" {
            Button { nudge(focus, by: -1) } label: { Image(systemName: "minus") }.accessibilityLabel("Less")
            Button { nudge(focus, by: 1) } label: { Image(systemName: "plus") }.accessibilityLabel("More")
            Spacer()
            if let next = fieldOrder.firstIndex(of: focus).map({ $0 + 1 }), next < fieldOrder.count {
                Button("Next") { focusedField = fieldOrder[next] }
            }
            Button("Done") { focusedField = nil }.fontWeight(.semibold)
        }
    }

    private func nudge(_ focus: String, by direction: Int) {
        let parts = focus.split(separator: ".")
        guard parts.count == 2, let setID = UUID(uuidString: String(parts[0])),
              let li = lines.firstIndex(where: { $0.plan.sets.contains { $0.id == setID } }),
              let si = lines[li].plan.sets.firstIndex(where: { $0.id == setID }) else { return }
        let timed = lines[li].choice.definition?.mode == .duration || lines[li].choice.definition?.mode == .distanceDuration
        if parts[1] == "w" {
            let step = lines[li].pounds ? 5 / 2.2046226218 : 2.5
            let next = max(0, (lines[li].plan.sets[si].targetWeightKg ?? 0) + Double(direction) * step)
            lines[li].plan.sets[si].targetWeightKg = next > 0 ? next : nil
        } else if timed {
            lines[li].plan.sets[si].targetDurationS = max(5, (lines[li].plan.sets[si].targetDurationS ?? 30) + direction * 5)
        } else {
            let reps = max(1, (lines[li].plan.sets[si].repsMin ?? 0) + direction)
            lines[li].plan.sets[si].repsMin = reps
            lines[li].plan.sets[si].repsMax = reps
        }
        feedback += 1
    }

    private var reorderSheet: some View {
        VStack(spacing: 16) {
            NoopSheetHeader(title: "Reorder exercises", closeLabel: "Done") { reorder = false }
            List {
                ForEach(lines) { line in Text(line.choice.name.noopLocalized).listRowBackground(NoopHTMLColor.card) }
                    .onMove { source, destination in
                        withAnimation(spring) {
                            var plans = lines.map(\.plan)
                            RoutineEditing.move(&plans, from: source, to: destination)
                            let byID = Dictionary(uniqueKeysWithValues: lines.map { ($0.id, $0) })
                            lines = plans.compactMap { byID[$0.id] }
                            feedback += 1
                        }
                    }
            }.environment(\.editMode, .constant(.active)).scrollContentBackground(.hidden)
        }.padding(20).background(NoopCanvasFill()).noopSheet()
    }

    private func openPicker(at index: Int? = nil) { insertion = index; replacement = nil; backupFor = nil; picking = true }

    private func add(_ choices: [NoopFitnessExerciseChoice]) {
        guard !choices.isEmpty else { return }
        if let backupFor, let index = lines.firstIndex(where: { $0.id == backupFor }) {
            self.backupFor = nil
            guard let choice = choices.first, choice.name != lines[index].choice.name else { return }
            withAnimation(spring) {
                lines[index].plan.backupExercise = choice.name
                NoopToastCenter.shared.show(String(localized: "Backup: \(choice.name.noopLocalized)"), symbol: "checkmark")
                feedback += 1
            }
            return
        }
        withAnimation(spring) {
            if let replacement, let index = lines.firstIndex(where: { $0.id == replacement }), let choice = choices.first {
                lines[index].choice = choice
                lines[index].plan.exerciseId = choice.id
                lines[index].plan.sets = (0..<3).map { _ in .init() }
                lines[index].plan.progression = nil
            } else {
                let new = choices.map { choice in
                    Line(choice: choice, plan: .init(exerciseId: choice.id, sets: (0..<3).map { _ in .init() },
                                                     restSeconds: LiftPlanItem.defaultRestSec), pounds: units == .imperial)
                }
                lines.insert(contentsOf: new, at: min(insertion ?? lines.count, lines.count))
                NoopToastCenter.shared.show(new.count == 1 ? String(localized: "1 exercise added") : String(localized: "\(new.count) exercises added"), symbol: "checkmark")
                for line in new { Task { await prefill(line.id) } }
            }
            normalizeGroups(); feedback += 1
        }
        insertion = nil; replacement = nil
    }

    private func linkedToNext(_ id: UUID) -> Bool {
        guard let index = lines.firstIndex(where: { $0.id == id }), index + 1 < lines.count,
              let group = lines[index].plan.supersetId else { return false }
        return group == lines[index + 1].plan.supersetId
    }

    private func link(_ index: Int) {
        guard index + 1 < lines.count else { return }
        let group = lines[index].plan.supersetId ?? UUID()
        let nextGroup = lines[index + 1].plan.supersetId
        for i in lines.indices where i == index || i == index + 1 || (nextGroup != nil && lines[i].plan.supersetId == nextGroup) {
            lines[i].plan.supersetId = group
        }
        feedback += 1
    }

    private func unlink(_ group: UUID?) {
        for index in lines.indices where lines[index].plan.supersetId == group { lines[index].plan.supersetId = nil }
    }

    private func normalizeGroups() {

        let groups = Set(lines.compactMap { $0.plan.supersetId })
        for group in groups {
            let indices = lines.indices.filter { lines[$0].plan.supersetId == group }
            if indices.count < 2 || indices.last! - indices.first! + 1 != indices.count { unlink(group) }
        }
    }

    private func move(_ index: Int, by delta: Int) {
        guard lines.indices.contains(index + delta) else { return }
        withAnimation(spring) { lines.swapAt(index, index + delta); normalizeGroups(); feedback += 1 }
    }

    private func duplicate(_ index: Int) {
        let old = lines[index]
        let plan = RoutineEditing.duplicate(.init(title: "", exercises: [old.plan]), title: "", now: 0).exercises[0]
        withAnimation(spring) { lines.insert(.init(choice: old.choice, plan: plan, pounds: old.pounds), at: index + 1); normalizeGroups() }
    }

    private func copySet(_ set: RoutineSetPlan) -> RoutineSetPlan {
        .init(phase: set.phase, intensifier: set.intensifier, targetWeightKg: set.targetWeightKg,
              repsMin: set.repsMin, repsMax: set.repsMax, targetDurationS: set.targetDurationS,
              targetDistanceM: set.targetDistanceM, restSeconds: set.restSeconds,
              intensifierConfiguration: set.intensifierConfiguration)
    }

    private func removeSet(_ id: UUID, from lineID: UUID) {
        guard let index = lines.firstIndex(where: { $0.id == lineID }) else { return }
        withAnimation(spring) { lines[index].plan.sets.removeAll { $0.id == id }; feedback += 1 }
    }

    private func previous(_ id: UUID) async -> History? {
        guard let line = lines.first(where: { $0.id == id }), let store = await repo.storeHandle() else { return nil }
        let now = Int(Date().timeIntervalSince1970)
        let sessions = (try? await store.liftSessions(deviceId: repo.deviceId, fromTs: 0, toTs: now)) ?? []
        for session in sessions.sorted(by: { $0.startTs > $1.startTs }) where session.endTs != nil {
            let sets = ((try? await store.liftSets(sessionId: session.id)) ?? []).filter { $0.exercise == line.choice.name && !$0.isWarmup }
            if !sets.isEmpty {
                return History(lineID: id, date: Date(timeIntervalSince1970: Double(session.startTs)), sets: sets.sorted { $0.ord < $1.ord }.map {
                    .init(targetWeightKg: $0.weightKg, repsMin: $0.reps, repsMax: $0.reps, restSeconds: $0.restSec)
                })
            }
        }
        return nil
    }

    private func prefill(_ id: UUID) async {
        guard let initial = lines.first(where: { $0.id == id })?.plan,
              let previous = await previous(id), let index = lines.firstIndex(where: { $0.id == id }), lines[index].plan == initial else { return }
        lines[index].plan.sets = previous.sets
    }

    private func lastTime(_ id: UUID) async {
        if let previous = await previous(id) { history = previous }
        else { NoopToastCenter.shared.show(String(localized: "No previous session for this exercise"), symbol: "info.circle") }
    }

    private func load() async {
        guard !loaded, let store = await repo.storeHandle() else { return }
        do {
            vocabulary = try await store.liftExercises(deviceId: repo.deviceId)
            if let id = navigation.fitnessRoutineID {
                program = try await store.liftPrograms(deviceId: repo.deviceId, includeArchived: true).first { $0.id == id }
                name = program?.name ?? ""
                let items = try await store.liftProgramItems(programId: id)
                lines = items.sorted { $0.ord < $1.ord }.map { item in
                    let choice = vocabulary.first { $0.name == item.exercise }.map(NoopFitnessExerciseChoice.choice)
                        ?? NoopFitnessExerciseChoice.catalogue.first { $0.name == item.exercise }
                        ?? .init(name: item.exercise, primary: nil, secondaries: [], equipment: nil, isYours: true)
                    let decoded = item.planJSON.flatMap { $0.data(using: .utf8) }.flatMap { try? JSONDecoder().decode(RoutineExercise.self, from: $0) }
                    let plan = decoded ?? RoutineExercise(id: UUID(uuidString: item.id) ?? UUID(), exerciseId: choice.id,
                        sets: (0..<max(1, item.targetSets ?? 3)).map { _ in
                            .init(targetWeightKg: item.targetWeightKg, repsMin: item.targetRepsLow, repsMax: item.targetRepsHigh)
                        }, restSeconds: item.restSec ?? 120, note: item.note)
                    return Line(choice: choice, plan: plan, pounds: units == .imperial)
                }
            }
            loaded = true
        } catch { self.error = "The routine could not be loaded. Reopen it to try again." }
    }

    private func save() async {
        guard canSave, !saving, let store = await repo.storeHandle() else { return }
        saving = true
        defer { saving = false }
        let now = Int(Date().timeIntervalSince1970)
        let id = program?.id ?? navigation.fitnessRoutineID ?? "routine-\(UUID().uuidString)"
        var title = typedName.isEmpty ? suggestedName : typedName
        if typedName.isEmpty {

            let taken = Set(((try? await store.liftPrograms(deviceId: repo.deviceId)) ?? [])
                .filter { $0.id != id }.map { $0.name.lowercased() })
            var n = 2
            let base = title
            while taken.contains(title.lowercased()) { title = "\(base) \(n)"; n += 1 }
        }
        let row = LiftProgramRow(id: id, deviceId: repo.deviceId, name: title, note: program?.note,
                                 createdAt: program?.createdAt ?? now, updatedAt: now, archived: false)
        do {
            let items = try lines.enumerated().map { ord, line in
                let set = line.plan.sets.first
                return LiftProgramItemRow(id: line.id.uuidString, deviceId: repo.deviceId, programId: id, ord: ord,
                    exercise: line.choice.name, targetSets: line.plan.sets.count, targetRepsLow: set?.repsMin,
                    targetRepsHigh: set?.repsMax, targetRpe: nil, targetWeightKg: set?.targetWeightKg,
                    restSec: line.plan.restSeconds, note: line.plan.note,
                    planJSON: String(decoding: try JSONEncoder().encode(line.plan), as: UTF8.self))
            }
            let exercises = try lines.map { line in
                let known = vocabulary.first { $0.name == line.choice.name }
                return LiftExerciseRow(id: known?.id ?? "ex-\(UUID().uuidString)", deviceId: repo.deviceId,
                    name: line.choice.name, primaryMuscle: line.choice.primary, secondaryMuscles: line.choice.secondaries,
                    createdAt: known?.createdAt ?? now, lastUsedTs: known?.lastUsedTs,
                    definitionJSON: try line.choice.definition.map { String(decoding: try JSONEncoder().encode($0), as: UTF8.self) })
            }
            _ = try await store.upsertLiftExercises(exercises)
            try await store.saveLiftProgram(row, items: items)
            if planIt { settings.schedule(routineID: id, name: title, dates: repeatPlan.dates, includesTime: repeatPlan.includesTime) }
            NoopFitnessModel.markChanged()
            await repo.refresh()
            await fitness.load(repo: repo, profile: profile)
            navigation.fitnessRoutineID = id
            navigation.back(or: .fitness)
        } catch { self.error = "The routine could not be saved. Your edits are still here; try again." }
    }

    private func archive() async {
        guard var row = program, let store = await repo.storeHandle() else { return }
        do {
            row.archived = true
            row.updatedAt = Int(Date().timeIntervalSince1970)
            let items = try await store.liftProgramItems(programId: row.id)
            try await store.saveLiftProgram(row, items: items)
            settings.removeUpcoming(routineID: row.id)
            settings.routineToast = "Routine deleted"
            NoopFitnessModel.markChanged()
            await repo.refresh()
            await fitness.load(repo: repo, profile: profile)
            navigation.fitnessRoutineID = nil
            navigation.reset(to: .fitness)
        } catch { self.error = "The routine could not be deleted. Try again." }
    }
}

#endif

struct NoopSwipeToDelete: ViewModifier {
    let onDelete: () -> Void
    @State private var offset: CGFloat = 0
    @State private var tracking = false
    private let trigger: CGFloat = 96

    func body(content: Content) -> some View {
        content
            .background(NoopHTMLColor.card)
            .offset(x: offset)
            .background(alignment: .trailing) {
                RoundedRectangle(cornerRadius: NoopRadius.control, style: .continuous)
                    .fill(NoopHTMLColor.red.opacity(min(1, 0.35 + Double(-offset / trigger) * 0.65)))
                    .overlay(alignment: .trailing) {
                        Image(systemName: "trash.fill").font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(.white)
                            .scaleEffect(-offset >= trigger ? 1.15 : 1)
                            .padding(.trailing, 16)
                    }
                    .opacity(offset < -4 ? 1 : 0)
            }
            .contentShape(Rectangle())
            .simultaneousGesture(
                DragGesture(minimumDistance: 16)
                    .onChanged { drag in
                        if !tracking {
                            guard abs(drag.translation.width) > abs(drag.translation.height) * 1.6 else { return }
                            tracking = true
                        }
                        offset = min(0, drag.translation.width)
                    }
                    .onEnded { drag in
                        defer { tracking = false }
                        guard tracking else { return }
                        if -drag.translation.width >= trigger || drag.predictedEndTranslation.width < -trigger * 2 {

                            withAnimation(.easeIn(duration: 0.18)) { offset = -500 } completion: {
                                withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { onDelete() }
                                offset = 0
                            }
                        } else {
                            withAnimation(NoopMotion.snap) { offset = 0 }
                        }
                    }
            )
            .sensoryFeedback(.impact(weight: .medium), trigger: -offset >= trigger)
            .clipped()
    }
}
