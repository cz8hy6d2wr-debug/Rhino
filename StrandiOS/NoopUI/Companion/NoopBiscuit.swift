#if os(iOS)
import Biscuit
import Combine
import StrandFitness
import SwiftUI

extension BiscuitReaction {

    var haptic: NoopHaptics.Kind {
        switch self {
        case .pat: .settle
        case .giggle: .giggle
        case .startle: .edge
        case .wince, .wink: .tick
        case .bounce: .plop
        case .eyeRoll, .angry: .grumble
        case .ignore: .pass
        case .squish: .squish
        }
    }

    var isPoke: Bool { self != .squish }
}

extension BiscuitColor {
    var swiftUI: Color { Color(red: red, green: green, blue: blue) }

    static func recovery(_ score: Double?) -> BiscuitColor {
        guard let score else { return .resting }
        return score >= 67 ? .goodRecovery : score < 34 ? .lowRecovery : .resting
    }
}

struct NoopBiscuitDay {
    var recovery: Double?

    var hrvDip = false
    var trainedToday = false

    var milestoneToday = false

    var streakAtRisk = false

    var streakBroke = false

    var strainOnTarget = false
    var strainPastTarget = false

    var stressHigh = false

    var vitalsOff = false

    var noHeartRate = false

    var sleepScore: Double?

    var wokeAt: Date?

    var restingHR: Double?
    var dayHR: [(ts: Int, bpm: Double)] = []

    static let grogginess: TimeInterval = 2 * 3600

    func recentHR(at now: Date) -> Double? {
        let from = Int(now.timeIntervalSince1970) - 1800, to = Int(now.timeIntervalSince1970)
        let bpm = dayHR.filter { $0.ts >= from && $0.ts <= to }.map(\.bpm)
        return bpm.isEmpty ? nil : bpm.reduce(0, +) / Double(bpm.count)
    }

    func mood(at now: Date = Date(), canSleep: Bool = false, sessionLive: Bool = false,
              calendar: Calendar = .current) -> BiscuitMood {
        let hour = calendar.component(.hour, from: now)
        let lateNight = hour >= 23 || hour < 5
        let morning = hour < 12
        if milestoneToday { return .radiant }
        if sessionLive { return .focused }
        if trainedToday { return .proud }
        if streakAtRisk, hour >= 18 { return .worried }
        if lateNight { return canSleep ? .asleep : .sleepy }
        if streakBroke, morning { return .sad }
        if strainPastTarget { return .overwhelmed }

        let groggy = wokeAt.map { now.timeIntervalSince($0) < Self.grogginess } ?? true
        if stressHigh || (groggy && vitalsOff) { return .worried }
        if groggy, let recovery, recovery < 34 { return .sleepy }
        if groggy, hrvDip { return .sleepy }
        if noHeartRate, hour >= 10 { return .skeptical }
        if let sleepScore, sleepScore >= 0.9, morning { return .delighted }
        if strainOnTarget { return .confident }

        if !groggy, let resting = restingHR, let recent = recentHR(at: now) {
            let lift = recent - resting
            if lift >= 25 { return .playful }
            if lift <= 5 { return .calm }
            return (recovery ?? 0) >= 67 ? .happy : .neutral
        }
        if let recovery, recovery >= 67 { return calendar.isDateInWeekend(now) ? .playful : .happy }

        return hour >= 20 ? .calm : .neutral
    }

    func outfits(at now: Date = Date(), sessionLive: Bool, readingData: Bool,
                 calendar: Calendar = .current) -> Set<BiscuitOutfit> {
        let hour = calendar.component(.hour, from: now)
        var outfits: Set<BiscuitOutfit> = []
        if sessionLive { outfits.insert(.coach) }
        else if milestoneToday { outfits.insert(.crown) }
        else if hour >= 22 || hour < 5 { outfits.insert(.nightcap) }
        if readingData { outfits.insert(.glasses) }
        return outfits
    }

    @MainActor
    static func current(_ record: NoopDayRecord?, goals: NoopGoalsStore = .shared) -> NoopBiscuitDay {
        var day = NoopBiscuitDay()
        if let record, record.loaded {
            day.recovery = record.rings.recovery
            if let hrv = record.vitals.first(where: { $0.key == "hrv" }) { day.hrvDip = hrv.value < hrv.low }
            if let strain = record.rings.strain, let target = record.rings.strainTarget {
                day.strainOnTarget = target.contains(strain / 100)
                day.strainPastTarget = strain / 100 > target.upperBound
            }
            day.stressHigh = record.stressLevel.map { NoopDayRecord.stressStep($0) >= 2 } ?? false
            day.vitalsOff = record.vitalsOut >= 2
            day.noHeartRate = record.dayHRPoints.isEmpty
            day.sleepScore = record.rings.sleep
            day.wokeAt = record.rest.latest?.endDate
            day.restingHR = record.vitals.first(where: { $0.key == "rhr" })?.value
            day.dayHR = record.dayHRPoints.map { ($0.ts, $0.bpm) }
        }
        if let streak = goals.streak {
            day.trainedToday = streak.todayCover == .trained
            day.milestoneToday = day.trainedToday && ActivityStreak.milestones.contains(streak.current)
            day.streakAtRisk = streak.atRisk && streak.current > 0
            if let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: Date()) {
                day.streakBroke = streak.current == 0 && streak.day(yesterday) == .missed
            }
        }
        return day
    }
}

@MainActor
final class NoopBiscuitPokes: ObservableObject {
    static let shared = NoopBiscuitPokes()
    private static let countKey = "noop.biscuit.pokes"

    @Published private(set) var count = UserDefaults.standard.integer(forKey: countKey)

    @Published private(set) var line: String?

    static let toastedAt = 500
    var toastedUnlocked: Bool { count >= Self.toastedAt }

    private static let milestones: [Int: String] = [
        10: "Ten pokes. I'm keeping count, you know.",
        25: "Twenty-five. I'm a biscuit, not a button.",
        50: "Fifty. That side is officially crumbly.",
        100: "A hundred pokes. This is going in my diary.",
        250: "Two hundred and fifty. Do you poke your toaster too?",
        toastedAt: "Five hundred. Fine. You've earned my toasted coat — it's in Svea settings.",
        1000: "A thousand. I give up. We're friends now."
    ]

    private var lineTask: Task<Void, Never>?

    func poked() {
        count += 1
        UserDefaults.standard.set(count, forKey: Self.countKey)
        guard let said = Self.milestones[count] else { return }
        line = said
        NoopBiscuitStyle.play(.milestone)
        lineTask?.cancel()
        lineTask = Task {
            try? await Task.sleep(for: .seconds(5))
            guard !Task.isCancelled else { return }
            line = nil
        }
    }

    func coat(recovery: Double?) -> BiscuitColor {
        NoopBiscuitStyle.shared.coatColor(recovery: recovery)
    }
}

enum NoopAISwitches {
    static let companionKey = "noop.ai.companion"
    static let biscuitKey = "noop.ai.biscuit"

    static var companionOn: Bool { UserDefaults.standard.bool(forKey: companionKey) }
    static var biscuitOn: Bool { companionOn && UserDefaults.standard.bool(forKey: biscuitKey) }

    static func settle(hasProvider: Bool) {
        guard UserDefaults.standard.object(forKey: companionKey) == nil else { return }
        UserDefaults.standard.set(hasProvider, forKey: companionKey)
    }
}

@MainActor
final class NoopBiscuitFlight: ObservableObject {
    static let shared = NoopBiscuitFlight()

    struct Trip: Identifiable {
        let id = UUID()
        let from: CGRect, to: CGRect
        let mood: BiscuitMood, outfits: Set<BiscuitOutfit>, color: BiscuitColor

        var jumping = false
    }

    struct Dust: Identifiable {
        let id = UUID()
        let at: CGRect
    }

    @Published var trip: Trip?

    @Published var dust: Dust?

    var origin = CGRect.zero
    var slot = CGRect.zero
}

private struct NoopBiscuitFlightOrigin: ViewModifier {
    @ObservedObject private var flight = NoopBiscuitFlight.shared

    func body(content: Content) -> some View {
        content
            .opacity(flight.trip == nil ? 1 : 0)

            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { flight.origin = $0 }
    }
}

extension View {

    func noopBiscuitFlightOrigin() -> some View { modifier(NoopBiscuitFlightOrigin()) }
}

struct NoopBiscuitFlightLayer: View {
    @ObservedObject private var flight = NoopBiscuitFlight.shared

    var body: some View {
        ZStack {
            if let trip = flight.trip {
                NoopBiscuitFlyer(trip: trip) { flight.trip = nil }.id(trip.id)
            }
            if let dust = flight.dust {
                NoopBiscuitDust(at: dust.at) { flight.dust = nil }.id(dust.id)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}

private struct NoopBiscuitFlyer: View {
    let trip: NoopBiscuitFlight.Trip
    let landed: () -> Void
    @State private var progress: CGFloat = 0

    private static let drawn: CGFloat = 140

    var body: some View {
        BiscuitStillView(mood: trip.mood, outfits: trip.outfits, bodyColor: trip.color, eyes: NoopBiscuitStyle.shared.eyes)
            .frame(width: Self.drawn, height: Self.drawn)
            .drawingGroup()
            .modifier(NoopBiscuitFlightPath(progress: progress, from: trip.from, to: trip.to, drawn: Self.drawn, jumping: trip.jumping))
            .onAppear {
                if trip.jumping {

                    NoopBiscuitStyle.play(.perch, after: NoopBiscuitHop.contact)
                    withAnimation(.linear(duration: NoopBiscuitHop.total)) { progress = 1 } completion: { landed() }
                } else {

                    withAnimation(.timingCurve(0.55, 0, 0.95, 0.65, duration: 0.44)) { progress = 1 } completion: { landed() }
                }
            }
    }
}

private struct NoopBiscuitFlightPath: ViewModifier, Animatable {
    var progress: CGFloat
    let from: CGRect, to: CGRect, drawn: CGFloat
    let jumping: Bool

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    @ViewBuilder
    func body(content: Content) -> some View {
        if jumping {
            let hop = NoopBiscuitHop(progress: progress, from: from, to: to)
            content
                .scaleEffect(x: hop.scaleX, y: hop.scaleY, anchor: .bottom)
                .scaleEffect((from.width + (to.width - from.width) * hop.across) / drawn)
                .position(hop.center)
        } else {
            let speed = progress * progress
            content
                .scaleEffect(x: 1 - 0.1 * speed, y: 1 + 0.2 * speed)
                .scaleEffect((from.width + (to.width - from.width) * progress) / drawn)
                .rotationEffect(.degrees(-5 * progress))
                .position(x: from.midX + (to.midX - from.midX) * progress,
                          y: from.midY + (to.midY - from.midY) * progress)
        }
    }
}

struct NoopBiscuitHop {
    static let rise: Double = 0.36, fall: Double = 0.18, squash: Double = 0.05
    static var contact: Double { rise + fall }
    static var total: Double { rise + fall + squash }

    static let overshoot: CGFloat = 40

    static let flatX: CGFloat = 0.2, flatY: CGFloat = 0.22

    let center: CGPoint
    let across: CGFloat
    let scaleX: CGFloat, scaleY: CGFloat

    init(progress: CGFloat, from: CGRect, to: CGRect) {
        let t = Double(progress) * Self.total
        let apex = to.midY - Self.overshoot
        across = CGFloat(min(t / Self.contact, 1))
        let x = from.midX + (to.midX - from.midX) * across
        if t < Self.rise {

            let u = CGFloat(t / Self.rise), left = (1 - u) * (1 - u)
            center = CGPoint(x: x, y: from.midY + (apex - from.midY) * (1 - left))
            scaleX = 1 - 0.1 * left; scaleY = 1 + 0.2 * left
        } else if t < Self.contact {

            let v = CGFloat((t - Self.rise) / Self.fall)
            center = CGPoint(x: x, y: apex + (to.midY - apex) * v * v)
            scaleX = 1 - 0.05 * v; scaleY = 1 + 0.1 * v
        } else {

            let w = CGFloat(min((t - Self.contact) / Self.squash, 1))
            center = CGPoint(x: x, y: to.midY)
            scaleX = 1 + Self.flatX * w; scaleY = 1 - Self.flatY * w
        }
    }
}

private struct NoopBiscuitDust: View {
    let at: CGRect
    let done: () -> Void
    @State private var progress: CGFloat = 0

    private static let puffs: [(x: CGFloat, reach: CGFloat, rise: CGFloat, size: CGFloat)] = [
        (-1, 50, 7, 22), (-1, 34, 17, 18), (-1, 20, 4, 14), (-1, 62, 15, 12),
        (1, 52, 9, 21), (1, 36, 18, 17), (1, 22, 3, 14), (1, 64, 12, 12)
    ]

    var body: some View {
        ZStack {
            ForEach(Self.puffs.indices, id: \.self) { index in
                let puff = Self.puffs[index]
                Circle()
                    .fill(NoopHTMLColor.inkSoft)
                    .frame(width: puff.size, height: puff.size)
                    .scaleEffect(0.45 + progress)
                    .blur(radius: 2 + 4 * progress)
                    .opacity(0.85 * (1 - progress) * (1 - progress))
                    .offset(x: puff.x * puff.reach * progress, y: -puff.rise * progress)
            }
        }
        .position(x: at.midX, y: at.maxY - 8)
        .onAppear {
            withAnimation(.easeOut(duration: 0.75)) { progress = 1 } completion: { done() }
        }
    }
}

private struct NoopBiscuitTremble: ViewModifier, Animatable {
    var progress: CGFloat

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        let t = progress.truncatingRemainder(dividingBy: 1)
        return content.offset(x: 2.2 * sin(.pi * t) * sin(2 * .pi * 15 * t))
    }
}

struct NoopTabBiscuit: View {
    var navigation: NoopNavigation
    @ObservedObject private var flight = NoopBiscuitFlight.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var biscuit = BiscuitController(mood: .calm, frugal: true, framing: .head)
    @ObservedObject private var pokes = NoopBiscuitPokes.shared
    @ObservedObject private var style = NoopBiscuitStyle.shared
    @Environment(\.auraDayStore) private var dayStore
    @Environment(\.noopLiveBarInset) private var liveBarInset

    @State private var coat = BiscuitColor.resting
    @State private var glow = BiscuitColor.resting

    @State private var pull = CGSize.zero
    @State private var nudge = CGSize.zero
    @State private var scrollSettle: Task<Void, Never>?

    @State private var squash: CGFloat = 0
    @State private var hunch: CGFloat = 0
    @State private var tremble: CGFloat = 0

    @State private var tantrum: Task<Void, Never>? { didSet { tantrumSince = Date() } }
    @State private var tantrumSince = Date.distantPast

    private static let tantrumLimit: TimeInterval = 8

    @Environment(\.scenePhase) private var scenePhase
    @State private var roamX: CGFloat = 0
    @State private var glideTilt: Double = 0
    @State private var lie: CGFloat = 0
    @State private var spin: Double = 0
    @State private var peekTilt: Double = 0
    @State private var bumpSide: CGFloat = 1
    @State private var bumpSquash: CGFloat = 0
    @State private var syncHop: CGFloat = 0

    @State private var sleeping = false
    @State private var breath: CGFloat = 0
    @State private var rest = Rest.awake
    @State private var roaming = false

    @State private var rouse = 0
    @State private var roamer = NoopBiscuitRoamer()
    @State private var lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
    @State private var bubble: String?
    @State private var bubbleTask: Task<Void, Never>?
    enum Rest { case awake, lying, dozing }

    private static let roamReach: CGFloat = 28

    private static let lieDrop: CGFloat = 12

    private var onSvea: Bool { navigation.route.act == .svea }
    private var covered: Bool { navigation.addSheetPresented || navigation.overlay != nil }

    private var mayRoam: Bool {
        !reduceMotion && !lowPower && scenePhase == .active && !onSvea && !covered
            && tantrum == nil && flight.trip == nil
    }

    private static let area = CGSize(width: 104, height: 78)
    private static let reach = CGSize(width: 22, height: 12)

    var body: some View {
        ZStack {

            NoopBiscuitGlow(color: glow.swiftUI)
                .offset(y: 12)
                .opacity(onSvea ? 0 : 1)
                .animation(.smooth(duration: 0.5), value: onSvea)
                .animation(.smooth(duration: 0.6), value: glow)
                .allowsHitTesting(false)
            biscuitView
                .opacity(flight.trip == nil ? 1 : 0)
                .overlay(alignment: .bottom) {

                    if let bubble, !onSvea {
                        NoopBiscuitThought(text: bubble)
                            .fixedSize()
                            .padding(.bottom, 56 - 20 * lie)
                            .onTapGesture { hush() }
                            .transition(reduceMotion ? .opacity : .asymmetric(
                                insertion: .identity,
                                removal: .modifier(active: NoopFogFade(amount: 1), identity: NoopFogFade(amount: 0))))
                    }
                }
                .offset(x: pull.width + nudge.width + roamX, y: pull.height + nudge.height)
        }
        .frame(width: Self.area.width, height: Self.area.height)
        .overlay {

            if onSvea {
                NoopIconButton(systemImage: "chevron.down", label: "Close Svea", action: goHome)
                    .offset(y: 8)
                    .transition(.opacity.combined(with: .scale(scale: 0.92)))
            }
        }
        .animation(.smooth(duration: 0.25), value: onSvea)

        .offset(y: -8)
    }

    private func goHome() {
        NoopBiscuitStyle.play(.settle)
        let from = flight.origin
        if !reduceMotion, from != .zero, flight.slot != .zero {
            tantrum?.cancel()
            tantrum = Task {}
            biscuit.mood = .surprised
            flight.trip = .init(from: from, to: flight.slot, mood: .surprised, outfits: biscuit.outfits, color: coat)
        }
        navigation.closeSvea()
    }

    private func jump() {
        tantrum?.cancel()
        guard !reduceMotion, flight.slot != .zero else {
            NoopBiscuitStyle.play(.settle)
            navigation.reset(to: .coach)
            navigation.askFocusRequest += 1
            return
        }
        tantrum = Task { @MainActor in
            NoopBiscuitStyle.play(.crouch)
            biscuit.mood = .focused
            withAnimation(.easeOut(duration: 0.34)) { squash = 0.72 }
            withAnimation(.linear(duration: 0.34)) { tremble += 1 }
            try? await Task.sleep(for: .seconds(0.34))
            guard !Task.isCancelled else { return }

            let width = UIScreen.main.bounds.width
            let top = flight.origin != .zero ? flight.origin : CGRect(x: width / 2 - 66, y: 70, width: 132, height: 132)
            NoopBiscuitStyle.play(.lift)
            flight.dust = .init(at: flight.slot)
            flight.trip = .init(from: flight.slot, to: top, mood: .delighted, outfits: biscuit.outfits, color: coat, jumping: true)
            squash = 0
            navigation.reset(to: .coach)
            tantrum = nil
            dress()
        }
    }

    private func landed() {
        NoopBiscuitStyle.play(.land)
        flight.dust = .init(at: flight.slot)
        tantrum?.cancel()
        tantrum = Task { @MainActor in
            squash = 1
            withAnimation(.spring(duration: 0.42, bounce: 0.5)) { squash = 0 }
            try? await Task.sleep(for: .seconds(0.42))
            guard !Task.isCancelled else { return }
            biscuit.mood = .overwhelmed
            biscuit.play(.shake)
            try? await Task.sleep(for: .seconds(1.05))
            guard !Task.isCancelled else { return }
            biscuit.mood = .angry
            withAnimation(.spring(duration: 0.28, bounce: 0.1)) { hunch = 1 }
            try? await Task.sleep(for: .seconds(0.3))
            guard !Task.isCancelled else { return }
            NoopBiscuitStyle.play(.grumble)
            withAnimation(.linear(duration: 1.5)) { tremble += 1 }
            try? await Task.sleep(for: .seconds(2.3))
            guard !Task.isCancelled else { return }
            withAnimation(.smooth(duration: 0.5)) { hunch = 0 }
            tantrum = nil
            dress()
        }
    }

    private static func resisted(_ travel: CGSize) -> CGSize {
        func ease(_ x: CGFloat, _ limit: CGFloat) -> CGFloat { limit * tanh(x / limit) }
        return CGSize(width: ease(travel.width, reach.width), height: ease(travel.height, reach.height))
    }

    private func lean(_ offset: CGSize) {
        withAnimation(.spring(duration: 0.35, bounce: 0.2)) { nudge = offset } completion: {
            withAnimation(.smooth(duration: 0.6)) { nudge = .zero }
        }
    }

    private var biscuitView: some View {
        BiscuitView(controller: biscuit, label: "Add",
                    onTap: { roused(); navigation.plus() },
                    onLongPress: { roused(); jump() },
                    onDrag: { travel in
                        roused()
                        if let travel {
                            withAnimation(.interactiveSpring(duration: 0.18)) { pull = Self.resisted(travel) }
                        } else {
                            withAnimation(.spring(duration: 0.5, bounce: 0.35)) { pull = .zero }
                        }
                    })
            .frame(width: 66, height: 66)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { flight.slot = $0 }
            .scaleEffect(x: 1 + 0.3 * squash + 0.05 * hunch, y: 1 - 0.34 * squash - 0.09 * hunch, anchor: .bottom)
            .offset(y: 3 * hunch)
            .modifier(NoopBiscuitTremble(progress: tremble))
            .scaleEffect(x: 1 + 0.22 * lie, y: 1 - 0.3 * lie, anchor: .bottom)
            .offset(y: Self.lieDrop * lie)
            .rotationEffect(.degrees(spin))
            .rotationEffect(.degrees(peekTilt), anchor: .bottom)
            .rotationEffect(.degrees(glideTilt))
            .scaleEffect(x: 1 - 0.18 * bumpSquash, y: 1 + 0.08 * bumpSquash, anchor: bumpSide > 0 ? .trailing : .leading)
            .offset(y: -16 * syncHop)
            .scaleEffect(x: 1 + 0.03 * breath, y: 1 + 0.06 * breath, anchor: .bottom)
            .onChange(of: flight.trip == nil) { _, down in

                if down, !onSvea { landed() }
            }

            .allowsHitTesting(!onSvea)
            .accessibilityHidden(onSvea)
            .biscuitReactions(biscuit)
            .accessibilityHint("Hold to talk to Svea")
            .task(id: style.revision) { dress() }
            .onReceive(Publishers.Merge(
                (dayStore?.$record.map { _ in () }.eraseToAnyPublisher() ?? Empty().eraseToAnyPublisher()),
                NoopGoalsStore.shared.$streak.map { _ in () }.eraseToAnyPublisher()
            )) { _ in
                let wasMilestone = biscuit.outfits.contains(.crown)
                dress()
                if biscuit.outfits.contains(.crown), !wasMilestone { biscuit.play(.celebrate) }
            }
            .onChange(of: liveBarInset) { _, _ in dress() }
            .task(id: "\(mayRoam)-\(rouse)") { await roam() }
            .task(id: sleeping && mayBreathe) { await breathe() }
            .background(NoopBiscuitSyncWatch { synced() })
            .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange).receive(on: DispatchQueue.main)) { _ in
                lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { greetIfDue() }
            }
            .onChange(of: navigation.route.act == .svea, initial: true) { _, onSvea in
                if onSvea { hush() }
                if biscuit.visible == onSvea { biscuit.play(onSvea ? .hide : .appear) }
                if onSvea, tantrum != nil {
                    tantrum?.cancel()
                    tantrum = nil
                    hunch = 0
                    dress()
                }
            }

            .task {
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(60))
                    dress()
                    greetIfDue()
                }
            }

            .onChange(of: navigation.selectedTab) { old, new in
                guard old != new else { return }
                roused()
                let left = [.today, .trends].contains(new)
                biscuit.play(left ? .lookLeft : .lookRight)
                lean(CGSize(width: left ? -10 : 10, height: 0))
            }
            .onChange(of: navigation.logRevision) { _, _ in roused(); biscuit.play(.bounce) }
            .onChange(of: navigation.journalRevision) { _, _ in roused(); biscuit.play(.nod) }
            .onChange(of: navigation.journalCompleted) { _, _ in biscuit.play(.celebrate) }

            .onChange(of: navigation.addSheetPresented || navigation.overlay != nil, initial: true) { _, covered in
                biscuit.isPaused = covered
            }
            .task {
                try? await Task.sleep(for: .seconds(1.5))
                greetIfDue()
                #if DEBUG
                if ProcessInfo.processInfo.arguments.contains("--biscuit-showcase") { await showcase() }
                #endif
            }
            .onAppear {
                biscuit.actsOnItsOwn = true
                NoopTabBarScroll.shared.onScroll = { [weak biscuit] delta in
                    roused()
                    biscuit?.reactToScroll(delta: delta)

                    let lift = max(-6, min(6, nudge.height * 0.7 - delta * 0.4))
                    withAnimation(.interactiveSpring(duration: 0.25)) { nudge.height = lift }
                    scrollSettle?.cancel()
                    scrollSettle = Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(220))
                        guard !Task.isCancelled else { return }
                        withAnimation(.spring(duration: 0.5, bounce: 0.25)) { nudge.height = 0 }
                    }
                }
            }
    }

    private var mayBreathe: Bool {
        !reduceMotion && !lowPower && scenePhase == .active && !onSvea && !covered
    }

    private func breathe() async {
        guard sleeping, mayBreathe else {
            if breath != 0 { withAnimation(.smooth(duration: 0.6)) { breath = 0 } }
            return
        }
        while !Task.isCancelled {
            withAnimation(.easeInOut(duration: 1.8)) { breath = 1 }
            try? await Task.sleep(for: .seconds(1.8))
            withAnimation(.easeInOut(duration: 2.4)) { breath = 0 }
            try? await Task.sleep(for: .seconds(3.4))
        }
        withAnimation(.smooth(duration: 0.6)) { breath = 0 }
    }

    private func restMood(_ day: BiscuitMood) -> BiscuitMood {
        switch rest {
        case .awake: day
        case .lying: day == .asleep ? .asleep : .sleepy
        case .dozing: .asleep
        }
    }

    private func roused() {
        roamer.touched = Date()
        roamer.planner.answered()
        guard roaming || rest != .awake || roamX != 0 || lie != 0 else { return }
        let wasDown = rest != .awake
        rest = .awake
        roaming = false
        rouse &+= 1
        withAnimation(.spring(duration: 0.45, bounce: 0.35)) {
            roamX = 0; lie = 0; peekTilt = 0; glideTilt = 0; bumpSquash = 0
            spin = (spin / 360).rounded() * 360
        }
        if wasDown {
            biscuit.play(.startle)
            dress()
        }
    }

    private func roam() async {
        guard mayRoam else {

            if roaming {
                roaming = false
                withAnimation(.smooth(duration: 0.4)) {
                    roamX = 0; peekTilt = 0; glideTilt = 0; bumpSquash = 0
                    spin = (spin / 360).rounded() * 360
                }
            }
            return
        }
        while !Task.isCancelled, rest != .dozing {
            do {
                try await Task.sleep(for: .seconds(roamer.planner.wait(liveliness: style.liveliness)))

                guard Date().timeIntervalSince(roamer.touched) > 8,
                      let action = roamer.planner.next(mood: biscuit.mood, lying: rest == .lying) else { continue }
                roaming = true
                try await perform(action)
                roaming = false
            } catch {
                return
            }
        }
    }

    private func perform(_ action: BiscuitRoamAction) async throws {
        let reach = Self.roamReach
        let side: CGFloat = Bool.random() ? 1 : -1
        switch action {
        case .wander:
            let slow = [.sad, .embarrassed].contains(biscuit.mood)
            let speed: CGFloat = slow ? 14 : 26
            try await glide(to: side * CGFloat.random(in: 12...reach), speed: speed)
            biscuit.play(.lookAround)
            try await pause(2.6)
            try await glide(to: 0, speed: speed)
        case .sway:

            for (index, toward) in [CGFloat(-1), 1, -1, 1].enumerated() {
                let width = reach * (0.45 + 0.15 * CGFloat(index))
                withAnimation(.smooth(duration: 0.3)) { glideTilt = Double(toward) * 13 }
                biscuit.play(toward < 0 ? .lookLeft : .lookRight)
                try await pause(0.22)
                withAnimation(.smooth(duration: 0.55)) { roamX = toward * width }
                try await pause(0.55)
            }

            withAnimation(.smooth(duration: 0.35)) { roamX = 0; glideTilt = -16 }
            try await pause(0.35)
            withAnimation(.spring(duration: 1.1, bounce: 0.65)) { glideTilt = 0 }
            biscuit.play(.startle)
            try await pause(1.1)
        case .pace:
            for end in [-reach, reach, -reach, reach] { try await glide(to: end, speed: 60) }
            try await glide(to: 0, speed: 60)
            biscuit.play(.sigh)
        case .peekLeft, .peekRight:
            let toward: CGFloat = action == .peekLeft ? -1 : 1
            try await glide(to: toward * reach, speed: 30)
            withAnimation(.spring(duration: 0.4, bounce: 0.2)) { peekTilt = Double(toward) * 12 }
            biscuit.play(.peek)
            try await pause(2.4)
            withAnimation(.spring(duration: 0.4, bounce: 0)) { peekTilt = 0 }
            try await glide(to: 0, speed: 30)
        case .roll:
            try await glide(to: -side * reach, speed: 30)
            withAnimation(.easeInOut(duration: 1.1)) { roamX = side * reach; spin += Double(side) * 360 }
            try await pause(1.1)
            biscuit.play(.shake)
            try await pause(0.8)
            try await glide(to: 0, speed: 26)
        case .bump:
            bumpSide = side
            withAnimation(.easeIn(duration: 0.4)) { roamX = side * reach }
            try await pause(0.4)
            withAnimation(.spring(duration: 0.12, bounce: 0)) { bumpSquash = 1 }
            biscuit.play(.startle)
            try await pause(0.12)
            withAnimation(.spring(duration: 0.5, bounce: 0.5)) { bumpSquash = 0; roamX = side * (reach - 14) }
            try await pause(0.5)
            biscuit.play(.shake)
            try await pause(1)
            try await glide(to: 0, speed: 22)
        case .lieDown:

            try await glide(to: side * reach, speed: 20)
            biscuit.play(.yawn)
            try await pause(1.2)
            withAnimation(.spring(duration: 0.8, bounce: 0.12)) { lie = 1 }
            rest = .lying
            dress()
            if style.talk == .chatty { say(NoopBiscuitTalk.napping) }
        case .doze:
            rest = .dozing
            dress()
        }
    }

    private func glide(to x: CGFloat, speed: CGFloat) async throws {
        let distance = abs(x - roamX)
        guard distance > 0.5 else { return }
        let seconds = max(0.5, Double(distance / speed))
        let toward: Double = x < roamX ? -1 : 1
        biscuit.play(toward < 0 ? .lookLeft : .lookRight)
        withAnimation(.smooth(duration: seconds)) { roamX = x }
        withAnimation(.smooth(duration: seconds * 0.4)) { glideTilt = toward * 7 }
        try await pause(seconds * 0.5)
        withAnimation(.smooth(duration: seconds * 0.7)) { glideTilt = 0 }
        try await pause(seconds * 0.5)
    }

    private func pause(_ seconds: Double) async throws {
        try await Task.sleep(for: .seconds(seconds))
    }

    private func say(_ line: String, for seconds: Double = 5) {
        guard !onSvea else { return }
        bubbleTask?.cancel()
        withAnimation(.spring(duration: 0.35, bounce: 0.2)) { bubble = line }
        AccessibilityNotification.Announcement(line).post()
        bubbleTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            hush()
        }
    }

    private func hush() {
        bubbleTask?.cancel()
        guard bubble != nil else { return }
        withAnimation(.smooth(duration: 0.5)) { bubble = nil }
    }

    private func greetIfDue(at now: Date = Date()) {
        guard style.talk != .quiet, !onSvea, !covered, scenePhase == .active, tantrum == nil, bubble == nil,
              let record = dayStore?.record, record.loaded else { return }
        let today = NoopBiscuitTalk.dayKey(now)
        let hour = Calendar.current.component(.hour, from: now)
        if (5..<12).contains(hour), NoopBiscuitTalk.lastMorning != today {
            NoopBiscuitTalk.lastMorning = today
            roused()
            biscuit.play(.wave)
            say(NoopBiscuitTalk.morning(recovery: record.rings.recovery))
            return
        }
        guard NoopBiscuitTalk.lastEvening != today,
              let plan = NoopTodayTileSheet.bedtimePlan(day: record) else { return }
        let minute = Calendar.current.component(.hour, from: now) * 60 + Calendar.current.component(.minute, from: now)
        let until = ((plan.bed - minute) % 1440 + 1440) % 1440
        guard until > 0, until <= 45,
              let bed = Calendar.current.date(bySettingHour: plan.bed / 60, minute: plan.bed % 60, second: 0, of: now) else { return }
        NoopBiscuitTalk.lastEvening = today
        roused()
        biscuit.play(.yawn)
        say(NoopBiscuitTalk.evening(bed: bed))
    }

    private func synced() {
        guard !onSvea, !covered, scenePhase == .active, tantrum == nil else { return }
        roused()
        biscuit.play(.bounce)
        if !reduceMotion {
            withAnimation(.spring(duration: 0.26, bounce: 0)) { syncHop = 1 } completion: {
                withAnimation(.spring(duration: 0.45, bounce: 0.45)) { syncHop = 0 }
            }
        }
        if style.talk == .chatty { say(NoopBiscuitTalk.synced, for: 3) }
    }

    #if DEBUG

    private func showcase() async {
        func step(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }
        rouse &+= 1
        await step(1)
        biscuit.play(.wave)
        say(NoopBiscuitTalk.morning(recovery: dayStore?.record.rings.recovery), for: 3.5)
        await step(4.5)
        for action in [BiscuitRoamAction.wander, .sway, .pace, .peekLeft, .peekRight, .roll, .bump] {
            roaming = true
            try? await perform(action)
            roaming = false
            await step(1.2)
        }
        synced()
        say(NoopBiscuitTalk.synced, for: 2.5)
        await step(3)
        biscuit.play(.yawn)
        say(NoopBiscuitTalk.evening(bed: Date().addingTimeInterval(1800)), for: 3.5)
        await step(4.5)
        roaming = true
        try? await perform(.lieDown)
        roaming = false
        await step(4)
        try? await perform(.doze)
    }
    #endif

    private func dress() {
        if let held = tantrum, held.isCancelled || Date().timeIntervalSince(tantrumSince) > Self.tantrumLimit {
            held.cancel()
            tantrum = nil
            withAnimation(.smooth(duration: 0.5)) { hunch = 0; squash = 0 }
        }
        let day = NoopBiscuitDay.current(dayStore?.record)
        let mood = tantrum == nil ? restMood(day.mood(canSleep: true, sessionLive: liveBarInset > 0)) : biscuit.mood
        let outfits = style.outfits(day.outfits(sessionLive: liveBarInset > 0, readingData: false))
        let recovery = dayStore?.record.rings.recovery
        let coat = style.coatColor(recovery: recovery)

        if biscuit.mood != mood { biscuit.mood = mood }
        if sleeping != (mood == .asleep) { sleeping = mood == .asleep }
        if biscuit.outfits != outfits { biscuit.outfits = outfits }
        if biscuit.bodyColor != coat { biscuit.bodyColor = coat; self.coat = coat }
        let glow = style.glowColor(recovery: recovery)
        if self.glow != glow { self.glow = glow }
        style.apply(to: biscuit)
    }
}

extension View {

    func biscuitReactions(_ biscuit: BiscuitController) -> some View {
        onAppear {
            biscuit.onReaction = { reaction in
                NoopBiscuitStyle.play(reaction.haptic)
                if reaction.isPoke { NoopBiscuitPokes.shared.poked() }
            }
        }
    }
}
#endif
