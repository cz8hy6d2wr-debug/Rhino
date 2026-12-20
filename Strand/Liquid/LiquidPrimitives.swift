import SwiftUI
import StrandDesign

enum LiquidRender {

    static func vessel(_ base: GraphicsContext, _ size: CGSize, _ sim: LiquidSim, now: Double, tint: Color) {
        let diameter = max(2, min(size.width, size.height) - 3)
        let rect = CGRect(x: (size.width - diameter) / 2, y: (size.height - diameter) / 2,
                          width: diameter, height: diameter)
        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        let radius = diameter * 0.39
        let lineWidth = max(5, diameter * 0.105)
        let cap = StrokeStyle(lineWidth: lineWidth, lineCap: .round)
        var ctx = base

        let shadowRect = rect.offsetBy(dx: 0, dy: max(1, diameter * 0.010))
        ctx.fill(Path(ellipseIn: shadowRect), with: .color(Color.black.opacity(0.14)))

        ctx.fill(Path(ellipseIn: rect), with: .linearGradient(
            Gradient(colors: [
                NoopVisualStyle.surfaceTop,
                NoopVisualStyle.surfaceBottom
            ]),
            startPoint: CGPoint(x: rect.midX, y: rect.minY),
            endPoint: CGPoint(x: rect.midX, y: rect.maxY)
        ))

        ctx.fill(Path(ellipseIn: rect), with: .radialGradient(
            Gradient(stops: [
                .init(color: Color.white.opacity(0.07), location: 0.00),
                .init(color: Color.white.opacity(0.02), location: 0.42),
                .init(color: Color.clear, location: 0.72),
                .init(color: Color.black.opacity(0.10), location: 1.00)
            ]),
            center: CGPoint(x: rect.midX, y: rect.minY + diameter * 0.32),
            startRadius: 0,
            endRadius: diameter * 0.52
        ))

        ctx.fill(Path(ellipseIn: rect), with: .linearGradient(
            Gradient(stops: [
                .init(color: Color.clear, location: 0.00),
                .init(color: Color.clear, location: 0.55),
                .init(color: Color.black.opacity(0.06), location: 1.00)
            ]),
            startPoint: CGPoint(x: rect.midX, y: rect.minY),
            endPoint: CGPoint(x: rect.midX, y: rect.maxY)
        ))

        let track = fullArc(center: center, radius: radius)

        ctx.stroke(track, with: .linearGradient(
            Gradient(colors: [
                Color.white.opacity(0.08),
                NoopVisualStyle.border.opacity(0.18),
                NoopVisualStyle.border.opacity(0.50)
            ]),
            startPoint: CGPoint(x: rect.midX, y: rect.minY),
            endPoint: CGPoint(x: rect.midX, y: rect.maxY)
        ), style: StrokeStyle(lineWidth: lineWidth + 1.6, lineCap: .round))

        ctx.stroke(track, with: .color(NoopVisualStyle.border.opacity(0.72)), style: cap)

        let level = max(0, min(1, sim.level))
        if level > 0.004 {
            let progress = partialArc(center: center, radius: radius, level: level)

            ctx.stroke(progress, with: .color(tint.opacity(0.18)),
                       style: StrokeStyle(lineWidth: lineWidth + 2.0, lineCap: .round))

            ctx.stroke(progress, with: .linearGradient(
                progressGradient(tint),
                startPoint: CGPoint(x: rect.minX, y: rect.maxY),
                endPoint: CGPoint(x: rect.maxX, y: rect.minY)
            ), style: cap)
        }

        ctx.stroke(Path(ellipseIn: rect.insetBy(dx: 0.5, dy: 0.5)),
                   with: .color(NoopVisualStyle.borderHighlight.opacity(0.55)), lineWidth: 1)
    }

    private static func fullArc(center: CGPoint, radius: CGFloat) -> Path {
        var p = Path()
        p.addArc(center: center, radius: radius, startAngle: .degrees(-90),
                 endAngle: .degrees(270), clockwise: false)
        return p
    }

    private static func partialArc(center: CGPoint, radius: CGFloat, level: Double) -> Path {
        var p = Path()
        p.addArc(center: center, radius: radius, startAngle: .degrees(-90),
                 endAngle: .degrees(-90 + 360 * level), clockwise: false)
        return p
    }

    private static func progressGradient(_ tint: Color) -> Gradient {
        Gradient(stops: [
            .init(color: tint.liquidDarker(0.48), location: 0.00),
            .init(color: tint.liquidLighter(0.38), location: 0.34),
            .init(color: tint.liquidDarker(0.22), location: 0.58),
            .init(color: tint.liquidLighter(0.28), location: 0.82),
            .init(color: tint.liquidDarker(0.35), location: 1.00)
        ])
    }

    static func tube(_ base: GraphicsContext, _ size: CGSize, _ sim: LiquidSim, now: Double,
                     frac: Double, tint: Color, showsHighlight: Bool = true,
                     usesCleanFill: Bool = false) {
        let w = size.width, h = size.height, r = h / 2
        let outline = Path(roundedRect: CGRect(x: 0.5, y: 0.5, width: w - 1, height: h - 1), cornerRadius: r)
        var ctx = base
        ctx.fill(outline, with: .color(NoopVisualStyle.inset))
        ctx.stroke(
            outline,
            with: .color(NoopVisualStyle.border.opacity(0.72)),
            lineWidth: NoopMetrics.hairlineWidth
        )

        var clip = ctx
        clip.clip(to: outline)
        let shift = -sim.a * h * 1.3
        let edge = max(r * 0.8, min(w - 2, frac * (w - 4) + shift))
        let bulge = r * 0.6 + sin(sim.p1 * 2) * sim.energy * h * 0.3 - 0.01 * h * 6
        var p = Path()
        p.move(to: CGPoint(x: 0, y: 0))
        p.addLine(to: CGPoint(x: edge - r * 0.3, y: 0))
        p.addQuadCurve(to: CGPoint(x: edge - r * 0.3, y: h), control: CGPoint(x: edge + bulge, y: h / 2))
        p.addLine(to: CGPoint(x: 0, y: h))
        p.closeSubpath()
        let fillGradient = usesCleanFill
            ? progressGradient(tint)
            : Gradient(colors: [tint.opacity(0.84), tint.liquidDarker(0.28).opacity(0.86)])
        clip.fill(p, with: .linearGradient(
            fillGradient,
            startPoint: CGPoint(x: 0, y: usesCleanFill ? h / 2 : 0),
            endPoint: CGPoint(x: usesCleanFill ? w : 0, y: usesCleanFill ? h / 2 : h)
        ))
        if showsHighlight {
            clip.fill(Path(CGRect(x: 2, y: 1.2, width: max(0, edge - r * 0.6), height: 1)),
                      with: .color(.white.opacity(0.12)))
        }
        if !usesCleanFill {
            for i in 0..<min(8, sim.flecks.count) {
                let f = sim.flecks[i]
                let spark = pow(max(0, sin(f.ph + sim.a * 5 + now * f.sp)), 10)
                if spark < 0.08 { continue }
                let fx = 3 + (f.x + 1.05) / 2.1 * max(1, edge - 8)
                clip.fill(Path(CGRect(x: fx, y: h * 0.15 + f.z * h * 0.7,
                                      width: 1 + spark, height: 1 + spark)),
                          with: .color(.white.opacity(spark * 0.6)))
            }
        }
    }

    static func thread(_ base: GraphicsContext, _ size: CGSize, values: [Double], now: Double,
                       tint: Color, scrubIndex: Int? = nil, segments: [String]? = nil) {
        guard values.count >= 2 else { return }
        let w = size.width, h = size.height, pad = LiquidThreadGeometry.pad

        let bounds = LiquidThreadGeometry.bounds(values)
        let n = values.count
        func px(_ i: Int) -> Double { LiquidThreadGeometry.x(index: i, count: n, width: w) }
        func py(_ v: Double) -> Double { LiquidThreadGeometry.y(value: v, bounds: bounds, height: h) }
        func appendRun(_ p: inout Path, _ lo: Int, _ hi: Int) {

            guard hi > lo else {
                let x = px(lo), y = py(values[lo])
                p.move(to: CGPoint(x: x - 0.6, y: y))
                p.addLine(to: CGPoint(x: x + 0.6, y: y))
                return
            }
            p.move(to: CGPoint(x: px(lo), y: py(values[lo])))
            for i in (lo + 1)..<hi {
                let xc = (px(i) + px(i + 1)) / 2, yc = (py(values[i]) + py(values[i + 1])) / 2
                p.addQuadCurve(to: CGPoint(x: xc, y: yc), control: CGPoint(x: px(i), y: py(values[i])))
            }
            p.addLine(to: CGPoint(x: px(hi), y: py(values[hi])))
        }

        var runs: [ClosedRange<Int>] = [0...(n - 1)]
        if let segs = segments, segs.count == n { runs = hrGapRuns(segments: segs) }
        func curve() -> Path {
            var p = Path()
            for r in runs { appendRun(&p, r.lowerBound, r.upperBound) }
            return p
        }
        var ctx = base

        let line = curve()
        ctx.stroke(line, with: .color(tint.opacity(0.9)), style: StrokeStyle(lineWidth: 2.4, lineCap: .round, lineJoin: .round))

        let phase = -(now * 55).truncatingRemainder(dividingBy: 414)
        ctx.stroke(line, with: .color(.white.opacity(0.55)),
                   style: StrokeStyle(lineWidth: 1.1, lineCap: .round, dash: [14, 400], dashPhase: phase))

        let ex = px(n - 1), ey = py(values[n - 1])
        let pr = 3 + sin(now * 6) * 1.1
        ctx.fill(Path(ellipseIn: CGRect(x: ex - pr - 4, y: ey - pr - 4, width: (pr + 4) * 2, height: (pr + 4) * 2)), with: .color(tint.opacity(0.15)))
        ctx.fill(Path(ellipseIn: CGRect(x: ex - pr, y: ey - pr, width: pr * 2, height: pr * 2)), with: .color(tint))

        if let si = scrubIndex, si >= 0, si < n {
            let sx = px(si), sy = py(values[si])
            var hair = Path()
            hair.move(to: CGPoint(x: sx, y: pad * 0.2))
            hair.addLine(to: CGPoint(x: sx, y: h - pad * 0.2))
            ctx.stroke(hair, with: .color(.white.opacity(0.28)),
                       style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
            ctx.fill(Path(ellipseIn: CGRect(x: sx - 9, y: sy - 9, width: 18, height: 18)), with: .color(tint.opacity(0.18)))
            ctx.fill(Path(ellipseIn: CGRect(x: sx - 4, y: sy - 4, width: 8, height: 8)), with: .color(.white))
            ctx.stroke(Path(ellipseIn: CGRect(x: sx - 4.5, y: sy - 4.5, width: 9, height: 9)), with: .color(tint), lineWidth: 2)
        }
    }
}

struct LiquidTube: View {
    let frac: Double
    let tint: Color
    var height: CGFloat = 14
    var animated: Bool = true
    var showsHighlight: Bool = true
    var usesCleanFill: Bool = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject private var motion = NoopMotionState.shared

    @ObservedObject private var wake = LiquidWake.shared
    @State private var sim = LiquidSim(target: 0)

    @State private var atRest = false

    var body: some View {

        if animated && !motion.poseStill(reduceMotion) && !atRest { liveTube } else { restingTube }
    }

    private var restingTube: some View {
        staticTube
            .onChangeCompat(of: frac) { _ in atRest = false }
            .onChangeCompat(of: wake.tiltEpoch) { _ in atRest = false }
    }

    private var liveTube: some View {

        TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { tl in
            let now = liquidSeconds(tl.date)
            Canvas { context, size in
                sim.step(now: now, tilt: LiquidMotion.shared.tilt, target: frac)
                LiquidRender.tube(context, size, sim, now: now, frac: max(0, min(1, frac)),
                                  tint: tint, showsHighlight: showsHighlight,
                                  usesCleanFill: usesCleanFill)
                if sim.settled, !atRest { Task { @MainActor in atRest = true } }
            }
        }
        .frame(height: height)
        .onChangeCompat(of: frac) { _ in atRest = false }
        .onChangeCompat(of: wake.tiltEpoch) { _ in atRest = false }
        .onAppear { LiquidMotion.shared.acquire() }
        .onDisappear { LiquidMotion.shared.release() }
    }

    private var staticTube: some View {
        Canvas { context, size in
            LiquidRender.tube(context, size, LiquidSim.posed(frac), now: 0,
                              frac: max(0, min(1, frac)), tint: tint,
                              showsHighlight: showsHighlight, usesCleanFill: usesCleanFill)
        }
        .frame(height: height)
    }
}

extension View {

    @ViewBuilder func liquidTapHaptic(trigger: some Equatable) -> some View {
        if #available(iOS 17.0, macOS 14.0, *) {
            self.sensoryFeedback(.impact(weight: .light), trigger: trigger)
        } else {
            self
        }
    }

    @ViewBuilder func liquidSelectionHaptic(trigger: some Equatable) -> some View {
        if #available(iOS 17.0, macOS 14.0, *) {
            self.sensoryFeedback(.selection, trigger: trigger)
        } else {
            self
        }
    }

    @ViewBuilder func liquidMediumHaptic(trigger: some Equatable) -> some View {
        if #available(iOS 17.0, macOS 14.0, *) {
            self.sensoryFeedback(.impact(weight: .medium), trigger: trigger)
        } else {
            self
        }
    }
}

struct LiquidPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.975 : 1)
            .opacity(configuration.isPressed ? 0.86 : 1)
            .animation(.easeOut(duration: 0.16), value: configuration.isPressed)
    }
}

extension View {

    func liquidGlass<S: Shape>(in shape: S, interactive: Bool = false) -> some View {
        modifier(LiquidGlassModifier(shape: shape, interactive: interactive))
    }
}

extension View {

    @ViewBuilder func liquidBottomAnchored() -> some View {
        if #available(iOS 17.0, macOS 14.0, *) {
            self.defaultScrollAnchor(.bottom)
        } else {
            self
        }
    }

    @ViewBuilder func liquidInteractiveKeyboardDismiss() -> some View {
        self.scrollDismissesKeyboard(.interactively)
    }

    @ViewBuilder func liquidWritingTools() -> some View {
        if #available(iOS 18.0, *) {
            self.writingToolsBehavior(.complete)
        } else {
            self
        }
    }

    @ViewBuilder func liquidCrispChatEdges() -> some View {
        if #available(iOS 26.0, *) {
            self.scrollEdgeEffectStyle(.hard, for: .top)
                .scrollEdgeEffectStyle(.hard, for: .bottom)
        } else {
            self
        }
    }
}

extension View {

    @ViewBuilder func zoomSource(id: String, namespace: Namespace.ID) -> some View {
        if #available(iOS 18.0, *) {
            self.matchedTransitionSource(id: id, in: namespace)
        } else {
            self
        }
    }

    @ViewBuilder func zoomDestination(id: String, namespace: Namespace.ID) -> some View {
        if #available(iOS 18.0, *) {
            self.navigationTransition(.zoom(sourceID: id, in: namespace))
        } else {
            self
        }
    }
}

enum LiquidThreadGeometry {

    static let pad: Double = 10

    static func bounds(_ values: [Double]) -> (min: Double, span: Double) {
        guard !values.isEmpty else { return (0, 10) }
        var mn = Double.greatestFiniteMagnitude, mx = -Double.greatestFiniteMagnitude
        for v in values { mn = min(mn, v); mx = max(mx, v) }
        return (mn, max(10, mx - mn))
    }

    static func x(index: Int, count: Int, width: Double) -> Double {
        guard count > 1 else { return width / 2 }
        return pad + Double(index) * (width - 2 * pad) / Double(count - 1)
    }

    static func y(value: Double, bounds: (min: Double, span: Double), height: Double) -> Double {
        height - pad - (value - bounds.min) / bounds.span * (height - 2 * pad)
    }

    static func index(atX x: Double, count: Int, width: Double) -> Int {
        guard count > 1 else { return 0 }
        let usable = max(1, width - 2 * pad)
        let t = min(1, max(0, (x - pad) / usable))
        return min(count - 1, max(0, Int((t * Double(count - 1)).rounded())))
    }
}

private struct LiquidGlassModifier<S: Shape>: ViewModifier {
    let shape: S
    let interactive: Bool
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    @ViewBuilder
    func body(content: Content) -> some View {
        if reduceTransparency {
            content.background(StrandPalette.surfaceRaised, in: shape)
        } else {
            if #available(iOS 26.0, *) {
                if interactive {
                    content.glassEffect(.regular.interactive(), in: shape)
                } else {
                    content.glassEffect(.regular, in: shape)
                }
            } else {
                content.background(.ultraThinMaterial, in: shape)
            }
        }
    }
}
