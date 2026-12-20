#if os(iOS)
import SwiftUI

enum AuraShareMoment: String, CaseIterable {
    case recovery, sleep, strain

    case week

    static func current(_ r: NoopRingValues, weekReady: Bool = false, now: Date = Date()) -> AuraShareMoment? {
        var sunday = Calendar.current.component(.weekday, from: now) == 1
        #if DEBUG
        if CommandLine.arguments.contains("--aura-week-moment") { sunday = true }

        if CommandLine.arguments.contains("--aura-sleep-moment"), !AuraShareMoment.sleep.resting { return .sleep }
        #endif
        let found: [AuraShareMoment] = [
            sunday && weekReady ? .week : nil,
            (r.recovery ?? 0) >= 85 ? .recovery : nil,
            (r.sleep ?? 0) >= 0.9 && (r.sleepMinutes ?? 0) >= 420 ? .sleep : nil,
            (r.strain ?? 0) >= 75 ? .strain : nil,
        ].compactMap { $0 }
        return found.first { !$0.resting }
    }

    var origin: AuraShareOrigin {
        switch self {
        case .recovery: .metric(.recovery)
        case .sleep: .sleep
        case .strain: .metric(.strain)
        case .week: .week
        }
    }

    func tint(_ r: NoopRingValues) -> Color {
        let family = NoopHeroFamily.current
        switch self {
        case .recovery: return family.dayColor(.recovery, r.recovery ?? 67)
        case .sleep: return family.dayColor(.sleep, r.sleepMinutes ?? 0)
        case .strain: return family.dayColor(.strain, r.strain ?? 0)
        case .week: return NoopHTMLColor.blue
        }
    }

    func line(_ r: NoopRingValues, day: Int) -> String {
        let lines: [String]
        switch self {
        case .recovery:
            let v = Int((r.recovery ?? 0).rounded())
            lines = [String(localized: "\(v)% recovered. That's a rare one."), String(localized: "Fully charged at \(v)%. Show it off?"), String(localized: "\(v)% — your body did its job overnight.")]
        case .sleep:
            let t = AuraShareText.duration(r.sleepMinutes ?? 0)
            lines = [String(localized: "\(t) of real sleep. Worth sharing."), String(localized: "A near-perfect night: \(t)."), String(localized: "You slept like a pro. \(t).")]
        case .strain:
            let v = noopStrainText(r.strain ?? 0)
            lines = [String(localized: "\(v) strain. You earned that."), String(localized: "Big day at \(v). Share the effort?"), String(localized: "\(v) strain — one for the record.")]
        case .week:
            lines = [String(localized: "Your week in review is ready."), String(localized: "Seven days in one card. Share your week?"), String(localized: "Your week, at a glance.")]
        }
        return lines[abs(day) % lines.count]
    }

    private var key: String { "aura.share.moment.\(rawValue)" }

    var resting: Bool {
        let last = UserDefaults.standard.double(forKey: key)
        return last > 0 && Date().timeIntervalSince1970 - last < 7 * 86_400
    }

    func rest() { UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: key) }
}

struct AuraShareMomentBanner: View {
    let rings: NoopRingValues
    let record: NoopDayRecord

    let week: AuraShareWeek?
    @State private var moment: AuraShareMoment?

    init(rings: NoopRingValues, record: NoopDayRecord, week: AuraShareWeek?) {
        self.rings = rings
        self.record = record
        self.week = week
        _moment = State(initialValue: AuraShareMoment.current(rings, weekReady: week?.isReady == true))
    }
    @State private var open = false
    @Environment(\.noopInStack) private var inStack

    var body: some View {
        Group {
            if let moment, inStack {

                NoopNoticeCard(tint: moment.tint(rings), eyebrow: "Share",
                               title: String(localized: "A day worth sharing"),
                               message: moment.line(rings, day: Calendar.current.ordinality(of: .day, in: .era, for: Date()) ?? 0),
                               decline: "Not now", accept: "Share",
                               onDecline: {
                                   moment.rest()
                                   noopWithAnimation(NoopMotion.fadeOut) { self.moment = nil }
                               },
                               onAccept: {

                                   moment.rest()
                                   AuraShareMomentPresenter.request = .build(origin: moment.origin, record: record, week: week)
                                   NotificationCenter.default.post(name: AuraShareMomentPresenter.open, object: nil)
                               }) {
                    Image(systemName: "square.and.arrow.up")
                }
            } else if let moment {
                HStack(spacing: NoopSpace.s) {
                    Circle().fill(moment.tint(rings)).frame(width: 8, height: 8)
                        .shadow(color: moment.tint(rings).opacity(0.7), radius: 4)
                    Text(moment.line(rings, day: Calendar.current.ordinality(of: .day, in: .era, for: Date()) ?? 0))
                        .font(NoopHTMLFont.sans(NoopType.footnote, weight: .medium))
                        .foregroundStyle(NoopHTMLColor.ink)
                        .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    NoopActionButton(title: "Share", size: .small, fullWidth: false) {
                        moment.rest()
                        open = true
                    }
                    Button {
                        moment.rest()
                        noopWithAnimation(NoopMotion.fadeOut) { self.moment = nil }
                    } label: {
                        Image(systemName: "xmark").font(.system(size: 12, weight: .bold))
                            .foregroundStyle(NoopHTMLColor.faint)
                            .frame(width: 28, height: 28)
                            .noopHitTarget()
                    }
                    .buttonStyle(NoopHTMLPressStyle())
                    .accessibilityLabel("Not now")
                }
                .padding(.leading, NoopSpace.m).padding(.trailing, NoopSpace.xs).padding(.vertical, NoopSpace.xs)
                .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous)
                    .strokeBorder(moment.tint(rings).opacity(0.25), lineWidth: 0.5))
                .transition(.opacity.combined(with: .scale(scale: 0.97, anchor: .top)))
                .auraShareSheet(isPresented: $open) {
                    .build(origin: moment.origin, record: record, week: week)
                }
            }
        }
        .onChange(of: rings) { _, r in
            if moment == nil { noopWithAnimation(NoopMotion.reveal) { moment = AuraShareMoment.current(r, weekReady: week?.isReady == true) } }
        }
    }
}
#endif

struct AuraShareMomentPresenter: ViewModifier {
    static let open = Notification.Name("aura.shareMoment.open")

    @MainActor static var request: AuraShareSubject?
    @State private var shown = false

    func body(content: Content) -> some View {
        content
            .onReceive(NotificationCenter.default.publisher(for: Self.open)) { _ in if Self.request != nil { shown = true } }
            .auraShareSheet(isPresented: $shown) { Self.request ?? .build(origin: .today, record: NoopDayRecord(), week: nil) }
    }
}
