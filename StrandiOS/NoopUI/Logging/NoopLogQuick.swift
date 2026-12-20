import SwiftUI
import TipKit
import StrandAnalytics
import WhoopStore

struct NoopLogQuick<Actions: View>: View {
    var navigation: NoopNavigation

    var routines: [NoopFitnessSnapshot.Routine] = []
    var startRoutine: ((NoopFitnessSnapshot.Routine) -> Void)? = nil

    var startSport: ((String) -> Void)? = nil

    var nextRoutine: NoopFitnessSnapshot.Routine? = nil

    var at: Date? = nil

    var plan: ((LogItem?, String) -> Void)? = nil

    @ViewBuilder var actions: (Int) -> Actions
    @Environment(Repository.self) private var repo
    @Environment(AppModel.self) private var app
    @Environment(ProfileStore.self) private var profile
    @AppStorage(NoopLogPrefs.cupKey) private var cupMl = 250
    @AppStorage(NoopLogPrefs.pinnedKey) private var pinnedRaw = ""
    @AppStorage(NoopLogPrefs.hiddenKey) private var hiddenRaw = ""
    @AppStorage(NoopJournalPrefs.enabledKey) private var enabledRaw = ""
    @StateObject private var customs = JournalCatalogStore()

    @State private var text = ""

    @State private var learned: [String]? = NoopLogSheetMemory.learned
    @State private var weighInDue = false
    @State private var todayRows: [LogEntryRow] = NoopLogSheetMemory.rows

    @State private var todayWorkouts: [WorkoutRow] = NoopLogSheetMemory.workouts
    @State private var justLogged: (id: UUID, label: String, rows: [LogEntryRow], names: [String])?

    @State private var modelRows: [(item: LogItem, parsed: LogInput.Parsed)] = []
    @State private var modelFor = ""

    @State private var askingLength: NoopIdentifiedSport?
    @State private var loggedWorkout: WorkoutRow?

    @State private var doneFromText: Set<String> = []

    @State private var awaitingLength: LogItem?

    @State private var addingFood = false

    @AppStorage(NoopFood.key) private var foodOn = true

    @State private var foodName = ""

    @State private var meal: MealReader.Reading?
    @State private var mealFor = ""
    @State private var checkingMeal: MealCheck?

    @State private var showingCamera = false
    @State private var cameraScan: NoopCameraHandoff?
    @State private var cameraPhoto: NoopCameraHandoff?

    @State private var habits = LogHabits()
    @State private var logged: [String: Int] = NoopLogSheetMemory.logged

    @State private var lastPick: (item: LogItem, query: String)?
    @FocusState private var typing: Bool

    @State private var closing = false
    @State private var tallyEditing = false

    private var today: String { at.map { NoopCycleDay.day(for: $0) } ?? NoopCycleDay.today(repo) }

    private var moment: Date { at ?? Date() }
    private func ids(_ raw: String) -> [String] { raw.split(separator: "\n").map(String.init) }

    private var ownItems: [LogItem] {
        customs.items.filter { $0.custom && !$0.hidden }.map { LogCatalog.custom(question: $0.canonical) }
    }

    private var allItems: [LogItem] {
        LogCatalog.items.filter { !LogCatalog.automatic.contains($0.id) } + ownItems
            + NoopLogActivity.sports + routines.map(NoopLogActivity.item(routine:))
    }

    private var usuals: [LogItem] {
        let hidden = Set(ids(hiddenRaw))
        return LogTimeline.dock(pinned: ids(pinnedRaw), learned: (learned ?? LogTimeline.starterUsuals).filter { !hidden.contains($0) })
            .map(NoopLogDisplay.item)
    }

    private var tiles: [LogItem] {
        var list = usuals

        if let e = ExperimentStore.shared.running(today: today), let item = LogCatalog.item(id: e.plan.itemID) {
            let night = ExperimentSchedule.night(on: today, plan: e.plan)
            let on: Bool = if case .on = night { true } else if case .washout(.on) = night { true } else { false }
            if on { list = [item] + list.filter { $0.id != item.id }.prefix(7) }
        }
        guard weighInDue, let weight = LogCatalog.item(id: "weight") else { return list }
        return [weight] + list.filter { $0.id != weight.id }.prefix(7)
    }

    private var todayLogged: [LogEntryRow] {
        todayRows.filter { $0.answer != false && !LogCatalog.automatic.contains($0.item) }
            .enumerated()
            .sorted { ($0.element.start ?? 0, $0.offset) > ($1.element.start ?? 0, $1.offset) }
            .map(\.element)
    }

    private var results: [(item: LogItem, parsed: LogInput.Parsed)] {

        let said = typed.lowercased()
        let named = routines.map(NoopLogActivity.item(routine:)).filter { said.contains($0.name.lowercased()) }
            .map { (item: $0, parsed: LogInput.parse(typed, nowMinute: 0)) }
        var known = habits
        known.usage.merge(logged, uniquingKeysWith: +)

        let found = readsAsSentence
            ? (ownItems.filter { said.contains($0.name.lowercased()) } + allItems.filter { habits.score(said, $0) > 0 })
                .map { (item: $0, parsed: LogInput.parse(typed, nowMinute: 0)) }
            : LogInput.results(text, items: allItems, habits: known).filter { hit in !named.contains { $0.item.id == hit.item.id } }

        guard !namesPlace(in: typed) else { return named }

        let tallies: [(item: LogItem, parsed: LogInput.Parsed)] = Tally.parse(typed).compactMap { entry in
            LogCatalog.item(id: entry.exercise.itemID).map {
                (item: $0, parsed: LogInput.Parsed(amount: Double(entry.amount), unit: entry.exercise.unit))
            }
        }
        let rest = (named + found).filter { hit in tallies.isEmpty || !Tally.isTally(hit.item.id) }
        return (tallies + rest).filter { !doneFromText.contains($0.item.id) }
    }
    private var typed: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var typedSets: Bool { !Tally.parse(typed).isEmpty }
    private var readsAsSentence: Bool { LogInput.isSentence(typed) && NoopLogModels.current?.isAvailable == true }

    private var ownName: String {
        let parsed = LogInput.parse(typed, nowMinute: 0)
        return parsed.query.isEmpty ? typed : parsed.query.prefix(1).uppercased() + parsed.query.dropFirst()
    }
    private var isQuestion: Bool { LogInput.isQuestion(text) }
    private var journalLeft: Int {
        let answered = Set(todayRows.map(\.item))
        return NoopJournalPrefs.ids(enabledRaw).filter { !answered.contains($0) && !LogCatalog.automatic.contains($0) }.count
    }

    @ViewBuilder private var picks: some View {
        if !typing, !closing, let nextRoutine, let startRoutine { nextLine(nextRoutine, start: startRoutine) }
        if plan == nil { NoopTallyStrip(todayRows: todayRows, editing: $tallyEditing) { item, parsed in log(item, parsed) } }
        grid
        actions(journalLeft)
    }

    var body: some View {
        VStack(spacing: NoopSpace.m) {
            todayCard
            if typed.isEmpty, foodOn, eatenToday > 0 { nutritionStrip.transition(.opacity.combined(with: .move(edge: .top))) }
            if typed.isEmpty {

                ScrollView {
                    VStack(spacing: NoopSpace.m) { picks }
                }
                .defaultScrollAnchor(.bottom)
                .scrollBounceBehavior(.basedOnSize)

                .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.06)],
                                     startPoint: .top, endPoint: .bottom))
            } else {
                ScrollView {
                    resultRows.frame(maxWidth: .infinity)
                }
                .defaultScrollAnchor(.bottom)
                .scrollDismissesKeyboard(.interactively)
            }
            TipView(NoopBiscuitMemoryTip())
                .tipBackground(Color.white.opacity(0.07))
                .padding(.bottom, 8)
            field
        }
        .background(NoopKeyboardLeavesWithSheet { closing = true })
        .animation(noopReduceMotion ? nil : NoopMotion.settle, value: typed.isEmpty)

        .contentShape(Rectangle())
        .simultaneousGesture(TapGesture().onEnded { if tallyEditing { tallyEditing = false } })
        .onChange(of: text) { doneFromText = [] }
        .sheet(isPresented: $addingFood, onDismiss: { foodName = "" }) {
            NoopFoodAISheet(day: today, startingAt: at, startingText: foodName, onDone: {
                Task { await load(); navigation.logRevision += 1 }
            })
            .environment(repo)
            .noopSheet()
        }
        .sheet(item: $askingLength) { sport in
            NoopManualWorkoutSheet(sport: sport.name) { row, _ in
                let item = awaitingLength
                awaitingLength = nil
                saveWorkout(row, label: item?.name, from: item)
            }
                .environment(repo)
                .noopSheet()
        }
        .task {
            if navigation.opensFoodSheet {
                navigation.opensFoodSheet = false
                if foodOn { addingFood = true } else { await raiseKeyboard() }
            } else {
                await raiseKeyboard()
            }
            #if DEBUG
            if let preview = navigation.logTextPreview {
                navigation.logTextPreview = nil
                text = preview
            }
            if ProcessInfo.processInfo.arguments.contains("--noop-food-camera") { showingCamera = true }

            if let i = ProcessInfo.processInfo.arguments.firstIndex(of: "--noop-food-check"), i + 1 < ProcessInfo.processInfo.arguments.count {
                let words = ProcessInfo.processInfo.arguments[i + 1]
                let reading = await MealReader.read(words, library: await repo.foodLibrary())
                checkingMeal = MealCheck(text: words, reading: reading,
                                         allKinds: ProcessInfo.processInfo.arguments.contains("--noop-food-all-kinds"))
            }

            let args = ProcessInfo.processInfo.arguments
            if let i = args.firstIndex(of: "--noop-food-barcode"), i + 1 < args.count {
                cameraScan = NoopCameraHandoff(result: .barcode(args[i + 1]))
            }
            #endif
            await load()
            weighInDue = await repo.weighInDue()
            await NoopLogModels.current?.prewarm()
        }

        .task(id: typed) { await askModel() }
        .task(id: typed) { await readMeal() }
        .fullScreenCover(isPresented: $showingCamera) {
            NoopFoodCamera(canPhotograph: FoodAI.canPhotograph) { result in
                if case .photo = result { cameraPhoto = NoopCameraHandoff(result: result) } else { cameraScan = NoopCameraHandoff(result: result) }
            }
        }
        .sheet(item: $cameraScan) { handoff in
            NoopFoodAISheet(day: today, startingAt: at, onDone: {
                Task { await load(); navigation.logRevision += 1 }
            }, startingScan: handoff.result)
            .environment(repo)
            .noopSheet()
        }
        .sheet(item: $cameraPhoto) { handoff in
            NoopFoodAISheet(day: today, startingAt: at, onDone: {
                Task { await load(); navigation.logRevision += 1 }
            }, startingPhoto: handoff.photo)
            .environment(repo)
            .noopSheet()
        }
        .sheet(item: $checkingMeal) { check in
            NoopFoodAISheet(day: today, startingAt: at, startingText: check.text, initialItems: check.reading.items,
                            unknown: check.reading.unknown, onDone: {
                text = ""
                Task { await load(); navigation.logRevision += 1 }
            }, showsAllKinds: check.allKinds)
            .environment(repo)
            .noopSheet()
        }
    }

    private var eatenToday: Double {
        todayRows.filter { $0.item == FoodLog.item }.reduce(0) { $0 + ($1.amount ?? 0) }
    }

    private var nutritionStrip: some View {
        Button { open(.nutrition) } label: {
            HStack(spacing: 10) {
                Image(systemName: "fork.knife")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(LogCatalog.food.tint)
                Text(onAnotherDay.map { String(localized: "\(Int(eatenToday.rounded()).formatted()) kcal eaten on \($0)") }
                     ?? String(localized: "\(Int(eatenToday.rounded()).formatted()) kcal eaten today"))
                    .font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold))
                    .foregroundStyle(NoopHTMLColor.ink)
                    .monospacedDigit()
                    .contentTransition(.numericText(value: eatenToday))
                Spacer(minLength: 0)
                Text("Nutrition".noopLocalized)
                    .font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold))
                    .foregroundStyle(NoopHTMLColor.blueLight)
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(NoopHTMLColor.blueLight)
            }
            .padding(.horizontal, NoopSpace.cardPadding)
            .frame(height: 44)
            .background(Color.white.opacity(0.05), in: Capsule())
        }
        .buttonStyle(NoopHTMLPressStyle())
        .padding(.top, NoopSpace.xs)
    }

    private var noopReduceMotion: Bool { UIAccessibility.isReduceMotionEnabled }

    private var todayCard: some View {
        let last = todayLogged.first
        let workout = todayWorkouts.max { $0.endTs < $1.endTs }

        let showsWorkout = workout.map { $0.endTs >= (last?.start ?? 0) } ?? false
        let item = last.map { NoopLogDisplay.item($0.item) }
        let count = todayLogged.count + todayWorkouts.count
        let name = showsWorkout ? workout.map { WorkoutSource.displaySport($0.sport) } : last.map(NoopLogDisplay.name)
        let at = showsWorkout ? workout?.endTs : last?.start
        return HStack(spacing: 12) {

            if !showsWorkout, last?.item == FoodLog.item, let food = justLogged?.label ?? last.map(NoopLogDisplay.name),
               NoopFoodIcon.knows(food) {
                NoopFoodIcon(id: nil, name: food, size: 40)
            } else {
                NoopLogTile(symbol: showsWorkout ? NoopFitnessCardioLive.symbol(for: workout?.sport ?? "") : item?.symbol ?? "sun.max",
                            tint: showsWorkout ? NoopHTMLColor.blue : item?.tint ?? NoopHTMLColor.muted, side: 40,
                            picture: showsWorkout ? nil : item?.picture)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(justLogged?.label ?? name ?? "Nothing logged yet")
                    .font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold))
                    .foregroundStyle(NoopHTMLColor.ink)
                    .lineLimit(1)
                    .contentTransition(.opacity)
                Text(todayLine(at, count: count))
                    .font(NoopHTMLFont.sans(NoopType.caption))
                    .foregroundStyle(NoopHTMLColor.copy)
                    .monospacedDigit()
                    .lineLimit(1)
                    .contentTransition(.numericText())
            }
            Spacer(minLength: 4)
            if let justLogged {
                Button("Undo") { undo(justLogged) }
                    .font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold))
                    .foregroundStyle(NoopHTMLColor.blueLight)
                    .frame(minWidth: 44, minHeight: 44)
                    .buttonStyle(NoopPlainHitStyle())
                    .transition(.opacity)
            }
            Button {
                typing = false
                navigation.afterAddSheet { navigation.push(.journal) }
            } label: {
                Text("Timeline")
                    .font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold))
                    .foregroundStyle(NoopHTMLColor.ink)
                    .padding(.horizontal, 14)
                    .frame(minHeight: 36)
                    .background(Color.white.opacity(0.08), in: Capsule())
                    .contentShape(Capsule())
            }
            .buttonStyle(NoopHTMLPressStyle())
            .frame(minHeight: 44)
            .accessibilityHint("Opens today's timeline")
        }
        .padding(.leading, 12).padding(.trailing, 10).padding(.vertical, 10)
        .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous).strokeBorder(NoopHTMLColor.border, lineWidth: 0.5))
        .animation(noopReduceMotion ? nil : NoopMotion.settle, value: justLogged?.id)
    }

    private var onAnotherDay: String? {
        guard at != nil, today != NoopCycleDay.today(repo), let date = NoopCycleDay.date(today) else { return nil }
        return date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
    }

    private func todayLine(_ at: Int?, count: Int) -> String {
        if justLogged != nil { return onAnotherDay.map { String(localized: "Logged · \(count) on \($0)") } ?? String(localized: "Just now · \(count) today") }
        guard count > 0 else { return "Tap a tile or type below" }
        let time = at.map { Date(timeIntervalSince1970: TimeInterval($0)).formatted(date: .omitted, time: .shortened) }
        return [time, onAnotherDay.map { String(localized: "\(count) on \($0)") } ?? String(localized: "\(count) today")].compactMap { $0 }.joined(separator: " · ")
    }

    private func nextLine(_ routine: NoopFitnessSnapshot.Routine, start: @escaping (NoopFitnessSnapshot.Routine) -> Void) -> some View {
        HStack(spacing: 10) {
            NoopLogTile(symbol: "dumbbell", tint: NoopHTMLColor.volt)
            VStack(alignment: .leading, spacing: 1) {
                Text("Next")
                    .font(NoopHTMLFont.sans(NoopType.caption))
                    .foregroundStyle(NoopHTMLColor.copy)
                Text(routine.name.noopLocalized)
                    .font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold))
                    .foregroundStyle(NoopHTMLColor.ink)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            NoopActionButton(title: "Start", size: .small, fullWidth: false) { start(routine) }
                                .environment(\.noopAccent, Self.startAccent)
        }
        .noopLogPill()
        .transition(.opacity)
    }

    private var field: some View {
        HStack(spacing: 8) {
            Image(systemName: "sparkle.magnifyingglass")
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(NoopHTMLColor.blueLight)
            TextField(plan == nil ? "Log anything… 2 beers, 20 min sauna" : "Plan anything… a run, sauna, answer emails", text: $text)
                .font(NoopHTMLFont.sans(NoopType.subhead))
                .foregroundStyle(NoopHTMLColor.ink)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .focused($typing)
                .submitLabel(.done)
                .onSubmit(submit)
            if text.isEmpty, foodOn {
                Button { typing = false; showingCamera = true } label: {
                    Image(systemName: "camera.viewfinder")
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(NoopHTMLColor.blueLight)
                        .frame(width: 36, height: 36)
                }
                .buttonStyle(NoopPlainHitStyle())
                .accessibilityLabel(FoodAI.canPhotograph ? "Food camera: photo, barcode or label" : "Scan a barcode or label")
                .popoverTip(NoopFoodCameraTip(), arrowEdge: .bottom)
                .transition(.opacity)
            }
            if !text.isEmpty {
                Button { text = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 16))
                        .foregroundStyle(NoopHTMLColor.muted)
                        .frame(width: 32, height: 32)
                }
                .buttonStyle(NoopPlainHitStyle())
                .accessibilityLabel("Clear")
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 50)
        .background(Color.white.opacity(0.07), in: Capsule())
    }

    private var grid: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 4), spacing: 14) {
            ForEach(tiles) { item in tile(item) }
        }
    }

    private func tile(_ item: LogItem) -> some View {
        let count = todayRows.filter { $0.item == item.id && $0.answer != false }.count
        let isWater = item.id == "water"
        return Button { log(item, LogInput.Parsed()) } label: {
            VStack(spacing: 7) {
                NoopLogTile(symbol: item.symbol, tint: item.tint, side: 44, picture: item.picture)
                    .symbolEffect(.bounce, value: count)
                    .overlay(alignment: .topTrailing) {
                        if count > 1 {
                            Text("\(count)")
                                .font(NoopHTMLFont.sans(11, weight: .bold))
                                .foregroundStyle(NoopHTMLColor.ink)
                                .monospacedDigit()
                                .padding(.horizontal, 5)
                                .frame(minWidth: 18, minHeight: 18)
                                .background(NoopHTMLColor.cardRaised, in: Capsule())
                                .overlay(Capsule().strokeBorder(NoopHTMLColor.borderStrong, lineWidth: 0.5))
                                .offset(x: 6, y: -6)
                        }
                    }
                Text(isWater ? String(localized: "+\(cupMl) ml") : item.id == "weight" ? String(localized: "Weigh in") : item.name.noopLocalized)
                    .font(NoopHTMLFont.sans(NoopType.eyebrow, weight: .medium))
                    .foregroundStyle(NoopHTMLColor.inkSoft)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(NoopHTMLPressStyle())
        .contextMenu {
            if isWater {
                Section("Your usual drink") {
                    ForEach(NoopLogPrefs.cupSizes, id: \.self) { ml in
                        Button { cupMl = ml } label: { Label("\(ml) ml", systemImage: cupMl == ml ? "checkmark" : "drop") }
                    }
                }
            }
            ForEach(LogCatalog.options(for: item.id)) { option in
                Button(option.label) { log(item, LogInput.Parsed(amount: option.amount, unit: option.unit, minutes: option.minutes, note: option.note)) }
            }
            Divider()
            if ids(pinnedRaw).contains(item.id) {
                Button("Unpin", systemImage: "pin.slash") { pinnedRaw = ids(pinnedRaw).filter { $0 != item.id }.joined(separator: "\n") }
            } else {
                Button("Pin to the front", systemImage: "pin") { pinnedRaw = (ids(pinnedRaw) + [item.id]).joined(separator: "\n") }
                Button("Hide this suggestion", systemImage: "eye.slash") { hiddenRaw = (ids(hiddenRaw) + [item.id]).joined(separator: "\n") }
            }
        }
        .accessibilityLabel(isWater ? String(localized: "Log water, \(cupMl) millilitres") : String(localized: "Log \(item.name)"))
        .accessibilityValue(count > 0 ? String(localized: "\(count) today") : "")
    }

    @ViewBuilder private var resultRows: some View {
        VStack(spacing: 8) {
            ForEach(places(in: typed)) { place in destinationRow(place) }
            ForEach(shownResults, id: \.item.id) { result in
                Button { log(result.item, result.parsed) } label: {
                    HStack(spacing: 10) {
                        NoopLogTile(symbol: result.item.symbol, tint: result.item.tint, picture: result.item.picture)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(result.item.name.noopLocalized)
                                .font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold))
                                .foregroundStyle(NoopHTMLColor.ink)
                            if let line = LogInput.describe(result.parsed, clock: NoopLogDisplay.minuteClock) {
                                Text(line.noopLocalized)
                                    .font(NoopHTMLFont.sans(NoopType.caption))
                                    .foregroundStyle(NoopHTMLColor.copy)
                                    .monospacedDigit()
                            }
                        }
                        Spacer(minLength: 0)
                        if let routine = routine(result.item), let startRoutine {
                            NoopActionButton(title: "Start", size: .small, fullWidth: false) { startRoutine(routine) }
                                .environment(\.noopAccent, Self.startAccent)
                        } else if NoopLogActivity.isSport(result.item), let startSport {
                            NoopActionButton(title: "Start", size: .small, fullWidth: false) { startSport(result.item.name) }
                                .environment(\.noopAccent, Self.startAccent)
                        }
                        NoopFitnessIconGlyph(glyph: .plus, compact: true)
                            .accessibilityHidden(true)
                    }
                    .noopLogPill()
                }
                .buttonStyle(NoopHTMLPressStyle())
            }
            ForEach(teachRows) { item in
                Button { log(item, LogInput.parse(typed, nowMinute: 0)) } label: {
                    HStack(spacing: 10) {
                        NoopLogTile(symbol: item.symbol, tint: item.tint, picture: item.picture)
                        Text(item.name.noopLocalized)
                            .font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold))
                            .foregroundStyle(NoopHTMLColor.ink)
                        Spacer(minLength: 0)
                        NoopFitnessIconGlyph(glyph: .plus, compact: true)
                            .accessibilityHidden(true)
                    }
                    .noopLogPill()
                }
                .buttonStyle(NoopHTMLPressStyle())
                .accessibilityHint("Remembers what you typed as this")
            }
            ForEach(extraRows, id: \.item.id) { result in
                Button { log(result.item, result.parsed) } label: {
                    HStack(spacing: 10) {
                        NoopLogTile(symbol: result.item.symbol, tint: result.item.tint, picture: result.item.picture)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(result.item.name.noopLocalized)
                                .font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold))
                                .foregroundStyle(NoopHTMLColor.ink)
                            if let line = LogInput.describe(result.parsed, clock: NoopLogDisplay.minuteClock) {
                                Text(line.noopLocalized)
                                    .font(NoopHTMLFont.sans(NoopType.caption))
                                    .foregroundStyle(NoopHTMLColor.copy)
                                    .monospacedDigit()
                            }
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "sparkles")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(NoopHTMLColor.blueLight)
                    }
                    .noopLogPill()
                }
                .buttonStyle(NoopHTMLPressStyle())
                .transition(.opacity.combined(with: .move(edge: .top)))
                .accessibilityHint("Suggested from what you typed")
            }

            if foodOn, !isQuestion, !typedSets, places(in: typed).isEmpty, typed.trimmingCharacters(in: .whitespaces).count >= 2,
               isFood || !namesNonFood {
                Button {
                    typing = false
                    let words = typed.trimmingCharacters(in: .whitespaces)
                    if let plan {
                        plan(nil, words)
                    } else {
                        foodName = words
                        addingFood = true
                    }
                } label: {
                    HStack(spacing: 10) {

                        NoopFoodIcon(id: nil, name: typed, size: 36)
                        VStack(alignment: .leading, spacing: 1) {
                            Text("\u{201C}\(typed.trimmingCharacters(in: .whitespaces))\u{201D}")
                                .font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold))
                                .foregroundStyle(NoopHTMLColor.ink)
                                .lineLimit(1)
                            Text("Log as food, with what's in it".noopLocalized)
                                .font(NoopHTMLFont.sans(NoopType.caption))
                                .foregroundStyle(NoopHTMLColor.copy)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "fork.knife")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(LogCatalog.food.tint)
                    }
                    .noopLogPill()
                }
                .buttonStyle(NoopHTMLPressStyle())
            }
            if !isFood, !typedSets, (results.isEmpty && extraRows.isEmpty) || LogInput.namesNothing(typed, items: allItems), !isQuestion,
               places(in: typed).isEmpty {
                Button(action: addOwn) {
                    HStack(spacing: 10) {
                        NoopLogTile(symbol: LogCatalog.symbol(forName: ownName), tint: LogItem.Group.custom.tint)
                        Text("Add \u{201C}\(ownName)\u{201D}")
                            .font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold))
                            .foregroundStyle(NoopHTMLColor.blueLight)
                            .lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .noopLogPill()
                }
                .buttonStyle(NoopHTMLPressStyle())
            }

            if isQuestion, NoopAISwitches.companionOn, app.coach.isConfigured {
                Button {

                    navigation.openSvea(configured: app.coach.isConfigured)
                } label: {
                    HStack(spacing: 10) {
                        NoopLogTile(symbol: "bubble.left", tint: NoopHTMLColor.blue)
                        Text("Ask Svea")
                            .font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold))
                            .foregroundStyle(NoopHTMLColor.ink)
                        Spacer(minLength: 0)
                    }
                    .noopLogPill()
                }
                .buttonStyle(NoopHTMLPressStyle())
            }
        }
    }

    private func destinationRow(_ place: LogDestination) -> some View {
        let look: (name: String, symbol: String, tint: Color) = switch place {
        case .bloodwork: (String(localized: "Bloodwork"), "drop", NoopHTMLColor.red)
        case .measurements: (String(localized: "Weight and measurements"), "scalemass", NoopHTMLColor.blush)
        case .journal: ("Journal", "moon.stars", NoopHTMLColor.night)
        case .timeline: ("Timeline", "calendar.day.timeline.left", NoopHTMLColor.blue)
        case .nutrition: ("Nutrition", "fork.knife", LogCatalog.food.tint)
        }
        return Button { open(place) } label: {
            HStack(spacing: 10) {
                NoopLogTile(symbol: look.symbol, tint: look.tint)
                Text(look.name.noopLocalized)
                    .font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold))
                    .foregroundStyle(NoopHTMLColor.ink)
                    .lineLimit(1)
                Spacer(minLength: 0)
                Text("Open")
                    .font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold))
                    .foregroundStyle(NoopHTMLColor.blueLight)
            }
            .noopLogPill()
        }
        .buttonStyle(NoopHTMLPressStyle())
    }

    private func raiseKeyboard() async {
        try? await Task.sleep(for: .milliseconds(50))
        if !Task.isCancelled { typing = true }
    }

    private func open(_ place: LogDestination) {
        typing = false
        navigation.afterAddSheet {
            switch place {
            case .bloodwork: navigation.enterLabPicker()
            case .measurements: navigation.push(.fitnessBody)
            case .journal:
                navigation.journalOpensOnAnswers = true
                navigation.push(.journal)
            case .timeline: navigation.push(.journal)
            case .nutrition: navigation.push(.nutrition)
            }
        }
    }

    private func submit() {
        if let place = places(in: typed).first, results.isEmpty {
            open(place)
        } else if let first = (results + extraRows).first {
            let done = ["did", "done", "finished", "had"].contains { typed.lowercased().hasPrefix($0 + " ") }
            if !done, let routine = routine(first.item), let startRoutine {
                startRoutine(routine)
            } else {
                log(first.item, first.parsed)
            }
        }
    }

    private var teachRows: [LogItem] {

        guard !isFood, results.isEmpty, extraRows.isEmpty, !isQuestion, typed.count >= 3, !readsAsSentence,
              places(in: typed).isEmpty else { return [] }
        var out = routines.map(NoopLogActivity.item(routine:))
        out += usuals.filter { $0.id != "water" }
        return Array(out.prefix(3))
    }

    private var extraRows: [(item: LogItem, parsed: LogInput.Parsed)] {
        guard modelFor == typed, !isFood, !typedSets else { return [] }
        guard !namesPlace(in: typed) else { return [] }
        let shown = results.map(\.item.id) + Array(doneFromText)
        return modelRows.filter { !shown.contains($0.item.id) }
    }

    private func places(in text: String) -> [LogDestination] {
        LogDestination.found(in: text).filter { foodOn || $0 != .nutrition }
    }
    private func namesPlace(in text: String) -> Bool {
        !places(in: text).isEmpty && LogDestination.isNamed(in: text)
    }

    private var isFood: Bool {
        guard foodOn else { return false }

        if NoopFoodIcon.knows(typed.trimmingCharacters(in: .whitespaces)) { return true }
        guard mealFor == typed, let meal else { return false }
        return !meal.items.isEmpty
    }

    private var namesNonFood: Bool {
        let words = typed.trimmingCharacters(in: .whitespaces)
        return results.contains { r in
            ![LogItem.Group.food, .drinks].contains(r.item.group)
                && (r.item.name.localizedCaseInsensitiveCompare(words) == .orderedSame
                    || r.item.aliases.contains { $0.localizedCaseInsensitiveCompare(words) == .orderedSame })
        }
    }

    private var shownResults: [(item: LogItem, parsed: LogInput.Parsed)] {
        guard isFood else { return results }
        return results.filter { $0.item.group != .custom }
    }

    private func readMeal() async {
        let text = typed
        guard foodOn, text.count >= 3, !isQuestion, places(in: text).isEmpty else {
            meal = nil
            return
        }
        try? await Task.sleep(for: .milliseconds(250))
        guard !Task.isCancelled else { return }
        let library = await repo.foodLibrary()
        var reading = await MealReader.read(text, library: library)

        if let slot = FoodRoutine.usualMeal(in: text, now: moment) {
            guard let usual = await repo.foodSuggestions(day: today, at: moment, meal: slot).usual else {
                meal = nil
                return
            }
            reading = MealReader.Reading(items: usual.foods.map {
                FoodAI.Item(name: $0.name, serving: $0.serving ?? "1 serving", grams: $0.grams, nutrients: $0.nutrients)
            }, unknown: [])
        }
        guard !Task.isCancelled, text == typed else { return }
        noopWithAnimation(NoopMotion.settle) {
            meal = reading
            mealFor = text
        }
    }

    private func askModel() async {
        let text = typed
        modelRows = []
        guard let model = NoopLogModels.current, model.isAvailable,
              LogInput.worthAsking(text, ruleResults: results.count) else { return }

        try? await Task.sleep(for: .milliseconds(350))
        guard !Task.isCancelled else { return }
        let items = allItems
        let guesses = await model.read(text, knownItems: items.map(\.name))
        guard !Task.isCancelled, text == typed else { return }
        let rows = LogInput.checked(guesses, text: text, items: items)
        noopWithAnimation(NoopMotion.settle) {
            modelRows = rows
            modelFor = text
        }
    }

    private func load() async {
        todayRows = await repo.logEntries(day: today)
        let dayStart = Int((NoopCycleDay.date(today) ?? Calendar.current.startOfDay(for: Date())).timeIntervalSince1970)
        todayWorkouts = await repo.workoutRows(days: 2, reconcileHrCap: 0).filter { $0.startTs >= dayStart }

        let usualsNow = await repo.logUsuals()
        if learned == nil { learned = usualsNow }
        logged = await repo.logUsage()
        if habits == LogHabits(), let data = UserDefaults.standard.data(forKey: NoopLogPrefs.habitsKey),
           let saved = try? JSONDecoder().decode(LogHabits.self, from: data) { habits = saved }
        NoopLogSheetMemory.keep(rows: todayRows, workouts: todayWorkouts, learned: usualsNow, logged: logged)
    }

    private func saveHabits() {
        if let data = try? JSONEncoder().encode(habits) { UserDefaults.standard.set(data, forKey: NoopLogPrefs.habitsKey) }
    }

    private func addOwn() {
        let name = ownName
        if let plan {
            plan(nil, name)
            return
        }
        let cal = Calendar.current.dateComponents([.hour, .minute], from: moment)
        let parsed = LogInput.parse(typed, nowMinute: (cal.hour ?? 0) * 60 + (cal.minute ?? 0))
        customs.addCustom(name)
        let item = LogCatalog.custom(question: name)
        if LogTimeline.fitsTile(item.id), !ids(pinnedRaw).contains(item.id) { pinnedRaw = (ids(pinnedRaw) + [item.id]).joined(separator: "\n") }
        log(item, parsed)
    }

    static var startAccent: NoopAccent { .blue }

    private func routine(_ item: LogItem) -> NoopFitnessSnapshot.Routine? {
        guard NoopLogActivity.isRoutine(item) else { return nil }
        return routines.first { NoopLogActivity.item(routine: $0).id == item.id }
    }

    private func logActivity(_ item: LogItem, _ parsed: LogInput.Parsed) {
        let sport = NoopLogActivity.sport(of: item)
        guard let minutes = parsed.minutes else {
            awaitingLength = item
            askingLength = NoopIdentifiedSport(name: sport)
            return
        }
        let dayStart = NoopCycleDay.dayStart(for: moment)
        let start = parsed.atMinute.map { dayStart.addingTimeInterval(TimeInterval($0 * 60)) }
            ?? (at ?? Date().addingTimeInterval(TimeInterval(-minutes * 60)))
        guard let row = WorkoutSource.buildManualRowFromSpan(start: start, end: start.addingTimeInterval(TimeInterval(minutes * 60)),
                                                             sport: sport, avgHr: nil, energyKcal: nil) else {
            awaitingLength = item
            askingLength = NoopIdentifiedSport(name: sport)
            return
        }
        saveWorkout(row, label: item.name, from: item)
    }

    private func finished(_ item: LogItem?) {
        let left = results.count + extraRows.count
        guard let item, left > 1 else { text = ""; return }
        doneFromText.insert(item.id)
    }

    private func saveWorkout(_ row: WorkoutRow, label: String? = nil, from item: LogItem? = nil) {
        NoopHaptics.play(.add)
        finished(item)
        Task {
            await NoopLogActivity.save(row, repo: repo, app: app)
            await load()
            navigation.logRevision += 1
            let mark = UUID()
            loggedWorkout = row
            noopWithAnimation(NoopMotion.settle) { justLogged = (mark, label ?? row.sport, [], [label ?? row.sport]) }
            try? await Task.sleep(for: .seconds(8))
            if justLogged?.id == mark {
                noopWithAnimation(NoopMotion.settle) { justLogged = nil }
                loggedWorkout = nil
            }
        }
    }

    private func log(_ item: LogItem, _ parsed: LogInput.Parsed) {

        if let e = Tally.exercise(itemID: item.id), parsed.amount == nil || parsed.unit != e.unit || parsed.count != 1 {
            log(item, LogInput.Parsed(amount: parsed.amount ?? Double(NoopTallyPrefs.usual(e)), unit: e.unit,
                                      atMinute: parsed.atMinute))
            return
        }
        if let plan {
            plan(item, item.name)
            return
        }
        let query = LogInput.lookupWords(typed)
        habits.picked(item, query: query)
        lastPick = (item, query)
        saveHabits()
        if NoopLogActivity.isActivity(item) {
            logActivity(item, parsed)
            return
        }

        if item.id == "weight", parsed.unit != "kg" {
            typing = false
            navigation.bodyOpensMeasuring = true
            navigation.afterAddSheet { navigation.push(.fitnessBody) }
            return
        }

        if foodOn, item.id == "meal" || item.id == FoodLog.item {
            typing = false
            foodName = ""
            addingFood = true
            return
        }
        if item.id == "mood", parsed.moodScore == nil {
            navigation.afterAddSheet {
                navigation.journalOpensOnAnswers = true
                navigation.push(.journal)
            }
            return
        }
        loggedWorkout = nil
        if let e = Tally.exercise(itemID: item.id), let amount = parsed.amount {
            NoopHaptics.tally()
            NoopTallyPrefs.remember(Int(amount.rounded()), for: e)
        } else {
            NoopHaptics.play(item.id == "water" ? .plop : .add)
        }
        finished(item)
        Task {
            let isWater = item.id == "water"
            let now = Int(moment.timeIntervalSince1970)
            let dayStart = Int(NoopCycleDay.dayStart(for: moment).timeIntervalSince1970)
            let lasting = parsed.minutes.map { $0 * 60 }
            let start = parsed.atMinute.map { dayStart + $0 * 60 } ?? now - (at == nil ? (lasting ?? 0) : 0)
            var made: [LogEntryRow] = []
            for _ in 0..<max(1, parsed.count) {
                made += await repo.addLogEntry(item: item.id, day: today, start: start, end: lasting.map { start + $0 },
                                               amount: parsed.moodScore.map(Double.init) ?? parsed.amount ?? (isWater ? Double(cupMl) : nil),
                                               unit: parsed.unit ?? (isWater ? "ml" : nil), note: parsed.note, source: .sheet)
            }
            await load()
            navigation.logRevision += 1
            guard !made.isEmpty else { return }
            let mark = UUID()
            let times = parsed.count > 1 ? " ×\(parsed.count)"
                : Tally.exercise(itemID: item.id).flatMap { e in parsed.amount.map { " " + Tally.amountText(Int($0.rounded()), of: e) } } ?? ""

            let earlier = justLogged
            let names = (earlier?.names ?? []) + ["\(item.name)\(times)"]
            noopWithAnimation(NoopMotion.settle) {
                justLogged = (mark, names.count > 2 ? String(localized: "\(names.count) things") : names.joined(separator: ", "),
                              (earlier?.rows ?? []) + made, names)
            }
            weighInDue = item.id == "weight" ? false : weighInDue

            if let e = Tally.exercise(itemID: item.id), let amount = parsed.amount {
                let total = await NoopTallyData.reps(repo: repo).filter { $0.key == e.key }.reduce(0) { $0 + $1.amount }
                if let m = Tally.milestone(crossedFrom: total - Int(amount.rounded()), to: total), justLogged?.id == mark {
                    NoopHaptics.play(.milestone)
                    noopWithAnimation(NoopMotion.pop) {
                        justLogged?.label = String(localized: "Milestone · \(e.name.noopLocalized) \(e.seconds ? Tally.holdText(m) : m.formatted())")
                    }
                }
            }
            try? await Task.sleep(for: .seconds(8))
            if justLogged?.id == mark { noopWithAnimation(NoopMotion.settle) { justLogged = nil } }
        }
    }

    private func undo(_ done: (id: UUID, label: String, rows: [LogEntryRow], names: [String])) {
        noopWithAnimation(NoopMotion.settle) { justLogged = nil }
        NoopHaptics.play(.cancel)
        if let lastPick {
            habits.undo(lastPick.item, query: lastPick.query)
            saveHabits()
        }
        lastPick = nil
        Task {
            for row in done.rows { await repo.deleteLogEntry(row) }
            if let workout = loggedWorkout {
                loggedWorkout = nil
                await repo.deleteWorkout(workout)
                NoopFitnessModel.markChanged()
                await repo.refresh()
            }
            await load()
            navigation.logRevision += 1
        }
    }
}

struct NoopCameraHandoff: Identifiable {
    let id = UUID()
    let result: NoopFoodCameraResult
    var photo: UIImage? { if case .photo(let image) = result { image } else { nil } }
}

struct MealCheck: Identifiable {
    let id = UUID()
    let text: String
    let reading: MealReader.Reading

    var allKinds = false
}

private struct NoopKeyboardLeavesWithSheet: UIViewControllerRepresentable {

    let closing: () -> Void

    func makeUIViewController(context: Context) -> Probe { Probe() }
    func updateUIViewController(_ probe: Probe, context: Context) { probe.closing = closing }

    final class Probe: UIViewController {
        var closing: () -> Void = {}

        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            guard let coordinator = transitionCoordinator, coordinator.isInteractive else {
                leave()
                return
            }
            coordinator.notifyWhenInteractionChanges { [weak self] context in
                if !context.isCancelled { self?.leave() }
            }
        }

        private func leave() {
            closing()
            view.window?.endEditing(true)
        }
    }
}

@MainActor enum NoopLogSheetMemory {
    static var rows: [LogEntryRow] = []
    static var workouts: [WorkoutRow] = []

    static var learned: [String]? = UserDefaults.standard.stringArray(forKey: learnedKey)
    static var logged: [String: Int] = [:]
    private static let learnedKey = "noop.log.sheet.usuals"

    static func keep(rows: [LogEntryRow], workouts: [WorkoutRow], learned: [String]?, logged: [String: Int]) {
        self.rows = rows; self.workouts = workouts; self.logged = logged
        if learned != self.learned {
            self.learned = learned
            UserDefaults.standard.set(learned, forKey: learnedKey)
        }
    }
}
