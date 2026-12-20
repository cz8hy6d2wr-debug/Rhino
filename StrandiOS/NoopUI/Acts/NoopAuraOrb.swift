import SwiftUI
import StrandDesign

struct NoopAuraOrb: View {

    var shapeScore: Double

    var colorScore: Double
    var paused = false

    var drift: CGFloat = 0

    var haloOpacity: Double = 0.59

    var recolourFrom: Double? = nil

    var changeToken = 0

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(NoopOrbSkin.storageKey) private var orbSkin = ""
    @ObservedObject private var motion = NoopMotionState.shared

    @State private var spinOffset: Double = 0
    @State private var heldSpin: Double?

    @State private var touch: CGPoint?
    @State private var field = NoopAuraField()

    @State private var change: (start: Double, shape: Double, color: Double)?

    @State private var onScreen = true

    @State private var openedAt: Double?

    private var still: Bool { paused || reduceMotion || !onScreen }

    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            let scale = side / NoopAuraOrbModel.referenceSide
            NoopAnimatedTimeline(minimumInterval: 1.0 / 30.0, paused: still, hero: true) { timeline in
            let t = (paused || reduceMotion) ? 4.0 : NoopAuraOrbModel.clock(timeline.date)
            let age = change.map { t - $0.start }.flatMap { $0 >= 0 ? $0 : nil }
            let changing = age.map { $0 < NoopAuraOrbModel.recolourSeconds } ?? false
            let progress = NoopAuraMath.smooth((age ?? 0) / NoopAuraOrbModel.recolourSeconds)
            let color = changing ? (change?.color ?? colorScore) + (colorScore - (change?.color ?? colorScore)) * progress : colorScore
            let form = changing ? (change?.shape ?? shapeScore) : shapeScore
            let palette = NoopOrbSkin.named(orbSkin)?.palette ?? NoopAuraOrbModel.palette(color)
            let wash = LinearGradient(colors: [palette.top, palette.bottom], startPoint: .top, endPoint: .bottom)
            let since = age == nil ? (openedAt ?? t) : (change?.start ?? t) + NoopAuraOrbModel.recolourSeconds
            let moving = NoopAuraOrbModel.offsets(at: t, since: changing ? (openedAt ?? t) : since,
                                                  count: NoopAuraOrbModel.segmentCount(form), score: form)
            var offsets: NoopAuraVector {
                guard changing else { return moving }
                var settling = moving
                settling.scale(by: 1 - progress)
                return settling
            }
            let spin = heldSpin ?? (NoopAuraOrbModel.naturalSpin(t) + spinOffset)
            let inset = NoopAuraOrbModel.inset(form) * scale
            let shape = NoopAmoebaShape(offsets: offsets, inset: inset, unit: scale)
            ZStack {

                let q: CGFloat = 0.25, pad = 50 * scale * q * 2.5
                NoopAmoebaShape(offsets: offsets, inset: inset * q, unit: scale * q)
                    .stroke(wash, lineWidth: 15 * scale * q)
                    .frame(width: side * q, height: side * q)
                    .blur(radius: 50 * scale * q)
                    .padding(pad)
                    .drawingGroup()
                    .scaleEffect(1 / q)
                    .frame(width: side, height: side)
                    .opacity(haloOpacity)

                ZStack {
                shape.fill(wash)
                shape.fill(RadialGradient(stops: [
                    .init(color: .black, location: 0),
                    .init(color: .black, location: 0.6),
                    .init(color: .clear, location: 1)
                ], center: .center, startRadius: 0, endRadius: side / 2))

                shape.stroke(wash, lineWidth: 1.2 * scale).opacity(0.85)

                let lean = motion.isHot
                let centre = touch.map { NoopAuraField.fieldPoint($0, spin: spin, size: geo.size, side: side) }
                let push = NoopAuraOrbModel.push(age: age)
                let fade = (paused || reduceMotion) ? 1 : NoopAuraMath.smooth((t - (openedAt ?? t)) / NoopAuraOrbModel.specksFadeSeconds)
                Canvas { context, size in
                    field.advance(to: t, centre: centre, strength: push, settled: paused || reduceMotion)
                    context.opacity = (t - (openedAt ?? t)) < 0 ? 1 : fade
                    field.draw(in: &context, size: size, spin: spin, scale: scale, stride: lean ? 2 : 1)
                }
                .clipShape(shape)
                }
                .frame(width: side, height: side)
                .drawingGroup()
            }
            .frame(width: side, height: side)

            .background {
                if drift > 0 {
                    Canvas { context, size in
                        NoopAuraDrift.draw(in: &context, size: size, t: t, spin: spin, scale: scale,
                                           rim: side / 2 - inset,
                                           reach: side * drift, tint: palette.bottom)
                    }
                    .drawingGroup()
                    .frame(width: side * (1 + 2 * drift), height: side * (1 + 2 * drift))
                    .allowsHitTesting(false)
                }
            }
            .position(x: geo.size.width / 2, y: geo.size.height / 2)
            }
            .modifier(NoopAuraTouch(touch: $touch))
            .onChange(of: touch) { old, new in
                let natural = NoopAuraOrbModel.naturalSpin(NoopAuraOrbModel.clock(Date()))
                if (old == nil) != (new == nil) {
                    if new != nil { heldSpin = natural + spinOffset }
                    else { spinOffset = (heldSpin ?? natural) - natural; heldSpin = nil }
                }
            }
        }
        .onChange(of: [shapeScore, colorScore]) { old, _ in
            guard !still, openedAt != nil else { return }
            change = (NoopAuraOrbModel.clock(Date()), old[0], recolourFrom ?? old[1])
        }
        .onChange(of: changeToken) {
            guard !still, openedAt != nil else { return }
            change = (NoopAuraOrbModel.clock(Date()), shapeScore, recolourFrom ?? colorScore)
        }
        .onAppear {
            onScreen = true
            if !still { openedAt = NoopAuraOrbModel.clock(Date()) }
            #if DEBUG
            if CommandLine.arguments.contains("--noop-orb-change") {
                change = (NoopAuraOrbModel.clock(Date()) + 8, 0.7, 1)
            }
            #endif
        }

        .onChange(of: still) { _, isStill in
            if !isStill, openedAt == nil { openedAt = NoopAuraOrbModel.clock(Date()) }
        }
        .onDisappear { onScreen = false }
        .modifier(NoopAuraVisibility(onScreen: $onScreen))
        .accessibilityHidden(true)
    }
}

enum NoopAuraOrbModel {

    static let referenceSide: CGFloat = 260

    static let recolourSeconds = 2.0

    static let burstSeconds = 0.75

    static let specksFadeSeconds = 4.25

    static func push(age: Double?) -> Double {
        guard let age else { return -6 }
        if age < recolourSeconds { return 12 }
        return age < recolourSeconds + burstSeconds ? -12 : -6
    }

    static func clock(_ date: Date) -> Double { date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 3600) }

    static func naturalSpin(_ t: Double) -> Double { t / 30 * 2 * .pi }

    static func segmentCount(_ score: Double) -> Int {
        let s = min(max(score, 0), 1)
        let n = s > 0.5 ? 2 * (s - 0.5) * 11 + 14 : 2 * s * 9 + 5
        return Int(n.rounded())
    }

    static func inset(_ score: Double) -> CGFloat { CGFloat(27.2 - 7.4 * min(max(score, 0), 1)) }

    static func offsets(at t: Double, since: Double, count: Int, score: Double) -> NoopAuraVector {
        let s = min(max(score, 0), 1)
        let lower = -27.4 * s, upper = 27.2 - 7.4 * s

        let first = t >= since ? Int(since.rounded(.down)) : Int.min
        func unit(_ second: Int, _ point: Int, _ salt: Double) -> Double {
            let x = sin(Double(second) * 12.9898 + Double(point) * 78.233 + salt) * 43_758.5453
            return x - x.rounded(.down)
        }
        func target(_ second: Int, _ point: Int) -> Double {
            guard second >= first, unit(second, point, 4.1) < 0.5 else { return 0 }
            return lower + (upper - lower) * unit(second, point, 0)
        }
        func ease(_ u: Double) -> Double {
            let v = min(max(u, 0), 1)
            return v * v * (3 - 2 * v)
        }
        let now = Int(t.rounded(.down))
        return NoopAuraVector((0..<count).map { point in
            var value = target(now - 6, point)
            for second in (now - 5)...now {
                value += (target(second, point) - target(second - 1, point)) * ease((t - Double(second)) / 6)
            }
            return value
        })
    }

    static let neutralScore = 2.0 / 3.0

    static func colorScore(yearsDifference d: Double?) -> Double {
        guard let d else { return 0 }
        return d >= 0 ? 2.0 / 3.0 + min(d, 1) / 3 : max(0, 1.0 / 3.0 * (1 + d))
    }

    private static let palettes: [(UInt32, UInt32)] = [
        (0x00F19F, 0x79FFBF), (0x00F19F, 0x70C0FF), (0x69D3DD, 0x70C0FF), (0xFFA722, 0xFFE66A)
    ]

    static func palette(_ score: Double) -> (top: Color, bottom: Color) {
        let s = min(max(score, 0), 1) * Double(palettes.count - 1)
        let i = min(Int(s), palettes.count - 2), t = s - Double(i)
        let a = palettes[i], b = palettes[i + 1]
        return (mix(a.0, b.0, t), mix(a.1, b.1, t))
    }

    private static func mix(_ a: UInt32, _ b: UInt32, _ t: Double) -> Color {
        func c(_ v: UInt32, _ shift: UInt32) -> Double { Double((v >> shift) & 0xFF) / 255 }
        return Color(red: c(a, 16) + (c(b, 16) - c(a, 16)) * t,
                     green: c(a, 8) + (c(b, 8) - c(a, 8)) * t,
                     blue: c(a, 0) + (c(b, 0) - c(a, 0)) * t)
    }
}

struct NoopAuraVector: VectorArithmetic {
    var values: [Double]
    init(_ values: [Double]) { self.values = values }

    static var zero: NoopAuraVector { NoopAuraVector([]) }
    static func + (l: NoopAuraVector, r: NoopAuraVector) -> NoopAuraVector { combine(l, r, +) }
    static func - (l: NoopAuraVector, r: NoopAuraVector) -> NoopAuraVector { combine(l, r, -) }
    mutating func scale(by rhs: Double) { values = values.map { $0 * rhs } }
    var magnitudeSquared: Double { values.reduce(0) { $0 + $1 * $1 } }

    private static func combine(_ l: NoopAuraVector, _ r: NoopAuraVector, _ op: (Double, Double) -> Double) -> NoopAuraVector {
        let n = max(l.values.count, r.values.count)
        return NoopAuraVector((0..<n).map { i in
            op(i < l.values.count ? l.values[i] : 0, i < r.values.count ? r.values[i] : 0)
        })
    }
}

struct NoopAmoebaShape: Shape {
    var offsets: NoopAuraVector
    var inset: CGFloat
    var unit: CGFloat = 1

    var animatableData: NoopAuraVector {
        get { offsets }
        set { offsets = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let n = offsets.values.count
        guard n >= 3 else { return Path(ellipseIn: rect.insetBy(dx: inset, dy: inset)) }
        let c = CGPoint(x: rect.midX, y: rect.midY)
        let base = Double(min(rect.width, rect.height) / 2 - inset)
        let k = 4.0 / 3.0 * tan(Double.pi / (2 * Double(n)))
        let pts: [(p: CGPoint, tan: CGVector)] = (0..<n).map { i in
            let a = Double(i) / Double(n) * 2 * .pi - .pi / 2
            let r = max(1, base + offsets.values[i] * Double(unit))
            let p = CGPoint(x: c.x + CGFloat(cos(a) * r), y: c.y + CGFloat(sin(a) * r))
            return (p, CGVector(dx: -sin(a) * r * k, dy: cos(a) * r * k))
        }
        var path = Path()
        path.move(to: pts[0].p)
        for i in 1...n {
            let prev = pts[i - 1], cur = pts[i % n]
            path.addCurve(to: cur.p,
                          control1: CGPoint(x: prev.p.x + prev.tan.dx, y: prev.p.y + prev.tan.dy),
                          control2: CGPoint(x: cur.p.x - cur.tan.dx, y: cur.p.y - cur.tan.dy))
        }
        path.closeSubpath()
        return path
    }
}

final class NoopAuraField {
    private struct Speck {
        var x, y, vx, vy: Double
        let born, size: Double
    }

    private static let birthsPerSecond = 90.0
    private static let lifespan = 5.0
    private static let most = 450
    private static let growth = 30.0

    private static let shades = 8

    private static let brightest = 0.5

    private var specks: [Speck] = []
    private var last: Double?
    private var owed = 0.0
    private var now = 0.0

    static func fieldPoint(_ p: CGPoint, spin: Double, size: CGSize, side: CGFloat) -> CGPoint {
        let x = Double(p.x - size.width / 2) / Double(side), y = Double(p.y - size.height / 2) / Double(side)
        let c = cos(-spin), s = sin(-spin)
        return CGPoint(x: 0.5 + x * c - y * s, y: 0.5 + x * s + y * c)
    }

    func advance(to t: Double, centre: CGPoint?, strength: Double, settled: Bool) {
        if settled {
            if specks.isEmpty {
                for step in 0..<50 { advance(to: Double(step) * 0.1, centre: nil, strength: strength, settled: false) }
                last = nil
            }
            return
        }

        let dt = last.map { min(max(t - $0, 0), 0.1) } ?? 0
        last = t
        now += dt
        owed += Self.birthsPerSecond * dt
        while owed >= 1 {
            owed -= 1
            if specks.count < Self.most { specks.append(Self.born(at: now)) }
        }
        specks.removeAll { now - $0.born >= Self.lifespan }
        let cx = centre.map { Double($0.x) } ?? 0.5, cy = centre.map { Double($0.y) } ?? 0.5
        let pull = strength / 1000
        for i in specks.indices {
            let dx = cx - specks[i].x, dy = cy - specks[i].y
            let d2 = dx * dx + dy * dy
            if d2 > 0 {
                let d = d2.squareRoot(), a = pull / (d2 + 0.0025) * dt / d
                specks[i].x += dx * a
                specks[i].y += dy * a
            }
            specks[i].x += specks[i].vx * dt
            specks[i].y += specks[i].vy * dt
        }
    }

    private static func born(at now: Double) -> Speck {
        let angle = Double.random(in: 0..<(2 * .pi)), radius = Double.random(in: 0...0.5)
        let heading = Double.random(in: 0..<(2 * .pi)), speed = Double.random(in: -0.075...0.075)
        return Speck(x: 0.5 + cos(angle) * radius, y: 0.5 + sin(angle) * radius,
                     vx: cos(heading) * speed, vy: sin(heading) * speed,
                     born: now, size: Double.random(in: -0.08...0.40))
    }

    func draw(in context: inout GraphicsContext, size: CGSize, spin: Double, scale: CGFloat, stride step: Int) {
        let side = Double(min(size.width, size.height))
        let cosine = cos(spin), sine = sin(spin)
        var cores = [Path](repeating: Path(), count: Self.shades)
        var edges = [Path](repeating: Path(), count: Self.shades)
        for i in Swift.stride(from: 0, to: specks.count, by: step) {
            let speck = specks[i]
            let life = (now - speck.born) / Self.lifespan
            let width = abs(speck.size) * (1 + (Self.growth - 1) * life) * Double(scale)
            guard width > 0.15 else { continue }
            let alpha = life < 0.5 ? 1 : 1 - (life - 0.5) * 2
            let shade = min(Self.shades - 1, Int(alpha * Double(Self.shades)))
            let ux = speck.x - 0.5, uy = speck.y - 0.5
            let x = size.width / 2 + CGFloat((ux * cosine - uy * sine) * side)
            let y = size.height / 2 + CGFloat((ux * sine + uy * cosine) * side)
            let w = CGFloat(width)
            cores[shade].addEllipse(in: CGRect(x: x - w / 2, y: y - w / 2, width: w, height: w))

            if w > 2 {
                let e = w * 1.12
                edges[shade].addEllipse(in: CGRect(x: x - e / 2, y: y - e / 2, width: e, height: e))
            }
        }
        for shade in 0..<Self.shades {
            let alpha = (Double(shade) + 0.5) / Double(Self.shades) * Self.brightest
            context.fill(edges[shade], with: .color(.white.opacity(alpha * 0.25)))
            context.fill(cores[shade], with: .color(.white.opacity(alpha)))
        }
    }
}

enum NoopAuraEmbers {
    static func draw(in context: inout GraphicsContext, size: CGSize, t: Double, spin: Double, scale: CGFloat,
                     tint: Color = .white, pushes: [(t: Double, p: CGPoint)] = [], emitter: (Double) -> CGPoint) {
        let centre = CGPoint(x: size.width / 2, y: size.height / 2)
        let r = Double(min(size.width, size.height)) / 2
        context.blendMode = .plusLighter
        for i in 0..<230 {
            let h = { (k: Int) in NoopAuraMath.hash(i * 13 + k) }
            let life = 2.5 + 1.5 * h(1)
            let p = ((t + h(2) * life * 7) / life).truncatingRemainder(dividingBy: 1)
            let origin = emitter(t - p * life)
            let travel = 1 - (1 - p) * (1 - p)

            let fromAge = abs(origin.x - centre.x) < 0.5 && abs(origin.y - centre.y) < 0.5
            let start = fromAge ? 0.4 : 0.03
            let dist = r * (start + (0.5 + 0.48 * sqrt(h(3)) - start) * travel)
            let angle = h(4) * 2 * .pi + spin + (h(5) < 0.5 ? 1 : -1) * 0.5 * travel
            var x = origin.x + CGFloat(cos(angle) * dist), y = origin.y + CGFloat(sin(angle) * dist)

            let born = t - p * life
            let clear = r * (0.17 + 0.05 * h(8))
            for m in pushes where m.t > born + 0.1 {
                let dx = Double(x - m.p.x), dy = Double(y - m.p.y)
                let d = (dx * dx + dy * dy).squareRoot()
                guard d < clear else { continue }
                let ux = d > 0.001 ? dx / d : cos(h(9) * 2 * .pi), uy = d > 0.001 ? dy / d : sin(h(9) * 2 * .pi)
                x = m.p.x + CGFloat(ux * clear); y = m.p.y + CGFloat(uy * clear)
            }
            let big = h(6) > 0.88
            let grown = 0.2 + 0.8 * travel
            let s = Double(scale) * (big ? 4.5 + 4.5 * h(7) : 1.3 + 2.4 * h(7)) * grown

            let alpha = NoopAuraMath.step(0, 0.18, p) * (1 - NoopAuraMath.step(0.72, 1, p)) * (big ? 0.45 : 0.95)
            guard alpha > 0.02 else { continue }
            let rect = CGRect(x: x - s / 2, y: y - s / 2, width: s, height: s)
            if big {

                context.fill(Path(ellipseIn: rect), with: .radialGradient(
                    Gradient(colors: [tint.opacity(alpha), tint.opacity(alpha * 0.55), tint.opacity(0)]),
                    center: CGPoint(x: x, y: y), startRadius: 0, endRadius: s / 2))
            } else {
                context.fill(Path(ellipseIn: rect), with: .color(tint.opacity(alpha)))
                context.fill(Path(ellipseIn: rect.insetBy(dx: s * 0.3, dy: s * 0.3)), with: .color(.white.opacity(alpha * 0.5)))
            }
        }
    }
}

enum NoopAuraDrift {
    static func draw(in context: inout GraphicsContext, size: CGSize, t: Double, spin: Double, scale: CGFloat,
                     rim: CGFloat, reach: CGFloat, tint: Color) {
        let c = CGPoint(x: size.width / 2, y: size.height / 2)
        context.blendMode = .plusLighter
        for i in 0..<140 {
            let h = { (k: Int) in NoopAuraMath.hash(i * 17 + 5000 + k) }
            let life = 6 + 5 * h(1)
            let p = ((t + h(2) * life * 9) / life).truncatingRemainder(dividingBy: 1)
            let travel = 1 - pow(1 - p, 1.6)
            let dist = Double(rim) * (0.88 + 0.1 * h(3)) + Double(reach) * (0.15 + 0.85 * h(4)) * travel
            let angle = h(5) * 2 * .pi + spin * 0.5 + (h(6) - 0.5) * 0.6 * p
            let x = c.x + CGFloat(cos(angle) * dist), y = c.y + CGFloat(sin(angle) * dist)
            let away = max(0, (dist - Double(rim)) / Double(reach))
            let fade = NoopAuraMath.step(0, 0.12, p) * pow(max(0, 1 - away), 1.4)
            let big = h(7) > 0.85
            let s = Double(scale) * (big ? 3.5 + 4 * h(8) : 1.2 + 2.2 * h(8)) * (1 - 0.35 * travel)
            let alpha = fade * (big ? 0.45 : 0.8)
            guard alpha > 0.02 else { continue }
            let rect = CGRect(x: x - s / 2, y: y - s / 2, width: s, height: s)
            let color = h(9) > 0.85 ? Color.white : tint
            if big {
                context.fill(Path(ellipseIn: rect.insetBy(dx: -s * 0.6, dy: -s * 0.6)), with: .radialGradient(
                    Gradient(colors: [color.opacity(alpha), color.opacity(0)]),
                    center: CGPoint(x: x, y: y), startRadius: 0, endRadius: s * 1.1))
            } else {
                context.fill(Path(ellipseIn: rect), with: .color(color.opacity(alpha)))
            }
        }
    }
}

enum NoopAuraMath {
    static func hash(_ n: Int) -> Double {
        let x = sin(Double(n) * 127.1 + 311.7) * 43_758.5453
        return x - floor(x)
    }
    static func smooth(_ x: Double) -> Double { let c = max(0, min(1, x)); return c * c * (3 - 2 * c) }
    static func step(_ a: Double, _ b: Double, _ x: Double) -> Double { smooth((x - a) / (b - a)) }
}

private struct NoopAuraVisibility: ViewModifier {
    @Binding var onScreen: Bool

    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content.onScrollVisibilityChange(threshold: 0.02) { onScreen = $0 }
        } else {
            content
        }
    }
}

private struct NoopAuraTouch: ViewModifier {
    @Binding var touch: CGPoint?

    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content.gesture(NoopAuraTouchRecognizer(touch: $touch))
        } else {
            content
        }
    }
}

@available(iOS 18.0, *)
private struct NoopAuraTouchRecognizer: UIGestureRecognizerRepresentable {
    @Binding var touch: CGPoint?

    func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
        let press = UILongPressGestureRecognizer()
        press.minimumPressDuration = 0.12
        press.allowableMovement = 10
        return press
    }

    func handleUIGestureRecognizerAction(_ recognizer: UILongPressGestureRecognizer, context: Context) {
        switch recognizer.state {
        case .began, .changed: touch = context.converter.localLocation
        default: touch = nil
        }
    }
}
