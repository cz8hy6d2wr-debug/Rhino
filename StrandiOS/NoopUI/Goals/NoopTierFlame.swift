#if os(iOS)
import SwiftUI
import StrandDesign
import StrandFitness

struct NoopTierFlame: View {
    let skin: NoopFlameSkin
    var size: CGFloat = 64

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var tier: RewardChest.Tier { skin.rarity }
    private var roomy: Bool { size >= 44 }

    private var hero: Bool { size >= 56 }

    @State private var settled = false

    static let burn: Duration = .seconds(10)

    var body: some View {

        NoopAnimatedTimeline(paused: reduceMotion || !hero || settled) { context in
            let t = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 3600)
            ZStack {
                if roomy, tier == .legendary { rays(t) }
                if roomy, tier >= .epic { halo(t) }
                fire(t)
                if roomy, tier >= .rare { embers(t) }
                if roomy, tier == .legendary { orbit(t) }
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
        .task(id: hero) {
            guard hero else { return }
            settled = false
            try? await Task.sleep(for: Self.burn)
            if !Task.isCancelled { settled = true }
        }
    }

    private func fire(_ t: Double) -> some View {
        let w = size * (tier >= .epic ? 0.86 : 0.78), h = size * (tier >= .epic ? 1.08 : 1.0)
        return Rectangle()
            .fill(.white)
            .frame(width: w, height: h)
            .colorEffect(ShaderLibrary.noopFlame(
                .float2(w, h), .float(Float(t)), .float(Float(tier.rawValue)),
                .color(skin.outer[0]), .color(skin.outer[1]), .color(skin.outer[2]), .color(skin.core[0])))
            .offset(y: -(h - size) / 2)
    }

    private func embers(_ t: Double) -> some View {
        let count = tier == .rare ? 7 : tier == .epic ? 10 : 14
        return Canvas { ctx, box in
            for i in 0..<count {
                let seed = Double(i) * 12.9898
                let period = 1.6 + frac(sin(seed) * 43758.5) * 1.4
                let p = frac(t / period + frac(sin(seed * 3.1) * 9183.1))
                let x = box.width * (0.5 + (frac(sin(seed * 7.7) * 1234.5) - 0.5) * 0.5 + sin(t * 2 + seed) * 0.04 * p)
                let y = box.height * (0.45 - p * 0.45)
                let r = size * (0.03 + 0.022 * frac(sin(seed * 5.3) * 777.7)) * (1 - p * 0.55)
                let colour = i.isMultiple(of: 3) ? skin.core[0] : skin.outer[i.isMultiple(of: 2) ? 0 : 1]
                let life = (1 - p) * min(1, p * 4)

                let g = r * 2.6
                ctx.opacity = life * 0.35
                ctx.fill(Path(ellipseIn: CGRect(x: x - g, y: y - g, width: g * 2, height: g * 2)),
                         with: .radialGradient(Gradient(colors: [skin.glow, skin.glow.opacity(0)]),
                                               center: CGPoint(x: x, y: y), startRadius: 0, endRadius: g))
                ctx.opacity = life
                ctx.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)), with: .color(colour))
            }
        }
        .frame(width: size * 1.4, height: size * 1.4)
        .blendMode(.plusLighter)
        .allowsHitTesting(false)
    }

    private func halo(_ t: Double) -> some View {
        Circle()
            .strokeBorder(AngularGradient(colors: [skin.outer[0], skin.glow.opacity(0.1), skin.outer[1], skin.glow.opacity(0.1), skin.outer[0]],
                                          center: .center),
                          lineWidth: size * 0.035)
            .frame(width: size * 1.18, height: size * 1.18)
            .rotationEffect(.radians(t * 0.6))
            .blur(radius: size * 0.012)
            .opacity(0.8)
            .offset(y: size * 0.04)
    }

    private func rays(_ t: Double) -> some View {
        Circle()
            .fill(AngularGradient(colors: Array(repeating: [skin.glow.opacity(0.45), .clear, .clear], count: 6).flatMap { $0 } + [skin.glow.opacity(0.45)],
                                  center: .center))
            .frame(width: size * 1.7, height: size * 1.7)
            .mask(RadialGradient(colors: [.black, .clear], center: .center, startRadius: size * 0.2, endRadius: size * 0.85))
            .rotationEffect(.radians(-t * 0.25))
            .blendMode(.plusLighter)
    }

    private func orbit(_ t: Double) -> some View {
        Canvas { ctx, box in
            let c = CGPoint(x: box.width / 2, y: box.height / 2 + size * 0.05)
            for i in 0..<3 {
                let a = t * 1.4 + Double(i) * 2 * .pi / 3
                let p = CGPoint(x: c.x + cos(a) * size * 0.55, y: c.y + sin(a) * size * 0.16)
                let front = sin(a) > 0
                let r = size * (front ? 0.04 : 0.025)
                ctx.opacity = front ? 1 : 0.45
                ctx.addFilter(.shadow(color: skin.glow, radius: r * 2))
                ctx.fill(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)), with: .color(skin.core[0]))
            }
        }
        .frame(width: size * 1.4, height: size * 1.4)
        .blendMode(.plusLighter)
        .allowsHitTesting(false)
    }

    private func frac(_ v: Double) -> Double { v - floor(v) }
}
#endif
