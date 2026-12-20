import SwiftUI
import StrandAnalytics

struct NoopGlanceHeader: View {
    let values: NoopRingValues

    var kcal: Double?

    var sleepNeedMin: Double?

    var vitalsLine: String?
    var vitalsOut: Int = 0
    var open: (NoopRingMetric) -> Void = { _ in }
    var openVitals: () -> Void = {}

    var body: some View {
        VStack(spacing: NoopSpace.m) {
            HStack(alignment: .center, spacing: NoopSpace.m) {
                Button { open(.recovery) } label: { recovery }
                    .buttonStyle(NoopHTMLPressStyle())
                VStack(alignment: .leading, spacing: NoopSpace.m) {
                    Button { open(.strain) } label: { strainRow }
                        .buttonStyle(NoopHTMLPressStyle())
                    Button { open(.sleep) } label: { sleepRow }
                        .buttonStyle(NoopHTMLPressStyle())
                }
            }
            if let vitalsLine {
                Button(action: openVitals) { vitals(vitalsLine) }
                    .buttonStyle(NoopHTMLPressStyle())
            }
            if values.recovery == nil, let nights = values.recoveryCalibrationNights {
                Text("Calibrating recovery: \(nights) of \(Baselines.minNightsSeed) nights")
                    .font(NoopHTMLFont.sans(13, weight: .medium))
                    .foregroundStyle(NoopHTMLColor.muted)
            }
        }
        .padding(.vertical, 4)
    }

    private var recoveryColor: Color {
        guard let r = values.recovery else { return NoopHTMLColor.faint }
        return NoopHeroFamily.noop.dayColor(.recovery, r)
    }

    private var recovery: some View {
        VStack(spacing: 6) {
            ZStack {
                NoopSlotClock { t, reveal in
                    Canvas { context, size in
                        NoopGlanceSphere.draw(in: &context, size: size, time: t, reveal: reveal,
                                              color: recoveryColor, lit: values.recovery != nil)
                    }
                }
                if let r = values.recovery {
                    NoopCountUp(value: r, font: NoopHTMLFont.outfit(NoopType.title1, weight: .light))
                        .foregroundStyle(NoopHTMLColor.ink)
                        .shadow(color: .black.opacity(0.6), radius: 8)
                } else {
                    Text("—").font(NoopHTMLFont.outfit(NoopType.title1, weight: .light)).foregroundStyle(NoopHTMLColor.faint)
                }
            }
            .frame(width: 128, height: 128)
            caption("Recovery")
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Recovery"))
        .accessibilityValue(Text(values.recovery.map { "\(Int($0.rounded())) percent" } ?? String(localized: "not scored yet")))
    }

    private var strainRow: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                figure(values.strain.map(noopStrainShort) ?? "—", lit: values.strain != nil)
                caption("Strain")
                Spacer(minLength: 4)
                if let kcal {
                    Text("\(Int(kcal.rounded()).formatted()) kcal")
                        .font(NoopHTMLFont.sans(NoopType.caption))
                        .monospacedDigit()
                        .foregroundStyle(NoopHTMLColor.copy)
                }
            }
            NoopSlotClock { t, reveal in
                Canvas { context, size in
                    NoopGlanceMeter.draw(in: &context, size: size, fill: values.strainFill, reveal: reveal, time: t,
                                         from: Color(hex: 0x1F6FE0), to: NoopHTMLColor.blueLight,
                                         tick: values.strainTarget.map { ($0.lowerBound + $0.upperBound) / 2 })
                }
            }
            .frame(height: NoopGlanceMeter.height)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Strain"))
        .accessibilityValue(Text(values.strain.map(noopStrainShort) ?? String(localized: "none yet")))
    }

    private var sleepFill: Double {
        if let m = values.sleepMinutes, let need = sleepNeedMin, need > 0 { return min(1, m / need) }
        return values.sleepFill
    }

    private var metNeed: Bool? {
        guard let m = values.sleepMinutes, let need = sleepNeedMin, need > 0 else { return nil }
        return m >= need * 0.95
    }

    private var sleepRow: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                figure(values.sleepMinutes.map { NoopRestRecord.duration($0) } ?? "—", lit: values.sleepMinutes != nil)
                caption("Sleep")
                if let score = values.sleep {
                    Text("\(Int((min(1, score) * 100).rounded()))")
                        .font(NoopHTMLFont.sans(NoopType.caption, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(NoopHTMLColor.copy)
                }
                Spacer(minLength: 4)
                if let metNeed {
                    Circle()
                        .fill(metNeed ? NoopHeroFamily.noop.dayColor(.recovery, 100) : NoopHTMLColor.warm)
                        .frame(width: 7, height: 7)
                        .accessibilityLabel(Text(metNeed ? "Need met" : "Short of your need"))
                }
            }
            NoopSlotClock { t, reveal in
                Canvas { context, size in
                    NoopGlanceMeter.draw(in: &context, size: size, fill: sleepFill, reveal: reveal, time: t,
                                         from: Color(hex: 0x6F7BFF), to: NoopRingValues.sleepColor, tick: nil)
                }
            }
            .frame(height: NoopGlanceMeter.height)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Sleep"))
        .accessibilityValue(Text(values.sleepMinutes.map { NoopRestRecord.duration($0) } ?? String(localized: "no sleep recorded")))
    }

    private func vitals(_ line: String) -> some View {
        HStack(spacing: NoopSpace.s) {
            Text("Vitals")
                .font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold))
                .foregroundStyle(NoopHTMLColor.ink)
            Spacer(minLength: 0)
            Circle().fill(vitalsOut > 0 ? NoopHTMLColor.warm : NoopHeroFamily.noop.dayColor(.recovery, 100))
                .frame(width: 7, height: 7)
            Text(line)
                .font(NoopHTMLFont.sans(NoopType.caption, weight: .medium))
                .textCase(.uppercase)
                .noopCapsTracking(1.0)
                .foregroundStyle(NoopHTMLColor.copy)
        }
        .padding(.horizontal, NoopSpace.m)
        .frame(minHeight: 52)
        .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous).strokeBorder(NoopHTMLColor.border, lineWidth: 0.5))
        .accessibilityElement(children: .combine)
    }

    private func figure(_ text: String, lit: Bool) -> some View {
        Text(text)
            .font(NoopHTMLFont.outfit(NoopType.title2, weight: .light))
            .monospacedDigit()
            .foregroundStyle(lit ? NoopHTMLColor.ink : NoopHTMLColor.faint)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
    }

    private func caption(_ text: LocalizedStringKey) -> some View {
        Text(text)
            .font(NoopHTMLFont.sans(NoopType.eyebrow, weight: .semibold))
            .noopCapsTracking(1.2)
            .textCase(.uppercase)
            .foregroundStyle(NoopHTMLColor.muted)
    }
}

enum NoopGlanceSphere {
    static let count = 900

    private static let points: [(x: Double, y: Double, z: Double, seed: Double)] = {
        let golden = Double.pi * (3 - 5.0.squareRoot())
        return (0..<count).map { i in
            let y = 1 - 2 * (Double(i) + 0.5) / Double(count)
            let r = (1 - y * y).squareRoot()
            let a = golden * Double(i)
            let seed = (sin(Double(i) * 12.9898) * 43_758.5453).truncatingRemainder(dividingBy: 1)
            return (cos(a) * r, y, sin(a) * r, abs(seed))
        }
    }()

    static func draw(in context: inout GraphicsContext, size: CGSize, time t: Double, reveal: Double, color: Color, lit: Bool) {
        let c = CGPoint(x: size.width / 2, y: size.height / 2)
        let radius = min(size.width, size.height) / 2 * 0.86 * (1 + 0.025 * sin(t * 0.9))
        let spin = t * 0.22
        let tilt = 0.38
        let (cs, sn, ct, st) = (cos(spin), sin(spin), cos(tilt), sin(tilt))
        let base = lit ? color : color.opacity(0.5)
        for p in points {

            let x1 = p.x * cs + p.z * sn
            let z1 = -p.x * sn + p.z * cs
            let y2 = p.y * ct - z1 * st
            let z2 = p.y * st + z1 * ct

            let arrive = min(1, max(0, reveal * 1.35 - p.seed * 0.35))
            let spread = 1 + (1 - arrive) * (0.7 + p.seed)
            let depth = (z2 + 1) / 2

            let grain = 1 + (p.seed - 0.5) * 0.12
            let px = c.x + x1 * radius * spread * grain
            let py = c.y + y2 * radius * spread * grain
            let dot = 0.6 + 1.3 * depth
            let alpha = (0.18 + 0.82 * depth) * arrive * (lit ? 1 : 0.45)
            context.fill(Path(ellipseIn: CGRect(x: px - dot / 2, y: py - dot / 2, width: dot, height: dot)),
                         with: .color(base.opacity(alpha)))
        }
    }
}

enum NoopGlanceMeter {
    static let rows = 4
    static let dot: CGFloat = 3
    static let gap: CGFloat = 2.4
    static var height: CGFloat { CGFloat(rows) * dot + CGFloat(rows - 1) * gap }

    static func draw(in context: inout GraphicsContext, size: CGSize, fill: Double, reveal: Double, time t: Double,
                     from: Color, to: Color, tick: Double?) {
        let columns = max(1, Int((size.width + gap) / (dot + gap)))
        let lit = Double(columns) * min(1, max(0, fill)) * reveal
        let wave = (t * 0.35).truncatingRemainder(dividingBy: 1) * (lit + 12) - 6
        let unlit = Color.white.opacity(0.09)
        for col in 0..<columns {
            let x = CGFloat(col) * (dot + gap)
            let on = Double(col) < lit
            let k = lit > 0 ? Double(col) / max(1, lit) : 0
            let glow = on ? max(0, 1 - abs(Double(col) - wave) / 5) * 0.35 : 0
            let colour: Color = on ? mix(from, to, k).opacity(0.75 + glow) : unlit
            for row in 0..<rows {
                let y = CGFloat(row) * (dot + gap)
                context.fill(Path(ellipseIn: CGRect(x: x, y: y, width: dot, height: dot)), with: .color(colour))
            }
        }
        if let tick {
            let x = CGFloat(min(1, max(0, tick))) * size.width
            context.fill(Path(roundedRect: CGRect(x: x - 0.75, y: -3, width: 1.5, height: size.height + 6), cornerRadius: 0.75),
                         with: .color(NoopHTMLColor.ink.opacity(0.85 * reveal)))
        }
    }

    private static func mix(_ a: Color, _ b: Color, _ k: Double) -> Color {
        let ra = UIColor(a).rgba, rb = UIColor(b).rgba
        let k = min(1, max(0, k))
        return Color(red: ra.0 + (rb.0 - ra.0) * k, green: ra.1 + (rb.1 - ra.1) * k, blue: ra.2 + (rb.2 - ra.2) * k)
    }
}

private extension UIColor {
    var rgba: (Double, Double, Double) {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        getRed(&r, green: &g, blue: &b, alpha: &a)
        return (Double(r), Double(g), Double(b))
    }
}
