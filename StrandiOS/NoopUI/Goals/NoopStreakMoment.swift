#if os(iOS)
import SwiftUI
import StrandFitness

enum NoopStreakShow: Identifiable, Equatable {

    case intro

    case day(from: Int)
    case milestone(Int)

    case chest(RewardChest)

    case nextLeg(from: Int, options: [Int])

    var id: String {
        switch self {
        case .intro: "intro"
        case let .day(from): "day-\(from)"
        case let .milestone(n): "milestone-\(n)"
        case let .chest(c): "chest-\(c.id)"
        case .nextLeg: "next-leg"
        }
    }
}

private struct NoopStreakMomentHost: ViewModifier {
    var repo: Repository
    let busy: Bool

    @ObservedObject private var store = NoopGoalsStore.shared
    @State private var shown: NoopStreakShow?

    func body(content: Content) -> some View {
        content
            .task(id: repo.refreshSeq) { await check() }
            .onReceive(NotificationCenter.default.publisher(for: NoopFitnessModel.changed)) { _ in Task { await check() } }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)) { _ in
                Task { await check() }
            }
            .onChange(of: store.streaksOn) { _, on in if on { Task { await check() } } }
            .onChange(of: busy) { _, now in if !now { Task { await check() } } }

            .onChange(of: shown) { _, now in if now == nil { Task { await check() } } }
            .fullScreenCover(item: $shown) { show in
                switch show {
                case .intro:
                    NoopStreakIntro {
                        UserDefaults.standard.set(true, forKey: NoopStreakIntro.seenKey)
                        shown = nil
                    }
                case let .day(from):
                    if let r = store.streak {
                        NoopStreakDayView(raised: r, from: from) {
                            shown = nil
                        }
                    }
                case let .milestone(n):
                    NoopStreakMilestoneView(days: n) {
                        store.markCelebrated(n)
                        shown = nil
                    }
                case let .chest(c):
                    NoopChestOpenView(chest: c) { shown = nil }
                case let .nextLeg(from, options):
                    NoopNextLegView(from: from, options: options) { shown = nil }
                }
            }
    }

    private func check() async {
        guard !busy, shown == nil, store.goalsOn else { return }
        await store.refresh(repo: repo)

        try? await Task.sleep(for: .milliseconds(600))
        guard !busy, shown == nil else { return }
        if store.streaksOn, !UserDefaults.standard.bool(forKey: NoopStreakIntro.seenKey) { shown = .intro; return }
        #if DEBUG
        if let forced = Self.debugShow() { shown = forced; return }
        #endif
        let trainedToday = store.streak?.todayCover == .trained
        if trainedToday, let n = store.pendingMilestone() { shown = .milestone(n); return }
        switch store.nextMoment() {
        case let .streakUp(from)?: shown = .day(from: from); return
        case .goalReached?: NoopHaptics.play(.goalReached)
        case .ahead?: NoopHaptics.play(.ahead)
        case .frozen?: NoopHaptics.play(.frozen)
        case nil: break
        }
        guard trainedToday else { return }
        if let chest = store.chestToPresent() { shown = .chest(chest); return }

        if let options = store.legChoice { shown = .nextLeg(from: store.reachedLeg?.target ?? 0, options: options) }
    }

    #if DEBUG
    private static var debugShown = false

    private static func debugShow() -> NoopStreakShow? {
        let args = CommandLine.arguments
        if !debugShown, args.contains("--noop-next-leg") {
            debugShown = true
            return .nextLeg(from: 7, options: StreakChallenge.options(after: 7))
        }
        guard !debugShown, args.contains("--noop-streak-day"),
              let r = NoopGoalsStore.shared.streak, r.current > 0 else { return nil }
        debugShown = true
        return .day(from: r.current - 1)
    }
    #endif
}

extension View {

    func noopStreakMoments(repo: Repository, busy: Bool) -> some View {
        modifier(NoopStreakMomentHost(repo: repo, busy: busy))
    }
}

struct NoopStreakDayView: View {

    let raised: ActivityStreak.Reading
    let from: Int
    let done: () -> Void

    @ObservedObject private var store = NoopGoalsStore.shared
    @State private var lit = false
    @State private var building = 0
    @State private var ignited = false
    @State private var rolled = false
    @State private var landed = false
    @State private var stamped = false
    @State private var told = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var reading: ActivityStreak.Reading { store.streak ?? raised }
    private var count: Int { reading.current }
    private var record: Bool { NoopGoalsText.isRecord(reading) }
    private var tint: Color { record ? NoopHTMLColor.gold : NoopHTMLColor.warm }

    var body: some View {
        ZStack {
            NoopHTMLColor.canvas.ignoresSafeArea()
            RadialGradient(colors: [tint.opacity(ignited ? (landed ? 0.30 : 0.55) : 0), .clear],
                           center: .init(x: 0.5, y: 0.34), startRadius: 8, endRadius: 400)
                .ignoresSafeArea()
                .accessibilityHidden(true)

            VStack(spacing: 0) {
                Spacer(minLength: NoopSpace.xxl)
                flame
                    .padding(.bottom, NoopSpace.m)
                NoopStreakOdometer(from: from, to: count, rolled: rolled, size: NoopType.display + 24)
                    .foregroundStyle(ignited ? NoopHTMLColor.ink : NoopHTMLColor.muted)
                    .scaleEffect(ignited && !landed && !reduceMotion ? 1.14 : 1)
                    .opacity(lit ? 1 : 0)
                Text("day streak")
                    .font(NoopHTMLFont.sans(NoopType.body, weight: .semibold))
                    .foregroundStyle(tint)
                    .opacity(landed ? 1 : 0)
                    .scaleEffect(landed || reduceMotion ? 1 : 0.9)
                    .padding(.top, 2)
                if record {
                    Text("New best")
                        .font(NoopHTMLFont.sans(NoopType.eyebrow, weight: .bold)).textCase(.uppercase).noopCapsTracking(0.8)
                        .foregroundStyle(NoopHTMLColor.canvas)
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(NoopHTMLColor.gold, in: Capsule())
                        .padding(.top, NoopSpace.s)
                        .opacity(landed ? 1 : 0)
                        .scaleEffect(landed || reduceMotion ? 1 : 0.9)
                }

                NoopStreakWeekRow(reading: reading, todayFlipped: stamped)
                    .padding(.top, NoopSpace.xxl)
                    .padding(.horizontal, NoopSpace.l)
                    .opacity(landed ? 1 : 0)
                    .offset(y: landed || reduceMotion ? 0 : 14)

                VStack(spacing: NoopSpace.m) {
                    Text(NoopGoalsText.dayLine(reading))
                        .font(NoopHTMLFont.sans(NoopType.body)).foregroundStyle(NoopHTMLColor.inkSoft)
                        .multilineTextAlignment(.center).lineSpacing(4)
                        .fixedSize(horizontal: false, vertical: true)

                    if let (leg, done) = store.legShown {
                        NoopLegBar(challenge: leg, done: done,
                                   chest: RewardChest.tier(forLeg: leg.legStart, target: leg.target),
                                   from: from, hero: true)
                            .padding(.top, NoopSpace.s)
                    } else { nextStep }
                }
                .padding(.horizontal, NoopSpace.xxl)
                .padding(.top, NoopSpace.xl)
                .opacity(told ? 1 : 0)
                .offset(y: told || reduceMotion ? 0 : 8)

                Spacer(minLength: NoopSpace.xl)
                NoopActionButton(title: "Continue") { done() }

                    .environment(\.noopAccent, .of(tint))
                    .padding(.horizontal, NoopSpace.l)
                    .opacity(told ? 1 : 0)
                    .disabled(!told)
            }
            .padding(.bottom, NoopSpace.l)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(count)-day streak. \(NoopGoalsText.dayLine(reading))")
        .task { await play() }
    }

    private var flame: some View {
        NoopStreakFlame(count: count, cover: .trained,
                        size: NoopStreakFlame.size(for: count, base: 96), breathes: landed)
            .saturation(ignited ? 1 : 0)
            .brightness(ignited ? 0 : -0.15)

            .keyframeAnimator(initialValue: Rumble(), trigger: building) { v, r in
                v.rotationEffect(.degrees(r.angle), anchor: .bottom).scaleEffect(r.scale, anchor: .bottom)
            } keyframes: { _ in
                KeyframeTrack(\.angle) {
                    for (i, a) in [-1.0, 1.5, -2.0, 2.5, -3.5, 4.0, -4.5, 5.0, -3.0, 0].enumerated() {
                        LinearKeyframe(a, duration: max(0.06, 0.15 - 0.01 * Double(i)))
                    }
                }
                KeyframeTrack(\.scale) {
                    CubicKeyframe(1.1, duration: 1.1)
                    CubicKeyframe(1.0, duration: 0.05)
                }
            }
            .scaleEffect(ignited && !landed && !reduceMotion ? 1.4 : 1, anchor: .bottom)
            .overlay { NoopIgniteSparks(fired: ignited, tint: tint) }
            .opacity(lit ? 1 : 0)
            .frame(height: 150)
    }

    private struct Rumble { var angle = 0.0; var scale = 1.0 }

    private var nextStep: some View {
        let next = ActivityStreak.nextMilestone(after: count)
        let prev = ActivityStreak.milestones.last { $0 <= count } ?? 0
        let share = Double(count - prev) / Double(max(1, next - prev))
        return VStack(spacing: 8) {
            HStack {
                Text(next - count == 1 ? String(localized: "Tomorrow is \(next) days") : String(localized: "\(next - count) more to \(next) days"))
                    .font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink)
                Spacer()
                Image(systemName: "flame.fill").font(.system(size: 12, weight: .semibold)).foregroundStyle(NoopHTMLColor.warm)
                Text("\(next)").font(NoopHTMLFont.sans(NoopType.caption, weight: .bold)).monospacedDigit()
                    .foregroundStyle(NoopHTMLColor.warm)
            }
            GeometryReader { geo in
                Capsule().fill(Color.white.opacity(0.08))
                    .overlay(alignment: .leading) {
                        Capsule().fill(LinearGradient(colors: [Color(hex: 0xFFC56B), NoopHTMLColor.warm],
                                                      startPoint: .leading, endPoint: .trailing))
                            .frame(width: max(8, geo.size.width * (told ? share : Double(max(0, count - 1 - prev)) / Double(max(1, next - prev)))))
                    }
            }
            .frame(height: 8)
        }
        .padding(14)
        .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous).strokeBorder(NoopHTMLColor.border, lineWidth: 0.5))
        .accessibilityElement(children: .combine)
    }

    private func play() async {
        if reduceMotion {
            lit = true; ignited = true; rolled = true; landed = true; stamped = true; told = true
            NoopHaptics.play(.streakUp)
            return
        }
        noopWithAnimation(NoopMotion.reveal) { lit = true }
        try? await Task.sleep(for: .milliseconds(450))
        NoopHaptics.play(.streakUp)
        building += 1
        try? await Task.sleep(for: .seconds(NoopHaptics.streakHitAt - 0.12))
        rolled = true
        try? await Task.sleep(for: .milliseconds(120))
        noopWithAnimation(.spring(duration: 0.4, bounce: 0.45)) { ignited = true }
        try? await Task.sleep(for: .milliseconds(620))
        noopWithAnimation(.spring(duration: 0.55, bounce: 0.2)) { landed = true }
        try? await Task.sleep(for: .milliseconds(450))
        NoopHaptics.play(.streakCheck)
        noopWithAnimation(.spring(duration: 0.4, bounce: 0.4)) { stamped = true }
        try? await Task.sleep(for: .milliseconds(350))
        noopWithAnimation(.smooth(duration: 0.4)) { told = true }
    }
}

private struct NoopIgniteSparks: View {
    let fired: Bool
    let tint: Color

    var body: some View {
        ZStack {
            ForEach(0..<14, id: \.self) { i in
                let angle = Double(i) / 14 * 2 * .pi + (i.isMultiple(of: 2) ? 0.15 : -0.1)
                let reach = i.isMultiple(of: 3) ? 150.0 : 105.0
                Circle()
                    .fill(i.isMultiple(of: 2) ? tint : Color(hex: 0xFFE3A8))
                    .frame(width: i.isMultiple(of: 3) ? 8 : 5)
                    .keyframeAnimator(initialValue: 0.0, trigger: fired) { v, t in
                        v.offset(x: cos(angle) * reach * t, y: sin(angle) * reach * t - 30 * t)
                            .scaleEffect(1 - 0.7 * t)
                            .opacity(t == 0 ? 0 : 1 - t)
                    } keyframes: { _ in
                        KeyframeTrack {
                            CubicKeyframe(1, duration: 0.8 + Double(i % 4) * 0.04)
                        }
                    }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

struct NoopStreakOdometer: View {
    let from: Int
    let to: Int
    let rolled: Bool
    let size: CGFloat

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let stagger = 0.08
    static let spin = 0.55

    static func duration(from: Int, to: Int) -> Double {
        let changed = columns(from: from, to: to).filter { $0.old != $0.new }.count
        return spin + stagger * Double(max(0, changed - 1))
    }

    fileprivate struct Column { let old: Int?; let new: Int; let place: Int }

    fileprivate static func columns(from: Int, to: Int) -> [Column] {
        let new = Array(String(to)).compactMap { $0.wholeNumberValue }
        let old = Array(String(from)).compactMap { $0.wholeNumberValue }
        return new.indices.map { i in
            let place = new.count - 1 - i
            let j = old.count - 1 - place
            return Column(old: j >= 0 ? old[j] : nil, new: new[i], place: place)
        }
    }

    var body: some View {
        let columns = Self.columns(from: from, to: to)
        let changedPlaces = columns.filter { $0.old != $0.new }.map(\.place).sorted()
        let height = size * 1.08
        HStack(spacing: -size * 0.04) {
            ForEach(columns, id: \.place) { c in
                let order = changedPlaces.firstIndex(of: c.place) ?? 0
                digit(c, height: height)
                    .noopAnimation(.spring(duration: Self.spin, bounce: 0.18).delay(Self.stagger * Double(order)), value: rolled)
            }
        }
        .font(NoopHTMLFont.outfit(size, weight: .light)).tracking(-4).monospacedDigit()
        .frame(height: height)
        .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.16),
                                     .init(color: .black, location: 0.84), .init(color: .clear, location: 1)],
                             startPoint: .top, endPoint: .bottom))
        .accessibilityElement().accessibilityLabel("\(rolled ? to : from)")
    }

    @ViewBuilder
    private func digit(_ c: Column, height: CGFloat) -> some View {
        if let old = c.old {

            let target = c.new >= old ? c.new : c.new + 10
            let at = rolled || reduceMotion ? target : old
            VStack(spacing: 0) {
                ForEach(0..<20, id: \.self) { n in
                    Text("\(n % 10)").frame(height: height)
                }
            }
            .fixedSize()
            .offset(y: -CGFloat(at) * height + height * 9.5)
            .frame(height: height)
            .clipped()
        } else {

            Text("\(c.new)")
                .frame(height: height)
                .offset(y: rolled || reduceMotion ? 0 : height * 0.7)
                .opacity(rolled || reduceMotion ? 1 : 0)
        }
    }
}

struct NoopStreakWeekRow: View {
    let reading: ActivityStreak.Reading
    let todayFlipped: Bool

    private var cal: Calendar { NoopGoalsStore.cal }

    private func firstDay(_ today: Date) -> Date {
        if let since = reading.since, reading.current > 0 {
            let first = cal.startOfDay(for: since)
            if let age = cal.dateComponents([.day], from: first, to: today).day, (0..<7).contains(age) { return first }
        }
        return cal.dateInterval(of: .weekOfYear, for: today)?.start ?? today
    }

    var body: some View {

        let today = reading.days.last.map { cal.startOfDay(for: $0.date) } ?? cal.startOfDay(for: Date())
        let days = (0..<7).compactMap { cal.date(byAdding: .day, value: $0, to: firstDay(today)) }
        HStack(spacing: 0) {
            ForEach(days, id: \.self) { date in
                let isToday = date == today
                VStack(spacing: 8) {
                    Text(date.formatted(.dateTime.weekday(.narrow)))
                        .font(NoopHTMLFont.sans(NoopType.eyebrow, weight: isToday ? .bold : .semibold))
                        .foregroundStyle(isToday ? NoopHTMLColor.ink : NoopHTMLColor.muted)
                    Group {
                        if isToday {
                            NoopStreakFlip(angle: todayFlipped ? 180 : 0) {
                                NoopStreakMark(day: .pending, future: false)
                            } back: {
                                NoopStreakMark(day: reading.day(date, calendar: cal), future: false, check: true)
                            }
                            .noopAnimation(.spring(duration: 0.5, bounce: 0.25), value: todayFlipped)
                        } else {
                            NoopStreakMark(day: reading.day(date, calendar: cal), future: date > today, check: true)
                        }
                    }
                    .frame(width: 34, height: 34)

                    .background(Circle().strokeBorder(Color.white.opacity(0.07), lineWidth: 1))
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement()
                .accessibilityLabel("\(date.formatted(.dateTime.weekday(.wide))), \(date > today ? String(localized: "ahead") : (reading.day(date, calendar: cal)?.label ?? String(localized: "no streak")).noopLocalized)")
            }
        }
        .padding(.vertical, 14)
        .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous).strokeBorder(NoopHTMLColor.border, lineWidth: 0.5))
    }
}

struct NoopStreakFlip<Front: View, Back: View>: View, Animatable {
    var angle: Double
    @ViewBuilder let front: Front
    @ViewBuilder let back: Back

    init(angle: Double, @ViewBuilder front: () -> Front, @ViewBuilder back: () -> Back) {
        self.angle = angle; self.front = front(); self.back = back()
    }

    nonisolated var animatableData: Double {
        get { angle }
        set { angle = newValue }
    }

    var body: some View {
        ZStack {
            if angle < 90 { front } else { back.rotation3DEffect(.degrees(180), axis: (0, 1, 0)) }
        }
        .rotation3DEffect(.degrees(angle), axis: (0, 1, 0), perspective: 0.5)
    }
}
#endif
