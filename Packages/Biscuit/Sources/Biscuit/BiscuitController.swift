import SwiftUI

@MainActor
public final class BiscuitController: ObservableObject {

    @Published public var mood: BiscuitMood { didSet { if mood != oldValue { stirred(); moodArrived() } } }
    @Published public var outfits: Set<BiscuitOutfit> { didSet { previousOutfits = oldValue; outfitStart = now; if outfits != oldValue { stirred() } } }
    @Published public var bodyColor: BiscuitColor { didSet { previousColor = oldValue; colorStart = now; if bodyColor != oldValue { stirred() } } }
    @Published public var isGhost = false { didSet { ghostStart = now; if isGhost != oldValue { stirred() } } }
    @Published public var eyeStyle: BiscuitEyeStyle = .biscuit { didSet { if eyeStyle != oldValue { stirred() } } }
    @Published public var cloudMotion = true
    @Published public var floats = true
    @Published public var looksAround = true

    public var actsOnItsOwn: Bool {
        get { scheduler.acts }
        set { scheduler.acts = newValue }
    }

    public var temper: BiscuitTemper {
        get { touch.temper }
        set { touch.temper = newValue }
    }

    public var liveliness: BiscuitLiveliness {
        get { BiscuitLiveliness(pace: scheduler.actPace) }
        set { scheduler.actPace = newValue.pace }
    }
    @Published public var visible = true { didSet { visibilityStart = now; if visible != oldValue { stirred() } } }

    public let frugal: Bool

    public let framing: BiscuitFraming

    @Published public private(set) var stir = 0
    @Published public var isPaused = false {
        didSet {
            if isPaused && !oldValue { pausedAt = clock() }
            if !isPaused && oldValue, let pausedAt {
                let delta = clock().timeIntervalSince(pausedAt)
                origin = origin.addingTimeInterval(delta)
                ghostStart = ghostStart.addingTimeInterval(delta)
                shownStart = shownStart.addingTimeInterval(delta)
                outfitStart = outfitStart.addingTimeInterval(delta)
                colorStart = colorStart.addingTimeInterval(delta)
                visibilityStart = visibilityStart.addingTimeInterval(delta)
                if var active = request { active.started = active.started.addingTimeInterval(delta); request = active }
                self.pausedAt = nil
            }
        }
    }
    @Published public private(set) var lastAnimation: BiscuitAnimation = .idle
    private var ghostStart = Date.distantPast

    private var shownMood: BiscuitMood
    private var shownPrevious: BiscuitMood
    private var shownStart = Date.distantPast

    private var moodPoses: [BiscuitMood: [VectorObject]] = [:]
    private var previousOutfits: Set<BiscuitOutfit>
    private var previousColor: BiscuitColor
    private var outfitStart = Date.distantPast
    private var colorStart = Date.distantPast
    private var visibilityStart = Date()
    private var origin = Date()
    private var pausedAt: Date?
    private var request: Request?

    private var interrupted: (request: Request, at: Date)?
    private var touch = BiscuitTouchLayer()

    public var onReaction: ((BiscuitReaction) -> Void)?
    private var scheduler: BiscuitBehaviorScheduler
    private let clock: () -> Date

    private var scrollTravel = 0.0
    private var scrollDirection = 0.0
    private var lastScrollAt = Date.distantPast

    private var bloomStart = Date.distantPast

    private(set) var debugScrollReactions = 0
    private var now: Date { pausedAt ?? clock() }
    private struct Request {
        let name: String
        var started: Date
        func age(at date: Date) -> Double { max(0,date.timeIntervalSince(started)) }
    }

    public init(mood: BiscuitMood = .neutral, outfits: Set<BiscuitOutfit> = [], bodyColor: BiscuitColor = .resting,
                appearsOnStart: Bool = true, frugal: Bool = false, framing: BiscuitFraming = .body,
                behaviorSeed: UInt64? = nil, clock: @escaping () -> Date = Date.init) {
        self.clock = clock
        self.frugal = frugal
        self.framing = framing
        scheduler = BiscuitBehaviorScheduler(seed: behaviorSeed ?? UInt64.random(in: .min ... .max))
        scheduler.breathsOnly = frugal
        origin = clock(); visibilityStart = origin
        self.mood = mood; shownMood = mood; shownPrevious = mood
        self.outfits = outfits; previousOutfits = outfits
        self.bodyColor = bodyColor; previousColor = bodyColor
        if !appearsOnStart { visibilityStart = .distantPast }

        if frugal { cloudMotion = false }
    }
    public func play(_ animation: BiscuitAnimation) {
        defer { stirred() }
        let date = now
        lastAnimation = animation
        let duration = (try? BiscuitScene.result.get()).flatMap { $0.seconds(of: animation.rawValue) } ?? 0.8
        scheduler.noteInteraction(at:max(0,date.timeIntervalSince(origin)), until:max(0,date.timeIntervalSince(origin))+duration+0.8)
        switch animation {
        case .appear: visible = true; visibilityStart = date
        case .hide: visible = false; visibilityStart = date
        case .idle: request = nil; floats = true
        default:
            if let active = request { interrupted = (active, date) }
            request = Request(name:animation.rawValue,started:date)
        }
    }

    public func touchBegan(at point: CGPoint, in size: CGSize) {
        bloomStart = now
        guard let (u, v) = bodyOffset(point, in: size) else { return }
        touch.began(u: u, v: v, at: now)
        noteInteraction(seconds: 1.2)
        stirred()
    }

    public func touchMoved(to point: CGPoint, in size: CGSize) {
        guard touch.isActive, let (u, v) = bodyOffset(point, in: size) else { return }
        touch.moved(u: u, v: v)
    }

    public func touchEnded(cancelled: Bool = false) {
        let (reaction, clip) = touch.ended(at: now, tapped: !cancelled)
        if let clip { play(clip) }
        if let reaction { onReaction?(reaction) }
        noteInteraction(seconds: 1.6)
        stirred()
    }

    public func poke() {
        touchBegan(at: CGPoint(x: 1, y: 0.55), in: CGSize(width: 1, height: 1))
        touchEnded()
    }

    private func bodyOffset(_ point: CGPoint, in size: CGSize) -> (Double, Double)? {
        let scale = min(size.width, size.height) / 320 * framing.zoom
        guard scale > 0 else { return nil }
        let x = (point.x - size.width / 2) / scale
        let y = (point.y - size.height / 2) / scale - 8
        return (Double(x) / 90, Double(y) / 80)
    }

    private func stirred() { stir &+= 1 }

    public func redrawWhenMoodLapses() async {
        guard let lapse = touch.nextChange(after: now) else { return }
        try? await Task.sleep(for: .seconds(max(0, lapse.timeIntervalSince(now)) + 0.05))
        guard !Task.isCancelled else { return }
        stir &+= 1
    }

    var debugClip: String? { request?.name }

    private static func arrival(of mood: BiscuitMood) -> BiscuitAnimation? {
        switch mood {
        case .sleepy, .asleep: .yawn
        case .worried, .sad: .sigh
        case .proud, .confident: .nod
        case .radiant: .celebrate
        case .happy, .delighted, .playful: .bounce
        case .curious: .think
        case .skeptical: .eyeRoll
        default: nil
        }
    }

    private func moodArrived() {
        let date = now
        guard actsOnItsOwn, visible, date.timeIntervalSince(visibilityStart) > 1.5,
              request == nil, touch.isSettled, touch.moodOverride(at: date) == nil,
              let clip = Self.arrival(of: mood),
              let seconds = (try? BiscuitScene.result.get())?.artboard.animation(named: clip.rawValue)?.seconds else { return }
        let start = date.addingTimeInterval(0.28)
        request = Request(name: clip.rawValue, started: start)
        let t = max(0, date.timeIntervalSince(origin))
        scheduler.noteAct(at: t, until: t + 0.28 + seconds + 0.8)
    }

    public func isMoving(at date: Date) -> Bool {
        isMovingQuickly(at: date) || scheduler.isMoving(at: max(0, (pausedAt ?? date).timeIntervalSince(origin)))
    }

    public func isMovingQuickly(at date: Date) -> Bool {
        let date = pausedAt ?? date
        if request != nil || interrupted != nil || !touch.isSettled { return true }
        if (touch.moodOverride(at: date) ?? mood) != shownMood { return true }
        let scene = try? BiscuitScene.result.get()
        func length(_ clip: String, _ fallback: Double) -> Double { scene?.artboard.animation(named: clip)?.seconds ?? fallback }
        let blends: [(Date, Double)] = [(shownStart, 0.3), (outfitStart, 0.2), (colorStart, 0.45),
                                        (ghostStart, length(isGhost ? "aura_veil_on" : "aura_veil_off", 1.2)),
                                        (visibilityStart, length(visible ? "aura_arrive" : "aura_depart", 1.2))]
        if blends.contains(where: { date.timeIntervalSince($0.0) < $0.1 }) { return true }
        return scheduler.isMovingQuickly(at: max(0, date.timeIntervalSince(origin)))
    }

    public func nextBeat(after date: Date) -> Date {
        let date = pausedAt ?? date
        var next = origin.addingTimeInterval(scheduler.nextEvent(after: max(0, date.timeIntervalSince(origin))))
        if let change = touch.nextChange(after: date), change < next { next = change }
        return next
    }

    private func noteInteraction(seconds: Double) {
        let t = max(0, now.timeIntervalSince(origin))
        scheduler.noteInteraction(at: t, until: t + seconds)
    }

    public func reactToScroll(delta: Double) {
        guard delta.isFinite, delta != 0 else {return}
        let date = now
        if date.timeIntervalSince(lastScrollAt) > 2 { scrollTravel = 0; scrollDirection = 0 }
        lastScrollAt = date
        scrollTravel += delta
        guard abs(scrollTravel) >= 20 else {return}
        let direction: Double = scrollTravel > 0 ? 1 : -1
        scrollTravel = 0
        guard direction != scrollDirection else {return}
        scrollDirection = direction
        debugScrollReactions += 1
        play(direction > 0 ? .scrollDown : .scrollUp)
    }
    func pose(at date: Date, reducedMotion: Bool) -> [VectorObject] {
        guard let scene = try? BiscuitScene.result.get() else { return [] }
        let date = pausedAt ?? date
        let elapsed = max(0, date.timeIntervalSince(origin))
        if let active = request, let seconds = scene.seconds(of: active.name), active.age(at:date) > seconds { request = nil }
        if let faded = interrupted, date.timeIntervalSince(faded.at) > 0.18 { interrupted = nil }
        let effective = touch.moodOverride(at: date) ?? mood
        if effective != shownMood {
            shownPrevious = shownMood; shownMood = effective; shownStart = date
        }
        func progress(_ start: Date, _ seconds: Double) -> Double {
            if reducedMotion { return 1 }
            let t = min(1, max(0, date.timeIntervalSince(start) / seconds))
            return t * t * (3 - 2 * t)
        }

        func moodPose(_ mood: BiscuitMood) -> [VectorObject] {
            if let cached = moodPoses[mood] { return cached }
            var objects = scene.artboard.objects
            scene.apply("aura_eye_base", to: &objects)
            scene.apply("aura_mood_" + mood.rawValue, to: &objects)
            moodPoses[mood] = objects
            return objects
        }
        var objects = moodPose(shownMood)
        let blend = progress(shownStart, 0.24)
        if blend < 1 {
            let old = moodPose(shownPrevious)
            for i in objects.indices {
                for (key, value) in objects[i].values {
                    let previous = old[i].values[key] ?? value
                    objects[i].values[key] = key == "colorValue"
                        ? PersonalityTimeline.colorLerp(previous, value, blend)
                        : previous + (value - previous) * blend
                }
            }
        }
        scene.apply(isGhost ? "aura_veil_on" : "aura_veil_off",
                    seconds: reducedMotion ? .greatestFiniteMagnitude : max(0, date.timeIntervalSince(ghostStart)), to: &objects)
        let thinkAge = request.flatMap { $0.name == BiscuitAnimation.think.rawValue ? $0.age(at: date) : nil }
        scene.applyEyes(eyeStyle, mood: shownMood, thinkAge: reducedMotion ? nil : thinkAge, objects: &objects)
        let outfitMix = progress(outfitStart, 0.16)
        for outfit in BiscuitOutfit.allCases {
            scene.apply("aura_outfit_" + outfit.rawValue + (previousOutfits.contains(outfit) ? "_on" : "_off"), to: &objects)
            scene.apply("aura_outfit_" + outfit.rawValue + (outfits.contains(outfit) ? "_on" : "_off"), mix: outfitMix, to: &objects)
        }
        let coat = PersonalityTimeline.colorLerp(previousColor.argb, bodyColor.argb, progress(colorStart, 0.4))
        scene.tint(coat, objects: &objects)

        let bloomAge = date.timeIntervalSince(bloomStart)
        let bloom = frugal || reducedMotion || bloomAge < 0 || bloomAge > 1.8 ? 0
            : bloomAge < 0.5 ? sin(.pi / 2 * bloomAge / 0.5) : 0.5 + 0.5 * cos(.pi * (bloomAge - 0.5) / 1.3)
        let breath = frugal || reducedMotion ? 0.5 : 0.5 + 0.5 * sin(2 * .pi * elapsed / 7)
        scene.frame(framing, objects: &objects)
        if !reducedMotion {
            if cloudMotion { scene.apply("aura_cloud_drift", seconds: elapsed, loop: true, to: &objects) }

            if !frugal { scene.breatheOutline(at: elapsed, objects: &objects) }
            let behavior = scheduler.sample(at:elapsed,mood:shownMood,enabled:looksAround && visible && !touch.isActive)

            if let act = behavior.act, request == nil, interrupted == nil,
               let seconds = scene.seconds(of: act.rawValue) {
                request = Request(name: act.rawValue, started: date)
                scheduler.noteAct(at: elapsed, until: elapsed + seconds + 0.8)
            }
            if let announced = touch.step(to: date) { onReaction?(announced) }
            if floats {scene.apply("aura_hover",seconds:behavior.floatSeconds,loop:true,mix:behavior.floatStrength,to:&objects)}
            if let names = scene.bindings.nameToObject["Noop Aura"] {
                func add(_ node:String,_ property:String,_ value:Double) {
                    if let id = names[node] {objects[id].values[property,default:0] += value}
                }
                func multiply(_ node:String,_ property:String,_ value:Double) {
                    if let id = names[node] {objects[id].values[property,default:1] *= value}
                }
                add("Aura gaze","x",behavior.eyeX); add("Aura gaze","y",behavior.eyeY)
                multiply("Aura lids","scaleY",behavior.lid)
                add("Reaction","x",behavior.bodyX); add("Reaction","y",behavior.bodyY)
                add("Reaction","rotation",behavior.tilt)
                multiply("Aura eye left","scaleY",1-behavior.curiosity)
                multiply("Aura eye right","scaleY",1+behavior.curiosity)

                add("Aura gaze","x",touch.gazeX.value); add("Aura gaze","y",touch.gazeY.value)
                multiply("Aura lids","scaleY",max(0.05,touch.lids.value))
                add("Reaction","x",touch.leanX.value)
                add("Reaction","y",touch.leanY.value + 75 * (1 - touch.squashY.value))
                add("Reaction","rotation",touch.tilt.value)
                multiply("Reaction","scaleX",touch.squashX.value)
                multiply("Reaction","scaleY",touch.squashY.value)
            }
            func envelope(_ request: Request, _ seconds: Double) -> Double {
                let age = request.age(at:date)
                guard age <= seconds else { return 0 }
                return min(1, age / 0.12) * min(1, max(0, (seconds - age) / 0.18))
            }
            func perform(_ request: Request, mix: Double) {
                if request.name == BiscuitAnimation.peek.rawValue {
                    BiscuitPeek.apply(at: request.age(at: date), mix: mix, glasses: outfits.contains(.glasses), scene: scene, to: &objects)
                } else {
                    scene.apply(request.name, seconds: request.age(at:date), mix: mix, to: &objects)
                }
            }
            if let faded = interrupted, let seconds = scene.seconds(of: faded.request.name) {
                perform(faded.request, mix: envelope(faded.request, seconds) * (1 - progress(faded.at, 0.18)))
            }
            if let request, let seconds = scene.seconds(of: request.name) {
                perform(request, mix: envelope(request, seconds))
            }

        }

        scene.light(coat: coat, breath: breath, bloom: bloom, objects: &objects)
        scene.applyVisibility(visible: visible,
                              age: reducedMotion ? .greatestFiniteMagnitude : max(0, date.timeIntervalSince(visibilityStart)),
                              to: &objects)
        return objects
    }
}

public enum BiscuitLiveliness: String, CaseIterable, Sendable {
    case calm, usual, lively
    var pace: Double { switch self { case .calm: 2; case .usual: 1; case .lively: 0.55 } }
    init(pace: Double) { self = pace > 1.5 ? .calm : pace < 0.8 ? .lively : .usual }
}
