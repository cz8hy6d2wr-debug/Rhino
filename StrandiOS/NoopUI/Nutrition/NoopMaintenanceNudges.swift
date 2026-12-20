#if os(iOS)
import SwiftUI
import WhoopStore
import StrandAnalytics

struct NoopMaintenanceNudges: Equatable {
    struct Moved: Equatable {
        let from: Double
        let to: Double
    }

    var fullDayKcal: Double?

    var fullDay: String?
    var weighIn = false
    var moved: Moved?

    private static let fullDaySkipKey = "noop.nudge.fullDay.skipped"
    private static let weighInSkipKey = "noop.nudge.weighIn.skipped"

    private static let toldKey = "noop.maintenance.told"

    static let beforeBedMinutes = 90

    static let weighInsAWeek = 3

    static let movedKcal = 100.0

    @MainActor static func load(repo: Repository, profile: ProfileStore, wokeAt: Date?, now: Date = Date()) async -> NoopMaintenanceNudges {
        var out = NoopMaintenanceNudges()
        #if DEBUG

        if CommandLine.arguments.contains("--noop-nudges") {
            return NoopMaintenanceNudges(fullDayKcal: 1_840, fullDay: "debug-day", weighIn: true,
                                         moved: Moved(from: 2_290, to: 2_410))
        }
        #endif
        let cal = Calendar.current
        let defaults = UserDefaults.standard

        let day = NoopCycleDay.today(repo, now: now)
        let food = await repo.foodDay(day)
        let marks = (try? await repo.storeHandle()?.foodDayMarks(deviceId: repo.deviceId, from: day, to: day)) ?? [:]
        if !food.foods.isEmpty, marks[day] == nil, defaults.string(forKey: fullDaySkipKey) != day,
           eveningDue(now: now, bedtimeMinute: await repo.usualRoutine().bedtime, calendar: cal) {
            out.fullDay = day
            out.fullDayKcal = food.total.kcal
        }

        if let wokeAt, now.timeIntervalSince(wokeAt) >= 0, now.timeIntervalSince(wokeAt) < 4 * 3600,
           defaults.string(forKey: weighInSkipKey) != Repository.localDayKey(now),
           let store = await repo.storeHandle() {
            let logged = (try? await store.bodyMeasurements(deviceId: repo.deviceId)) ?? []
            let weights = await NoopFitnessBodyScreen.mergingHealth(logged, store: store).filter { $0.kind == .weight }
            let today = Repository.localDayKey(now)
            let weekAgo = now.addingTimeInterval(-7 * 86_400).timeIntervalSince1970
            let thisWeek = Set(weights.filter { Double($0.ts) >= weekAgo }
                .map { Repository.localDayKey(Date(timeIntervalSince1970: TimeInterval($0.ts))) })
            out.weighIn = !weights.isEmpty && !thisWeek.contains(today) && thisWeek.count < weighInsAWeek
        }

        if let e = await NoopMaintenance.today(repo: repo, profile: NutritionNow.person(profile)).estimate, e.stage != .starting {
            let told = (defaults.string(forKey: toldKey) ?? "").split(separator: "|").compactMap { Double($0) }
            if told.count == 2 {
                if abs(e.kcal - told[0]) >= movedKcal, now.timeIntervalSince1970 - told[1] >= 6 * 86_400 {
                    out.moved = Moved(from: told[0], to: e.kcal)
                }
            } else {
                tell(e.kcal, now: now)
            }
        }
        return out
    }

    static func eveningDue(now: Date, bedtimeMinute: Int, calendar: Calendar) -> Bool {
        let parts = calendar.dateComponents([.hour, .minute], from: now)
        var minute = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
        var bed = bedtimeMinute

        if bed < 5 * 60 { bed += 24 * 60 }
        if minute < 5 * 60 { minute += 24 * 60 }
        return minute >= 17 * 60 && minute >= bed - beforeBedMinutes
    }

    static func skipFullDay(_ day: String) { UserDefaults.standard.set(day, forKey: fullDaySkipKey) }
    static func skipWeighIn(now: Date = Date()) {
        UserDefaults.standard.set(Repository.localDayKey(now), forKey: weighInSkipKey)
    }
    static func tell(_ kcal: Double, now: Date = Date()) {
        UserDefaults.standard.set("\(kcal.rounded())|\(now.timeIntervalSince1970.rounded())", forKey: toldKey)
    }
}

struct NoopFullDayCard: View {
    let kcal: Double
    let onAnswer: (Bool) -> Void

    var body: some View {
        NoopNoticeCard(tint: NoopIntakeTone.food, eyebrow: "Maintenance", title: "Logged everything you ate today?",
                       message: String(localized: "Your log says \(Int(kcal.rounded()).formatted()) kcal. Full days are how Aura measures what keeps your weight steady."),
                       decline: "Not quite", accept: "Yes, all of it",
                       onDecline: {
                           NoopHaptics.play(.cancel)
                           onAnswer(false)
                       },
                       onAccept: {
                           NoopHaptics.play(.save)
                           onAnswer(true)
                       }) {
            Image(systemName: "fork.knife").font(.system(size: 15, weight: .semibold))
        }
    }
}

struct NoopWeighInCard: View {
    let onDone: () -> Void

    @Environment(Repository.self) private var repo
    @Environment(ProfileStore.self) private var profile
    @AppStorage(UnitPrefs.systemKey) private var unitSystemRaw = UnitSystem.metric.rawValue
    @State private var text = ""
    @State private var hints: [NoopWaterHints.Hint] = []
    @State private var saving = false
    @FocusState private var focused: Bool

    @State private var entering = false

    private var units: UnitSystem { UnitSystem(rawValue: unitSystemRaw) ?? .metric }
    private var kg: Double? {
        Double(text.replacingOccurrences(of: ",", with: ".")).flatMap { $0 > 0 ? NoopBodyFormat.stored($0, .weight, units) : nil }
    }

    private var water: [NoopWaterHints.Hint] {
        guard let kg, abs(kg - profile.weightKg) >= NoopWaterHints.jumpKg else { return [] }
        return hints
    }

    var body: some View {
        if entering { field } else {
            NoopNoticeCard(tint: Color(hex: 0xF5A97A), eyebrow: "Maintenance", title: "Morning weigh-in",
                           message: "A few a week keep your maintenance sharp. After the bathroom, before you eat.",
                           decline: "Not today", accept: "Weigh in",
                           onDecline: {
                               NoopHaptics.play(.cancel)
                               NoopMaintenanceNudges.skipWeighIn()
                               onDone()
                           },
                           onAccept: {
                               NoopHaptics.play(.tick)
                               noopWithAnimation(NoopMotion.reveal) { entering = true }
                               DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { focused = true }
                           }) {
                Image(systemName: "scalemass.fill")
            }
        }
    }

    private var field: some View {
        let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "scalemass.fill").font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(NoopHTMLColor.canvas)
                    .frame(width: 34, height: 34)
                    .background(Color(hex: 0xF5A97A), in: Circle())
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Morning weigh-in").font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold))
                        .foregroundStyle(NoopHTMLColor.ink)
                    Text("A few a week keep your maintenance sharp. After the bathroom, before you eat.")
                        .font(NoopHTMLFont.sans(NoopType.footnote)).foregroundStyle(NoopHTMLColor.inkSoft)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            HStack(spacing: 10) {
                HStack(spacing: 6) {
                    TextField(NoopBodyFormat.display(profile.weightKg, .weight, units).formatted(.number.precision(.fractionLength(1))),
                              text: $text)
                        .keyboardType(.decimalPad)
                        .focused($focused)
                        .font(NoopHTMLFont.sans(NoopType.title3, weight: .semibold)).monospacedDigit()
                        .foregroundStyle(NoopHTMLColor.ink)
                    Text(NoopBodyFormat.unit(.weight, units)).font(NoopHTMLFont.sans(NoopType.footnote))
                        .foregroundStyle(NoopHTMLColor.copy)
                }
                .padding(.horizontal, 14)
                .frame(height: 44)
                .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: NoopRadius.control, style: .continuous))
                NoopActionButton(title: "Save", enabled: kg.map { BodyMeasurementKind.weight.plausible.contains($0) } ?? false && !saving) {
                    Task { await save() }
                }
                .frame(width: 96)
            }
            ForEach(water, id: \.reason) { hint in
                Label { Text("Marked as water: \(hint.why.lowercased())") } icon: { Image(systemName: "sparkles") }
                    .font(NoopHTMLFont.sans(NoopType.caption, weight: .medium)).foregroundStyle(NoopHTMLColor.inkSoft)
            }
            Button("Not today") {
                NoopHaptics.play(.cancel)
                NoopMaintenanceNudges.skipWeighIn()
                onDone()
            }
            .font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold))
            .foregroundStyle(NoopHTMLColor.inkSoft)
            .buttonStyle(.plain)
            .frame(minHeight: 44)
        }
        .padding(16)
        .background(NoopHTMLColor.card, in: shape)
        .overlay(shape.strokeBorder(NoopHTMLColor.border, lineWidth: 0.5))
        .task { hints = await NoopWaterHints.load(repo: repo, day: Repository.localDayKey(Date())) }
    }

    private func save() async {
        guard let kg, let store = await repo.storeHandle() else { return }
        saving = true
        focused = false
        let ts = Int(Date().timeIntervalSince1970)
        let reasons = water.map(\.reason.rawValue).joined(separator: ",")
        let row = BodyMeasurementRow(id: "body-weight-\(ts)", deviceId: repo.deviceId, ts: ts, kind: .weight, value: kg,
                                     waterNote: reasons.isEmpty ? nil : reasons)
        if (try? await store.upsertBodyMeasurements([row])) != nil {
            profile.weightKg = kg
            NotificationCenter.default.post(name: .noopWeightRecorded, object: nil)
            NoopMaintenance.forget()
            NoopHaptics.play(.save)
            onDone()
        }
        saving = false
    }
}

struct NoopMaintenanceMovedCard: View {
    let moved: NoopMaintenanceNudges.Moved
    let onSee: () -> Void
    let onDone: () -> Void

    var body: some View {
        let change = Int((moved.to - moved.from).rounded())
        let to = Int(moved.to.rounded()).formatted()
        NoopNoticeCard(tint: Color(hex: 0xF5A97A), eyebrow: "Maintenance",
                       title: change > 0 ? String(localized: "Up to \(to) kcal a day") : String(localized: "Down to \(to) kcal a day"),
                       message: change > 0
                           ? String(localized: "\(abs(change)) more than before, from what you ate and how your weight moved. Your calorie goal follows it.")
                           : String(localized: "\(abs(change)) less than before, from what you ate and how your weight moved. Your calorie goal follows it."),
                       decline: "See why", accept: "Got it",
                       onDecline: {
                           NoopHaptics.play(.tick)
                           NoopMaintenanceNudges.tell(moved.to)
                           onSee()
                       },
                       onAccept: {
                           NoopHaptics.play(.save)
                           NoopMaintenanceNudges.tell(moved.to)
                           onDone()
                       }) {
            Image(systemName: change > 0 ? "arrow.up.right" : "arrow.down.right").font(.system(size: 15, weight: .bold))
        }
    }
}
#endif
