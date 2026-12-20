#if os(iOS)
import SwiftUI
import StrandDesign

extension EnvironmentValues {

    @Entry var noopSkyWeather: DaySky.Now? = nil

    @Entry var noopSkyFrost: Double = 0
}

extension View {

    func noopCardWeather() -> some View { modifier(NoopCardWeather()) }

    func noopFrostRim<S: Shape>(_ shape: S) -> some View { modifier(NoopFrostRim(shape: shape)) }
}

private struct NoopFrostRim<S: Shape>: ViewModifier {
    let shape: S
    @Environment(\.noopSkyFrost) private var frost

    func body(content: Content) -> some View {
        content.overlay {
            if frost > 0 {
                GeometryReader { g in

                    let w = min(g.size.width, g.size.height) * (0.04 + 0.05 * frost)
                    Rectangle()
                        .fill(.white)
                        .colorEffect(ShaderLibrary.noopFrostTexture())
                        .mask { shape.stroke(.white, lineWidth: w * 2).blur(radius: w * 0.4) }
                        .clipShape(shape)
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
                .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 3), value: frost > 0)
    }
}

private struct NoopCardWeather: ViewModifier {
    @Environment(\.noopSkyWeather) private var sky

    func body(content: Content) -> some View {
        content.overlay(alignment: .top) {
            if let sky, NoopCardEdgeWeather.shows(sky.condition) {
                NoopOwnGraph { NoopCardEdgeWeather(now: sky) }
                    .frame(height: NoopCardEdgeWeather.band)
                    .offset(y: -NoopCardEdgeWeather.band + 2)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
    }
}

struct NoopCardEdgeWeather: View {
    let now: DaySky.Now

    static let band: CGFloat = 30
    static func shows(_ c: DaySky.Condition) -> Bool { [.drizzle, .rain, .downpour, .storm, .snow].contains(c) }

    var body: some View {
        let snow = now.condition == .snow
        NoopAnimatedTimeline(minimumInterval: snow ? 1 / 15 : 1 / 30) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            Canvas { ctx, size in
                if snow { Self.snow(&ctx, size: size, t: t, now: now) } else { Self.rain(&ctx, size: size, t: t, now: now) }
            }
        }
    }

    private static func rain(_ ctx: inout GraphicsContext, size: CGSize, t: Double, now: DaySky.Now) {
        let heavy = now.condition == .downpour || now.condition == .storm
        let fine = now.condition == .drizzle
        let (more, _) = NoopWeatherSky.rainStrength(perHour: now.rainPerHour, fine: fine, heavy: heavy)
        let edge = Double(size.height) - 2
        let inset = 20.0, span = Double(size.width) - 2 * inset
        guard span > 0 else { return }
        let life = 0.36, gravity = 420.0
        let scale = fine ? 0.6 : heavy ? 1.2 : 1
        for i in 0..<Int((8 * more).rounded()) {
            let period = 0.6 + 0.9 * unit(Double(i) * 1.7)
            let k = t / period + unit(Double(i) * 3.1)
            let cycle = floor(k)
            let u = (k - cycle) * period / life

            let toImpact = period * (1 - (k - cycle))
            if toImpact < 0.07 {
                let next = Double(i) * 13.7 + (cycle + 1) * 1.31
                let nx = inset + span * unit(next)
                let head = edge - 1 - 260 * toImpact
                var fall = Path()
                fall.move(to: CGPoint(x: nx, y: head - 9 * scale))
                fall.addLine(to: CGPoint(x: nx, y: head))
                ctx.stroke(fall, with: .linearGradient(Gradient(colors: [.white.opacity(0), .white.opacity(0.55)]),
                                                       startPoint: CGPoint(x: nx, y: head - 9 * scale), endPoint: CGPoint(x: nx, y: head)),
                           style: StrokeStyle(lineWidth: 1.1 * scale, lineCap: .round))
            }
            guard u < 1 else { continue }
            let seed = Double(i) * 13.7 + cycle * 1.31
            let x = inset + span * unit(seed)
            let s = scale * (1.0 + 0.8 * unit(seed + 2))
            let w = (4 + 14 * u) * s
            ctx.fill(Path(ellipseIn: CGRect(x: x - w / 2, y: edge - 1.4, width: w, height: 2.6)),
                     with: .color(.white.opacity(0.65 * (1 - u) * (1 - u))))
            let tau = u * life
            for j in 0..<3 {
                let sj = seed + Double(j) * 5.3
                let vx = (unit(sj) * 2 - 1) * 42 * s
                let vy = (50 + 40 * unit(sj + 1)) * s
                let py = edge - 1 - vy * tau + 0.5 * gravity * tau * tau
                guard py <= edge else { continue }
                let r = (0.7 + 0.5 * unit(sj + 2)) * s
                ctx.fill(Path(ellipseIn: CGRect(x: x + vx * tau - r, y: py - r, width: r * 2, height: r * 2)),
                         with: .color(.white.opacity(0.9 * (1 - u))))
            }
        }
    }

    private static func snow(_ ctx: inout GraphicsContext, size: CGSize, t: Double, now: DaySky.Now) {
        let more = NoopWeatherSky.snowStrength(perHour: now.snowPerHour)
        let edge = Double(size.height) - 2
        let w = Double(size.width), inset = 12.0
        guard w > 2 * inset + 20 else { return }
        let thick = 1.4 + 1.3 * min(1.5, more)
        func rimTop(_ x: Double) -> Double {
            let taper = min(1, (x - inset) / 18, (w - inset - x) / 18)
            let lump = 0.7 + 0.18 * sin(x / 23 + 1.3) + 0.12 * sin(x / 8.7)
            return edge + 0.6 - thick * max(0, taper) * lump
        }
        var rim = Path()
        rim.move(to: CGPoint(x: inset, y: edge + 0.6))
        for x in stride(from: inset, through: w - inset, by: 3) { rim.addLine(to: CGPoint(x: x, y: rimTop(x))) }
        rim.addLine(to: CGPoint(x: w - inset, y: edge + 0.6))
        rim.closeSubpath()
        ctx.fill(rim, with: .linearGradient(Gradient(colors: [.white.opacity(0.85), .white.opacity(0.5)]),
                                            startPoint: CGPoint(x: 0, y: edge - thick), endPoint: CGPoint(x: 0, y: edge + 0.6)))
        for i in 0..<Int((6 * more).rounded()) {
            let period = 3.5 + 2.5 * unit(Double(i) * 2.9)
            let k = t / period + unit(Double(i) * 6.1)
            let cycle = floor(k)
            let f = (k - cycle) * period
            let seed = Double(i) * 9.1 + cycle * 2.7
            let x0 = inset + 10 + (w - 2 * inset - 20) * unit(seed)
            let r = 1.1 + 0.7 * unit(seed + 1)
            let fall = 1.1
            let rest = rimTop(x0) - r * 0.4
            let y: Double, x: Double, a: Double
            if f < fall {
                let p = f / fall
                y = rest - 22 * (1 - p)
                x = x0 + sin(f * 3 + seed) * 2.5 * (1 - p)
                a = min(1, p * 4) * 0.8
            } else {
                y = rest
                x = x0
                a = 0.8 * max(0, 1 - (f - fall) / (period - fall))
            }
            ctx.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)), with: .color(.white.opacity(a)))
        }
    }

    static func unit(_ x: Double) -> Double { let v = sin(x * 12.9898 + 4.1414) * 43_758.5453; return v - floor(v) }
}

struct NoopGlassDrops: View {
    let now: DaySky.Now
    let live: Bool

    var body: some View {
        NoopAnimatedTimeline(minimumInterval: 1 / 20, paused: !live) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            Canvas { ctx, size in draw(&ctx, size: size, t: t) }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func draw(_ ctx: inout GraphicsContext, size: CGSize, t: Double) {
        let heavy = now.condition == .downpour || now.condition == .storm
        let fine = now.condition == .drizzle
        let (more, _) = NoopWeatherSky.rainStrength(perHour: now.rainPerHour, fine: fine, heavy: heavy)
        let w = Double(size.width), h = Double(size.height) * 0.8
        let u = NoopCardEdgeWeather.unit

        let glint = now.condition == .storm ? NoopWeatherSky.flashStrength(t) : 0
        for i in 0..<Int((26 * more).rounded()) {
            let period = 9 + 10 * u(Double(i) * 2.3)
            let k = t / period + u(Double(i) * 4.7)
            let cycle = floor(k)
            let f = (k - cycle) * period
            let seed = Double(i) * 7.1 + cycle * 3.3
            let x0 = w * u(seed), y0 = h * 0.9 * u(seed + 1)
            var r = (fine ? 1.2 : 1.6) + 3.2 * pow(u(seed + 2), 2)
            let runs = r > 3 && u(seed + 3) < 0.6
            let sitEnd = period * (0.35 + 0.3 * u(seed + 4))
            var x = x0, y = y0
            var a = min(1, f / 0.12)
            if runs && f > sitEnd {
                let s = f - sitEnd
                let speed = 60 + 90 * u(seed + 5)
                let travel = speed * (s - 0.5 * (1 - exp(-s / 0.5)))
                y = y0 + travel
                x = x0 + sin(s * 2.6 + seed) * 1.6
                r *= max(0.6, 1 - s * 0.12)
                a *= max(0, 1 - max(0, y - h) / 40)

                var ty = y0 + 6
                while ty < y - r * 2 {
                    let age = (ty - y0) / max(1, travel)
                    let tr = r * (0.22 + 0.18 * u(ty + seed))
                    let ta = 0.8 * (0.35 + 0.65 * age) * max(0, 1 - (f - sitEnd) / (period - sitEnd))
                    lens(&ctx, x: x0 + sin((ty - y0) / speed * 2.6 + seed) * 1.6, y: ty, r: tr, a: ta, glint: glint)
                    ty += 7 + 6 * u(ty * 0.37 + seed)
                }
            } else {

                a *= min(1, max(0, (period - f) / 1.5))
            }

            if f < 0.3 {
                let p = f / 0.3, rr = r * (1.2 + 1.6 * p)
                ctx.stroke(Path(ellipseIn: CGRect(x: x0 - rr, y: y0 - rr, width: rr * 2, height: rr * 2)),
                           with: .color(.white.opacity(0.28 * (1 - p))), lineWidth: 0.7)
            }
            if a > 0.01 { lens(&ctx, x: x, y: y, r: r, a: a, glint: glint) }
        }
    }

    private func lens(_ ctx: inout GraphicsContext, x: Double, y: Double, r: Double, a: Double, glint: Double = 0) {
        let rect = CGRect(x: x - r, y: y - r * 1.1, width: r * 2, height: r * 2.2)
        let shape = Path(ellipseIn: rect)
        ctx.fill(shape, with: .linearGradient(Gradient(colors: [.black.opacity(0.22 * a), .white.opacity(0.3 * a)]),
                                              startPoint: CGPoint(x: x, y: rect.minY), endPoint: CGPoint(x: x, y: rect.maxY)))
        ctx.stroke(shape, with: .color(.black.opacity(0.16 * a)), lineWidth: 0.6)
        let hr = max(0.5, r * 0.32)
        ctx.fill(Path(ellipseIn: CGRect(x: x - r * 0.42 - hr / 2, y: y - r * 0.6 - hr / 2, width: hr, height: hr)),
                 with: .color(.white.opacity(0.75 * a)))
        if glint > 0 {

            ctx.stroke(shape, with: .color(.white.opacity(0.55 * glint * a)), lineWidth: 0.8)
            ctx.fill(Path(ellipseIn: CGRect(x: x - r * 0.42 - hr, y: y - r * 0.6 - hr, width: hr * 2, height: hr * 2)),
                     with: .color(.white.opacity(0.9 * glint * a)))
        }
    }
}

struct NoopGlassFrost: View {

    let amount: Double
    @State private var shown = 0.0

    @State private var lead: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static func amount(tempC: Double) -> Double { tempC > 0 ? 0 : min(1, 0.35 + -tempC * 0.06) }

    var body: some View {
        Rectangle()
            .fill(.white)
            .modifier(NoopFrostEffect(amount: shown, lead: lead))

            .onGeometryChange(for: CGFloat.self) { -$0.frame(in: .global).minX } action: { lead = max(0, $0) }
            .onAppear { grow(to: amount, over: 6) }
            .onChange(of: amount) { _, a in grow(to: a, over: 3) }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private func grow(to a: Double, over seconds: Double) {
        if reduceMotion { shown = a } else { withAnimation(.easeOut(duration: seconds)) { shown = a } }
    }
}

private struct NoopFrostEffect: ViewModifier, Animatable {
    var amount: Double
    let lead: CGFloat
    var animatableData: Double {
        get { amount }
        set { amount = newValue }
    }

    func body(content: Content) -> some View {
        let a = Float(amount), l = Float(lead)
        return content.visualEffect { view, proxy in

            let screen = Float(proxy.size.width) - 2 * l
            return view.colorEffect(ShaderLibrary.noopGlassFrost(.float(l), .float(screen), .float(a)))
        }
    }
}
#endif
