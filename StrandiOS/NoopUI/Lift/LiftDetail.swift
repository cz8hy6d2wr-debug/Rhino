#if os(iOS)
import SwiftUI
import StrandFitness
import StrandAnalytics
import UniformTypeIdentifiers
import Security
import WhoopStore
import StrandImport
import StrandTraining

struct NoopLiftDetailScreen: View {
    var navigation: NoopNavigation
    @ObservedObject var flow: NoopLiftFlowModel

    var asSheet = false
    @Environment(\.dismiss) private var dismiss
    @Environment(Repository.self) private var repo
    @AppStorage(UnitPrefs.systemKey) private var unitSystemRaw = UnitSystem.metric.rawValue

    private var units: UnitSystem { UnitSystem(rawValue: unitSystemRaw) ?? .metric }
    private var record: LiftSessionRow? {
        flow.selectedSession ?? (nil)
    }
    private var sets: [LiftSetRow] {
        flow.sessionSets
    }
    private var working: [LiftSetRow] { sets.filter { !$0.isWarmup } }
    private var volume: Double { working.compactMap(\.volumeKg).reduce(0, +) }
    private var heaviest: LiftSetRow? { working.filter { $0.weightKg != nil }.max { ($0.weightKg ?? 0) < ($1.weightKg ?? 0) } }

    @State private var records: [NoopLiftRecord] = []

    @State private var celebrating = false
    @State private var rating = false
    @State private var newRpe = 6.0
    @State private var insightsFor: NoopFitnessExerciseChoice?

    @State private var matched: WorkoutRow?
    @State private var confirmDelete = false

    var body: some View {
        Group {
            if asSheet {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        content
                    }
                    .padding(.horizontal, 20).padding(.top, 6).padding(.bottom, 28)
                }
                .noopSheetHeader(top: 18) {
                    NoopSheetHeader(title: "Workout") { dismiss() }
                }
                .background { NoopActivityBackdrop(tint: NoopHTMLColor.volt) }
            } else {
                NoopScreen(topInset: 56) {
                    VStack(alignment: .leading, spacing: 14) {
                        NoopLiftBackHeader(label: navigation.liftDetailReturnRoute == .history ? "Everything you logged" : navigation.liftDetailReturnRoute.screenTitle) {
                            navigation.back(or: navigation.liftDetailReturnRoute)
                        }
                        content
                    }
                }
            }
        }
        .task { await load(); await loadMatched() }
        .sheet(item: $insightsFor) { choice in
            NoopFitnessExerciseDetail(choice: choice, initialTab: .records).noopSheet()
        }
        .sheet(isPresented: $rating) {
            NoopLiftEffortSheet(rating: $newRpe) {
                rating = false
                Task { await saveRpe() }
            }
            .noopSheet()
        }
        .confirmationDialog("Delete this session?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) { Task { await deleteSession() } }
            Button("Cancel", role: .cancel) {}
        } message: { Text("This removes it and every set in it from your record.") }
    }

    private func deleteSession() async {
        guard let record, true, let store = await repo.storeHandle() else { return }
        _ = try? await store.deleteLiftSession(id: record.id)
        if let matched {
            if WorkoutSource.classify(matched.source) == .lifting {

                _ = try? await store.deleteWorkouts(deviceId: LiftingImporter.sourceId, sport: matched.sport,
                                                    from: matched.startTs, to: matched.startTs)
            } else {
                await repo.deleteWorkout(matched)
            }
        }
        flow.selectedSession = nil
        NoopFitnessModel.markChanged()
        await repo.refresh()
        if asSheet { dismiss() } else { navigation.back(or: navigation.liftDetailReturnRoute) }
    }

    private func open(_ route: NoopRoute) {
        guard asSheet else { navigation.push(route); return }
        dismiss()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { navigation.push(route) }
    }

    private func shareContent(_ record: LiftSessionRow) -> NoopShareContent {
        let minutes = max(1, ((record.endTs ?? record.startTs) - record.startTs) / 60)
        var figures: [(value: String, label: String)] = [
            (minutes >= 60 ? NoopDurationText.short(minutes: minutes) : String(localized: "\(minutes) min"), "time"),
            ("\(working.count)", working.count == 1 ? String(localized: "set") : String(localized: "sets")),
        ]
        if volume > 0 {
            figures.append((LiftFormat.trim((LiftFormat.display(fromKilograms: volume, system: units)).rounded()),
                            String(localized: "\(LiftFormat.weightUnit(units)) lifted")))
        }
        if !records.isEmpty { figures.append(("\(records.count)", records.count == 1 ? String(localized: "record") : String(localized: "records"))) }
        return NoopShareContent(symbol: "figure.strengthtraining.traditional", tint: NoopHTMLColor.volt,
                                ink: NoopHTMLColor.voltInk, kind: "Strength training",
                                title: record.programName ?? "A lift", when: detailSubtitle(record), figures: figures)
    }

    private var content: some View {
            VStack(alignment: .leading, spacing: 14) {
                if let record {
                    NoopSessionHero(symbol: "figure.strengthtraining.traditional", kind: "Strength training",
                                    title: record.programName ?? "A lift", when: detailSubtitle(record),
                                    source: "Rhino · recorded live",
                                    celebrate: celebrating, share: shareContent(record))
                        .onAppear {
                            if navigation.justFinishedLiftID == record.id {
                                celebrating = true
                                navigation.justFinishedLiftID = nil
                            }
                        }
                    if !records.isEmpty { recordsStrip }
                    NoopSessionHeading(title: "Workout details")
                    if let strain = matched?.strain, strain > 0 {
                        let e = NoopSessionEffort.describe(strain)
                        NoopSessionRingRow(value: e.value, fraction: e.fraction, title: "Strain", line: e.line)
                    }
                    statsGrid(record)
                    NoopSessionHeading(title: "Perceived effort")
                    effortCard(record)
                    if let words = NoopLiftReflection.text(record.note), words != record.programName {
                        NoopSessionHeading(title: "Reflection")
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Image(systemName: "text.bubble").font(.system(size: 12, weight: .semibold)).foregroundStyle(NoopHTMLColor.warm)
                            Text(words).font(NoopHTMLFont.sans(NoopType.subhead)).foregroundStyle(NoopHTMLColor.inkSoft)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                        }
                        .fitnessCard()
                    }
                    if !muscleShares.isEmpty {
                        NoopSessionHeading(title: "Muscles")
                        musclesCard
                    }
                    NoopSessionHeading(title: "Exercises", subtitle: exercisesLine)
                    exerciseTables
                    if let end = record.endTs {
                        NoopSessionHeart(start: record.startTs, end: end, source: matched?.source ?? "")
                    }
                } else {
                    NoopLiftTitle(title: "No session selected",
                                  subtitle: "Open a lifting session from your history to see what was recorded.")
                    NoopLiftActionButton(title: "Open programs") { navigation.replace(with: .liftLibrary) }
                }
            }
    }

    private var exercisesLine: String {
        let n = Set(working.map(\.exercise)).count
        return "\(String(localized: "\(n) exercises")), \(String(localized: "\(working.count) sets"))"
    }

    private func loadMatched() async {
        guard let record else { matched = nil; return }
        matched = (await repo.workoutRows(days: 400))
            .filter { abs($0.startTs - record.startTs) <= 180 }
            .min { abs($0.startTs - record.startTs) < abs($1.startTs - record.startTs) }
    }

    private var recordsStrip: some View {
        VStack(alignment: .leading, spacing: NoopSpace.headerToCard) {
            NoopSectionLabel(records.count == 1 ? String(localized: "A personal record") : String(localized: "\(records.count) personal records"))
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(records) { r in
                        VStack(alignment: .leading, spacing: 6) {
                            Image(systemName: r.symbol).font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(r.tint)
                                .frame(width: 30, height: 30).background(r.tint.opacity(0.15), in: Circle())
                            Text(r.exercise.noopLocalized).font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy).lineLimit(1)
                            Text(r.title.noopLocalized).font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink)
                                .lineLimit(1)
                            Text(r.detail.noopLocalized).font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold)).foregroundStyle(r.tint).lineLimit(1)
                        }
                        .padding(14).frame(width: 168, alignment: .leading)
                        .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(r.tint.opacity(0.25), lineWidth: 0.6))
                    }
                }
                .padding(.horizontal, 20)
            }
            .padding(.horizontal, -20)
        }
    }

    private func statsGrid(_ record: LiftSessionRow) -> some View {
        let total = record.endTs.map { $0 - record.startTs }
        let active = working.compactMap { s in s.startTs.flatMap { a in s.endTs.map { $0 - a } } }.filter { $0 > 0 }.reduce(0, +)
        let reps = working.compactMap(\.reps).reduce(0, +)
        var items: [NoopSessionFigures.Item] = []
        if active > 0 { items.append(.init(label: "Active duration", value: liftClock(active))) }
        items.append(.init(label: "Total duration", value: total.map { liftClock($0) } ?? "—"))
        items.append(.init(label: "Total reps", value: reps > 0 ? "\(reps)" : "—"))
        items.append(.init(label: "Total weight", value: volume > 0 ? groupedWeight(volume) : "—",
                           unit: volume > 0 ? LiftFormat.weightUnit(units) : nil))
        if let hr = matched?.avgHr { items.append(.init(label: "Avg HR", value: "\(hr)", unit: "bpm")) }
        if let kcal = matched?.energyKcal, kcal > 0 { items.append(.init(label: "Energy", value: "\(Int(kcal.rounded()))", unit: "kcal")) }
        if let h = heaviest, let w = liftWeight(h.weightKg, system: units) {
            items.append(.init(label: "Heaviest set", value: h.reps.map { "\(w) × \($0)" } ?? w))
        }
        return NoopSessionFigures(items: items)
    }

    private func effortCard(_ record: LiftSessionRow) -> some View {
        Button {
            newRpe = record.sessionRpe ?? 6
            rating = true
        } label: {
            let rpe = record.sessionRpe
            NoopSessionRingRow(value: rpe.map { "\(Int($0.rounded()))" } ?? "–", fraction: (rpe ?? 0) / 10,
                               title: rpe.map { NoopLiftEffortSheet.word(Int($0.rounded())) } ?? "How hard was it?",
                               line: rpe == nil ? "Not rated yet. Tap to rate it from 1 to 10." : "Your rating, out of 10. Tap to change it.",
                               colors: [NoopHTMLColor.blueLight, Color(hex: 0xF2B45C), effortColor(rpe ?? 0)],
                               chevron: true)
        }
        .buttonStyle(NoopHTMLPressStyle())
    }

    private func effortColor(_ v: Double) -> Color {
        v < 4 ? NoopHTMLColor.blueLight : v < 7 ? NoopHTMLColor.warm : v < 9 ? NoopHTMLColor.amber : NoopHTMLColor.red
    }

    private func saveRpe() async {
        guard var row = flow.selectedSession, let store = await repo.storeHandle() else { return }
        row.sessionRpe = newRpe.rounded()
        if (try? await store.upsertLiftSessions([row])) != nil { flow.selectedSession = row; NoopFitnessModel.markChanged() }
    }

    private var muscleShares: [(muscle: LiftMuscle, share: Double)] {
        var credit: [LiftMuscle: Double] = [:]
        for s in working {
            if let p = s.primaryMuscle { credit[p, default: 0] += 1 }
            for m in s.secondaryMuscles where m != s.primaryMuscle { credit[m, default: 0] += 0.5 }
        }
        let total = credit.values.reduce(0, +)
        guard total > 0 else { return [] }

        return credit.map { ($0.key, $0.value / total) }.sorted {
            $0.share != $1.share ? $0.share > $1.share
                : (LiftMuscle.allCases.firstIndex(of: $0.muscle) ?? 0) < (LiftMuscle.allCases.firstIndex(of: $1.muscle) ?? 0)
        }
    }

    private var musclesCard: some View {
        NoopSessionMuscles(shares: Array(muscleShares.prefix(6))) {
            Button { open(.liftMuscles) } label: {
                HStack(spacing: 6) {
                    Text("How sets are credited").font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold))
                    Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold))
                }
                .foregroundStyle(NoopHTMLColor.copy).frame(maxWidth: .infinity, minHeight: 40)
            }
            .buttonStyle(NoopPlainHitStyle())
        }
    }

    private static func amount(_ row: LiftSetRow, timed: Bool) -> String {
        if timed, let start = row.startTs, let end = row.endTs, end > start { return liftClock(end - start) }
        guard let reps = row.reps else { return "—" }
        return String(localized: "\(reps) reps")
    }

    private var exerciseTables: some View {
        let order = NSOrderedSet(array: sets.map(\.exercise)).array.compactMap { $0 as? String }
        let prSets = Set(records.compactMap(\.setID))
        return VStack(alignment: .leading, spacing: 12) {
            ForEach(order, id: \.self) { exercise in
                let rows = sets.filter { $0.exercise == exercise }
                let choice = NoopFitnessExerciseChoice.lookup(exercise)

                let timed = choice?.definition.map { [.duration, .distanceDuration].contains($0.mode) } ?? false
                NoopSessionCard {
                    VStack(alignment: .leading, spacing: 10) {
                        Button {
                            insightsFor = .named(exercise, primary: rows.first?.primaryMuscle, secondaries: rows.first?.secondaryMuscles ?? [])
                        } label: {
                        HStack(spacing: 13) {
                            if let choice {
                                NoopExerciseMedia(choice: choice, thumbnail: true, tile: 60)
                            } else {
                                NoopSportIcon(sport: NoopSportIcon.strength, size: 20, color: NoopHTMLColor.volt)
                                    .frame(width: 60, height: 60)
                                    .background(NoopHTMLColor.volt.opacity(0.12), in: RoundedRectangle(cornerRadius: NoopRadius.button, style: .continuous))
                            }
                            VStack(alignment: .leading, spacing: 3) {
                                Text(exercise.noopLocalized).font(NoopHTMLFont.sans(NoopType.body, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink)
                                let n = rows.filter { !$0.isWarmup }.count
                                Text([choice?.equipment?.split(separator: ",").first.map { String($0).capitalized },
                                      String(localized: "\(n) sets")].compactMap { $0 }.joined(separator: " · "))
                                    .font(NoopHTMLFont.sans(NoopType.footnote)).foregroundStyle(NoopHTMLColor.copy)
                            }
                            Spacer(minLength: 4)
                            Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(NoopHTMLColor.chevronDim)
                        }
                        .contentShape(Rectangle())
                        }
                        .buttonStyle(NoopHTMLPressStyle())
                        .accessibilityHint("Opens this exercise's records and history")
                        HStack(spacing: 8) {
                            Text("SET").frame(width: 36)
                            Text(LiftFormat.weightUnit(units).uppercased()).frame(maxWidth: .infinity)
                            Text(timed ? "TIME" : "REPS").frame(maxWidth: .infinity)
                            Text("REST").frame(maxWidth: .infinity)
                        }
                        .font(NoopHTMLFont.sans(NoopType.eyebrow, weight: .semibold)).noopCapsTracking(0.8).foregroundStyle(NoopHTMLColor.muted)
                        .padding(.top, 4)
                        ForEach(rows, id: \.id) { row in
                            HStack(spacing: 8) {
                                let type = NoopLiftSetType(warmup: row.isWarmup, kind: row.setKind)
                                Text(type.letter ?? "\(rows.prefix { $0.id != row.id }.filter { !$0.isWarmup }.count + 1)")
                                    .font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold))
                                    .foregroundStyle(type.tint ?? NoopHTMLColor.ink)
                                    .frame(width: 36, height: 36).background((type.tint ?? .white).opacity(type.tint == nil ? 0.06 : 0.14), in: Circle())
                                    .accessibilityLabel("\(type.title) set")
                                pill(row.weightKg.map { LiftFormat.trim(LiftFormat.display(fromKilograms: $0, system: units)) } ?? "—")
                                pill(Self.amount(row, timed: timed), trophy: prSets.contains(row.id))
                                pill(row.restSec.map { liftClock($0) } ?? "—", dim: true)
                            }
                            .opacity(row.isWarmup ? 0.75 : 1)
                        }
                    }
                }
            }
            Button { open(.liftEdit) } label: {
                HStack(spacing: 8) {
                    Image(systemName: "pencil").font(.system(size: 13, weight: .semibold))
                    Text("Correct something in this session").font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold))
                }
                .foregroundStyle(NoopHTMLColor.ink)
                .frame(maxWidth: .infinity, minHeight: 50)
                .background(Color.white.opacity(0.07), in: Capsule())
            }
            .buttonStyle(NoopHTMLPressStyle())
            .padding(.top, 4)
            Button(role: .destructive) { confirmDelete = true } label: {
                Text("Delete session").font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold))
                    .frame(maxWidth: .infinity, minHeight: 46)
            }
            .foregroundStyle(NoopHTMLColor.red)
            .buttonStyle(NoopPlainHitStyle())
        }
    }

    private func pill(_ text: String, trophy: Bool = false, dim: Bool = false) -> some View {
        HStack(spacing: 5) {
            Text(text.noopLocalized)
            if trophy { Image(systemName: "trophy.fill").font(.system(size: 10)).foregroundStyle(NoopHTMLColor.volt) }
        }
        .font(NoopHTMLFont.sans(NoopType.subhead, weight: .medium)).monospacedDigit()
        .foregroundStyle(dim ? NoopHTMLColor.inkSoft : NoopHTMLColor.ink)
        .frame(maxWidth: .infinity, minHeight: 40)
        .background(trophy ? NoopHTMLColor.volt.opacity(0.10) : Color.white.opacity(0.05),
                    in: RoundedRectangle(cornerRadius: NoopRadius.control, style: .continuous))
    }

    private func loadRecords() async {
        guard let record, !working.isEmpty, let store = await repo.storeHandle() else { records = []; return }
        let earlier = (try? await store.liftSessions(deviceId: repo.deviceId, fromTs: 0, toTs: record.startTs - 1)) ?? []
        var past: [LiftSetRow] = []
        for s in earlier where s.id != record.id {
            past += ((try? await store.liftSets(sessionId: s.id)) ?? []).filter { !$0.isWarmup }
        }
        records = NoopLiftRecord.find(now: working, past: past, units: units)
    }

    private func load() async {
        if let startTs = navigation.liftDetailStartTs {
            navigation.liftDetailStartTs = nil
            await flow.refresh(repo: repo)
            navigation.selectedLiftSessionID = flow.sessions.first { $0.startTs == startTs }?.id
            await flow.loadSession(id: navigation.selectedLiftSessionID, repo: repo)
            await loadRecords()
            return
        }
        if let shown = flow.selectedSession, !flow.sessionSets.isEmpty,
           navigation.selectedLiftSessionID == nil || shown.id == navigation.selectedLiftSessionID {
            await loadRecords()
            return
        }
        await flow.refresh(repo: repo)
        let id = navigation.selectedLiftSessionID ?? flow.sessions.first?.id
        navigation.selectedLiftSessionID = id
        await flow.loadSession(id: id, repo: repo)
        await loadRecords()
    }

    private func detailSubtitle(_ row: LiftSessionRow) -> String {
        let start = Date(timeIntervalSince1970: TimeInterval(row.startTs))
        let minutes = row.endTs.map { max(1, ($0 - row.startTs) / 60) }
        let end = row.endTs.map { Date(timeIntervalSince1970: TimeInterval($0)).noopLiftTime }
        _ = minutes
        return "\(start.formatted(.dateTime.weekday(.wide).day().month(.abbreviated))), \(start.noopLiftTime)" + (end.map { " – \($0)" } ?? "")
    }

    private func groupedWeight(_ kg: Double) -> String {
        let display = LiftFormat.display(fromKilograms: kg, system: units)

        return display.formatted(.number.precision(.fractionLength(display < 100 ? 0...1 : 0...0)).grouping(.automatic))
    }

    private func exerciseMeta(_ exercise: String, rows: [LiftSetRow]) -> String {
        return String(localized: "\(rows.count) working sets")
    }

}
#endif
