#if os(iOS)
import SwiftUI
import StrandDesign
import StrandFitness
import CoreMotion

private struct ChestMaterial {
    let lid: [Color]
    let body: [Color]

    let metal: [Color]

    let gem: [Color]?

    static func of(_ tier: RewardChest.Tier) -> ChestMaterial {
        switch tier {
        case .common:
            ChestMaterial(lid: [Color(hex: 0xA86E3E), Color(hex: 0x74472A)], body: [Color(hex: 0x8E5A33), Color(hex: 0x553420)],
                          metal: [Color(hex: 0xE4E4EA), Color(hex: 0xA2A2AE), Color(hex: 0x5E5E6A)], gem: nil)
        case .rare:
            ChestMaterial(lid: [Color(hex: 0x3D7AC0), Color(hex: 0x1E4677)], body: [Color(hex: 0x2F639E), Color(hex: 0x152F52)],
                          metal: [Color(hex: 0xF7FBFF), Color(hex: 0xBACBDC), Color(hex: 0x6E8196)],
                          gem: [Color(hex: 0xBDE7FF), Color(hex: 0x3B8FE8), Color(hex: 0x163E8A)])
        case .epic:
            ChestMaterial(lid: [Color(hex: 0xB0304A), Color(hex: 0x6A1626)], body: [Color(hex: 0x952640), Color(hex: 0x4A0F1C)],
                          metal: [Color(hex: 0xFFF2BC), Color(hex: 0xE5B651), Color(hex: 0x95631A)],
                          gem: [Color(hex: 0xFFC2CC), Color(hex: 0xE8304E), Color(hex: 0x7A0F22)])
        case .legendary:
            ChestMaterial(lid: [Color(hex: 0x34375A), Color(hex: 0x14152A)], body: [Color(hex: 0x262844), Color(hex: 0x0A0B15)],
                          metal: [Color(hex: 0xC9FFF3), Color(hex: 0x7CF5D8), Color(hex: 0x9A63E8)],
                          gem: [Color.white, Color(hex: 0x7CF5D8), Color(hex: 0x8A4FE0)])
        }
    }
}

private struct ChestLidShape: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        let shoulder = r.minY + r.height * 0.42
        p.move(to: CGPoint(x: r.minX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX, y: shoulder))
        p.addQuadCurve(to: CGPoint(x: r.maxX, y: shoulder), control: CGPoint(x: r.midX, y: r.minY - r.height * 0.42))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
        p.closeSubpath()
        return p
    }
}

private struct ChestLidArch: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        let shoulder = r.minY + r.height * 0.42
        p.move(to: CGPoint(x: r.minX + 2, y: shoulder))
        p.addQuadCurve(to: CGPoint(x: r.maxX - 2, y: shoulder), control: CGPoint(x: r.midX, y: r.minY - r.height * 0.42))
        return p
    }
}

struct NoopChestArt: View {
    let tier: RewardChest.Tier
    var size: CGFloat = 150

    var body: some View {
        let m = ChestMaterial.of(tier)
        let w = size, lidH = size * 0.42, bodyH = size * 0.48
        let metal = LinearGradient(colors: m.metal, startPoint: .top, endPoint: .bottom)
        let metalSide = LinearGradient(colors: [m.metal[2], m.metal[0], m.metal[1], m.metal[2]], startPoint: .leading, endPoint: .trailing)

        ZStack(alignment: .top) {

            Ellipse().fill(Color.black.opacity(0.45)).frame(width: w * 0.92, height: size * 0.09).blur(radius: size * 0.04)
                .offset(y: lidH + bodyH - size * 0.04)

            ZStack {
                RoundedRectangle(cornerRadius: size * 0.05, style: .continuous)
                    .fill(LinearGradient(colors: m.body, startPoint: .top, endPoint: .bottom))

                VStack(spacing: 0) {
                    ForEach(0..<3, id: \.self) { i in
                        Rectangle().fill(Color.clear)
                            .overlay(alignment: .bottom) {
                                if i < 2 { Rectangle().fill(Color.black.opacity(0.22)).frame(height: max(1, size * 0.008)) }
                            }
                    }
                }
                .padding(.vertical, size * 0.04)

                LinearGradient(colors: [.clear, Color.black.opacity(0.3)], startPoint: .center, endPoint: .bottom)
                    .clipShape(RoundedRectangle(cornerRadius: size * 0.05, style: .continuous))

                VStack { Spacer(); Rectangle().fill(metal).frame(height: size * 0.05) }
                    .clipShape(RoundedRectangle(cornerRadius: size * 0.05, style: .continuous))
                straps(metalSide, height: bodyH, rivetsAt: [0.18, 0.86])
            }
            .frame(width: w, height: bodyH)
            .offset(y: lidH)

            ZStack {
                ChestLidShape().fill(LinearGradient(colors: m.lid, startPoint: .top, endPoint: .bottom))
                ChestLidArch().stroke(LinearGradient(colors: [Color.white.opacity(0.55), Color.white.opacity(0.05)],
                                                     startPoint: .top, endPoint: .bottom),
                                      style: StrokeStyle(lineWidth: max(1.5, size * 0.018), lineCap: .round))
                    .padding(size * 0.03)
                straps(metalSide, height: lidH, rivetsAt: [0.45])
                    .mask(ChestLidShape())
                ChestLidShape().stroke(Color.black.opacity(0.35), lineWidth: max(1, size * 0.008))
            }
            .frame(width: w, height: lidH)

            Rectangle().fill(metal)
                .frame(width: w * 1.03, height: size * 0.065)
                .overlay(alignment: .top) { Rectangle().fill(Color.white.opacity(0.5)).frame(height: max(1, size * 0.008)) }
                .clipShape(RoundedRectangle(cornerRadius: size * 0.015, style: .continuous))
                .offset(y: lidH - size * 0.03)

            lock(m, metal: metal)
                .offset(y: lidH - size * 0.07)
        }
        .frame(width: w * 1.05, height: lidH + bodyH, alignment: .top)
        .accessibilityHidden(true)
    }

    private func straps(_ style: LinearGradient, height: CGFloat, rivetsAt: [CGFloat]) -> some View {
        ZStack {
            ForEach([0.22, 0.78], id: \.self) { x in
                ZStack {
                    Rectangle().fill(style)
                    ForEach(rivetsAt, id: \.self) { y in
                        Circle().fill(RadialGradient(colors: [Color.white.opacity(0.95), ChestMaterial.of(tier).metal[2]],
                                                     center: .init(x: 0.35, y: 0.3), startRadius: 0, endRadius: size * 0.02))
                            .frame(width: size * 0.034, height: size * 0.034)
                            .position(x: size * 0.045, y: height * y)
                    }
                }
                .frame(width: size * 0.09, height: height)
                .position(x: size * x, y: height / 2)
            }
        }
        .frame(width: size, height: height)
    }

    private func lock(_ m: ChestMaterial, metal: LinearGradient) -> some View {
        ZStack(alignment: .top) {
            UnevenRoundedRectangle(topLeadingRadius: size * 0.03, bottomLeadingRadius: size * 0.09,
                                   bottomTrailingRadius: size * 0.09, topTrailingRadius: size * 0.03, style: .continuous)
                .fill(metal)
                .overlay(UnevenRoundedRectangle(topLeadingRadius: size * 0.03, bottomLeadingRadius: size * 0.09,
                                                bottomTrailingRadius: size * 0.09, topTrailingRadius: size * 0.03, style: .continuous)
                    .stroke(Color.black.opacity(0.3), lineWidth: max(1, size * 0.006)))
                .frame(width: size * 0.2, height: size * 0.24)
            if let gem = m.gem {
                Circle()
                    .fill(RadialGradient(colors: gem, center: .init(x: 0.38, y: 0.32), startRadius: 0, endRadius: size * 0.06))
                    .overlay(Circle().fill(Color.white.opacity(0.9)).frame(width: size * 0.025, height: size * 0.025)
                        .offset(x: -size * 0.015, y: -size * 0.015))
                    .overlay(Circle().stroke(Color.black.opacity(0.35), lineWidth: max(1, size * 0.006)))
                    .frame(width: size * 0.1, height: size * 0.1)
                    .shadow(color: gem[1].opacity(0.4), radius: size * 0.02)
                    .offset(y: size * 0.035)
            }
            Capsule().fill(Color.black.opacity(0.7))
                .frame(width: size * 0.024, height: size * 0.055)
                .offset(y: m.gem == nil ? size * 0.09 : size * 0.155)
        }
    }
}

struct NoopChestOpenView: View {
    let chest: RewardChest
    let done: () -> Void

    init(chest: RewardChest, done: @escaping () -> Void) {
        self.chest = chest
        self.done = done
        _rive = State(initialValue: NoopRiveChest(chest: chest))
    }

    @ObservedObject private var store = NoopGoalsStore.shared
    @AppStorage(NoopFlameSkin.storageKey) private var skinId = NoopFlameSkin.ember.id
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject private var motion = NoopMotionState.shared

    private enum Phase { case arriving, waiting, burst, reveal }

    @State private var phase = Phase.arriving
    @State private var chestBreathUp = false
    @State private var dropped = false
    @State private var dust = false
    @State private var taps = 0
    @State private var hop = 0
    @State private var kick = 0
    @State private var flash = 0.0
    @State private var rive: NoopRiveChest

    @State private var holding = false
    @State private var holdFill = 0.0

    @State private var idle: Task<Void, Never>?

    @State private var sceneGone = false
    @State private var beam = 0.0
    @State private var burstAt: Date?
    @State private var flipAt: Date?
    @State private var reward: Reward?
    @State private var cardOut = false
    @State private var spin = 0.0
    @State private var told = false
    @State private var meter = 0.0

    private var need: Int { chest.tier >= .epic ? 4 : 3 }
    private var charge: Double { rive.kind.holds ? holdFill : Double(taps) / Double(need) }
    private var quest: Bool { rive.kind.holds }
    private var color: Color { chest.tier.color }

    private var suspense: Bool { chest.tier >= .epic }

    var body: some View {
        ZStack {
            backdrop
            if quest { scene }
            VStack(spacing: 0) {
                header
                Spacer(minLength: 0)
                ZStack {
                    stage
                    if cardOut, let reward { card(reward) }
                }

                .frame(maxWidth: .infinity)
                .frame(height: 420)
                Spacer(minLength: 0)
                footer
            }
            .padding(.bottom, NoopSpace.l)
            if let burstAt, !reduceMotion {
                NoopSparkBurst(start: burstAt, colors: [color, .white, color.opacity(0.7)], count: 56, origin: CGPoint(x: 0.5, y: 0.52),
                               speed: 1)
                    .allowsHitTesting(false)
            }
            if let flipAt, !reduceMotion {
                NoopSparkBurst(start: flipAt, colors: [color, .white], count: 30, origin: CGPoint(x: 0.5, y: 0.42), speed: 0.7)
                    .allowsHitTesting(false)
            }
            Color.white.opacity(flash).ignoresSafeArea().allowsHitTesting(false)
        }
        .keyframeAnimator(initialValue: CGFloat(0), trigger: kick) { view, x in view.offset(x: x) } keyframes: { _ in
            KeyframeTrack {
                CubicKeyframe(-12, duration: 0.05); CubicKeyframe(10, duration: 0.06); CubicKeyframe(-7, duration: 0.06)
                CubicKeyframe(4, duration: 0.07); CubicKeyframe(0, duration: 0.1)
            }
        }
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 0)
            .onChanged { _ in if quest { press(true) } }
            .onEnded { _ in if quest { press(false) } else { tapped() } })
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: "Open chest") { if phase == .waiting { Task { await burst() } } }
        .task {
            rive.onOpened = { Task { await burst() } }
            await arrive()
        }
        .onDisappear {
            idle?.cancel()
            NoopHaptics.chestHold(false)
        }
        .onAppear { store.markPresented(chest.id) }
    }

    private var backdrop: some View {
        ZStack {
            NoopHTMLColor.canvas.ignoresSafeArea()
            RadialGradient(colors: [color.opacity(phase == .arriving ? 0.08 : 0.18 + 0.25 * charge + (burstAt == nil ? 0 : 0.15)), .clear],
                           center: .init(x: 0.5, y: 0.5), startRadius: 20, endRadius: 520)
                .ignoresSafeArea()
                .noopAnimation(.smooth(duration: 0.4), value: taps)

            Color.clear.ignoresSafeArea().overlay {
                NoopGodRays(color: color, strength: phase == .arriving ? 0 : told ? 0.45 : 0.35 + 0.5 * charge + (burstAt == nil ? 0 : 0.4))
                    .offset(y: 30)
                    .noopAnimation(.smooth(duration: 0.5), value: taps)
                    .noopAnimation(.smooth(duration: 0.5), value: phase)
            }

            RadialGradient(colors: [.clear, Color.black.opacity(0.55)], center: .center, startRadius: 220, endRadius: 620)
                .ignoresSafeArea()
                .allowsHitTesting(false)
        }
    }

    private var scene: some View {
        Color.clear.ignoresSafeArea().overlay {
            NoopRiveChestView(chest: rive)
                .ignoresSafeArea()
        }
        .overlay(alignment: .top) {

            LinearGradient(stops: [.init(color: NoopHTMLColor.canvas, location: 0), .init(color: NoopHTMLColor.canvas, location: 0.62),
                                   .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom)
                .frame(height: 360).ignoresSafeArea()
        }
        .overlay(alignment: .bottom) {
            LinearGradient(colors: [.clear, NoopHTMLColor.canvas], startPoint: .top, endPoint: .bottom)
                .frame(height: 120).ignoresSafeArea()
        }
        .opacity(sceneGone ? 0 : phase == .arriving ? 0 : 1)
        .noopAnimation(.smooth(duration: 0.5), value: phase)
        .noopAnimation(.smooth(duration: 0.5), value: sceneGone)
        .allowsHitTesting(false)
    }

    private var header: some View {
        VStack(spacing: NoopSpace.xs) {
            HStack(spacing: 6) {
                ForEach(0...chest.tier.rawValue, id: \.self) { _ in
                    Image(systemName: "star.fill").font(.system(size: 10, weight: .bold))
                }
                Text("\(chest.tier.label) chest").textCase(.uppercase).noopCapsTracking(2)
            }
            .font(NoopHTMLFont.sans(NoopType.eyebrow, weight: .heavy))
            .foregroundStyle(color)
            .shadow(color: color.opacity(0.6), radius: 8)
            Text(chest.reason.noopLocalized)
                .font(NoopHTMLFont.outfit(NoopType.title2, weight: .medium)).tracking(-0.6)
                .foregroundStyle(NoopHTMLColor.ink)
                .multilineTextAlignment(.center)
        }
        .padding(.top, NoopSpace.xxl * 2)
        .padding(.horizontal, NoopSpace.l)
        .opacity(burstAt == nil ? (phase == .arriving ? 0 : 1) : 0)
        .offset(y: phase == .arriving && !reduceMotion ? -12 : 0)
        .noopAnimation(.smooth(duration: 0.4), value: phase)
    }

    @ViewBuilder
    private var footer: some View {
        if phase == .reveal, told {
            buttons
                .padding(.horizontal, NoopSpace.l)
                .frame(height: 96, alignment: .bottom)
                .transition(.opacity.combined(with: .offset(y: 24)))
        } else if phase == .waiting, quest {
            VStack(spacing: NoopSpace.s) {
                Capsule().fill(Color.white.opacity(0.14))
                    .frame(width: 160, height: 6)
                    .overlay(alignment: .leading) {
                        Capsule().fill(color).frame(width: 160 * holdFill, height: 6)
                            .shadow(color: color.opacity(0.8), radius: 6)
                    }
            }

            .accessibilityElement()
            .accessibilityLabel("Hold the chest to open it")
            .frame(height: 96)
            .transition(.opacity)
        } else if phase == .waiting {
            VStack(spacing: NoopSpace.s) {
                HStack(spacing: 8) {
                    ForEach(0..<need, id: \.self) { i in
                        Capsule().fill(i < taps ? color : Color.white.opacity(0.14))
                            .frame(width: i < taps ? 26 : 14, height: 6)
                            .shadow(color: i < taps ? color.opacity(0.8) : .clear, radius: 6)
                    }
                }
                .noopAnimation(.spring(duration: 0.3, bounce: 0.4), value: taps)
                Text(taps == 0 ? "Tap the chest to open it" : taps == need - 1 ? "One more!" : "Keep tapping")
                    .font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold))
                    .foregroundStyle(taps == need - 1 ? color : NoopHTMLColor.inkSoft)
                    .id(taps == 0 ? 0 : taps == need - 1 ? 2 : 1)
                    .transition(.opacity)
                    .phaseAnimator(motion.poseStill(reduceMotion) ? [1.0] : [1.0, 0.55]) { v, o in v.opacity(o) } animation: { _ in .easeInOut(duration: 0.9) }
            }
            .frame(height: 96)
            .transition(.opacity)
        } else {
            Color.clear.frame(height: 96)
        }
    }

    private var stage: some View {
        ZStack {

            LinearGradient(colors: [color.opacity(0), color.opacity(0.55), Color.white.opacity(0.8)], startPoint: .top, endPoint: .bottom)
                .frame(width: 150, height: 520)
                .mask(LinearGradient(colors: [.clear, .black, .black, .clear], startPoint: .leading, endPoint: .trailing))
                .blur(radius: 14)
                .scaleEffect(x: 1, y: beam, anchor: .bottom)
                .opacity(min(1, beam) * (told ? 0 : cardOut ? 0.55 : 1))
                .offset(y: -150)
                .blendMode(.plusLighter)

            Ellipse().stroke(Color.white.opacity(0.35), lineWidth: 3)
                .frame(width: 210, height: 34)
                .scaleEffect(dust ? 1.6 : 0.5)
                .opacity(dust ? 0 : 0.8)
                .offset(y: 118)
                .opacity(dropped ? 1 : 0)
            tappedChest
                .keyframeAnimator(initialValue: Hop(), trigger: hop) { v, h in
                    v.offset(y: h.y).rotationEffect(.degrees(h.r), anchor: .bottom)
                        .scaleEffect(x: h.sx, y: h.sy, anchor: .bottom)
                } keyframes: { _ in
                    let k = 0.6 + Double(taps) * 0.35
                    KeyframeTrack(\Hop.y) {
                        CubicKeyframe(-16 * k, duration: 0.12); CubicKeyframe(0, duration: 0.13); CubicKeyframe(0, duration: 0.2)
                    }
                    KeyframeTrack(\Hop.r) {
                        CubicKeyframe(-4 * k, duration: 0.08); CubicKeyframe(5 * k, duration: 0.09)
                        CubicKeyframe(-3 * k, duration: 0.09); CubicKeyframe(0, duration: 0.14)
                    }
                    KeyframeTrack(\Hop.sx) {
                        CubicKeyframe(0.94, duration: 0.1); CubicKeyframe(1, duration: 0.15); CubicKeyframe(1.08, duration: 0.07)
                        SpringKeyframe(1, duration: 0.25, spring: .bouncy)
                    }
                    KeyframeTrack(\Hop.sy) {
                        CubicKeyframe(1.06, duration: 0.1); CubicKeyframe(1, duration: 0.15); CubicKeyframe(0.9, duration: 0.07)
                        SpringKeyframe(1, duration: 0.25, spring: .bouncy)
                    }
                }

                .scaleEffect(chestBreathUp ? 1.025 : 1, anchor: .bottom)
                .task(id: phase == .waiting && !motion.poseStill(reduceMotion)) {
                    guard phase == .waiting, !motion.poseStill(reduceMotion) else {
                        withAnimation(.easeInOut(duration: 0.3)) { chestBreathUp = false }
                        return
                    }
                    while !Task.isCancelled {
                        for up in [true, false] {
                            withAnimation(.easeInOut(duration: 0.8)) { chestBreathUp = up }
                            try? await Task.sleep(for: .seconds(0.8))
                        }
                    }
                }
                .offset(y: dropped ? 30 : -720)
                .scaleEffect(cardOut ? 0.7 : 1, anchor: .bottom)
                .offset(y: cardOut ? 150 : 0)
                .opacity(told ? 0 : cardOut ? 0.75 : 1)
        }
    }

    @ViewBuilder
    private var tappedChest: some View {
        if quest {
            Color.clear.frame(width: 190, height: 190)
        } else {
            NoopRiveChestView(chest: rive)
                .frame(width: 300, height: 300)
                .mask(RadialGradient(colors: [.black, .black, .clear], center: .center, startRadius: 0, endRadius: 150))
                .blendMode(.lighten)
                .frame(width: 190, height: 190)
        }
    }

    private struct Hop {
        var y: CGFloat = 0
        var r: Double = 0
        var sx: CGFloat = 1
        var sy: CGFloat = 1
    }

    private func card(_ reward: Reward) -> some View {
        VStack(spacing: NoopSpace.l) {
            NoopRewardCardSpin(angle: spin) {
                NoopRewardCardBack(tier: chest.tier)
            } front: {
                NoopRewardCardFront(reward: reward, tier: rarity(of: reward))
            }
            .frame(width: 210, height: 270)
            .shadow(color: color.opacity(0.5), radius: 30)
            textBlock(reward)
                .opacity(told ? 1 : 0)
                .offset(y: told || reduceMotion ? 0 : 14)
        }
        .offset(y: -40)
        .transition(.asymmetric(insertion: .scale(scale: 0.15, anchor: .bottom).combined(with: .offset(y: 240)).combined(with: .opacity),
                                removal: .opacity))
    }

    private func rarity(of reward: Reward) -> RewardChest.Tier {
        if case let .item(id) = reward { return NoopCollectible.named(id)?.rarity ?? NoopFlameSkin.named(id).rarity }
        return .rare
    }

    @ViewBuilder
    private func textBlock(_ reward: Reward) -> some View {
        VStack(spacing: 6) {
            switch reward {
            case let .freeze(n):
                Text(n == 1 ? String(localized: "Streak freeze") : String(localized: "\(n) streak freezes"))
                    .font(NoopHTMLFont.outfit(NoopType.title2, weight: .medium)).tracking(-0.6).foregroundStyle(NoopHTMLColor.ink)
                Text("Insurance for the day life gets in the way.")
                    .font(NoopHTMLFont.sans(NoopType.footnote)).foregroundStyle(NoopHTMLColor.inkSoft)
                    .multilineTextAlignment(.center)
                meterRow(title: "Freezes held", have: store.streak?.freezesBanked ?? n, of: ChestRoll.freezeCap,
                         tint: NoopHTMLColor.blueLight)
            case let .item(id):
                if let item = NoopCollectible.named(id) {
                    newBadge(item.rarity)
                    Text(item.name.noopLocalized)
                        .font(NoopHTMLFont.outfit(NoopType.title2 + 4, weight: .medium)).tracking(-0.8).foregroundStyle(NoopHTMLColor.ink)
                        .multilineTextAlignment(.center)
                    Text(item.line.noopLocalized)
                        .font(NoopHTMLFont.sans(NoopType.footnote)).foregroundStyle(NoopHTMLColor.inkSoft)
                        .multilineTextAlignment(.center)
                    meterRow(title: "Collection", have: store.ownedCollectibles, of: NoopCollectible.offered.count, tint: item.glow)
                } else {
                let skin = NoopFlameSkin.named(id)
                newBadge(skin.rarity)
                Text("\(skin.name) flame")
                    .font(NoopHTMLFont.outfit(NoopType.title2 + 4, weight: .medium)).tracking(-0.8).foregroundStyle(NoopHTMLColor.ink)
                Text(skin.line.noopLocalized)
                    .font(NoopHTMLFont.sans(NoopType.footnote)).foregroundStyle(NoopHTMLColor.inkSoft)
                    .multilineTextAlignment(.center)
                meterRow(title: "Flames kept", have: store.ownedFlames + 1, of: NoopFlameSkin.catalog.count + 1, tint: skin.glow)
                }
            }
        }
        .padding(.horizontal, NoopSpace.xl)
    }

    private func newBadge(_ rarity: RewardChest.Tier) -> some View {
        HStack(spacing: 6) {
            Text("New").textCase(.uppercase).noopCapsTracking(1)
                .font(NoopHTMLFont.sans(NoopType.eyebrow, weight: .heavy)).foregroundStyle(NoopHTMLColor.canvas)
                .padding(.horizontal, 7).padding(.vertical, 3)
                .background(rarity.color, in: Capsule())
            Text("\(rarity.label) · \(rarity.stage)").textCase(.uppercase).noopCapsTracking(2)
                .font(NoopHTMLFont.sans(NoopType.eyebrow, weight: .heavy)).foregroundStyle(rarity.color)
                .shadow(color: rarity.color.opacity(0.7), radius: 8)
        }
    }

    private func meterRow(title: String, have: Int, of total: Int, tint: Color) -> some View {
        VStack(spacing: 6) {
            HStack {
                Text(title.noopLocalized).textCase(.uppercase).noopCapsTracking(1)
                    .font(NoopHTMLFont.sans(NoopType.eyebrow, weight: .bold)).foregroundStyle(NoopHTMLColor.muted)
                Spacer()
                Text("\(have) / \(total)").font(NoopHTMLFont.sans(NoopType.caption, weight: .bold)).monospacedDigit()
                    .foregroundStyle(NoopHTMLColor.ink)
            }
            GeometryReader { geo in
                let from = Double(max(0, have - 1)) / Double(max(1, total))
                let to = Double(have) / Double(max(1, total))
                Capsule().fill(Color.white.opacity(0.1))
                    .overlay(alignment: .leading) {
                        Capsule().fill(LinearGradient(colors: [tint.opacity(0.7), tint], startPoint: .leading, endPoint: .trailing))
                            .frame(width: geo.size.width * (from + (to - from) * meter))
                            .shadow(color: tint.opacity(0.8), radius: 6)
                    }
            }
            .frame(height: 7)
        }
        .padding(.top, NoopSpace.s)
        .frame(maxWidth: 260)
    }

    @ViewBuilder
    private var buttons: some View {
        if case let .item(id)? = reward, let item = NoopCollectible.named(id) {
            VStack(spacing: NoopSpace.xs) {
                if let action = item.useTitle {
                    NoopActionButton(title: action) {
                        item.use()
                        NoopHaptics.play(.settle)
                        done()
                    }
                    .environment(\.noopAccent, NoopAccent(fill: item.glow, ink: NoopHTMLColor.canvas))
                    NoopActionButton(title: "Later", variant: .plain) { done() }
                        .environment(\.noopAccent, .of(NoopHTMLColor.inkSoft))
                } else {
                    NoopActionButton(title: "Collect") { done() }
                        .environment(\.noopAccent, NoopAccent(fill: item.glow, ink: NoopHTMLColor.canvas))
                }
            }
        } else if case let .item(id)? = reward, skinId != id {
            let skin = NoopFlameSkin.named(id)
            VStack(spacing: NoopSpace.xs) {
                NoopActionButton(title: String(localized: "Light the \(skin.name.noopLocalized) flame")) {
                    skinId = id
                    NoopHaptics.play(.settle)
                    done()
                }
                .environment(\.noopAccent, NoopAccent(fill: skin.outer[1], ink: NoopHTMLColor.canvas))
                NoopActionButton(title: String(localized: "Keep \(NoopFlameSkin.named(skinId).name) for now"), variant: .plain) { done() }
                    .environment(\.noopAccent, .of(NoopHTMLColor.inkSoft))
            }
        } else {
            NoopActionButton(title: "Collect") { done() }
                .environment(\.noopAccent, NoopAccent(fill: color, ink: NoopHTMLColor.canvas))
        }
    }

    private func arrive() async {
        guard phase == .arriving else { return }
        if reduceMotion {
            dropped = true; phase = .waiting
            return
        }
        try? await Task.sleep(for: .milliseconds(250))
        noopWithAnimation(.spring(duration: 0.5, bounce: 0.32)) { dropped = true }
        try? await Task.sleep(for: .milliseconds(300))
        NoopHaptics.play(.land)
        withAnimation(.easeOut(duration: 0.6)) { dust = true }
        try? await Task.sleep(for: .milliseconds(250))
        phase = .waiting
        idle = Task {

            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(Int.random(in: 1600...3000)))
                guard !Task.isCancelled, phase == .waiting, taps == 0, !holding else { break }
                NoopHaptics.chestIdle()
            }
        }
    }

    private func tapped() {
        guard phase == .waiting else { return }
        if reduceMotion { Task { await burst() }; return }
        taps += 1
        hop += 1
        idle?.cancel()
        if taps >= need {

            NoopHaptics.chestOpen(tier: chest.tier.rawValue)
            Task { try? await Task.sleep(for: .seconds(NoopHaptics.openDelay)); await burst() }
        } else {
            NoopHaptics.chestTap(step: taps, of: need)
        }
    }

    private func press(_ down: Bool) {
        guard phase == .waiting, down != holding else { return }
        holding = down
        rive.hold(down)
        idle?.cancel()
        NoopHaptics.chestHold(down, seconds: NoopRiveChest.holdSeconds)
        if down {
            withAnimation(.linear(duration: NoopRiveChest.holdSeconds)) { holdFill = 1 }
        } else {
            noopWithAnimation(.smooth(duration: 0.3)) { holdFill = 0 }
        }
    }

    private func burst() async {
        guard phase == .waiting else { return }
        phase = .burst
        reward = store.open(chest.id)
        idle?.cancel()

        if quest || taps < need { NoopHaptics.chestOpen(tier: chest.tier.rawValue, build: false) }
        rive.open()
        if reduceMotion {
            sceneGone = true; cardOut = true; spin = 180; phase = .reveal; told = true; meter = 1
            return
        }
        burstAt = Date()
        kick += 1
        withAnimation(.easeOut(duration: 0.06)) { flash = chest.tier >= .epic ? 0.95 : 0.7 }
        if quest {

            try? await Task.sleep(for: .milliseconds(70))
            withAnimation(.easeOut(duration: 0.55)) { flash = 0 }
            try? await Task.sleep(for: .milliseconds(450))
            noopWithAnimation(.easeOut(duration: 0.35)) { beam = 1 }
            sceneGone = true
            try? await Task.sleep(for: .milliseconds(200))
        } else {

            noopWithAnimation(.easeOut(duration: 0.35)) { beam = 1 }
            try? await Task.sleep(for: .milliseconds(70))
            withAnimation(.easeOut(duration: 0.55)) { flash = 0 }
            try? await Task.sleep(for: .milliseconds(420))
        }

        noopWithAnimation(.spring(duration: 0.85, bounce: 0.22)) {
            cardOut = true
            spin = suspense ? 720 : 900
        }
        phase = .reveal
        if suspense {
            try? await Task.sleep(for: .milliseconds(1250))
            if let reward { NoopHaptics.rewardReveal(tier: rarity(of: reward).rawValue) }
            flipAt = Date()
            noopWithAnimation(.spring(duration: 0.55, bounce: 0.3)) { spin = 900 }
            try? await Task.sleep(for: .milliseconds(380))
        } else {
            try? await Task.sleep(for: .milliseconds(620))
            if let reward { NoopHaptics.rewardReveal(tier: rarity(of: reward).rawValue) }
        }
        noopWithAnimation(.spring(duration: 0.5, bounce: 0.2)) { told = true }
        try? await Task.sleep(for: .milliseconds(250))
        noopWithAnimation(.smooth(duration: 0.8)) { meter = 1 }
        try? await Task.sleep(for: .milliseconds(800))
        NoopHaptics.tick(strength: 0.6)
    }
}

private struct NoopRewardCardSpin<Back: View, Front: View>: View, Animatable {
    var angle: Double
    let back: Back
    let front: Front

    init(angle: Double, @ViewBuilder back: () -> Back, @ViewBuilder front: () -> Front) {
        self.angle = angle; self.back = back(); self.front = front()
    }

    nonisolated var animatableData: Double {
        get { angle }
        set { angle = newValue }
    }

    var body: some View {
        let a = angle.truncatingRemainder(dividingBy: 360)
        let showsBack = a < 90 || a >= 270
        ZStack {
            if showsBack { back } else { front.rotation3DEffect(.degrees(180), axis: (0, 1, 0)) }
        }
        .rotation3DEffect(.degrees(angle), axis: (0, 1, 0), perspective: 0.45)
    }
}

private struct NoopRewardCardBack: View {
    let tier: RewardChest.Tier

    var body: some View {
        let m = ChestMaterial.of(tier)
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        ZStack {
            shape.fill(LinearGradient(colors: m.lid, startPoint: .topLeading, endPoint: .bottomTrailing))

            VStack(spacing: 18) {
                ForEach(0..<7, id: \.self) { r in
                    HStack(spacing: 18) {
                        ForEach(0..<6, id: \.self) { _ in
                            Image(systemName: "flame.fill").font(.system(size: 11)).foregroundStyle(Color.white.opacity(0.07))
                        }
                    }
                    .offset(x: r % 2 == 0 ? 0 : 14)
                }
            }
            .clipShape(shape)
            Circle()
                .fill(RadialGradient(colors: [m.metal[0], m.metal[1], m.metal[2]], center: .init(x: 0.35, y: 0.3), startRadius: 0, endRadius: 50))
                .frame(width: 84, height: 84)
                .overlay(Text("?").font(NoopHTMLFont.outfit(46, weight: .semibold)).foregroundStyle(Color.black.opacity(0.55)))
                .shadow(color: tier.color.opacity(0.8), radius: 18)
            NoopSheen().clipShape(shape)
            shape.strokeBorder(LinearGradient(colors: m.metal, startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 4)
        }
    }
}

private struct NoopRewardCardFront: View {
    let reward: Reward
    let tier: RewardChest.Tier
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject private var motion = NoopMotionState.shared

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        let glow: Color = {
            if case let .item(id) = reward { return NoopCollectible.named(id)?.glow ?? NoopFlameSkin.named(id).glow }
            return NoopHTMLColor.blueLight
        }()
        ZStack {
            shape.fill(LinearGradient(colors: [Color(hex: 0x1C2121), Color(hex: 0x0E1111)], startPoint: .top, endPoint: .bottom))
            if tier >= .epic {
                NoopTiltLight(color: glow).clipShape(shape)
            } else {
                RadialGradient(colors: [glow.opacity(0.55), glow.opacity(0)], center: .init(x: 0.5, y: 0.42), startRadius: 4, endRadius: 150)
                    .clipShape(shape)
            }
            switch reward {
            case .freeze:
                ZStack {
                    Circle().stroke(NoopHTMLColor.blueLight.opacity(0.35), lineWidth: 1.5).frame(width: 150, height: 150)
                    Circle().stroke(NoopHTMLColor.blueLight.opacity(0.18), lineWidth: 1).frame(width: 182, height: 182)
                    Image(systemName: "snowflake")
                        .font(.system(size: 92, weight: .semibold))
                        .foregroundStyle(LinearGradient(colors: [.white, NoopHTMLColor.blueLight], startPoint: .top, endPoint: .bottom))
                        .shadow(color: NoopHTMLColor.blueLight.opacity(0.9), radius: 18)
                        .phaseAnimator(motion.poseStill(reduceMotion) ? [0.0] : [0.0, 30.0]) { v, a in v.rotationEffect(.degrees(a)) } animation: { _ in .linear(duration: 6) }
                }
                .offset(y: -8)
            case let .item(id):
                if let item = NoopCollectible.named(id) {
                    NoopCollectibleArt(item: item, size: 120).offset(y: -10)
                } else {
                    NoopStreakFlame(count: 1, size: 112, breathes: true, skin: NoopFlameSkin.named(id))
                        .offset(y: -10)
                }
            }
            if tier == .rare { NoopSheen(strength: 0.25).clipShape(shape) }
            shape.strokeBorder(LinearGradient(colors: [tier.color, tier.color.opacity(0.35), tier.color],
                                              startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 2.5)
            VStack {
                Spacer()
                HStack(spacing: 4) {
                    ForEach(0...tier.rawValue, id: \.self) { _ in
                        Image(systemName: "star.fill").font(.system(size: 10, weight: .bold))
                    }
                }
                .foregroundStyle(tier.color)
                .padding(.bottom, 16)
            }
        }
    }
}

private struct NoopSheen: View {
    var strength = 0.3
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if reduceMotion {
            Color.clear
        } else {
            NoopAnimatedTimeline() { tl in
                let t = tl.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 2.8) / 2.8
                GeometryReader { geo in
                    LinearGradient(colors: [.clear, Color.white.opacity(strength), .clear], startPoint: .leading, endPoint: .trailing)
                        .frame(width: geo.size.width * 0.45)
                        .rotationEffect(.degrees(18))
                        .offset(x: -geo.size.width * 0.6 + geo.size.width * 2.2 * t, y: 0)
                        .frame(height: geo.size.height * 1.4)
                        .offset(y: -geo.size.height * 0.2)
                }
                .blendMode(.plusLighter)
            }
            .allowsHitTesting(false)
        }
    }
}

private struct NoopTiltLight: View {
    let color: Color
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject private var motion = NoopMotionState.shared
    @State private var tilt = NoopTilt()

    var body: some View {
        let still = motion.poseStill(reduceMotion)
        NoopAnimatedTimeline { tl in
            let t = still ? SIMD2<Float>(0, 0) : tilt.read(at: tl.date)
            let x = 0.5 - Double(t.x) * 0.28, y = 0.42 - Double(t.y) * 0.22
            ZStack {
                RadialGradient(colors: [color.opacity(0.6), color.opacity(0)], center: .init(x: x, y: y), startRadius: 4, endRadius: 160)
                RadialGradient(colors: [Color.white.opacity(0.16), Color.white.opacity(0)], center: .init(x: x, y: y), startRadius: 0, endRadius: 70)
                    .blendMode(.plusLighter)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onAppear { if !still { tilt.start() } }
        .onDisappear { tilt.stop() }
        .onChange(of: still) { _, now in now ? tilt.stop() : tilt.start() }
    }
}

@MainActor
private final class NoopTilt {
    private let manager = CMMotionManager()
    private var origin: SIMD2<Double>?
    private var eased = SIMD2<Float>(0, 0)

    func start() {
        guard manager.isDeviceMotionAvailable, !manager.isDeviceMotionActive else { return }
        origin = nil
        manager.deviceMotionUpdateInterval = 1.0 / 60.0
        manager.startDeviceMotionUpdates()
    }

    func stop() {
        if manager.isDeviceMotionActive { manager.stopDeviceMotionUpdates() }
    }

    func read(at date: Date) -> SIMD2<Float> {
        var target = SIMD2<Float>(0, 0)
        if let a = manager.deviceMotion?.attitude {
            let now = SIMD2(a.roll, a.pitch)
            if origin == nil { origin = now }

            let d = (now - origin!) / 0.5
            target = SIMD2(Float(max(-1, min(1, d.x))), Float(max(-1, min(1, d.y))))
        } else if !manager.isDeviceMotionAvailable {
            let s = date.timeIntervalSinceReferenceDate
            target = SIMD2(Float(sin(s * 0.7) * 0.7), Float(cos(s * 0.5) * 0.4))
        }
        eased += (target - eased) * 0.18
        return eased
    }
}

private struct NoopGodRays: View {
    let color: Color
    let strength: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        NoopAnimatedTimeline(paused: reduceMotion) { tl in
            let angle = reduceMotion ? 0 : tl.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 60) * 6
            let stops: [Gradient.Stop] = (0..<16).flatMap { i -> [Gradient.Stop] in
                let a = Double(i) / 16
                return [.init(color: color.opacity(0), location: a), .init(color: color.opacity(0.22), location: a + 1 / 64),
                        .init(color: color.opacity(0), location: a + 2 / 32)]
            }
            Circle()
                .fill(AngularGradient(stops: stops, center: .center))
                .frame(width: 900, height: 900)
                .rotationEffect(.degrees(angle))
                .mask(RadialGradient(colors: [.black, .clear], center: .center, startRadius: 40, endRadius: 420))
                .opacity(strength)
                .blendMode(.plusLighter)
        }
        .allowsHitTesting(false)
    }
}

struct NoopSparkBurst: View {
    let start: Date
    let colors: [Color]
    let count: Int

    let origin: CGPoint
    var speed: Double = 1

    private static let life = 1.7

    var body: some View {
        NoopAnimatedTimeline() { tl in
            let t = tl.date.timeIntervalSince(start)
            Canvas { ctx, size in
                guard t < Self.life else { return }
                let o = CGPoint(x: size.width * origin.x, y: size.height * origin.y)
                for i in 0..<count {
                    let a = (-150 + 120 * rnd(i, 1)) * .pi / 180
                    let v = (320 + 520 * rnd(i, 2)) * speed
                    let x = o.x + cos(a) * v * t
                    let y = o.y + sin(a) * v * t + 0.5 * 1100 * t * t
                    let fade = max(0, 1 - t / (Self.life * (0.6 + 0.4 * rnd(i, 3))))
                    let s = 3 + 6 * rnd(i, 4)
                    var c = ctx
                    c.opacity = fade
                    c.translateBy(x: x, y: y)
                    c.rotate(by: .radians(t * (4 + 8 * rnd(i, 5))))
                    let color = colors[i % colors.count]
                    if i % 3 == 0 {

                        var p = Path()
                        p.move(to: CGPoint(x: 0, y: -s)); p.addLine(to: CGPoint(x: s * 0.25, y: -s * 0.25))
                        p.addLine(to: CGPoint(x: s, y: 0)); p.addLine(to: CGPoint(x: s * 0.25, y: s * 0.25))
                        p.addLine(to: CGPoint(x: 0, y: s)); p.addLine(to: CGPoint(x: -s * 0.25, y: s * 0.25))
                        p.addLine(to: CGPoint(x: -s, y: 0)); p.addLine(to: CGPoint(x: -s * 0.25, y: -s * 0.25))
                        p.closeSubpath()
                        c.fill(p, with: .color(.white))
                    } else {
                        c.fill(Path(roundedRect: CGRect(x: -s / 2, y: -s / 4, width: s, height: s / 2), cornerRadius: s / 6, style: .continuous),
                               with: .color(color))
                    }
                }
            }
        }
        .ignoresSafeArea()
    }

    private func rnd(_ i: Int, _ k: Int) -> Double {
        let x = sin(Double(i) * 12.9898 + Double(k) * 78.233) * 43758.5453
        return x - x.rounded(.down)
    }
}
#endif
