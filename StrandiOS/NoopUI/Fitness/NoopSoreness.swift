import SwiftUI
import StrandFitness

enum NoopSoreness {
    static let key = "fitness.soreness.v1"
    static let laterKey = "fitness.soreness.laterFor"

    static let askAfterH = 8.0
    static let askUntilH = 48.0

    static var answers: [MuscleFreshness.Soreness] {
        guard let data = UserDefaults.standard.data(forKey: key),
              let list = try? JSONDecoder().decode([MuscleFreshness.Soreness].self, from: data) else { return [] }
        return list
    }

    static func save(_ new: [MuscleFreshness.Soreness], now: Date = Date()) {
        let kept = (answers + new).filter { now.timeIntervalSince($0.date) < 30 * 86_400 }
        if let data = try? JSONEncoder().encode(kept) { UserDefaults.standard.set(data, forKey: key) }
        NotificationCenter.default.post(name: NoopFitnessModel.changed, object: nil)
    }

    static func isDue(lastSession: Date?, now: Date = Date()) -> Bool {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--noop-soreness") { return true }
        #endif
        guard let last = lastSession else { return false }
        let hours = now.timeIntervalSince(last) / 3600
        guard hours >= askAfterH, hours < askUntilH else { return false }
        if UserDefaults.standard.double(forKey: laterKey) == last.timeIntervalSince1970 { return false }
        return !answers.contains { $0.date > last }
    }

    static func later(for last: Date) {
        UserDefaults.standard.set(last.timeIntervalSince1970, forKey: laterKey)
    }

    static func title(_ level: MuscleFreshness.Soreness.Level) -> String {
        switch level { case .none: "Fine"; case .little: "A little"; case .sore: "Sore"; case .verySore: "Very sore" }
    }

    static func color(_ level: MuscleFreshness.Soreness.Level) -> Color {
        switch level {
        case .none: NoopHTMLColor.green
        case .little: NoopHTMLColor.volt
        case .sore: NoopHTMLColor.warm
        case .verySore: NoopHTMLColor.red
        }
    }
}

struct NoopSorenessCard: View {
    let onAnswer: () -> Void
    let onLater: () -> Void

    var body: some View {
        NoopNoticeCard(tint: NoopHTMLColor.volt, title: "How do your muscles feel?",
                       message: "A few taps after a session make the muscle map match how your body actually feels.",
                       decline: "Later", accept: "Tell Aura",
                       onDecline: { NoopHaptics.play(.cancel); onLater() },
                       onAccept: { NoopHaptics.play(.tick); onAnswer() }) {
            Image(systemName: "figure.strengthtraining.traditional").font(.system(size: 15, weight: .semibold))
        }
        .padding(.top, 14)
    }
}

struct NoopSorenessSheet: View {
    let readings: [MuscleFreshness.Reading]
    let close: () -> Void
    @State private var picks: [FitnessMuscleGroup: MuscleFreshness.Soreness.Level] = [:]

    private var groups: [FitnessMuscleGroup] {
        let worked = readings.filter { $0.percent < 95 && !$0.untracked }.sorted { $0.percent < $1.percent }.map(\.group)
        return worked.isEmpty ? [.quads, .hamstrings, .glutes, .chest, .lats, .shoulders] : Array(worked.prefix(8))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                legend
                ForEach(groups, id: \.self) { group in groupRow(group) }
                NoopActionButton(title: "Save", variant: .primary, enabled: !picks.isEmpty) {
                    let now = Date()
                    NoopSoreness.save(picks.map { MuscleFreshness.Soreness(group: $0.key, level: $0.value, date: now) })
                    NoopHaptics.play(.save)
                    close()
                }
                .padding(.top, 6)
            }
            .padding(.horizontal, NoopSpace.l)
            .padding(.bottom, NoopSpace.xxl)
        }
        .noopSheetHeader(top: 18) { NoopSheetHeader(title: "How do your muscles feel?", close: close) }
    }

    private var legend: some View {
        VStack(alignment: .leading, spacing: 8) {
            GeometryReader { g in
                Capsule()
                    .fill(LinearGradient(colors: MuscleFreshness.Soreness.Level.allCases.map(NoopSoreness.color),
                                         startPoint: .leading, endPoint: .trailing))
                    .frame(width: g.size.width, height: 6)
            }
            .frame(height: 6)
            HStack {
                Text("Fresh").foregroundStyle(NoopHTMLColor.green)
                Spacer()
                Text("Very sore").foregroundStyle(NoopHTMLColor.red)
            }
            .font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold))
            Text("Leave a group blank if you're not sure.")
                .font(NoopHTMLFont.sans(NoopType.footnote)).foregroundStyle(NoopHTMLColor.copy)
        }
        .padding(.top, 8)
        .padding(.bottom, 4)
    }

    private func groupRow(_ group: FitnessMuscleGroup) -> some View {
        let pick = picks[group]
        let tint = pick.map(NoopSoreness.color)
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Circle().fill(tint ?? Color.white.opacity(0.15)).frame(width: 8, height: 8)
                Text(group.title.noopLocalized).font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink)
                Spacer()
                if let pick {
                    Text(NoopSoreness.title(pick).noopLocalized)
                        .font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold))
                        .foregroundStyle(tint ?? NoopHTMLColor.copy)
                        .transition(.opacity)
                }
            }
            HStack(spacing: 6) {
                ForEach(MuscleFreshness.Soreness.Level.allCases, id: \.self) { level in
                    let on = pick == level
                    let c = NoopSoreness.color(level)
                    Button {
                        NoopHaptics.play(.tick)
                        withAnimation(.smooth(duration: 0.22)) { picks[group] = on ? nil : level }
                    } label: {
                        Text(NoopSoreness.title(level).noopLocalized)
                            .font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold))
                            .foregroundStyle(on ? Color.black.opacity(0.82) : c.opacity(0.9))
                            .lineLimit(1).minimumScaleFactor(0.85)
                            .frame(maxWidth: .infinity).frame(minHeight: 40)
                            .background(on ? c : c.opacity(0.10), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(NoopHTMLPressStyle())
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous)
                .fill(LinearGradient(colors: [(tint ?? .white).opacity(tint == nil ? 0.03 : 0.12), NoopHTMLColor.card],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
        )
        .overlay(RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous).strokeBorder((tint ?? .clear).opacity(0.3), lineWidth: 0.5))
    }
}
