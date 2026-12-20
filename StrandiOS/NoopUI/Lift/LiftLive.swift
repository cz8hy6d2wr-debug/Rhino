#if os(iOS)
import SwiftUI
import StrandFitness
import StrandAnalytics
import UniformTypeIdentifiers
import Security
import WhoopStore
import StrandImport
import StrandTraining

struct NoopLiftLiveScreen: View {
    var navigation: NoopNavigation
    @ObservedObject var flow: NoopLiftFlowModel
    @Environment(Repository.self) private var repo
    @EnvironmentObject private var live: LiftSessionController
    @AppStorage(UnitPrefs.systemKey) private var unitSystemRaw = UnitSystem.metric.rawValue
    @State private var loadText = ""

    @State private var swapFeedback = 0
    @State private var repsText = ""
    @State private var showFinish = false
    @State private var saving = false
    @State private var saveError: String?
    @State private var addingExercise = false
    @State private var vocabulary: [LiftExerciseRow] = []
    @State private var confirmDiscard = false
    @State private var ratingEffort = false

    @State private var reflection = ""
    @State private var sessionRpe = 6.0
    @State private var lastTime: [String: [Int: LiftSetCarry]] = [:]
    @State private var lastTimeFor: NoopLiftExerciseName?
    @FocusState private var focused: Field?
    @EnvironmentObject private var heart: LiveState
    @AppStorage(LiftSessionController.restAlertsKey) private var restAlerts = true
    @AppStorage(LiftSessionController.autoScrollKey) private var autoScroll = true
    @AppStorage(LiftSessionController.barKgKey) private var barKg = 20.0

    @State private var priorHistory: [String: [LiftHistorySet]] = [:]
    @State private var celebration: NoopLiftCelebration?
    @State private var insightsFor: NoopFitnessExerciseChoice?

    @State private var guideFor: NoopFitnessExerciseChoice?

    private var units: UnitSystem { UnitSystem(rawValue: unitSystemRaw) ?? .metric }
    private var presentation: LiftSessionController.Presentation? { live.presentation(system: units) }
    private var slot: LiftSlot? { live.engine?.currentSlot ?? live.engine?.nextPendingSlot }

    private var restBeforeNextExercise: [Int]? {
        guard let engine = live.engine, case .resting(let rested, let endsAt) = engine.stage,
              let next = engine.slotAfter(rested), next.exerciseIndex != rested.exerciseIndex else { return nil }
        return [endsAt, next.exerciseIndex]
    }

    var body: some View {
        Group {
            if let engine = live.engine, let presentation, let slot,
               let item = engine.planItem(for: slot) {
                session(engine: engine, presentation: presentation, slot: slot, item: item)
            } else {
                noSession
            }
        }
        .task { await prepare() }
        .noopWorkoutScreenAwake(activity: "\(live.engine?.sets.count ?? 0)|\(live.engine?.stageStartedAt ?? 0)")
        .task(id: live.engine?.plan.count) { await loadPriorHistory() }
        .onChange(of: slot) { _, _ in syncFields() }
        .onChange(of: live.engine?.sets.count) { old, new in
            syncFields()
            if (new ?? 0) > (old ?? 0) { celebrateRecords() }
        }
        .alert("Lift not saved", isPresented: Binding(
            get: { saveError != nil }, set: { if !$0 { saveError = nil } }
        )) {
            Button("OK", role: .cancel) { saveError = nil }
        } message: {
            Text(saveError ?? "Your session and its sets are still here. Try saving again.")
        }
    }

    private enum Field: Hashable { case weight, reps }

    private static func exerciseAnchor(_ index: Int) -> String { "lift-exercise-\(index)" }

    private var plateStepKg: Double { units == .metric ? 2.5 : LiftFormat.kilograms(fromDisplay: 5, system: units) }

    private func session(engine: LiftSessionEngine,
                         presentation: LiftSessionController.Presentation,
                         slot: LiftSlot,
                         item: LiftPlanItem) -> some View {
        ZStack(alignment: .bottom) {
            ScrollViewReader { scroll in
            NoopScreen(bottomInset: 120, topInset: 54) {
                VStack(alignment: .leading, spacing: 14) {
                    liveHeader(presentation)
                    ForEach(Array(engine.plan.enumerated()), id: \.offset) { index, line in
                        exerciseBlock(engine: engine, index: index, line: line, current: slot,
                                      isResting: presentation.isResting)
                            .id(Self.exerciseAnchor(index))
                    }
                    Button { addingExercise = true } label: {
                        HStack(spacing: 8) {
                            NoopCanonicalGlyph(name: .plus, size: 14, color: NoopHTMLColor.inkSoft)
                            Text("Add exercise").font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold)).foregroundStyle(NoopHTMLColor.inkSoft)
                        }
                        .frame(maxWidth: .infinity).frame(minHeight: 50)
                        .overlay(RoundedRectangle(cornerRadius: NoopRadius.button, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.14), style: StrokeStyle(lineWidth: 1, dash: [5, 4])))
                    }
                    .buttonStyle(NoopHTMLPressStyle())
                    Text("Warm-ups are left out of every figure. Sets you never reach are not saved.")
                        .font(NoopHTMLFont.sans(NoopType.eyebrow)).foregroundStyle(NoopHTMLColor.muted)
                        .frame(maxWidth: .infinity).multilineTextAlignment(.center)
                }
            }

            .onChange(of: slot.exerciseIndex) { _, index in
                guard autoScroll, focused == nil else { return }
                noopWithAnimation(NoopMotion.swap) { scroll.scrollTo(Self.exerciseAnchor(index), anchor: UnitPoint(x: 0.5, y: 0.12)) }
            }

            .task(id: restBeforeNextExercise) {
                guard let rest = restBeforeNextExercise else { return }
                let wait = rest[0] - LiftSessionController.unixNow
                if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
                guard !Task.isCancelled, !live.isPaused, autoScroll, focused == nil else { return }
                noopWithAnimation(NoopMotion.swap) { scroll.scrollTo(Self.exerciseAnchor(rest[1]), anchor: UnitPoint(x: 0.5, y: 0.12)) }
            }
            }

            if focused == nil {
                liveBar(engine: engine, presentation: presentation, slot: slot, item: item)

                    .padding(.horizontal, 14).padding(.bottom, 26)
                    .transition(.opacity.combined(with: .offset(y: 24)))
            }
        }
        .noopAnimation(NoopMotion.fade, value: focused == nil)

        .background {
            NoopLiftStateGlow(phase: NoopLiftSessionBar.phase(engine: engine, presentation: presentation))
        }
        .overlay(alignment: .top) {
            if let celebration {
                NoopLiftRecordBanner(celebration: celebration)
                    .padding(.horizontal, 14).padding(.top, 6)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .onTapGesture { noopWithAnimation(NoopMotion.swap) { self.celebration = nil } }
            }
        }

        .onChange(of: celebration?.id) { _, id in if id != nil { NoopHaptics.play(.newBest) } }
        .sheet(item: $guideFor) { NoopFitnessExerciseDetail(choice: $0).noopSheet() }
        .sheet(item: $insightsFor) { choice in
            NoopFitnessExerciseDetail(choice: choice, initialTab: .records).noopSheet()
        }
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) { keypadBar(slot: slot) }
        }
        .sheet(isPresented: $addingExercise) {
            NoopFitnessExercisePicker(yours: vocabulary) { choice in
                _ = live.addExercise(choice.name, primaryMuscle: choice.primary, secondaryMuscles: choice.secondaries)
            }
            .noopSheet()
        }
        .sheet(item: $lastTimeFor) { target in
            NoopLiftLastTimeSheet(exercise: target.name, sets: lastTime[target.name] ?? [:], units: units)
                .noopSheet([.medium])
        }
        .sheet(isPresented: $ratingEffort) {
            NoopLiftEffortSheet(rating: $sessionRpe, reflection: $reflection) {
                ratingEffort = false
                Task { await finish(includeShownValues: true) }
            }
            .noopSheet()
            .interactiveDismissDisabled(saving)
        }
        .alert("End the workout?", isPresented: $showFinish) {
            Button("Keep going", role: .cancel) { }
            Button("End workout") { ratingEffort = true }
        } message: {
            Text("The sets you completed are saved. Sets you never reached stay out of your record.")
        }
        .alert("Discard this workout?", isPresented: $confirmDiscard) {
            Button("Keep it", role: .cancel) { }
            Button("Discard", role: .destructive) {
                live.discard()
                navigation.replace(with: .fitness)
            }
        } message: {
            Text("Nothing from this session will be saved.")
        }
    }

    private func liveHeader(_ presentation: LiftSessionController.Presentation) -> some View {
        HStack(alignment: .center, spacing: 10) {

            NoopLiveMinimizeButton { navigation.back(or: .fitness) }
            VStack(alignment: .leading, spacing: 1) {

                TimelineView(.periodic(from: .now, by: 1)) { context in
                    Text(liftClock(liveElapsed(presentation, at: context.date), long: true))
                        .font(NoopHTMLFont.outfit(NoopType.title1, weight: .light))
                        .monospacedDigit()
                        .foregroundStyle(live.isPaused ? NoopHTMLColor.copy : NoopHTMLColor.ink)
                }
                HStack(spacing: 6) {
                    NoopSportIcon(sport: NoopSportIcon.strength, size: 13, color: NoopHTMLColor.warm)
                    Text(live.isPaused ? "Paused" : (live.programName ?? "Lift"))
                        .font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold))
                        .foregroundStyle(live.isPaused ? NoopHTMLColor.copy : NoopHTMLColor.warm)
                        .lineLimit(1)
                }
            }
            Spacer()
            Button {
                if live.engine?.allCompleted == true { ratingEffort = true } else { showFinish = true }
            } label: {
                Text("Finish").font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold))
                    .foregroundStyle(NoopHTMLColor.warmInk)
                    .padding(.horizontal, 18).frame(minHeight: 40)
                    .background(NoopHTMLColor.warm, in: Capsule())
            }
            .buttonStyle(NoopHTMLPressStyle())
            .disabled(saving)
            Menu {
                Button { live.togglePause() } label: {
                    Label(live.isPaused ? String(localized: "Resume workout") : String(localized: "Pause workout"), systemImage: live.isPaused ? "play" : "pause")
                }
                Button { live.undo() } label: { Label("Undo last step", systemImage: "arrow.uturn.backward") }
                    .disabled(!(live.engine?.canUndo ?? false))
                Toggle(isOn: Binding(get: { restAlerts }, set: { on in
                    restAlerts = on
                    if on { LiftSessionController.askForRestAlertsIfUndecided() }
                    live.refreshRestAlert()
                })) {
                    Label("Alert when rest ends", systemImage: "bell")
                }
                Divider()
                Button(role: .destructive) { confirmDiscard = true } label: { Label("Discard workout", systemImage: "trash") }
            } label: {
                Image(systemName: "ellipsis").font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(NoopHTMLColor.inkSoft)
                    .frame(width: 40, height: 40)
                    .background(Color.white.opacity(0.06), in: Circle())
                    .overlay(Circle().stroke(NoopHTMLColor.borderStrong, lineWidth: 0.5))
            }
        }
    }

    private func exerciseBlock(engine: LiftSessionEngine, index: Int, line: LiftPlanItem,
                               current: LiftSlot, isResting: Bool) -> some View {
        let slots = engine.slots(forExercise: index)
        let working = slots.filter { !live.isWarmup($0) }
        let done = working.filter { engine.isCompleted($0) }.count
        let isCurrent = current.exerciseIndex == index
        let group = line.supersetGroup
        let next = engine.plan.indices.contains(index + 1) ? engine.plan[index + 1] : nil
        let ramp = live.warmupSuggestion(forExercise: index, incrementKg: plateStepKg)
        let coach = done < working.count ? live.coachNote(forExercise: index, incrementKg: plateStepKg) : nil
        return VStack(alignment: .leading, spacing: 8) {
            if group != nil {
                supersetLabel(engine: engine, index: index, group: group)
            }
            HStack(spacing: 11) {
                if let choice = NoopFitnessExerciseChoice.lookup(line.exercise),
                   choice.definition.flatMap(ExerciseBundledMedia.still) != nil {

                    Button { guideFor = choice } label: {
                        NoopExerciseMedia(choice: choice, thumbnail: true, tile: 44)
                            .overlay(RoundedRectangle(cornerRadius: 44 * 0.26, style: .continuous)
                                .strokeBorder(NoopHTMLColor.warm.opacity(isCurrent ? 0.85 : 0), lineWidth: 1.5))
                    }
                    .buttonStyle(NoopHTMLPressStyle())
                    .noopAnimation(NoopMotion.swap, value: isCurrent)
                    .accessibilityLabel("How to do \(line.exercise)")
                } else {
                    NoopSportIcon(sport: NoopSportIcon.strength, size: 16, color: isCurrent ? NoopHTMLColor.warm : NoopHTMLColor.copy)
                        .frame(width: 36, height: 36)
                        .background((isCurrent ? NoopHTMLColor.warm : Color.white).opacity(isCurrent ? 0.14 : 0.05),
                                    in: RoundedRectangle(cornerRadius: NoopRadius.control, style: .continuous))
                }
                VStack(alignment: .leading, spacing: 2) {
                    Button {
                        insightsFor = .named(line.exercise, primary: line.primaryMuscle, secondaries: line.secondaryMuscles)
                    } label: {
                        Text(line.exercise.noopLocalized).font(NoopHTMLFont.sans(NoopType.body, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink)
                            .lineLimit(1)
                    }
                    .buttonStyle(NoopHTMLPressStyle())
                    .accessibilityHint("Opens this exercise's records and history")
                    Text(exerciseMeta(line, done: done, of: working.count, warmups: slots.count - working.count))
                        .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy).lineLimit(1)
                }
                Spacer(minLength: 4)

                let showsRests = restsShown.contains(line.exercise)
                Button {
                    noopWithAnimation(NoopMotion.swap) {
                        if showsRests { restsShown.remove(line.exercise) } else { restsShown.insert(line.exercise) }
                    }
                    restToggles += 1
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "timer").font(.system(size: 10.5, weight: .semibold))
                        Text(liftClock(line.restSec)).font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold)).monospacedDigit()
                    }
                    .foregroundStyle(showsRests ? NoopHTMLColor.canvas : NoopHTMLColor.copy)
                    .padding(.horizontal, 9).frame(height: 26)
                    .background(showsRests ? NoopHTMLColor.inkSoft : Color.white.opacity(0.05), in: Capsule())
                    .noopHitTarget()
                }
                .buttonStyle(NoopHTMLPressStyle())
                .sensoryFeedback(.selection, trigger: restToggles)
                .accessibilityLabel("Rest \(liftClock(line.restSec)) between sets")
                .accessibilityValue(showsRests ? "Shown under each set" : "Hidden")
                .accessibilityHint(showsRests ? "Hides the rests between sets" : "Shows the rests between sets")
                Menu {
                    Button { _ = live.addSet(toExercise: index) } label: { Label("Add a set", systemImage: "plus") }
                    Button { _ = live.removeSet(fromExercise: index) } label: { Label("Remove the last set", systemImage: "minus") }
                        .disabled(slots.count <= 1 || engine.isCompleted(slots.last ?? current))
                    Button { _ = live.insertWarmups(intoExercise: index, incrementKg: plateStepKg) } label: {
                        if let top = ramp.last?.targetWeightKg, let first = ramp.first?.targetWeightKg {
                            Label("Add \(ramp.count) warm-up sets, \(LiftFormat.trim(LiftFormat.display(fromKilograms: first, system: units)))–\(LiftFormat.trim(LiftFormat.display(fromKilograms: top, system: units))) \(LiftFormat.weightUnit(units))",
                                  systemImage: "flame")
                        } else {
                            Label("Add warm-up sets", systemImage: "flame")
                        }
                    }
                    .disabled(ramp.isEmpty)
                    Section {
                        if let next, group == nil || group != next.supersetGroup {
                            Button { live.linkSuperset(index) } label: {
                                Label("Superset with \(next.exercise)", systemImage: "link")
                            }
                        }
                        if group != nil {
                            Button { live.unlinkSuperset(index) } label: {
                                Label("Remove from superset", systemImage: "minus.circle")
                            }
                        }
                    }
                    Button { lastTimeFor = .init(name: line.exercise) } label: { Label("Last time", systemImage: "clock.arrow.circlepath") }
                    if let backup = engine.backup(forExercise: index) {
                        Button { swapToBackup(index, backup) } label: { Label("Swap to \(backup.noopLocalized)", systemImage: "arrow.left.arrow.right") }
                    }
                } label: {
                    Image(systemName: "ellipsis").font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(NoopHTMLColor.copy).frame(width: 32, height: 32).noopHitTarget()
                }
            }
            NoopExerciseNoteRow(exercise: line.exercise)
            if let backup = engine.backup(forExercise: index) {

                let swapped = line.routinePlan.map { NoopFitnessExerciseChoice.lookup(line.exercise)?.id != $0.exerciseId } ?? false
                backupPill(backup, index: index, swappedBack: swapped)
            }
            if let coach { coachLine(coach) }
            HStack(spacing: 8) {
                Text("SET").lineLimit(1).frame(width: 34, alignment: .leading)
                if isTimed(line) {
                    Text("TIME").frame(maxWidth: .infinity)
                } else {
                    Text(LiftFormat.weightUnit(units).uppercased()).frame(maxWidth: .infinity)
                    Text("REPS").frame(maxWidth: .infinity)
                }
                Color.clear.frame(width: 38, height: 1)
            }
            .font(NoopHTMLFont.sans(NoopType.eyebrow, weight: .semibold)).noopCapsTracking(0.8).foregroundStyle(NoopHTMLColor.muted)
            .padding(.top, 4)
            ForEach(slots, id: \.self) { row in
                setRow(row, engine: engine, active: row == current && !isResting)
                restLine(after: row, engine: engine, isLast: row == slots.last)
            }
            HStack(spacing: 8) {

                Button {
                    insightsFor = .named(line.exercise, primary: line.primaryMuscle, secondaries: line.secondaryMuscles)
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "chart.line.uptrend.xyaxis").font(.system(size: 11, weight: .semibold))
                        Text("Progression").font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold))
                    }
                    .foregroundStyle(NoopHTMLColor.inkSoft)
                    .frame(maxWidth: .infinity).frame(minHeight: 36)
                    .background(Color.white.opacity(0.04), in: RoundedRectangle(cornerRadius: NoopRadius.control, style: .continuous))
                }
                .buttonStyle(NoopHTMLPressStyle())
                .accessibilityHint("Opens this exercise's records and history")
                Button { _ = live.addSet(toExercise: index) } label: {
                    HStack(spacing: 5) {
                        NoopCanonicalGlyph(name: .plus, size: 11, color: NoopHTMLColor.inkSoft)
                        Text("Add set").font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold)).foregroundStyle(NoopHTMLColor.inkSoft)
                    }
                    .frame(maxWidth: .infinity).frame(minHeight: 36)
                    .background(Color.white.opacity(0.04), in: RoundedRectangle(cornerRadius: NoopRadius.control, style: .continuous))
                }
                .buttonStyle(NoopHTMLPressStyle())
            }
            .padding(.top, 4)
        }
        .padding(14)
        .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.panel, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: NoopRadius.panel, style: .continuous)
            .strokeBorder(isCurrent ? NoopHTMLColor.warm.opacity(0.28) : NoopHTMLColor.border, lineWidth: isCurrent ? 0.8 : 0.5))
        .overlay(alignment: .leading) {

            if group != nil {
                Capsule().fill(NoopHTMLColor.night).frame(width: 3).padding(.vertical, 20).offset(x: -1.5)
            }
        }
        .noopAnimation(NoopMotion.swap, value: group)
    }

    private func supersetLabel(engine: LiftSessionEngine, index: Int, group: UUID?) -> some View {
        let members = engine.plan.indices.filter { engine.plan[$0].supersetGroup == group }
        let position = (members.firstIndex(of: index) ?? 0) + 1
        let letter = String(UnicodeScalar(UInt8(64 + min(26, supersetOrdinal(engine: engine, group: group)))))
        return HStack(spacing: 6) {
            Image(systemName: "link").font(.system(size: 10, weight: .bold))
            Text("SUPERSET \(letter) · \(position) OF \(members.count)")
                .font(NoopHTMLFont.sans(NoopType.eyebrow, weight: .semibold)).noopCapsTracking(1)
        }
        .foregroundStyle(NoopHTMLColor.nightLight)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Superset \(letter), exercise \(position) of \(members.count). Sets alternate between them.")
    }

    private func supersetOrdinal(engine: LiftSessionEngine, group: UUID?) -> Int {
        var seen: [UUID] = []
        for line in engine.plan { if let g = line.supersetGroup, !seen.contains(g) { seen.append(g) } }
        return (group.flatMap { seen.firstIndex(of: $0) } ?? 0) + 1
    }

    private func backupPill(_ backup: String, index: Int, swappedBack: Bool) -> some View {
        Button { swapToBackup(index, backup) } label: {
            HStack(spacing: 7) {
                Image(systemName: swappedBack ? "arrow.uturn.backward" : "arrow.left.arrow.right").font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(NoopHTMLColor.warm)
                    .contentTransition(.symbolEffect(.replace))
                Text(swappedBack ? "Back to" : "Taken? Swap to").font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
                Text(backup.noopLocalized).font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink)
                    .lineLimit(1)
            }
            .padding(.horizontal, 11).frame(height: 30)
            .background(NoopHTMLColor.warm.opacity(0.1), in: Capsule())
            .overlay(Capsule().strokeBorder(NoopHTMLColor.warm.opacity(0.28), lineWidth: 0.75))
        }
        .buttonStyle(NoopHTMLPressStyle())
        .sensoryFeedback(.impact(weight: .light), trigger: swapFeedback)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityLabel("Swap to \(backup)")
        .accessibilityHint("Does the backup exercise instead, with the same sets and reps")
        .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .leading)))
    }

    private func swapToBackup(_ index: Int, _ backup: String) {
        let choice = NoopFitnessExerciseChoice.lookup(backup)
        noopWithAnimation(NoopMotion.swap) {
            guard live.swapToBackup(exerciseIndex: index, primaryMuscle: choice?.primary,
                                    secondaryMuscles: choice?.secondaries ?? []) else { return }
            swapFeedback += 1
        }

        Task { await loadLastSessionValues() }
    }

    private func exerciseMeta(_ line: LiftPlanItem, done: Int, of total: Int, warmups: Int) -> String {
        var parts = [String(localized: "\(done) of \(total) sets")]
        if warmups > 0 { parts.append(String(localized: "\(warmups) warm-up")) }
        let muscles = LiftMuscleSummary.line(primary: line.primaryMuscle, secondaries: line.secondaryMuscles)
        if !muscles.isEmpty { parts.append(muscles) }
        return parts.joined(separator: " · ")
    }

    @ViewBuilder
    private func setRow(_ row: LiftSlot, engine: LiftSessionEngine, active: Bool) -> some View {
        let done = engine.isCompleted(row)
        let values = live.values(of: row)
        let entered = live.enteredValues(for: row)
        let resting: Bool = {
            if case .resting(let s, _) = engine.stage { return s == row }
            return false
        }()
        let type = NoopLiftSetType(warmup: live.isWarmup(row), kind: live.kind(of: row))
        VStack(spacing: 10) {
        HStack(spacing: 8) {
            Menu {
                Picker("Set type", selection: Binding(get: { type }, set: { apply($0, to: row) })) {
                    ForEach(NoopLiftSetType.allCases, id: \.self) { option in
                        Label(option.title, systemImage: option.symbol).tag(option)
                    }
                }
                Divider()
                Button { lastTimeFor = .init(name: engine.planItem(for: row)?.exercise ?? "") } label: {
                    Label("Last time", systemImage: "clock.arrow.circlepath")
                }
            } label: {
                ZStack {
                    Circle().fill(done ? NoopHTMLColor.green.opacity(0.16) : type.tint.map { $0.opacity(0.14) } ?? Color.clear)
                    Circle().strokeBorder(active ? NoopHTMLColor.warm : done ? .clear : type.tint?.opacity(0.5) ?? Color.white.opacity(0.12), lineWidth: 1.2)
                    Text(type.letter ?? "\(workingNumber(row, engine: engine))")
                        .font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold))
                        .foregroundStyle(type.tint ?? (done ? NoopHTMLColor.green : active ? NoopHTMLColor.warm : NoopHTMLColor.inkSoft))
                }
                .frame(width: 30, height: 30)
                .contentTransition(.numericText())
            }
            .frame(width: 34, alignment: .leading)
            .accessibilityLabel("\(type.title) set \(row.setIndex). Change the set type or see last time.")
            if let line = engine.planItem(for: row), isTimed(line) {

                if active {

                    let target = holdLength(line, row) ?? 0
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        let left = target - max(0, Self.second(context.date) - engine.stageStartedAt)
                        cell(left >= 0 ? Self.clock(left) : "+" + Self.clock(-left), done: left < 0, typed: true)
                    }
                } else if done, let set = engine.sets.first(where: { $0.slot == row }) {
                    cell(Self.clock(max(0, set.endTs - set.startTs)), done: true, typed: true)
                } else {
                    cell(holdLength(line, row).map { Self.clock($0) } ?? "—", done: false, typed: false)
                }
            } else if active {
                field($loadText, placeholder: values.weightKg.map { LiftFormat.trim(LiftFormat.display(fromKilograms: $0, system: units)) } ?? "—",
                      focus: .weight, slot: row)
                field($repsText, placeholder: values.reps.map(String.init) ?? "—", focus: .reps, slot: row)
            } else {
                cell(values.weightKg.map { LiftFormat.trim(LiftFormat.display(fromKilograms: $0, system: units)) } ?? "—",
                     done: done, typed: entered.weightKg != nil)
                cell(values.reps.map(String.init) ?? "—", done: done, typed: entered.reps != nil)
            }
            Button {
                guard !live.isPaused else { return }
                if active {
                    focused = nil
                    writeFields(slot: row)
                    live.advance()
                } else if !done, !resting, let current = slot {
                    writeFields(slot: current)
                    live.start(row)
                }
            } label: {
                ZStack {
                    Circle().fill(done ? NoopHTMLColor.green : active ? NoopHTMLColor.warm : Color.white.opacity(0.06))
                    if done {
                        NoopCanonicalGlyph(name: .check, size: 14, color: NoopHTMLColor.canvas)
                    } else if active {
                        NoopCanonicalGlyph(name: .check, size: 14, color: NoopHTMLColor.warmInk)
                    } else {
                        NoopCanonicalGlyph(name: .play, size: 12, color: NoopHTMLColor.inkSoft)
                    }
                }
                .frame(width: 34, height: 34)
            }
            .buttonStyle(NoopHTMLPressStyle())
            .disabled(done)
            .frame(width: 38)
            .accessibilityLabel(done ? String(localized: "Done") : active ? String(localized: "Log set \(row.setIndex)") : String(localized: "Start set \(row.setIndex)"))
        }

        if active, focused == .weight, let load = plateBreakdown(for: engine.planItem(for: row)?.exercise) {
            NoopPlateBar(load: load)
                .transition(.asymmetric(insertion: .opacity.combined(with: .move(edge: .top)), removal: .opacity))
        }
        }
        .opacity(done || active ? 1 : 0.86)
        .noopAnimation(NoopMotion.swap, value: done)
        .noopAnimation(NoopMotion.swap, value: focused == .weight && active)
    }

    private func coachLine(_ note: LiftCoachNote) -> some View {
        let unit = LiftFormat.weightUnit(units)
        func w(_ kg: Double) -> String { LiftFormat.trim(LiftFormat.display(fromKilograms: kg, system: units)) }
        let last = note.lastReps.map(String.init).joined(separator: ", ")
        let (symbol, headline, reason): (String, String, String) = {
            switch note.advice {
            case .addWeight(let to, let by, let reps):
                return ("arrow.up.right", String(localized: "Go up to \(w(to)) \(unit.noopLocalized) for \(reps)"), String(localized: "+\(w(by)) \(unit.noopLocalized) · every set reached the top last time (\(last))"))
            case .addRep(let kg, let reps):
                return ("plus", String(localized: "\(w(kg)) \(unit.noopLocalized) again, aim for \(reps) reps"), String(localized: "One more than last time (\(last))"))
            case .repeatTarget(let kg, let reps):
                return ("arrow.counterclockwise", String(localized: "Hold \(w(kg)) \(unit.noopLocalized) for \(reps)"), String(localized: "Last time fell a little short (\(last)), so it is the same target"))
            }
        }()
        return HStack(alignment: .top, spacing: 10) {
            Image(systemName: symbol).font(.system(size: 11, weight: .bold)).foregroundStyle(NoopHTMLColor.warm)
                .frame(width: 22, height: 22).background(NoopHTMLColor.warm.opacity(0.14), in: Circle())
            VStack(alignment: .leading, spacing: 1) {
                Text(headline.noopLocalized).font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink)
                    .monospacedDigit()
                Text(reason.noopLocalized).font(NoopHTMLFont.sans(NoopType.eyebrow)).foregroundStyle(NoopHTMLColor.copy)
                    .monospacedDigit().fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12).padding(.vertical, 9)
        .background(NoopHTMLColor.warm.opacity(0.06), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private func workingNumber(_ row: LiftSlot, engine: LiftSessionEngine) -> Int {
        max(1, (1...row.setIndex).filter { !live.isWarmup(LiftSlot(exerciseIndex: row.exerciseIndex, setIndex: $0)) }.count)
    }

    private func apply(_ type: NoopLiftSetType, to row: LiftSlot) {
        switch type {
        case .working: live.setKind(row, nil); live.setWarmup(row, false)
        case .warmup: live.setWarmup(row, true)
        case .drop: live.setKind(row, .drop)
        case .failure: live.setKind(row, .failure)
        }
    }

    @ViewBuilder
    private func restLine(after row: LiftSlot, engine: LiftSessionEngine, isLast: Bool) -> some View {
        let shown = engine.planItem(for: row).map { restsShown.contains($0.exercise) } ?? false
        if case .resting(let s, _) = engine.stage, s == row {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let remaining = presentation?.heldClockSeconds ?? engine.restRemaining(now: Self.second(context.date)) ?? 0
                HStack(spacing: 8) {
                    Capsule().fill(NoopHTMLColor.blueLight.opacity(0.35)).frame(height: 1)
                    HStack(spacing: 5) {
                        Image(systemName: "timer").font(.system(size: 10, weight: .bold))
                        Text(remaining > 0 ? liftClock(remaining) : "Rest done")
                            .font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold)).monospacedDigit()
                    }
                    .foregroundStyle(NoopHTMLColor.blueInk)
                    .padding(.horizontal, 10).frame(height: 24)
                    .background(remaining > 0 ? NoopHTMLColor.blueLight : NoopHTMLColor.green, in: Capsule())
                    Capsule().fill(NoopHTMLColor.blueLight.opacity(0.35)).frame(height: 1)
                }
                .padding(.vertical, 2)
            }
        } else if shown, let rest = engine.recordedSet(for: row)?.restSec, !isLast {
            Text("rested \(liftClock(rest))")
                .font(NoopHTMLFont.sans(NoopType.eyebrow)).monospacedDigit().foregroundStyle(NoopHTMLColor.muted)
                .frame(maxWidth: .infinity)
        } else if shown, !isLast, engine.recordedSet(for: row) == nil, let planned = engine.planItem(for: row)?.restSec, planned > 0 {

            HStack(spacing: 8) {
                Capsule().fill(Color.white.opacity(0.05)).frame(height: 1)
                Text(liftClock(planned))
                    .font(NoopHTMLFont.sans(NoopType.eyebrow, weight: .medium)).monospacedDigit()
                    .foregroundStyle(NoopHTMLColor.muted.opacity(0.8))
                Capsule().fill(Color.white.opacity(0.05)).frame(height: 1)
            }
            .padding(.horizontal, 44)
            .accessibilityLabel("Rest \(liftClock(planned)) after this set")
        }
    }

    private func cell(_ t: String, done: Bool, typed: Bool) -> some View {
        Text(t.noopLocalized).font(NoopHTMLFont.sans(NoopType.subhead, weight: done ? .semibold : .regular))
            .foregroundStyle(done ? NoopHTMLColor.ink : typed ? NoopHTMLColor.inkSoft : NoopHTMLColor.muted)
            .monospacedDigit()
            .frame(maxWidth: .infinity).frame(minHeight: 40)
            .background(done ? NoopHTMLColor.green.opacity(0.08) : Color.white.opacity(0.03),
                        in: RoundedRectangle(cornerRadius: NoopRadius.control, style: .continuous))
    }

    private func field(_ text: Binding<String>, placeholder: String, focus: Field, slot: LiftSlot) -> some View {
        TextField(placeholder, text: text)
            .keyboardType(focus == .weight ? .decimalPad : .numberPad)
            .multilineTextAlignment(.center)
            .font(NoopHTMLFont.sans(NoopType.body, weight: .semibold))
            .foregroundStyle(NoopHTMLColor.ink)
            .monospacedDigit()
            .focused($focused, equals: focus)
            .onChange(of: text.wrappedValue) { _, _ in writeFields(slot: slot) }
            .frame(maxWidth: .infinity).frame(height: 40)
            .background(NoopHTMLColor.warm.opacity(focused == focus ? 0.16 : 0.08),
                        in: RoundedRectangle(cornerRadius: NoopRadius.control, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: NoopRadius.control, style: .continuous)
                .strokeBorder(NoopHTMLColor.warm.opacity(focused == focus ? 0.8 : 0.4), lineWidth: focused == focus ? 1.2 : 0.8))
    }

    @ViewBuilder
    private func keypadBar(slot: LiftSlot) -> some View {
        if let f = focused {
            Button { nudge(isWeight: f == .weight, amount: -1, slot: slot) } label: { Image(systemName: "minus") }
            Button { nudge(isWeight: f == .weight, amount: 1, slot: slot) } label: { Image(systemName: "plus") }
            Spacer()
            if f == .weight, let plates = plateLine(for: live.engine?.planItem(for: slot)?.exercise) {
                Text(plates.noopLocalized).font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold)).foregroundStyle(NoopHTMLColor.copy)
                    .lineLimit(1).minimumScaleFactor(0.7)
                Spacer()
            }
            Button(f == .weight ? "Reps" : "Done") {
                if f == .weight { focused = .reps } else { focused = nil; writeFields(slot: slot) }
            }
            .fontWeight(.semibold)
        }
    }

    private func plateBreakdown(for exercise: String?) -> NoopPlateBar.Load? {
        guard let exercise, let kind = NoopGymKit.bar(for: exercise),
              let total = Double(loadText.replacingOccurrences(of: ",", with: ".")) else { return nil }
        let metric = units == .metric
        let barKg = NoopGymKit.barKg(kind)
        let bar = metric ? barKg : (kind == .barbell ? (barKg >= 19 ? 45 : barKg >= 14 ? 35 : 25)
                                    : LiftFormat.display(fromKilograms: barKg, system: units).rounded())
        guard total > bar else { return nil }
        var side = (total - bar) / 2
        var used: [Double] = []
        for p in NoopGymKit.plates(metric: metric) {
            while side + 0.001 >= p { side -= p; used.append(p) }
        }
        guard !used.isEmpty else { return nil }
        return .init(bar: bar, perSide: used, leftover: side > 0.01 ? side : 0, metric: metric)
    }

    private func plateLine(for exercise: String?) -> String? {
        guard let load = plateBreakdown(for: exercise) else { return nil }
        var groups: [(Double, Int)] = []
        for p in load.perSide {
            if let i = groups.firstIndex(where: { $0.0 == p }) { groups[i].1 += 1 } else { groups.append((p, 1)) }
        }
        let used = groups.map { $0.1 > 1 ? "\($0.1)×\(LiftFormat.trim($0.0))" : LiftFormat.trim($0.0) }
        return "Each side: " + used.joined(separator: " + ") + (load.leftover > 0 ? " (+\(LiftFormat.trim(load.leftover)))" : "")
    }

    private func liveBar(engine: LiftSessionEngine, presentation: LiftSessionController.Presentation,
                         slot: LiftSlot, item: LiftPlanItem) -> some View {
        NoopLiftSessionBar(units: units, bpm: heart.heartRate, full: true, saving: saving,
                           advance: {
                               focused = nil
                               if engine.allCompleted { ratingEffort = true; return }
                               if !presentation.isResting { writeFields(slot: slot) }
                               live.advance()
                           },
                           addRest: { live.adjustRest(by: 30); restBumps += 1 })
        .sensoryFeedback(.increase, trigger: restBumps)

        .noopCelebrate(barBurst, in: RoundedRectangle(cornerRadius: NoopRadius.panel, style: .continuous), originX: 0.88)

        .onChange(of: engine.completedWorkingSets) { old, new in
            guard new > old else { return }
            if engine.allCompleted { return }
            NoopHaptics.play(.setDone)
            let exercise = engine.sets.last { !$0.isWarmup }?.exerciseIndex
            let exerciseDone = exercise.map { i in engine.slots(forExercise: i).allSatisfy(engine.isCompleted) } ?? false
            barBurst = exerciseDone
                ? NoopCelebration(symbol: "checkmark.circle.fill", tint: NoopHTMLColor.green, count: 5, sweep: true)
                : NoopCelebration(symbol: "dumbbell.fill", tint: NoopHTMLColor.warm, count: 3)
        }
        .onChange(of: engine.allCompleted) { _, done in
            guard done else { return }
            NoopHaptics.play(.lastSet)
            barBurst = NoopCelebration(symbol: "flame.fill", tint: NoopHTMLColor.green, count: 7, sweep: true)
        }
    }

    @State private var barBurst: NoopCelebration?

    @State private var restBumps = 0

    @State private var restToggles = 0

    @State private var restsShown: Set<String> = []

    private static func second(_ date: Date) -> Int { Int(date.timeIntervalSince1970) }

    private static func clock(_ seconds: Int) -> String { String(format: "%d:%02d", seconds / 60, seconds % 60) }

    private func holdLength(_ line: LiftPlanItem, _ slot: LiftSlot) -> Int? {
        NoopLiftHold.seconds(line, slot, own: vocabulary)
    }

    private func isTimed(_ line: LiftPlanItem) -> Bool { NoopLiftHold.isTimed(line, own: vocabulary) }

    private func liveElapsed(_ presentation: LiftSessionController.Presentation, at date: Date) -> Int {
        guard !live.isPaused else { return presentation.sessionElapsedSeconds }
        return presentation.sessionElapsedSeconds + max(0, Self.second(date) - live.now)
    }

    private var noSession: some View {
        NoopScreen(bottomInset: 26, topInset: 58) {
            VStack(alignment: .leading, spacing: 14) {
                NoopLiftTitle(title: "No lift is running",
                              subtitle: "Start from one of your programs. The session will remain live if you leave this screen.")
                NoopHTMLCard {
                    Text("Nothing is timed, inferred or saved until you start a session.")
                        .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.inkSoft)
                }
                NoopLiftActionButton(title: "Choose a program") { navigation.replace(with: .liftLibrary) }
            }
        }
    }

    private func prepare() async {
        await loadLastSessionValues()
        if let store = await repo.storeHandle() {
            vocabulary = (try? await store.liftExercises(deviceId: repo.deviceId)) ?? []
        }
        live.holdLength = { [self] line, slot in holdLength(line, slot) }
        syncFields()
    }

    private func loadPriorHistory() async {
        guard let engine = live.engine, true, let store = await repo.storeHandle() else { return }
        for name in Set(engine.plan.map(\.exercise)) where priorHistory[name] == nil {
            let rows = (try? await store.liftExerciseHistory(deviceId: repo.deviceId, exercise: name)) ?? []
            priorHistory[name] = rows.filter { $0.sessionStartTs < engine.startTs }
        }
    }

    private func celebrateRecords() {
        guard let engine = live.engine, let last = engine.sets.last, !live.isWarmup(last.slot),
              let line = engine.planItem(for: last.slot),
              let prior = priorHistory[line.exercise], !prior.isEmpty else { return }
        func row(_ slot: LiftSlot, id: String) -> LiftSetRow {
            let shown = live.values(of: slot)
            return LiftSetRow(id: id, deviceId: repo.deviceId, sessionId: "live", ord: 0, exercise: line.exercise,
                              primaryMuscle: line.primaryMuscle, setIndex: slot.setIndex, weightKg: shown.weightKg,
                              reps: shown.reps, rpe: nil, isWarmup: live.isWarmup(slot), startTs: nil, endTs: nil,
                              restSec: nil, note: nil)
        }
        let today = engine.sets.dropLast()
            .filter { engine.planItem(for: $0.slot)?.exercise == line.exercise }
            .map { LiftHistorySet(set: row($0.slot, id: "live-\($0.exerciseIndex)-\($0.setIndex)"), sessionStartTs: engine.startTs) }
        let set = row(last.slot, id: "live-now")
        let kinds = LiftRecords.broken(by: set, against: LiftRecords.exercise(prior + today))
        guard let first = kinds.first else { return }
        let shown = kinds.prefix(2).map { kind -> String in
            switch kind {
            case .heaviestWeight: return String(localized: "Heaviest \(NoopExerciseFormat.kg(set.weightKg ?? 0, units))")
            case .bestOneRepMax:
                return String(localized: "Est. max \(NoopExerciseFormat.kg(LiftMetrics.estimatedOneRepMaxKg(weightKg: set.weightKg, reps: set.reps) ?? 0, units))")
            case .bestSetVolume: return String(localized: "Best set \(NoopExerciseFormat.set(set.weightKg, set.reps, units))")
            case .mostReps: return String(localized: "Most reps \(set.reps ?? 0)")
            default: return NoopExerciseFormat.title(kind)
            }
        }
        let item = NoopLiftCelebration(exercise: line.exercise, lines: shown, symbol: NoopExerciseFormat.symbol(first),
                                       more: max(0, kinds.count - 2))
        noopWithAnimation(.spring(response: 0.42, dampingFraction: 0.82)) { celebration = item }
        Task {
            try? await Task.sleep(nanoseconds: 3_400_000_000)
            if celebration?.id == item.id { noopWithAnimation(NoopMotion.swap) { celebration = nil } }
        }
    }

    private func loadLastSessionValues() async {
        guard let engine = live.engine, let store = await repo.storeHandle() else { return }
        var result: [String: [Int: LiftSetCarry]] = [:]
        for name in NSOrderedSet(array: engine.plan.map(\.exercise)).compactMap({ $0 as? String }) {
            let rows = (try? await store.lastLiftSets(deviceId: repo.deviceId, exercise: name, before: engine.startTs)) ?? []
            result[name] = Dictionary(uniqueKeysWithValues: rows.filter { !$0.isWarmup }.map {
                ($0.setIndex, LiftSetCarry(weightKg: $0.weightKg, reps: $0.reps))
            })
        }
        live.setLastSession(result)
        lastTime = result
    }

    private func syncFields() {
        guard let slot else { loadText = ""; repsText = ""; return }
        let entered = live.enteredValues(for: slot)
        let shown = live.values(of: slot)
        let kg = entered.weightKg ?? shown.weightKg
        let reps = entered.reps ?? shown.reps
        loadText = kg.map { LiftFormat.trim(LiftFormat.display(fromKilograms: $0, system: units)) } ?? ""
        repsText = reps.map(String.init) ?? ""
    }

    private func writeFields(slot: LiftSlot) {
        let displayWeight = Double(loadText.replacingOccurrences(of: ",", with: "."))
        let kg = displayWeight.map { LiftFormat.kilograms(fromDisplay: $0, system: units) }
        live.updateSet(slot, weightKg: kg, reps: Int(repsText), rpe: nil, isWarmup: live.isWarmup(slot))
    }

    private func nudge(isWeight: Bool, amount: Int, slot: LiftSlot) {
        if isWeight {
            let current = Double(loadText.replacingOccurrences(of: ",", with: ".")) ?? 0

            let barred = live.engine?.planItem(for: slot).flatMap { NoopGymKit.bar(for: $0.exercise) } != nil
            let step = barred ? NoopGymKit.step(metric: units == .metric) : (units == .metric ? 2.5 : 5)
            loadText = LiftFormat.trim(max(0, current + Double(amount) * step))
        } else {
            repsText = String(max(0, (Int(repsText) ?? 0) + amount))
        }
        writeFields(slot: slot)
    }

    private func finish(includeShownValues: Bool) async {
        guard !saving, live.engine != nil else { return }
        saving = true
        defer { saving = false }
        if let slot { writeFields(slot: slot) }

        live.closeRunningRest()
        guard let engine = live.engine else { return }

        let sessionID = "manual-lift-\(repo.deviceId)-\(engine.startTs)"
        let finished: [LiftSessionController.FinishedSet]
        if includeShownValues {
            finished = engine.sets.map { set in
                let shown = live.values(of: set.slot)
                return .init(slot: set.slot, weightKg: shown.weightKg, reps: shown.reps,
                             rpe: set.rpe, isWarmup: set.isWarmup, startTs: set.startTs,
                             endTs: set.endTs, restSec: set.restSec,
                             kind: set.isWarmup ? nil : live.kind(of: set.slot))
            }
        } else {
            finished = live.setsToSave(completingUnfinished: false)
        }
        guard !finished.isEmpty else {
            live.discard()
            navigation.replace(with: .liftLibrary)
            return
        }

        if !live.isPaused { live.togglePause() }
        let end = live.now
        let activeDuration = live.sessionElapsedSeconds
        guard live.beginSaving() else { return }
        var saved = false
        defer { if !saved { live.saveFailed() } }
        guard let store = await repo.storeHandle() else {
            saveError = "The record is unavailable. Your session and its sets are still here. Try saving again."
            return
        }
        let sessionRow = LiftSessionRow(
            id: sessionID, deviceId: repo.deviceId, startTs: engine.startTs, endTs: end,
            sport: LiftingImporter.sport, programId: live.programId,
            programName: live.programName, sessionRpe: sessionRpe,

            note: NoopLiftReflection.text(reflection) ?? live.programName
        )
        let rows = finished.enumerated().map { ord, value -> LiftSetRow in
            let line = engine.planItem(for: value.slot)
            return LiftSetRow(
                id: "\(sessionID)-set-\(ord)", deviceId: repo.deviceId, sessionId: sessionID,
                ord: ord, exercise: line?.exercise ?? "", primaryMuscle: line?.primaryMuscle,
                secondaryMuscles: line?.secondaryMuscles ?? [], setIndex: value.slot.setIndex,
                weightKg: value.weightKg, reps: value.reps, rpe: value.rpe,
                isWarmup: value.isWarmup, startTs: value.startTs, endTs: value.endTs,
                restSec: value.restSec, note: nil, setKind: value.kind
            )
        }
        let workout = WorkoutRow(
            startTs: engine.startTs, endTs: end, sport: LiftingImporter.sport, source: "manual",
            durationS: Double(activeDuration), energyKcal: nil, avgHr: nil,
            maxHr: nil, strain: nil, distanceM: nil, zonesJSON: nil,
            notes: live.programName, steps: nil
        )
        do {
            _ = try await store.upsertLiftSessions([sessionRow])

            _ = try await store.replaceLiftSessionSets(sessionId: sessionID, rows: rows)
            _ = try await store.upsertWorkouts([workout], deviceId: repo.deviceId)
            NoopFitnessModel.markChanged()
        } catch {
            saveError = "The session could not be written. Your session and its sets are still here. Try saving again."
            return
        }
        saved = true
        navigation.recordFinishedLift(sessionID: sessionID, title: live.programName,
                                      durationSeconds: activeDuration,
                                      at: Date(timeIntervalSince1970: TimeInterval(end)))
        live.finishedSaving()
        await repo.refresh()
        await flow.refresh(repo: repo)
        flow.selectedSession = sessionRow
        flow.sessionSets = rows
        navigation.selectedLiftSessionID = sessionID
        navigation.justFinishedLiftID = sessionID
        navigation.liftDetailReturnRoute = .fitness
        navigation.land(on: .liftDetail, over: .fitness)
    }

    private func setLine(_ slot: LiftSlot) -> String {
        let values = live.values(of: slot)
        switch (liftWeight(values.weightKg, system: units), values.reps) {
        case let (weight?, reps?): return "\(weight) × \(reps)"
        case let (weight?, nil): return weight
        case let (nil, reps?): return String(localized: "\(reps) reps")
        default: return slot == self.slot ? String(localized: "logging") : "—"
        }
    }

    private func targetSummary(_ item: LiftPlanItem) -> String {
        guard item.targetWeightKg != nil || item.targetRepsLow != nil else { return String(localized: "no targets") }
        var pieces: [String] = []
        if let reps = item.targetRepsLow { pieces.append("\(item.targetSets) × \(reps)") }
        if let weight = liftWeight(item.targetWeightKg, system: units) { pieces.append(weight) }
        return pieces.joined(separator: " · ")
    }

}

struct NoopLiftCelebration: Equatable {
    let id = UUID()
    let exercise: String
    let lines: [String]
    let symbol: String
    let more: Int
}

struct NoopLiftRecordBanner: View {
    let celebration: NoopLiftCelebration
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "trophy.fill").font(.system(size: 17, weight: .semibold))
                .foregroundStyle(NoopHTMLColor.voltInk)
                .frame(width: 40, height: 40).background(NoopHTMLColor.volt, in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text("New record · \(celebration.exercise)")
                    .font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink)
                    .lineLimit(1)
                Text(celebration.lines.joined(separator: " · ") + (celebration.more > 0 ? " · +\(celebration.more)" : ""))
                    .font(NoopHTMLFont.sans(NoopType.caption)).monospacedDigit().foregroundStyle(NoopHTMLColor.volt)
                    .lineLimit(1).minimumScaleFactor(0.85)
            }
            Spacer(minLength: 0)
        }
        .padding(.leading, 10).padding(.trailing, 16).padding(.vertical, 10)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .background(NoopHTMLColor.cardRaised.opacity(0.9), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(NoopHTMLColor.volt.opacity(0.35), lineWidth: 0.8))
        .shadow(color: NoopHTMLColor.volt.opacity(0.18), radius: 18, y: 8)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isStaticText)
    }
}

enum NoopLiftSetType: CaseIterable, Hashable {
    case working, warmup, drop, failure

    init(warmup: Bool, kind: LiftSetKind?) {
        if warmup { self = .warmup; return }
        switch kind {
        case .drop: self = .drop
        case .failure: self = .failure
        case nil: self = .working
        }
    }

    var title: String {
        switch self {
        case .working: "Working"
        case .warmup: "Warm-up"
        case .drop: "Drop set"
        case .failure: "Failure"
        }
    }

    var symbol: String {
        switch self {
        case .working: "number"
        case .warmup: "flame"
        case .drop: "arrow.down.right"
        case .failure: "bolt"
        }
    }

    var letter: String? {
        switch self {
        case .working: nil
        case .warmup: "W"
        case .drop: "D"
        case .failure: "F"
        }
    }

    var tint: Color? {
        switch self {
        case .working: nil
        case .warmup: NoopHTMLColor.warm
        case .drop: NoopHTMLColor.nightLight
        case .failure: NoopHTMLColor.red
        }
    }
}
#endif
