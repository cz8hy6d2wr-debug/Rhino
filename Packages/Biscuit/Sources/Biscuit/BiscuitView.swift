import SwiftUI

struct BiscuitDrawing: View {
    let objects: [VectorObject]
    var framing: BiscuitFraming = .body

    private var bleed: CGFloat { framing == .head ? 1.25 : 1 }
    var body: some View {
        GeometryReader { proxy in
            Canvas { context, size in
                let scale = min(size.width, size.height) / bleed / 320 * framing.zoom
                context.withCGContext { cg in
                    cg.translateBy(x: size.width / 2 - 160 * scale, y: size.height / 2 - 160 * scale)
                    cg.scaleBy(x: scale, y: scale)
                    PersonalityRenderer.draw(objects: objects, in: cg)
                }
            }
            .frame(width: proxy.size.width * bleed, height: proxy.size.height * bleed)
            .position(x: proxy.size.width / 2, y: proxy.size.height / 2)
        }.aspectRatio(1, contentMode: .fit)
    }
}
public struct BiscuitView: View {
    @ObservedObject private var controller: BiscuitController
    @Environment(\.accessibilityReduceMotion) private var reducedMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var touching = false
    @GestureState private var pressing = false

    @State private var awake = true

    @State private var breathing = false
    @State private var lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
    @State private var pressStart = Date.distantPast
    @State private var pressTravel: CGFloat = 0
    @State private var longPressed = false
    private let onTap: (() -> Void)?
    private let onLongPress: (() -> Void)?
    private let onDrag: ((CGSize?) -> Void)?
    private let label: String?

    public init(controller: BiscuitController, label: String? = nil,
                onTap: (() -> Void)? = nil, onLongPress: (() -> Void)? = nil,
                onDrag: ((CGSize?) -> Void)? = nil) {
        self.controller = controller
        self.label = label
        self.onTap = onTap
        self.onLongPress = onLongPress
        self.onDrag = onDrag
    }
    public var body: some View {
        GeometryReader { proxy in
            let still = controller.isPaused || reducedMotion || scenePhase != .active || (controller.frugal && !awake)
            BiscuitFrames(controller: controller, still: still, reducedMotion: reducedMotion,
                          interval: !controller.frugal ? (touching ? 1.0 / 60 : 1.0 / 30) : breathing ? 1.0 / 15 : 1.0 / 30)
                .equatable()
            .contentShape(Rectangle())

            .highPriorityGesture(DragGesture(minimumDistance: 0)
                .updating($pressing) { _, pressing, _ in pressing = true }
                .onChanged { value in
                    pressTravel = max(pressTravel, hypot(value.translation.width, value.translation.height))
                    onDrag?(value.translation)
                    if touching { controller.touchMoved(to: value.location, in: proxy.size) }
                    else {
                        touching = true; pressStart = Date(); pressTravel = 0; longPressed = false
                        controller.touchBegan(at: value.startLocation, in: proxy.size)
                    }
                }
                .onEnded { _ in
                    touching = false
                    onDrag?(nil)
                    controller.touchEnded()
                    if !longPressed, Date().timeIntervalSince(pressStart) < 0.4, pressTravel < 10 { onTap?() }
                })

            .onChange(of: pressing) { _, isPressing in
                if !isPressing, touching { touching = false; onDrag?(nil); controller.touchEnded(cancelled: true) }
            }
            .task(id: touching) {
                guard touching, let onLongPress else { return }
                try? await Task.sleep(for: .seconds(0.5))
                guard !Task.isCancelled, touching, pressTravel < 10 else { return }
                longPressed = true
                onLongPress()
            }
        }
        .aspectRatio(1, contentMode: .fit)

        .task(id: FrugalWake(stir: controller.stir, active: scenePhase == .active, lowPower: lowPower)) {

            guard controller.frugal, !reducedMotion else {
                guard reducedMotion, scenePhase == .active else { return }
                await controller.redrawWhenMoodLapses()
                return
            }
            while !Task.isCancelled {
                let now = Date()
                if controller.isMoving(at: now) {
                    awake = true
                    breathing = !controller.isMovingQuickly(at: now)
                    try? await Task.sleep(for: .milliseconds(150))
                    continue
                }
                awake = false; breathing = false

                guard scenePhase == .active else { return }
                if lowPower { await controller.redrawWhenMoodLapses(); return }
                let wait = controller.nextBeat(after: now).timeIntervalSince(now) - 1.0 / 30
                if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
                guard !Task.isCancelled else { return }
                awake = true
                try? await Task.sleep(for: .milliseconds(150))
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange)) { _ in
            lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        }
        .accessibilityElement()
        .accessibilityLabel(label ?? "Biscuit, \(controller.mood.rawValue)")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { if let onTap { onTap() } else { controller.poke() } }
    }
}
private struct FrugalWake: Equatable { let stir: Int, active: Bool, lowPower: Bool }

private struct BiscuitFrames: View, @MainActor Equatable {
    @ObservedObject var controller: BiscuitController
    let still: Bool
    let reducedMotion: Bool
    let interval: Double

    static func == (a: Self, b: Self) -> Bool {
        a.controller === b.controller && a.still == b.still && a.reducedMotion == b.reducedMotion && a.interval == b.interval
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: interval, paused: still)) { timeline in

            BiscuitDrawing(objects: controller.pose(at: still ? Date() : timeline.date, reducedMotion: reducedMotion),
                           framing: controller.framing)
        }
    }
}

public struct BiscuitStillView: View {
    private let mood: BiscuitMood
    private let outfits: Set<BiscuitOutfit>
    private let color: BiscuitColor
    private let isGhost: Bool
    private let cloudPhase: Double
    private let framing: BiscuitFraming
    private let eyes: BiscuitEyeStyle
    public init(mood: BiscuitMood = .neutral, outfits: Set<BiscuitOutfit> = [], bodyColor: BiscuitColor = .resting, framing: BiscuitFraming = .body, isGhost: Bool = false, cloudPhase: Double = 0, eyes: BiscuitEyeStyle = .biscuit) {
        self.mood = mood; self.outfits = outfits; self.color = bodyColor; self.framing = framing
        self.isGhost = isGhost; self.cloudPhase = cloudPhase; self.eyes = eyes
    }
    public var body: some View {
        BiscuitDrawing(objects: (try? BiscuitScene.result.get().still(mood: mood, outfits: outfits, color: color, framing: framing, isGhost: isGhost, cloudPhase: cloudPhase, eyes: eyes)) ?? [], framing: framing)
            .accessibilityLabel("Biscuit, \(mood.rawValue)")
    }
}
