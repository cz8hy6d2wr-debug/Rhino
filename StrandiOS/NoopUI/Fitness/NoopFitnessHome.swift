#if os(iOS)
import SwiftUI
import StrandFitness
import StrandTraining
import WhoopStore

struct NoopFitnessHome: View {
    var navigation: NoopNavigation
    @ObservedObject var fitness: NoopFitnessModel
    @ObservedObject var layout: NoopFitnessSettings
    @Environment(Repository.self) private var repo
    @Environment(AppModel.self) private var model
    @Environment(ProfileStore.self) private var profile
    @EnvironmentObject private var importFlow: NoopLiftFlowModel
    @State private var selectedDay = Calendar.current.startOfDay(for: Date())
    @State private var choosingTally = false

    private var cycleToday: Date { NoopCycleDay.date(NoopCycleDay.today(repo)) ?? Calendar.current.startOfDay(for: Date()) }

    @StateObject private var pageLayout = NoopPageLayout(page: "fitness", catalog: NoopFitnessSettings.Section.allCases.map {
        NoopPageSection(id: $0.rawValue, title: $0.title, detail: Self.sectionDetail($0),
                        onByDefault: $0.onByDefault, liveWhileEditing: !$0.cards.isEmpty)
    })
    @State private var pageEditing = NoopPageEditing()

    @State private var hiddenAtStart: Set<NoopFitnessSettings.Card> = []
    @State private var savesAtStart = 0
    private var editing: Bool { pageEditing.active }
    @State private var planning = false
    @State private var allRoutines = false
    @State private var importing = false
    @State private var editingRotation = false
    @State private var showingBalance = false
    @AppStorage(NoopFitnessRotationStore.key) private var rotationRaw = ""
    @EnvironmentObject private var liftLive: LiftSessionController
    @State private var rotationRefusal: NoopRunningSession?

    @State private var reviewRows: [WorkoutRow] = []
    @State private var reviewing: WorkoutRow?
    @State private var askingSoreness = false
    @State private var sorenessHidden = false

    var body: some View {
        NoopScreen(topInset: 58) {
            VStack(alignment: .leading, spacing: 0) {
                NoopScreenHeader("Fitness", eyebrow: Self.dayTitle(selectedDay), tabRoot: true,
                                 eyebrowAction: ("Opens the calendar", openCalendar)) {
                    HStack(spacing: 8) {

                        NoopHeaderButton(label: "Body measurements and photos") { navigation.push(.fitnessBody) } glyph: {
                            Image(systemName: "ruler").font(.system(size: NoopHeaderButton<Image>.icon, weight: .medium))
                        }
                        NoopHeaderButton(label: "Calendar", action: openCalendar) {
                            Image(systemName: "calendar").font(.system(size: NoopHeaderButton<Image>.icon, weight: .medium))
                        }
                    }
                }
                if let s = fitness.snapshot {
                    content(s)
                        .sheet(isPresented: $planning) { NoopFitnessPlanSheet(routines: s.routines).environmentObject(layout).noopSheet() }
                } else {
                    Text(fitness.isLoading ? "Reading your training…" : "")
                        .font(NoopHTMLFont.sans(NoopType.footnote))
                        .foregroundStyle(NoopHTMLColor.copy)
                        .padding(.top, 40)
                }
            }
        }
        .noopEditBar($pageEditing, layout: pageLayout)
        #if DEBUG
        .modifier(NoopRoutePlannerDebugHost())
        #endif
        .onAppear {

            if selectedDay == Calendar.current.startOfDay(for: Date()) { selectedDay = cycleToday }

            if UserDefaults.standard.string(forKey: "noop.layout.fitness") == nil,
               layout.sections != NoopFitnessSettings.Section.allCases {
                pageLayout.save(layout.sections.map(\.rawValue))
            }
        }
        .onChange(of: pageLayout.order) { _, order in
            layout.sections = order.compactMap(NoopFitnessSettings.Section.init(rawValue:))
        }
        .onChange(of: pageEditing.active) { _, active in

            if active {
                hiddenAtStart = layout.hidden
                savesAtStart = pageEditing.saves
            } else if pageEditing.saves == savesAtStart {
                layout.hidden = hiddenAtStart
            }
        }
        .task { await loadReview() }
        .onReceive(NotificationCenter.default.publisher(for: NoopFitnessModel.changed)) { _ in Task { await loadReview() } }
        .sheet(item: Binding(get: { reviewing.map(NoopReviewTarget.init) }, set: { reviewing = $0?.row })) { target in
            NoopActivityConfirmSheet(row: target.row, onDone: { Task { await loadReview() } })
                .environment(repo)
                .environment(model)
                .noopSheet()
        }
        .sheet(isPresented: $showingBalance) {
            if let s = fitness.snapshot {
                let (reading, lifetime) = balance(s)
                NoopStrengthBalanceSheet(reading: reading, lifetimeKg: lifetime).noopSheet([.large])
            }
        }
        .sheet(isPresented: $editingRotation) {
            NoopFitnessRotationSheet(routines: fitness.snapshot?.routines ?? []).noopSheet([.large])
        }
        .sheet(isPresented: $importing) {
            NoopLiftImportSheet(navigation: navigation, flow: importFlow).environment(repo).noopSheet()
        }
        .sheet(isPresented: $allRoutines) {
            NoopFitnessRoutineGrid(navigation: navigation, routines: fitness.snapshot?.routines ?? []).noopSheet()
        }

        .onChange(of: layout.routineToast) { _, text in
            guard let text else { return }
            NoopToastCenter.shared.show(text.noopLocalized, symbol: "checkmark")
            layout.routineToast = nil
        }
    }

    private func loadReview() async {
        let rows = await NoopToReview.rows(repo)
        noopWithAnimation(NoopMotion.reveal) { reviewRows = rows }
    }

    @ViewBuilder
    private func content(_ s: NoopFitnessSnapshot) -> some View {
        if !reviewRows.isEmpty, !editing {
            NoopToReviewCard(rows: reviewRows, onOpen: { reviewing = $0 }, onChanged: { Task { await loadReview() } })
                .padding(.top, 14)
        }
        if !editing, !sorenessHidden, NoopSoreness.isDue(lastSession: s.history.sessions.first?.start) {
            NoopSorenessCard(onAnswer: { askingSoreness = true }, onLater: {
                if let last = s.history.sessions.first?.start { NoopSoreness.later(for: last) }
                noopWithAnimation(NoopMotion.reveal) { sorenessHidden = true }
            })
            .padding(.bottom, 8)
            .sheet(isPresented: $askingSoreness) {
                NoopSorenessSheet(readings: s.freshness) {
                    askingSoreness = false
                    noopWithAnimation(NoopMotion.reveal) { sorenessHidden = true }
                }
                .noopSheet()
            }
        }
        NoopFitnessDayStrip(sessions: s.history.sessions, plans: layout.plans, selected: Binding(
            get: { selectedDay },
            set: { day in

                if weekOffset(of: day) == weekOffset {
                    selectedDay = day
                } else {
                    noopWithAnimation(NoopMotion.swap) { selectedDay = day }
                }
            }), today: cycleToday)
            .padding(.horizontal, -NoopSpace.l)
            .padding(.bottom, weekOffset == 0 ? 14 : 10)
        if weekOffset == 0, !editing {
            let review = reviewReady(s)
            let weekly = review == nil ? weekReviewReady(s) : nil
            NoopFitnessGoalsCard(navigation: navigation)
                .padding(.bottom, review == nil && weekly == nil ? 22 : 10)
            if let weekly {
                weekReviewCard(weekly, s)
            }
            if let last = review {
                NoopOriginCard(navigation: navigation) { open in
                    Button {
                        navigation.fitnessReportStart = last
                        open(.fitnessReport)
                    } label: {
                        HStack(spacing: 13) {
                            Image(systemName: "sparkles").font(.system(size: 16, weight: .semibold)).foregroundStyle(NoopHTMLColor.voltInk)
                                .frame(width: 40, height: 40).background(NoopHTMLColor.volt, in: Circle())
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Your \(last.formatted(.dateTime.month(.wide))) review")
                                    .font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink)
                                Text("Workouts, records and where the sets went")
                                    .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(NoopHTMLColor.chevronDim)
                        }
                        .padding(.horizontal, 14).padding(.vertical, 12)
                        .background(LinearGradient(colors: [NoopHTMLColor.volt.opacity(0.12), NoopHTMLColor.card],
                                                   startPoint: .leading, endPoint: .trailing),
                                    in: RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous).strokeBorder(NoopHTMLColor.volt.opacity(0.2), lineWidth: 0.6))
                    }
                    .buttonStyle(NoopHTMLPressStyle())
                }
                .padding(.bottom, NoopSpace.sectionGap)
            }
            NoopYearInSportCard(history: s.history)
        }
        NoopEditableSections(layout: pageLayout, editing: $pageEditing, spacing: 0) { id in
            if let section = NoopFitnessSettings.Section(rawValue: id) {
                if editing && !section.cards.isEmpty {
                    cardEditor(section, s).padding(.bottom, 14)
                } else {

                    VStack(alignment: .leading, spacing: 0) { self.section(section, s) }
                }
            }
        }
        if editing {
            Button { navigation.push(.fitnessEdit) } label: {
                Text("Fitness settings").font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold))
                    .foregroundStyle(NoopHTMLColor.inkSoft).frame(maxWidth: .infinity).frame(minHeight: 46)
            }
            .buttonStyle(NoopHTMLPressStyle())
        }
    }

    private func weekReviewReady(_ s: NoopFitnessSnapshot) -> Date? {
        var cal = Calendar.current
        cal.firstWeekday = 2
        let weekday = (cal.component(.weekday, from: s.history.now) + 5) % 7
        guard weekday <= 2,
              let thisWeek = cal.dateInterval(of: .weekOfYear, for: s.history.now)?.start,
              let last = cal.date(byAdding: .weekOfYear, value: -1, to: thisWeek),
              s.history.sessions.contains(where: { $0.start >= last && $0.start < thisWeek }) else { return nil }
        return last
    }

    private func weekReviewCard(_ monday: Date, _ s: NoopFitnessSnapshot) -> some View {
        let end = Calendar.current.date(byAdding: .day, value: 7, to: monday) ?? monday
        let sessions = s.history.sessions.filter { $0.start >= monday && $0.start < end }
        let lift = sessions.filter { $0.kind == .strength }.reduce(0) { $0 + $1.durationS }
        let cardio = sessions.filter { $0.kind == .cardio }.reduce(0) { $0 + $1.durationS }
        let total = max(1, lift + cardio)
        return NoopOriginCard(navigation: navigation) { open in
            Button {
                navigation.fitnessReportStart = monday
                navigation.fitnessReportWeek = true
                open(.fitnessReport)
            } label: {
                HStack(spacing: 13) {
                    ZStack {
                        Circle().trim(from: 0, to: lift / total)
                            .stroke(NoopHTMLColor.volt, style: StrokeStyle(lineWidth: 4, lineCap: .butt))
                        Circle().trim(from: lift / total, to: 1)
                            .stroke(NoopHTMLColor.blueLight, style: StrokeStyle(lineWidth: 4, lineCap: .butt))
                    }
                    .rotationEffect(.degrees(-90))
                    .frame(width: 34, height: 34)
                    .padding(3)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Last week in review").font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink)
                        Text("\(sessions.count) workouts · \(NoopFitnessHome.duration(lift + cardio)) · records and where it went")
                            .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy).lineLimit(1)
                    }
                    Spacer()
                    Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(NoopHTMLColor.chevronDim)
                }
                .padding(.horizontal, 14).padding(.vertical, 12)
                .background(LinearGradient(colors: [NoopHTMLColor.blueLight.opacity(0.10), NoopHTMLColor.card, NoopHTMLColor.volt.opacity(0.08)],
                                           startPoint: .leading, endPoint: .trailing),
                            in: RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous).strokeBorder(NoopHTMLColor.border, lineWidth: 0.6))
            }
            .buttonStyle(NoopHTMLPressStyle())
        }
        .padding(.bottom, NoopSpace.sectionGap)
    }

    private func reviewReady(_ s: NoopFitnessSnapshot) -> Date? {
        let cal = Calendar.current
        guard cal.component(.day, from: s.history.now) <= 7,
              let thisMonth = cal.dateInterval(of: .month, for: s.history.now)?.start,
              let last = cal.date(byAdding: .month, value: -1, to: thisMonth),
              s.history.sessions.contains(where: { cal.isDate($0.start, equalTo: last, toGranularity: .month) })
        else { return nil }
        return last
    }

    static func sectionDetail(_ section: NoopFitnessSettings.Section) -> String {
        switch section {
        case .week: "Weights and cardio, day by day, against last week"
        case .activity: "The sessions and plans of the chosen day"
        case .routines: "Your routines, to start in one tap"
        case .sports: "Your sports, to start in one tap, and every other one"
        case .bests: "Your fastest 1 km, 5 km, 10 km and more, from every run and ride with a route"
        case .segments: "Stretches you run or ride again and again, timed every time you pass"
        case .heatmap: "Every route on one map, the streets you repeat glowing brightest"
        case .gear: "Your shoes and bikes, the distance each has carried, and when to replace them"
        case .load: "Cardio and muscular load against your normal"
        case .cardio: "Active time, energy, VO₂ max, recovery, focus and zones"
        case .strength: "Sets, volume and how fresh each muscle is"
        case .totals: "Sessions, time and distance over a period you choose, and where the time went"
        case .effortWeek: "Each day's Strain for the past week"
        case .tally: "Every push-up, pull-up and squat you log, adding up for life"
        }
    }

    @ViewBuilder
    private func cardEditor(_ section: NoopFitnessSettings.Section, _ s: NoopFitnessSnapshot) -> some View {
        let small = section.cards.filter { $0 != .freshness && $0 != .balance }
        VStack(alignment: .leading, spacing: 10) {
            Text(section.title.noopLocalized.noopCaps).font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold)).noopCapsTracking(1.2)
                .foregroundStyle(NoopHTMLColor.inkSoft).padding(.leading, 26)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                ForEach(small, id: \.self) { card in
                    editableCard(card) {
                        if section == .cardio { cardioCard(card, s) } else { strengthCard(card, s) }
                    }
                }
            }
            if section.cards.contains(.balance) {
                editableCard(.balance) { balanceCard(s) }
            }
            if section.cards.contains(.freshness) {
                editableCard(.freshness) { NoopFitnessFreshnessCard(readings: s.freshness) }
            }
        }
    }

    private func editableCard<C: View>(_ card: NoopFitnessSettings.Card, @ViewBuilder _ content: () -> C) -> some View {
        let shown = layout.isShown(card)
        return content()
            .allowsHitTesting(false)
            .opacity(shown ? 1 : 0.32)
            .overlay(alignment: .topLeading) {
                Button {
                    noopWithAnimation(NoopMotion.swap) {
                        if shown { layout.hidden.insert(card) } else { layout.hidden.remove(card) }
                    }
                } label: {
                    Image(systemName: shown ? "minus.circle.fill" : "plus.circle.fill")
                        .font(.system(size: 22)).symbolRenderingMode(.palette)
                        .foregroundStyle(.white, shown ? NoopHTMLColor.red : NoopHTMLColor.green)
                        .background(Circle().fill(NoopHTMLColor.canvas).padding(2))
                }
                .offset(x: -7, y: -7)
                .accessibilityLabel(shown ? "Hide \(card.title)" : "Show \(card.title)")
            }
    }

    @ViewBuilder
    private func rotationCard(_ routines: [NoopFitnessSnapshot.Routine]) -> some View {
        let order = NoopFitnessRotationStore.decode(rotationRaw)
        let lastDone = Dictionary(routines.compactMap { r in r.lastDone.map { (r.id, $0) } }, uniquingKeysWith: max)

        let today = Calendar.current
        let planned = layout.plans.first { p in
            today.isDateInToday(p.date) && routines.contains { $0.id == p.routineID }
                && (lastDone[p.routineID].map { !today.isDateInToday(Date(timeIntervalSince1970: Double($0))) } ?? true)
        }?.routineID
        if let id = planned ?? RoutineRotation.next(order: order, existing: Set(routines.map(\.id)), lastDone: lastDone),
           order.count >= 2,
           let next = routines.first(where: { $0.id == id }) {
            VStack(alignment: .leading, spacing: 8) {
                NoopFitnessRotationCard(routines: routines, order: order, next: next, planned: planned == next.id,
                                        open: { navigation.fitnessRoutineID = next.id; navigation.push(.fitnessRoutine) },
                                        start: { startRotation(next.id) },
                                        edit: { editingRotation = true })
                if let rotationRefusal {
                    Text("\(rotationRefusal.name) is still running. Finish it before starting another session.")
                        .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.warm)
                        .transition(.opacity)
                }
            }
            .padding(.bottom, 12)
        }
    }

    private func startRotation(_ id: String) {
        Task {
            if let blocked = await NoopFitnessRoutineStarter.start(routineID: id, repo: repo, live: liftLive, app: model,
                                                                   navigation: navigation) {
                noopWithAnimation(NoopMotion.swap) { rotationRefusal = blocked }
            } else { rotationRefusal = nil }
        }
    }

    private func newRoutine() {
        navigation.fitnessRoutineID = nil
        navigation.push(.fitnessRoutineEdit)
    }

    private func open(_ metric: NoopFitnessMetric) {

        if metric == .vo2 {
            navigation.metricSheet = NoopMetricSheetRequest(metricID: "apple-health:vo2max", group: "marker")
            return
        }
        navigation.fitnessMetric = metric
        navigation.fitnessExercise = metric == .volume ? fitness.snapshot?.topExercise?.name : nil
        navigation.push(.fitnessDetail)
    }

    @ViewBuilder
    private func section(_ section: NoopFitnessSettings.Section, _ s: NoopFitnessSnapshot) -> some View {
        switch section {
        case .week:
            if weekOffset == 0 {
                sectionTitle("This week")
                NoopFitnessWeekMixCard(week: s.week, history: s.history.sessions, now: s.history.now)
            }
        case .activity:
            sectionTitle(selectedDay == cycleToday ? "Today" : Self.dayTitle(selectedDay)) {
                NoopFitnessIconButton(glyph: .plus, compact: true) { navigation.plus() }
                    .accessibilityLabel("Start or log")
            }
            if selectedDay == cycleToday { NoopActivityOffer().padding(.bottom, NoopSpace.cardGap) }
            activity(s)
                .padding(.bottom, NoopSpace.sectionGap)
        case .effortWeek:
            sectionTitle("Strain, last seven days")
            NoopFitnessEffortWeek().padding(.bottom, NoopSpace.sectionGap)
        case .totals:
            sectionTitle("Totals")
            NoopFitnessTotalsCard(sessions: s.history.sessions, workouts: s.history.workouts, now: s.history.now)
                .padding(.bottom, NoopSpace.sectionGap)
        case .sports:
            sectionTitle("Cardio and sports")
            NoopFitnessSportsSection(navigation: navigation, workouts: s.history.workouts)
        case .bests:
            sectionTitle("Best efforts")
            NoopFitnessBestEffortsSection(navigation: navigation)
        case .segments:
            sectionTitle("Segments")
            NoopFitnessSegmentsSection(navigation: navigation)
        case .heatmap:
            sectionTitle("Your map")
            NoopFitnessHeatmapCard(navigation: navigation)
        case .gear:
            sectionTitle("Gear")
            NoopFitnessGearSection()
        case .tally:
            sectionTitle("Tally") {
                NoopActionButton(title: "Choose", variant: .plain, size: .small, fullWidth: false) { choosingTally = true }
            }
            NoopTallySection(navigation: navigation, choosing: $choosingTally)
        case .routines:
            sectionTitle("Routines") {
                if !s.routines.isEmpty {
                    NoopActionButton(title: "See all", variant: .plain, size: .small, fullWidth: false) { allRoutines = true }
                }
                Menu {
                    Button { newRoutine() } label: { Label("New routine", systemImage: "plus") }
                    Button { navigation.push(.fitnessProgram) } label: { Label("Build a program for me", systemImage: "sparkles") }
                    Button { planning = true } label: { Label("Plan a routine", systemImage: "calendar.badge.plus") }
                    Button { allRoutines = true } label: { Label("All routines", systemImage: "list.bullet") }
                    Button { editingRotation = true } label: { Label("Rotate routines", systemImage: "arrow.triangle.2.circlepath") }
                    Button { importing = true } label: { Label("Import from another app", systemImage: "square.and.arrow.down") }
                } label: {
                    NoopFitnessIconGlyph(glyph: .plus, compact: true)
                }
                .accessibilityLabel("Routines")
            }
            if s.routines.isEmpty {
                Button { newRoutine() } label: {
                    Text("Build a routine to start it in one tap and plan it on the calendar.")
                        .font(NoopHTMLFont.sans(NoopType.footnote)).foregroundStyle(NoopHTMLColor.copy)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(16)
                        .overlay(RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous)
                            .strokeBorder(NoopHTMLColor.borderStrong, style: StrokeStyle(lineWidth: 1, dash: [5, 4])))
                }
                .buttonStyle(NoopHTMLPressStyle())
                .padding(.bottom, 10)
                Button { navigation.push(.fitnessProgram) } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "sparkles").font(.system(size: 13, weight: .semibold)).foregroundStyle(NoopHTMLColor.volt)
                        Text("Or let Aura build a program for you").font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold))
                            .foregroundStyle(NoopHTMLColor.ink)
                        Spacer()
                        Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(NoopHTMLColor.chevronDim)
                    }
                    .padding(.horizontal, NoopSpace.cardPadding).frame(minHeight: 48)
                    .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.button, style: .continuous))
                }
                .buttonStyle(NoopHTMLPressStyle())
                .padding(.bottom, NoopSpace.sectionGap)
            } else {
                rotationCard(s.routines)
                ScrollView(.horizontal) {
                    HStack(spacing: 10) {
                        ForEach(s.routines) { r in
                            NoopOriginCard(navigation: navigation) { open in
                                NoopFitnessRoutineCard(routine: r) {
                                    navigation.fitnessRoutineID = r.id
                                    open(.fitnessRoutine)
                                }
                                .contextMenu {
                                    Button { navigation.fitnessRoutineID = r.id; open(.fitnessRoutine) } label: {
                                        Label("Open", systemImage: "list.bullet.rectangle")
                                    }
                                    Button { navigation.fitnessRoutineID = r.id; navigation.push(.fitnessRoutineEdit) } label: {
                                        Label("Edit", systemImage: "pencil")
                                    }
                                    Button { planning = true } label: { Label("Plan on the calendar", systemImage: "calendar") }
                                }
                            }
                        }
                        Button { allRoutines = true } label: {
                            VStack(spacing: 8) {
                                NoopFixedChevron(direction: .right, color: NoopHTMLColor.inkSoft)
                                    .frame(width: 38, height: 38).background(Color.white.opacity(0.06), in: Circle())
                                Text("All routines").font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold)).foregroundStyle(NoopHTMLColor.inkSoft)
                            }
                            .frame(width: 112).frame(maxHeight: .infinity)
                            .fitnessCard()
                        }
                        .buttonStyle(NoopHTMLPressStyle())
                    }
                    .padding(.horizontal, 20)
                }
                .scrollIndicators(.hidden)
                .padding(.horizontal, -20)
                .padding(.bottom, 26)
            }
        case .load:
            sectionTitle("Training load")
            HStack(spacing: 10) {
                let day = min(selectedDay, Date())
                tap(.cardioLoad) { NoopFitnessLoadCard(title: "Cardio", reading: s.history.load(.cardio, asOf: day), decimals: 1) }
                tap(.muscularLoad) { NoopFitnessLoadCard(title: "Muscular", reading: s.history.load(.muscular, asOf: day), decimals: 0) }
            }
            .padding(.bottom, 26)
        case .cardio:
            let cards = section.cards.filter(layout.isShown)
            if !cards.isEmpty {
                sectionTitle("Cardio")
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                    ForEach(cards, id: \.self) { card in cardioCard(card, s) }
                }
                .padding(.bottom, 26)
            }
        case .strength:
            let cards = section.cards.filter(layout.isShown)
            if !cards.isEmpty {
                sectionTitle("Strength")
                let small = cards.filter { $0 != .freshness && $0 != .balance }
                if !small.isEmpty {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                        ForEach(small, id: \.self) { card in strengthCard(card, s) }
                    }
                    .padding(.bottom, 10)
                }
                if cards.contains(.balance) {
                    Button { showingBalance = true } label: { balanceCard(s) }
                        .buttonStyle(NoopHTMLPressStyle())
                        .padding(.bottom, 10)
                }
                if cards.contains(.freshness) {
                    NoopOriginCard(navigation: navigation) { open in
                        Button { open(.fitnessMuscles) } label: { NoopFitnessFreshnessCard(readings: s.freshness) }
                            .buttonStyle(NoopHTMLPressStyle())
                    }
                }
                Spacer().frame(height: 26)
            }
        }
    }

    private func tap<C: View>(_ metric: NoopFitnessMetric, @ViewBuilder _ card: () -> C) -> some View {
        Button { open(metric) } label: { card() }
            .buttonStyle(NoopHTMLPressStyle())
    }

    @ViewBuilder
    private func cardioCard(_ card: NoopFitnessSettings.Card, _ s: NoopFitnessSnapshot) -> some View {
        switch card {
        case .activeTime:
            tap(.activeTime) {
                if s.activeSeconds.total > 0 || s.activeSeconds.previousTotal > 0 {
                    NoopFitnessTotalCard(title: "Active time", value: Self.duration(s.activeSeconds.total),
                                         caption: String(localized: "last \(s.periodDays) days"), series: s.activeSeconds, tint: NoopHTMLColor.blue)
                } else {
                    NoopFitnessEmptyCard(title: String(localized: "Active time"), line: String(localized: "No workouts in the last \(s.periodDays) days"))
                }
            }
        case .activeEnergy:
            tap(.activeEnergy) {
                if s.activeKcal.total > 0 || s.activeKcal.previousTotal > 0 {
                    NoopFitnessTotalCard(title: "Active energy", value: "\(Int(s.activeKcal.total.rounded()).formatted()) kcal",
                                         caption: String(localized: "last \(s.periodDays) days"), series: s.activeKcal, tint: NoopHTMLColor.blue)
                } else {
                    NoopFitnessEmptyCard(title: "Active energy", line: "Comes from your workouts' energy")
                }
            }
        case .vo2: tap(.vo2) { NoopFitnessVO2Card(readings: s.vo2Max) }
        case .recovery: tap(.recovery) { NoopFitnessRecoveryCard(reading: s.heartRateRecovery) }
        case .focus: tap(.focus) { NoopFitnessFocusCard(breakdown: s.cardioFocus) }
        case .zones: tap(.zones) { NoopFitnessZonesCard(minutes: s.zoneMinutes, names: s.zoneNames) }
        default: EmptyView()
        }
    }

    private func balance(_ s: NoopFitnessSnapshot) -> (StrengthBalance.Reading, Double) {
        let all = s.history.scoredSets.map(\.set)
        let recent = all.filter { s.history.inPeriod($0.date, days: 90) }
        let lifetime = all.reduce(0) { $0 + StrengthTotals.volumeKg($1, bodyMassKg: s.history.bodyMassKg) }
        return (StrengthBalance.reading(recent, bodyMassKg: s.history.bodyMassKg), lifetime)
    }

    private func balanceCard(_ s: NoopFitnessSnapshot) -> some View {
        let (reading, lifetime) = balance(s)
        return NoopStrengthBalanceCard(reading: reading, lifetimeKg: lifetime)
    }

    @ViewBuilder
    private func strengthCard(_ card: NoopFitnessSettings.Card, _ s: NoopFitnessSnapshot) -> some View {
        switch card {
        case .sets:
            tap(.sets) {
                if s.totalSets.total > 0 {
                    NoopFitnessTotalCard(title: "All muscles", value: "\(Int(s.totalSets.total))",
                                         caption: Int(s.totalSets.total) == 1 ? String(localized: "working set") : String(localized: "working sets"), series: s.totalSets, tint: NoopHTMLColor.blush)
                } else {
                    NoopFitnessEmptyCard(title: "All muscles", line: "Log a lift to see your sets")
                }
            }
        case .volume:
            tap(.volume) {
                if let top = s.topExercise {
                    NoopFitnessTotalCard(title: top.name, value: NoopFitnessFormat.kg(top.volume.total),
                                         caption: "total volume", series: top.volume, tint: NoopHTMLColor.blush)
                } else {
                    NoopFitnessEmptyCard(title: "Volume", line: "Log a lift to see it here")
                }
            }
        default: EmptyView()
        }
    }

    @ViewBuilder
    private func activity(_ s: NoopFitnessSnapshot) -> some View {
        let day = week(s).first { Calendar.current.isDate($0.date, inSameDayAs: selectedDay) }
        let sessions = day?.sessions ?? []
        let planned = layout.plans.filter { p in
            Calendar.current.isDate(p.date, inSameDayAs: selectedDay) && !sessions.contains { $0.routineID == p.routineID }
        }
        if sessions.isEmpty, !planned.isEmpty {
            VStack(spacing: 8) {
                ForEach(planned) { plan in
                    NoopOriginCard(navigation: navigation) { open in
                        Button {
                            navigation.fitnessRoutineID = plan.routineID
                            open(.fitnessRoutine)
                        } label: {
                            HStack(spacing: 13) {
                                NoopSportIcon(sport: NoopSportIcon.strength, size: 17, color: NoopHTMLColor.volt)
                                    .frame(width: 42, height: 42)
                                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .strokeBorder(NoopHTMLColor.volt.opacity(0.6), style: StrokeStyle(lineWidth: 1, dash: [3, 3])))
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("PLANNED").font(NoopHTMLFont.sans(NoopType.eyebrow, weight: .semibold)).noopCapsTracking(1.1).foregroundStyle(NoopHTMLColor.volt)
                                    Text(plan.routineName.noopLocalized).font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink)
                                }
                                Spacer()
                                NoopFixedChevron(direction: .right, color: NoopHTMLColor.chevronDim)
                            }
                            .fitnessCard()
                        }
                        .buttonStyle(NoopHTMLPressStyle())
                    }
                }
            }
        } else if sessions.isEmpty {
            HStack(spacing: 13) {
                NoopCanonicalGlyph(name: .moon, size: 18, color: NoopHTMLColor.copy)
                    .frame(width: 38, height: 38)
                    .background(Color.white.opacity(0.05), in: Circle())
                Text(selectedDay == cycleToday ? "Rest day so far" : "Rest day")
                    .font(NoopHTMLFont.sans(NoopType.subhead, weight: .medium))
                    .foregroundStyle(NoopHTMLColor.inkSoft)
                Spacer()
            }
            .padding(16)
            .overlay(RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous)
                .strokeBorder(NoopHTMLColor.borderStrong, style: StrokeStyle(lineWidth: 1, dash: [5, 4])))
        } else {
            VStack(spacing: 8) {
                ForEach(sessions) { session in
                    NoopFitnessSessionButton(session: session, navigation: navigation, returnRoute: .fitness)
                }
            }
        }
    }

    private func sectionTitle(_ text: String) -> some View {
        NoopSectionHeader(text).padding(.bottom, NoopSpace.xxs)
    }

    private func sectionTitle<T: View>(_ text: String, @ViewBuilder trailing: () -> T) -> some View {
        NoopSectionHeader(title: text, trailing: trailing).padding(.bottom, NoopSpace.xxs)
    }

    private func week(_ s: NoopFitnessSnapshot) -> [NoopFitnessSnapshot.WeekDay] { week(s, offset: weekOffset) }

    private func week(_ s: NoopFitnessSnapshot, offset weekOffset: Int) -> [NoopFitnessSnapshot.WeekDay] {
        guard weekOffset != 0 else { return s.week }
        var cal = Calendar.current
        cal.firstWeekday = 2
        let base = cal.dateInterval(of: .weekOfYear, for: cycleToday)?.start ?? Date()
        let monday = cal.date(byAdding: .weekOfYear, value: weekOffset, to: base) ?? base
        return (0..<7).compactMap { i in
            guard let d = cal.date(byAdding: .day, value: i, to: monday) else { return nil }
            return .init(date: d, sessions: s.history.sessions.filter { $0.day == d }.sorted { $0.start < $1.start })
        }
    }

    private func openCalendar() {
        navigation.fitnessCalendarDay = selectedDay
        navigation.push(.fitnessCalendar)
    }

    private var weekOffset: Int { weekOffset(of: selectedDay) }

    private func weekOffset(of day: Date) -> Int {
        var cal = Calendar.current
        cal.firstWeekday = 2
        guard let this = cal.dateInterval(of: .weekOfYear, for: cycleToday)?.start,
              let that = cal.dateInterval(of: .weekOfYear, for: day)?.start else { return 0 }
        return Int((Double(cal.dateComponents([.day], from: this, to: that).day ?? 0) / 7).rounded())
    }

    static func dayTitle(_ d: Date) -> String {
        let f = DateFormatter()
        f.setLocalizedDateFormatFromTemplate("EEEEdMMMM")
        return f.string(from: d)
    }

    static let cardHeight: CGFloat = 132

    static func duration(_ seconds: Double) -> String {

        if seconds < 60 { return seconds >= 1 ? "\(Int(seconds))s" : "0m" }
        let m = Int(seconds / 60)
        return NoopDurationText.short(minutes: m)
    }
}

struct NoopFitnessCardBackground: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(15)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous)
                .strokeBorder(NoopHTMLColor.border, lineWidth: 0.5))
    }
}

extension View {
    func fitnessCard() -> some View { modifier(NoopFitnessCardBackground()) }
}

struct NoopFitnessIconGlyph: View {
    let glyph: NoopCanonicalGlyphName
    var compact = false

    var body: some View {

        let size: NoopControlSize = .small
        NoopIconDiscShape(size: size) {
            NoopCanonicalGlyph(name: glyph, size: size.icon, color: NoopHTMLColor.inkSoft)
        }
    }
}

struct NoopFitnessIconButton: View {
    let glyph: NoopCanonicalGlyphName

    var compact = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            NoopFitnessIconGlyph(glyph: glyph, compact: compact)
        }
        .buttonStyle(NoopHTMLPressStyle())
    }
}

struct NoopFitnessSessionButton: View {
    let session: NoopFitnessSession
    var navigation: NoopNavigation
    let returnRoute: NoopRoute
    var showsDate = false
    @Environment(Repository.self) private var repo
    @Environment(AppModel.self) private var model
    @State private var editing: WorkoutRow?
    @State private var confirming: WorkoutRow?
    @State private var showingLift = false
    @EnvironmentObject private var liftFlow: NoopLiftFlowModel
    @State private var confirmDelete = false

    @Namespace private var zoom

    var body: some View {
        Button {
            if let lift = session.liftSessionID {
                navigation.selectedLiftSessionID = lift
                navigation.liftDetailReturnRoute = returnRoute
                showingLift = true
            } else if session.row != nil {

                confirming = session.row
            }
        } label: {
            NoopFitnessSessionRow(session: session, showsDate: showsDate)
        }
        .buttonStyle(NoopHTMLPressStyle())
        .zoomSource(id: "session", namespace: zoom)
        .disabled(session.liftSessionID == nil && session.row == nil)
        .contextMenu {
            if session.editable {
                Button("Edit details") { confirming = session.row }
                Button("Delete", role: .destructive) { confirmDelete = true }
            } else if let row = session.row {

                Button("Remove from Aura", role: .destructive) {
                    repo.removeImported(row)
                    Task {
                        NoopFitnessModel.markChanged()
                        await repo.refresh()
                    }
                }
            }
        }
        .confirmationDialog(session.detected ? "Delete this detected activity?" : "Delete this session?",
                            isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                guard let row = session.row else { return }
                Task {
                    await repo.deleteWorkout(row)
                    NoopFitnessModel.markChanged()
                    await repo.refresh()
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(session.detected ? "It will not be detected again." : "This removes it from your record.")
        }
        .sheet(item: Binding(get: { editing.map(NoopEditTarget.init) }, set: { editing = $0?.row })) { target in
            NoopManualWorkoutSheet(editing: target.row, reviewingSuggestion: session.detected) { row, replacing in
                Task {
                    await repo.saveManualWorkout(row, replacing: replacing)
                    NoopFitnessModel.markChanged()
                    await repo.refresh()

                    await model.intelligence.analyzeRecent()
                    NoopFitnessModel.markChanged()
                }
            }
            .environment(repo)
            .noopSheet()
        }
        .sheet(isPresented: $showingLift) {
            NoopLiftDetailScreen(navigation: navigation, flow: liftFlow, asSheet: true)
                .environment(repo)
                .noopSheet()
                .zoomDestination(id: "session", namespace: zoom)
        }
        .sheet(item: Binding(get: { confirming.map(NoopEditTarget.init) }, set: { confirming = $0?.row })) { target in
            NoopActivityConfirmSheet(row: target.row)
                .environment(repo)
                .environment(model)
                .noopSheet()
                .zoomDestination(id: "session", namespace: zoom)
        }
    }
}

private struct NoopReviewTarget: Identifiable {
    let row: WorkoutRow
    var id: Int { row.startTs }
}

private struct NoopEditTarget: Identifiable {
    let row: WorkoutRow
    var id: String { "\(row.source):\(row.startTs):\(row.sport)" }
}

struct NoopFitnessSessionRow: View {
    let session: NoopFitnessSession
    var showsDate = false

    var body: some View {
        let tint = Self.tint(session)
        HStack(spacing: 13) {
            NoopSportIcon(sport: Self.sport(session), size: 18, color: tint)
                .frame(width: 44, height: 44)
                .background(tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(when.noopLocalized).font(NoopHTMLFont.sans(NoopType.caption, weight: .medium)).foregroundStyle(NoopHTMLColor.copy)
                    if session.detected {
                        Text("detected")
                            .font(NoopHTMLFont.sans(NoopType.eyebrow, weight: .semibold)).foregroundStyle(NoopHTMLColor.volt)
                            .padding(.horizontal, 6).frame(minHeight: 17)
                            .background(NoopHTMLColor.volt.opacity(0.12), in: Capsule())
                    }
                }
                Text(session.title.noopLocalized)
                    .font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold))
                    .foregroundStyle(NoopHTMLColor.ink)
                    .lineLimit(1)
                HStack(spacing: 10) {
                    chip("clock", NoopFitnessHome.duration(session.durationS))
                    if let e = session.row?.strain, e > 0 { chip("bolt.fill", String(format: "%.1f", locale: AppLanguage.activeLocale, e), tint: NoopHTMLColor.volt) }
                    if let k = session.kcal, k > 0 { chip("flame.fill", "\(Int(k.rounded()))", tint: NoopHTMLColor.amber) }
                    if let hr = session.row?.avgHr, hr > 0 { chip("heart.fill", "\(hr)", tint: NoopHTMLColor.red) }
                }
            }
            Spacer(minLength: 4)
            if session.liftSessionID != nil || session.row != nil {
                NoopFixedChevron(direction: .right, color: NoopHTMLColor.chevronDim)
            }
        }
        .fitnessCard()
        .accessibilityElement(children: .combine)
    }

    private func chip(_ symbol: String, _ text: String, tint: Color = NoopHTMLColor.copy) -> some View {
        HStack(spacing: 3) {
            Image(systemName: symbol).font(.system(size: 9.5, weight: .semibold)).foregroundStyle(tint)
            Text(text.noopLocalized).font(NoopHTMLFont.sans(NoopType.caption, weight: .medium)).foregroundStyle(NoopHTMLColor.inkSoft).monospacedDigit()
        }
    }

    private var when: String {
        showsDate
            ? session.start.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute())
            : session.start.formatted(date: .omitted, time: .shortened)
    }

    static func sport(_ session: NoopFitnessSession) -> String {
        session.kind == .strength ? NoopSportIcon.strength : session.title
    }

    static func tint(_ session: NoopFitnessSession) -> Color {
        session.kind == .strength ? NoopHTMLColor.volt : NoopHTMLColor.blueLight
    }
}

struct NoopFitnessRoutineCard: View {
    let routine: NoopFitnessSnapshot.Routine
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 4) {
                NoopSportIcon(sport: NoopSportIcon.strength, size: 18, color: NoopHTMLColor.volt)
                    .padding(.bottom, 22)
                Text("Strength")
                    .font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold))
                    .foregroundStyle(NoopHTMLColor.volt)
                Text(routine.name.noopLocalized)
                    .font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold))
                    .foregroundStyle(NoopHTMLColor.ink)
                    .lineLimit(1)
                Text("\(String(localized: "\(routine.exercises) exercises")) · \(String(localized: "\(routine.sets) sets"))")
                    .font(NoopHTMLFont.sans(NoopType.caption))
                    .foregroundStyle(NoopHTMLColor.copy)
            }
            .frame(width: 168, alignment: .leading)
            .fitnessCard()
        }
        .buttonStyle(NoopHTMLPressStyle())
    }
}

struct NoopFitnessEmptyCard: View {
    let title: String
    let line: String

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title.noopLocalized).font(NoopHTMLFont.sans(NoopType.footnote, weight: .medium)).foregroundStyle(NoopHTMLColor.copy)
            Text("No data").font(NoopHTMLFont.outfit(NoopType.title3)).foregroundStyle(NoopHTMLColor.muted)
            Text(line.noopLocalized).font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.muted)
            Spacer(minLength: 0)
        }
        .frame(minHeight: NoopFitnessHome.cardHeight, alignment: .topLeading)
        .fitnessCard()
    }
}

extension AcuteChronicLoad.Status {
    var title: String {
        switch self {
        case .calibrating: "Calibrating"
        case .detraining: "Detraining"
        case .maintaining: "Maintaining"
        case .productive: "Productive"
        case .fatigued: "Fatigued"
        }
    }

    var color: Color {
        switch self {
        case .calibrating: NoopHTMLColor.copy
        case .detraining: NoopHTMLColor.night
        case .maintaining: NoopHTMLColor.blueLight
        case .productive: NoopHTMLColor.green
        case .fatigued: NoopHTMLColor.warm
        }
    }
}

struct NoopFitnessLoadCard: View {
    let title: String
    let reading: AcuteChronicLoad.Reading
    let decimals: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title.noopLocalized).font(NoopHTMLFont.sans(NoopType.footnote, weight: .medium)).foregroundStyle(NoopHTMLColor.copy)
            Text(reading.status.title.noopLocalized)
                .font(NoopHTMLFont.outfit(NoopType.title3))
                .foregroundStyle(reading.status.color)
            NoopFitnessGauge(reading: reading, decimals: decimals)
                .frame(height: 118)
                .padding(.top, 8)

            Text(reading.status == .calibrating ? "Needs a few weeks of sessions"
                 : String(localized: "Optimal \(fmt(reading.optimal.lowerBound))–\(fmt(reading.optimal.upperBound))"))
                .font(NoopHTMLFont.sans(NoopType.caption))
                .multilineTextAlignment(.center)
                .foregroundStyle(NoopHTMLColor.copy)
                .frame(maxWidth: .infinity)
        }
        .fitnessCard()
    }

    private func fmt(_ v: Double) -> String { String(format: "%.\(decimals)f", locale: AppLanguage.activeLocale, v) }
}

struct NoopFitnessGauge: View {
    let reading: AcuteChronicLoad.Reading
    let decimals: Int

    var body: some View {
        GeometryReader { geo in
            let size = min(geo.size.width, geo.size.height * 1.15)
            let r = size / 2 - 8
            let c = CGPoint(x: geo.size.width / 2, y: r + 8)
            let top = max(reading.gaugeMax, 0.0001)
            let f = { (v: Double) in min(1, max(0, v / top)) }
            ZStack {
                arc(c, r, 0, 1).stroke(Color.white.opacity(0.08), style: StrokeStyle(lineWidth: 9, lineCap: .round))
                if reading.status != .calibrating {
                    arc(c, r, f(reading.optimal.lowerBound), f(reading.optimal.upperBound))
                        .stroke(NoopHTMLColor.green.opacity(0.55), style: StrokeStyle(lineWidth: 9, lineCap: .round))
                }
                arc(c, r, 0, f(reading.acute))
                    .stroke(reading.status.color.opacity(0.9), style: StrokeStyle(lineWidth: 3, lineCap: .round))
                if reading.acute > 0 {
                    let a = angle(f(reading.acute))
                    Circle()
                        .fill(NoopHTMLColor.ink)
                        .frame(width: 11, height: 11)
                        .position(x: c.x + cos(a) * r, y: c.y + sin(a) * r)
                }
                Text(reading.acute > 0 ? String(format: "%.\(decimals)f", locale: AppLanguage.activeLocale, reading.acute) : "–")
                    .font(NoopHTMLFont.outfit(NoopType.title2))
                    .foregroundStyle(NoopHTMLColor.ink)
                    .position(c)
            }
        }
    }

    private func angle(_ f: Double) -> Double { (135 + 270 * f) * .pi / 180 }

    private func arc(_ c: CGPoint, _ r: CGFloat, _ a: Double, _ b: Double) -> Path {
        var p = Path()
        p.addArc(center: c, radius: r, startAngle: .radians(angle(a)), endAngle: .radians(angle(b)), clockwise: false)
        return p
    }
}

struct NoopFitnessTotalCard: View {
    let title: String
    let value: String
    let caption: String
    let series: PeriodTotals.Series
    let tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title.noopLocalized).font(NoopHTMLFont.sans(NoopType.footnote, weight: .medium)).foregroundStyle(NoopHTMLColor.copy).lineLimit(1)
            Text(value.noopLocalized).font(NoopHTMLFont.outfit(NoopType.title3)).foregroundStyle(NoopHTMLColor.ink)
                .lineLimit(1).minimumScaleFactor(0.7)
            Text(caption.noopLocalized).font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.muted)
            NoopFitnessCumulativeChart(series: series, tint: tint)
                .frame(height: 46)
                .padding(.top, 12)
        }
        .frame(minHeight: NoopFitnessHome.cardHeight, alignment: .topLeading)
        .fitnessCard()
    }
}

struct NoopFitnessCumulativeChart: View {
    let series: PeriodTotals.Series
    let tint: Color

    var body: some View { chartBody.noopChartZoom() }

    @ViewBuilder private var chartBody: some View {
        GeometryReader { geo in
            let top = max(series.total, series.previousTotal, 0.0001)
            ZStack {
                line(series.previous, top: top, in: geo.size)
                    .stroke(Color.white.opacity(0.22), style: StrokeStyle(lineWidth: 1.6, lineJoin: .round))
                line(series.current, top: top, in: geo.size)
                    .stroke(tint, style: StrokeStyle(lineWidth: 2.2, lineJoin: .round))
                if let last = series.current.last {
                    Circle().fill(tint).frame(width: 7, height: 7)
                        .position(x: geo.size.width, y: geo.size.height * (1 - last / top))
                }
            }
        }
    }

    private func line(_ values: [Double], top: Double, in size: CGSize) -> Path {
        var p = Path()
        guard values.count > 1 else { return p }
        for (i, v) in values.enumerated() {
            let pt = CGPoint(x: size.width * Double(i) / Double(values.count - 1), y: size.height * (1 - v / top))
            i == 0 ? p.move(to: pt) : p.addLine(to: pt)
        }
        return p
    }
}

struct NoopFitnessLineChart: View {
    let values: [Double]
    let tint: Color

    var body: some View { chartBody.noopChartZoom() }

    @ViewBuilder private var chartBody: some View {
        GeometryReader { geo in
            let lo = values.min() ?? 0, hi = values.max() ?? 1
            let span = max(hi - lo, 0.0001)
            let y = { (v: Double) in geo.size.height * (1 - (v - lo) / span) }
            ZStack {
                Path { p in
                    for (i, v) in values.enumerated() {
                        let pt = CGPoint(x: geo.size.width * Double(i) / Double(max(1, values.count - 1)), y: y(v))
                        i == 0 ? p.move(to: pt) : p.addLine(to: pt)
                    }
                }
                .stroke(tint, style: StrokeStyle(lineWidth: 2, lineJoin: .round))
                if let last = values.last {
                    Circle().fill(tint).frame(width: 7, height: 7).position(x: geo.size.width, y: y(last))
                }
            }
        }
        .clipped()
    }
}

struct NoopFitnessVO2Card: View {
    let readings: [(date: Date, value: Double)]

    var body: some View {
        if let last = readings.last {
            VStack(alignment: .leading, spacing: 2) {
                Text("VO₂ max").font(NoopHTMLFont.sans(NoopType.footnote, weight: .medium)).foregroundStyle(NoopHTMLColor.copy)
                Text(String(format: "%.1f", locale: AppLanguage.activeLocale, last.value)).font(NoopHTMLFont.outfit(NoopType.title3)).foregroundStyle(NoopHTMLColor.ink)
                Text("ml/kg/min · from Health").font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.muted)
                NoopFitnessLineChart(values: Self.weekly(readings), tint: NoopHTMLColor.green)
                    .frame(height: 46)
                    .padding(.top, 12)
            }
            .frame(minHeight: NoopFitnessHome.cardHeight, alignment: .topLeading)
            .fitnessCard()
        } else {
            NoopFitnessEmptyCard(title: "VO₂ max", line: "Comes from Apple Health")
        }
    }

    static func weekly(_ readings: [(date: Date, value: Double)]) -> [Double] {
        let cal = Calendar.current
        let from = cal.date(byAdding: .weekOfYear, value: -26, to: Date()) ?? .distantPast
        var weeks: [(Date, [Double])] = []
        for r in readings where r.date >= from {
            let w = cal.dateInterval(of: .weekOfYear, for: r.date)?.start ?? r.date
            if weeks.last?.0 == w { weeks[weeks.count - 1].1.append(r.value) } else { weeks.append((w, [r.value])) }
        }
        return weeks.map { $0.1.reduce(0, +) / Double($0.1.count) }
    }
}

struct NoopFitnessRecoveryCard: View {
    let reading: (date: Date, drop: Double)?

    var body: some View {
        if let reading {
            VStack(alignment: .leading, spacing: 2) {
                Text("Heart rate recovery").font(NoopHTMLFont.sans(NoopType.footnote, weight: .medium))
                    .foregroundStyle(NoopHTMLColor.copy).lineLimit(1).minimumScaleFactor(0.85)
                Text("\(Int(reading.drop.rounded())) bpm").font(NoopHTMLFont.outfit(NoopType.title3)).foregroundStyle(NoopHTMLColor.ink)
                Text("in the first minute").font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.muted)
                Text(band(reading.drop))
                    .font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold))
                    .foregroundStyle(reading.drop >= 20 ? NoopHTMLColor.green : NoopHTMLColor.warm)
                    .padding(.top, 14)
                Text(reading.date.formatted(date: .abbreviated, time: .omitted))
                    .font(NoopHTMLFont.sans(NoopType.eyebrow)).foregroundStyle(NoopHTMLColor.muted)
            }
            .frame(minHeight: NoopFitnessHome.cardHeight, alignment: .topLeading)
            .fitnessCard()
        } else {
            NoopFitnessEmptyCard(title: "Heart rate recovery", line: "Needs heart rate after a session")
        }
    }

    private func band(_ drop: Double) -> String {
        drop < 12 ? "Low" : drop < 20 ? "Fair" : drop < 30 ? "Good" : "Excellent"
    }
}

struct NoopFitnessFocusCard: View {
    let breakdown: CardioFocus.Breakdown

    var body: some View {
        if let dominant = breakdown.dominant {
            VStack(alignment: .leading, spacing: 2) {
                Text("Cardio focus").font(NoopHTMLFont.sans(NoopType.footnote, weight: .medium)).foregroundStyle(NoopHTMLColor.copy)
                Text("\(Int(((breakdown.shares[dominant] ?? 0) * 100).rounded()))%")
                    .font(NoopHTMLFont.outfit(NoopType.title3)).foregroundStyle(NoopHTMLColor.ink)
                Text(dominant.title.noopLocalized).font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold)).foregroundStyle(color(dominant))
                VStack(spacing: 6) {
                    ForEach(CardioFocus.Band.allCases, id: \.self) { b in
                        GeometryReader { g in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Color.white.opacity(0.06))
                                Capsule().fill(color(b))
                                    .frame(width: max(0, g.size.width * (breakdown.shares[b] ?? 0)))
                            }
                        }
                        .frame(height: 7)
                    }
                }
                .padding(.top, 12)
            }
            .frame(minHeight: NoopFitnessHome.cardHeight, alignment: .topLeading)
            .fitnessCard()
        } else {
            NoopFitnessEmptyCard(title: "Cardio focus", line: "Needs heart rate in a session")
        }
    }

    private func color(_ b: CardioFocus.Band) -> Color {
        switch b {
        case .lowAerobic: NoopHTMLColor.blueLight
        case .highAerobic: NoopHTMLColor.warm
        case .anaerobic: NoopHTMLColor.red
        }
    }
}

struct NoopFitnessZonesCard: View {
    let minutes: [Double]
    let names: [String]

    var body: some View {
        if let topIndex = minutes.indices.max(by: { minutes[$0] < minutes[$1] }), minutes[topIndex] > 0 {
            VStack(alignment: .leading, spacing: 2) {
                Text("Heart rate zones").font(NoopHTMLFont.sans(NoopType.footnote, weight: .medium)).foregroundStyle(NoopHTMLColor.copy)
                Text(names[safe: topIndex]).font(NoopHTMLFont.outfit(NoopType.title3)).foregroundStyle(NoopHTMLColor.ink)
                Text(NoopFitnessHome.duration(minutes[topIndex] * 60))
                    .font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold)).foregroundStyle(Self.colors[topIndex])
                HStack(alignment: .bottom, spacing: 5) {
                    let top = minutes.max() ?? 1
                    ForEach(minutes.indices, id: \.self) { i in
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .fill(Self.colors[i])
                            .frame(height: max(3, 46 * minutes[i] / top))
                    }
                }
                .frame(height: 46, alignment: .bottom)
                .padding(.top, 12)
            }
            .frame(minHeight: NoopFitnessHome.cardHeight, alignment: .topLeading)
            .fitnessCard()
        } else {
            NoopFitnessEmptyCard(title: "Heart rate zones", line: "Needs heart rate in a session")
        }
    }

    static let colors: [Color] = [Color(hex: 0x4A6B7C), NoopHTMLColor.blueLight, NoopHTMLColor.blue,
                                  NoopHTMLColor.warm, NoopHTMLColor.amber]
}

private extension Array where Element == String {
    subscript(safe i: Int) -> String { indices.contains(i) ? self[i] : "" }
}

struct NoopFitnessFreshnessCard: View {
    let readings: [MuscleFreshness.Reading]

    var body: some View {
        let sorted = readings.sorted { $0.percent < $1.percent }
        let shown = Array(sorted.prefix(6))
        let tracked = readings.filter { !$0.untracked }

        let calibrated = tracked.filter { $0.status != .calibrating }
        let learning = tracked.count - calibrated.count
        let ready = calibrated.filter { $0.status == .recovered }.count
        let tired = calibrated.filter { $0.status == .fatigued || $0.status == .depleted }.count
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Muscle freshness").font(NoopHTMLFont.sans(NoopType.footnote, weight: .medium)).foregroundStyle(NoopHTMLColor.copy)
                    Text(tracked.isEmpty ? "Log a lift to see it"
                         : calibrated.isEmpty ? "Still calibrating your muscles"
                         : tired == 0 ? String(localized: "Everything is ready") : String(localized: "\(tired) still recovering · \(ready) ready"))
                        .font(NoopHTMLFont.outfit(NoopType.title3)).foregroundStyle(NoopHTMLColor.ink)
                    if learning > 0 {
                        Text("\(learning) muscles still calibrating. Estimated from the sets and cardio you log, it settles after three training days.")
                            .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer()
                NoopFixedChevron(direction: .right, color: NoopHTMLColor.chevronDim)
            }
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 14) {
                ForEach(shown, id: \.group) { r in
                    let tint = Self.color(r.status)
                    HStack(spacing: 10) {
                        NoopFitnessMuscleThumb(group: r.group, tint: tint)
                            .frame(width: 30, height: 46)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(r.group.title.noopLocalized).font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink)
                                .lineLimit(1)
                            Text(r.untracked ? "No data" : "\(Int(r.percent.rounded()))%").font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold)).foregroundStyle(tint)
                            NoopFitnessDotMeter(percent: r.untracked ? 0 : r.percent, color: tint)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .fitnessCard()
    }

    static func color(_ s: MuscleFreshness.Status) -> Color {
        switch s {
        case .recovered: NoopHTMLColor.green
        case .fatigued: NoopHTMLColor.warm
        case .depleted: NoopHTMLColor.red
        case .calibrating: NoopHTMLColor.copy
        }
    }
}

struct NoopFitnessDotMeter: View {
    let percent: Double
    let color: Color

    var body: some View {
        let filled = percent <= 0 ? 0 : max(1, Int((percent / 10).rounded()))
        HStack(spacing: 4) {
            ForEach(0..<10, id: \.self) { i in
                Capsule()
                    .fill(i < filled ? color.opacity(i == filled - 1 ? 1 : 0.35) : Color.white.opacity(0.06))
                    .frame(width: 8, height: 11)
            }
        }
    }
}

struct NoopFitnessTotalsCard: View {
    let sessions: [NoopFitnessSession]
    let workouts: [NoopFitnessHistory.Workout]
    let now: Date

    @AppStorage(UnitPrefs.systemKey) private var unitSystemRaw = UnitSystem.metric.rawValue
    @AppStorage(UnitPrefs.distanceSystemKey) private var distanceSystemRaw = ""
    @State private var days = 30

    private var units: UnitSystem {
        UnitPrefs.resolveDistance(system: UnitSystem(rawValue: unitSystemRaw) ?? .metric, override: distanceSystemRaw)
    }

    var body: some View {
        let cal = Calendar.current
        let from = cal.date(byAdding: .day, value: -(days - 1), to: cal.startOfDay(for: now)) ?? now
        let shown = sessions.filter { $0.start >= from && $0.start <= now }
        let seconds = shown.reduce(0) { $0 + $1.durationS }
        let meters = workouts.filter { $0.start >= from && $0.start <= now }.compactMap(\.distanceM).reduce(0, +)
        let trained = Set(shown.map { cal.startOfDay(for: $0.start) }).count
        let byTitle = Dictionary(grouping: shown, by: \.title)
            .map { (title: $0.key, count: $0.value.count, seconds: $0.value.reduce(0) { $0 + $1.durationS }) }
            .sorted { $0.seconds > $1.seconds }
        let top = max(1, byTitle.first?.seconds ?? 1)
        return VStack(alignment: .leading, spacing: 14) {
            NoopTabs(options: [("7 days", 7), ("30 days", 30), ("90 days", 90), ("Year", 365)], selection: $days)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible())], spacing: 10) {
                tile("\(shown.count)", shown.count == 1 ? String(localized: "session") : String(localized: "sessions"))
                tile(NoopFitnessHome.duration(seconds), "active")
                tile(meters > 0 ? UnitFormatter.distanceFromMeters(meters, system: units) : "—", "covered")
                tile("\(max(0, days - trained))", String(localized: "of \(days) days without training"))
            }
            if !byTitle.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Where the time went").font(NoopHTMLFont.sans(NoopType.footnote, weight: .medium))
                        .foregroundStyle(NoopHTMLColor.copy)
                    ForEach(byTitle.prefix(6), id: \.title) { row in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(row.title.noopLocalized).font(NoopHTMLFont.sans(NoopType.subhead, weight: .medium)).foregroundStyle(NoopHTMLColor.ink)
                                Spacer()
                                Text(NoopFitnessHome.duration(row.seconds)).font(NoopHTMLFont.sans(NoopType.subhead))
                                    .foregroundStyle(NoopHTMLColor.ink).monospacedDigit()
                            }
                            GeometryReader { g in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(Color.white.opacity(0.06))
                                    Capsule().fill(NoopHTMLColor.blueLight).frame(width: max(8, g.size.width * row.seconds / top))
                                }
                            }
                            .frame(height: 6)
                            Text("\(row.count) sessions · \(NoopFitnessHome.duration(row.seconds / Double(row.count))) each")
                                .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
                        }
                    }
                }
                .fitnessCard()
            }
        }
    }

    private func tile(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(value.noopLocalized).font(NoopHTMLFont.outfit(NoopType.title2, weight: .medium)).foregroundStyle(NoopHTMLColor.ink)
                .monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
            Text(label.noopLocalized).font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
        }
        .fitnessCard()
    }
}

struct NoopFitnessEffortWeek: View {
    @Environment(Repository.self) private var repo

    var body: some View {
        let cal = Calendar.current
        let today = NoopCycleDay.date(NoopCycleDay.today(repo)) ?? cal.startOfDay(for: Date())
        let byDay = Dictionary(repo.days.map { ($0.day, $0.strain) }, uniquingKeysWith: { a, _ in a })
        let weekday = Date.FormatStyle().weekday(.abbreviated)
        let days: [(label: String, value: Double)] = (0..<7).reversed().compactMap { back in
            cal.date(byAdding: .day, value: -back, to: today).map {
                ($0.formatted(weekday), (byDay[Repository.localDayKey($0)] ?? nil) ?? 0)
            }
        }
        let total = days.map(\.value).reduce(0, +)
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("\(noopStrainText(total)) in total").font(NoopHTMLFont.sans(NoopType.footnote, weight: .medium))
                    .foregroundStyle(NoopHTMLColor.copy).monospacedDigit()
                Spacer()
            }
            HStack(alignment: .bottom, spacing: 6) {
                ForEach(days.indices, id: \.self) { i in
                    let v = days[i].value
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(v > 78 ? NoopHTMLColor.warm : v <= 0 ? Color.white.opacity(0.07) : NoopHTMLColor.blueLight.opacity(0.6))
                        .frame(maxWidth: .infinity)
                        .frame(height: max(3, CGFloat(min(100, v)) / 100 * 62))
                }
            }
            .frame(height: 62, alignment: .bottom)
            HStack(spacing: 6) {
                ForEach(days.indices, id: \.self) { i in
                    Text(days[i].label)
                        .font(NoopHTMLFont.sans(NoopType.eyebrow, weight: i == days.count - 1 ? .semibold : .regular))
                        .foregroundStyle(i == days.count - 1 ? NoopHTMLColor.blueLight : NoopHTMLColor.faint)
                        .frame(maxWidth: .infinity)
                }
            }
        }
        .fitnessCard()
    }
}

#endif
