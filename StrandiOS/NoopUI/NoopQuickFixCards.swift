import SwiftUI
import WhoopStore

enum NoopLongNight {
    static let answeredKey = "noop.longNight.answered"

    static func isDue(_ night: NoopRestRecord.Night?, needMin: Double, now: Date = Date()) -> Bool {
        #if DEBUG
        if CommandLine.arguments.contains("--noop-long-night") { return night != nil }
        #endif
        guard let night, Calendar.current.isDate(night.endDate, inSameDayAs: now),
              Calendar.current.component(.hour, from: now) < 20,
              night.asleepMin >= 600 || (needMin > 0 && night.asleepMin >= needMin + 150) else { return false }
        return !(UserDefaults.standard.stringArray(forKey: answeredKey) ?? []).contains(night.dayKey)
    }

    static func markAnswered(_ day: String) {
        let days = (UserDefaults.standard.stringArray(forKey: answeredKey) ?? []).filter { $0 != day }
        UserDefaults.standard.set(Array((days + [day]).suffix(30)), forKey: answeredKey)
    }
}

struct NoopLongNightCard: View {
    let night: NoopRestRecord.Night
    let onAllSleep: () -> Void
    let onFix: () -> Void

    var body: some View {
        NoopNoticeCard(tint: NoopHTMLColor.night, eyebrow: "Quick check",
                       title: String(localized: "A long night: \(AuraShareText.duration(night.asleepMin))"),
                       message: "Was all of it sleep? If part was on the couch or awake in bed, fix it so the night counts right.",
                       decline: "Fix it", accept: "All sleep",
                       onDecline: {
                           NoopHaptics.play(.tick)
                           NoopLongNight.markAnswered(night.dayKey)
                           onFix()
                       },
                       onAccept: {
                           NoopHaptics.play(.save)
                           NoopLongNight.markAnswered(night.dayKey)
                           onAllSleep()
                       }) {
            Image(systemName: "moon.zzz.fill").font(.system(size: 15, weight: .semibold))
        }
    }
}

struct NoopActivityQuickFixCard: View {
    let row: WorkoutRow
    let onChange: () -> Void
    let onLater: () -> Void
    let onDone: () -> Void
    @Environment(Repository.self) private var repo
    @Environment(AppModel.self) private var model
    @State private var working = false
    @State private var arrived = false

    @Environment(\.noopReturning) private var returning
    private let tint = NoopHTMLColor.volt

    static func quick(_ rows: [WorkoutRow], now: Date = Date()) -> WorkoutRow? {
        guard rows.count == 1, let row = rows.first,
              now.timeIntervalSince1970 - TimeInterval(row.startTs) < 48 * 3600 else { return nil }
        return row
    }

    private var named: Bool { !row.sport.isEmpty && row.sport.lowercased() != "detected" }
    @Environment(\.noopInStack) private var inStack

    var body: some View {
        if inStack { stackBody } else { pageBody }
    }

    private var stackBody: some View {
        NoopNoticeCard(tint: tint, eyebrow: "Quick check",
                       title: named ? String(localized: "Looks like \(row.sport)") : String(localized: "Aura spotted an activity"),
                       message: NoopToReviewCard.when(row) + " " + String(localized: "Tap here to pick another sport."),
                       decline: "Not a workout",
                       accept: named ? String(localized: "Yes, \(row.sport)") : String(localized: "What was it?"),
                       enabled: !working,
                       onDecline: { answer { await repo.dismissDetected(row) } },
                       onAccept: {
                           guard named else { onChange(); return }
                           answer(rescore: true) { await repo.relabelDetected(row, sport: row.sport) }
                       },
                       onOpen: onChange) {
            NoopSportIcon(sport: named ? row.sport : "Other", size: 11, color: NoopHTMLColor.voltInk)
        }
    }

    private var pageBody: some View {
        let shape = RoundedRectangle(cornerRadius: NoopRadius.panel, style: .continuous)
        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 12) {
                NoopSportIcon(sport: named ? row.sport : "Other", size: 16, color: NoopHTMLColor.voltInk)
                    .frame(width: 34, height: 34)
                    .background(tint, in: Circle())
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Quick check")
                        .font(NoopHTMLFont.sans(NoopType.eyebrow, weight: .semibold))
                        .noopCapsTracking(0.8).textCase(.uppercase)
                        .foregroundStyle(tint)
                    Text(named ? "Looks like \(row.sport)" : "Aura spotted an activity")
                        .font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold))
                        .foregroundStyle(NoopHTMLColor.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(NoopToReviewCard.when(row))
                        .font(NoopHTMLFont.sans(NoopType.caption))
                        .foregroundStyle(NoopHTMLColor.inkSoft)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                Button("Later") { NoopHaptics.play(.cancel); onLater() }
                    .font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold))
                    .foregroundStyle(NoopHTMLColor.inkSoft)
                    .buttonStyle(.plain)
                    .frame(minHeight: 44, alignment: .top)
                    .contentShape(Rectangle())
            }

            VStack(spacing: 8) {
                NoopActionButton(title: named ? String(localized: "Yes, \(row.sport)") : String(localized: "What was it?"), size: .small, fullWidth: true) {
                    guard named else { onChange(); return }

                    answer(rescore: true) { await repo.relabelDetected(row, sport: row.sport) }
                }
                .environment(\.noopAccent, NoopAccent.of(tint))
                HStack(spacing: 8) {
                    if named {
                        NoopActionButton(title: "Change", variant: .secondary, size: .small, fullWidth: true, action: onChange)
                    }
                    NoopActionButton(title: "Not a workout", variant: .secondary, size: .small, fullWidth: true) {
                        answer { await repo.dismissDetected(row) }
                    }
                }
            }
            .disabled(working)
            .opacity(working ? 0.5 : 1)
        }
        .padding(16)
        .background(tint.opacity(0.12), in: shape)
        .background(NoopHTMLColor.card, in: shape)
        .overlay(shape.strokeBorder(LinearGradient(colors: [tint.opacity(0.7), tint.opacity(0.3)], startPoint: .top, endPoint: .bottom),
                                    lineWidth: 0.75))
        .accessibilityElement(children: .contain)
        .opacity(arrived || returning ? 1 : 0)
        .offset(y: arrived || returning ? 0 : 8)
        .onAppear { noopWithAnimation(NoopMotion.arrive) { arrived = true } }
    }

    private func answer(rescore: Bool = false, _ work: @escaping () async -> Void) {
        working = true
        NoopHaptics.play(.tick)
        Task {
            await work()
            await repo.refresh()
            NoopHaptics.play(.save)
            working = false
            onDone()
            guard rescore else { return }
            await model.intelligence.analyzeRecent()
            NoopFitnessModel.markChanged()
        }
    }
}
