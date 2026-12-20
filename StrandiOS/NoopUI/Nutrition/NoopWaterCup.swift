import SwiftUI
import StrandDesign
import WhoopStore

enum NoopWaterStyle: String, CaseIterable {
    case glass, bottle, drops, ring

    var title: String {
        switch self {
        case .glass: String(localized: "Glass")
        case .bottle: String(localized: "Bottle")
        case .drops: String(localized: "Drops")
        case .ring: String(localized: "Porthole")
        }
    }

    var detail: String {
        switch self {
        case .glass: String(localized: "A glass that fills to your goal")
        case .bottle: String(localized: "A bottle with marks at each quarter")
        case .drops: String(localized: "One drop for every cup of the day")
        case .ring: String(localized: "A round window of water, ringed by your progress")
        }
    }
}

struct NoopWaterCupCard: View {
    let day: String
    let goalMl: Double
    var style: NoopWaterStyle = .glass

    @Environment(Repository.self) private var repo
    @AppStorage(NoopLogPrefs.cupKey) private var cupMl = 250
    @State private var totalMl: Double = 0
    @State private var lastPoured: [LogEntryRow] = []
    @State private var slosh = Date.distantPast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var fraction: Double { goalMl > 0 ? totalMl / goalMl : 0 }

    var body: some View {
        Group {
            if style == .drops {
                VStack(alignment: .leading, spacing: NoopSpace.m) {
                    info
                    NoopWaterDrops(totalMl: totalMl, cupMl: Double(cupMl), goalMl: goalMl) { pour() }
                        .accessibilityElement()
                        .accessibilityLabel("Water, \(Int(totalMl)) of \(Int(goalMl)) millilitres")
                        .accessibilityAddTraits(.isButton)
                        .accessibilityAction { pour() }
                    controls
                }
            } else {
                HStack(spacing: NoopSpace.l) {
                    visual
                        .onTapGesture { pour() }
                        .accessibilityElement()
                        .accessibilityLabel("Water, \(Int(totalMl)) of \(Int(goalMl)) millilitres")
                        .accessibilityAddTraits(.isButton)
                        .accessibilityAction { pour() }
                    info
                    Spacer(minLength: 0)
                }
            }
        }
        .padding(NoopSpace.cardPadding)
        .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: NoopRadius.card, style: .continuous))
        .noopAnimation(NoopMotion.reveal, value: lastPoured.isEmpty)
        .sensoryFeedback(.success, trigger: fraction >= 1)
        .task(id: day) { await reload() }
        .onReceive(NotificationCenter.default.publisher(for: FoodLog.didChange)) { _ in Task { await reload() } }
    }

    @ViewBuilder private var visual: some View {
        let since = reduceMotion ? Date.distantPast : slosh
        switch style {
        case .bottle: NoopWaterBottle(fraction: fraction, sloshSince: since).frame(width: 76, height: 128)
        case .ring: NoopWaterPorthole(fraction: fraction, sloshSince: since).frame(width: 112, height: 112)
        default: NoopWaterGlass(fraction: fraction, sloshSince: since).frame(width: 92, height: 124)
        }
    }

    private var info: some View {
            VStack(alignment: .leading, spacing: NoopSpace.xs) {
                NoopSectionLabel("Water")
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(liters(totalMl))
                        .font(NoopHTMLFont.outfit(NoopType.title2, weight: .medium))
                        .foregroundStyle(NoopHTMLColor.ink)
                        .monospacedDigit()
                        .contentTransition(.numericText(value: totalMl))
                    Text("of \(liters(goalMl)) L")
                        .font(NoopHTMLFont.sans(NoopType.footnote))
                        .foregroundStyle(NoopHTMLColor.copy)
                }
                Text((fraction >= 1 ? String(localized: "Goal reached") : String(localized: "Tap the \(tapTarget) for \(cupMl) ml")).noopLocalized)
                    .font(NoopHTMLFont.sans(NoopType.caption))
                    .foregroundStyle(fraction >= 1 ? NoopHTMLColor.blueLight : NoopHTMLColor.copy)
                    .contentTransition(.opacity)
                if style != .drops { controls }
            }
    }

    private var controls: some View {
        let layout = style == .drops ? AnyLayout(HStackLayout(spacing: NoopSpace.xs)) : AnyLayout(VStackLayout(alignment: .leading, spacing: NoopSpace.xs))
        return layout {
                HStack(spacing: NoopSpace.xs) {
                    ForEach([150, 250, 500], id: \.self) { ml in
                        NoopChip(title: "\(ml)", isOn: cupMl == ml) { cupMl = ml }
                            .accessibilityLabel("\(ml) millilitre cup")
                    }
                }

                Button("Undo") { undo() }
                    .font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold))
                    .foregroundStyle(NoopHTMLColor.blueLight)
                    .opacity(lastPoured.isEmpty ? 0 : 1)
                    .disabled(lastPoured.isEmpty)
                    .accessibilityHidden(lastPoured.isEmpty)
                    .padding(.leading, style == .drops ? NoopSpace.xs : 0)
        }
    }

    private var tapTarget: String {
        switch style {
        case .glass: String(localized: "glass")
        case .bottle: String(localized: "bottle")
        case .drops: String(localized: "next drop")
        case .ring: String(localized: "water")
        }
    }

    private func liters(_ ml: Double) -> String {
        (ml / 1000).formatted(.number.precision(.fractionLength(1)))
    }

    private func reload() async {
        let total = await repo.hydrationCountedTotal(day: day)
        noopWithAnimation(NoopMotion.glide) { totalMl = total }
    }

    private func pour() {
        NoopHaptics.play(.plop)
        slosh = Date()
        noopWithAnimation(.spring(duration: 0.6, bounce: 0.25)) { totalMl += Double(cupMl) }
        Task {
            let rows = await repo.addLogEntry(item: "water", day: day, start: Int(Date().timeIntervalSince1970),
                                              amount: Double(cupMl), unit: "ml", source: .tap)
            lastPoured = rows
            await reload()
            try? await Task.sleep(for: .seconds(6))
            if lastPoured == rows { lastPoured = [] }
        }
    }

    private func undo() {
        let rows = lastPoured
        lastPoured = []
        NoopHaptics.play(.cancel)
        Task {
            for row in rows { await repo.deleteLogEntry(row) }
            await reload()
        }
    }
}

struct NoopWaterGlass: View {
    let fraction: Double
    let sloshSince: Date

    private static let sloshSeconds = 2.2

    var body: some View {
        NoopAnimatedTimeline(paused: Date().timeIntervalSince(sloshSince) > Self.sloshSeconds) { context in
            let t = context.date.timeIntervalSince(sloshSince)
            let amp = t < Self.sloshSeconds ? 5 * (1 - t / Self.sloshSeconds) : 0
            ZStack {
                NoopGlassShape().fill(Color.white.opacity(0.05))
                NoopWaterShape(level: min(1, max(0, fraction)), amplitude: amp, phase: t * 7)
                    .fill(LinearGradient(colors: [NoopHTMLColor.blueLight, NoopHTMLColor.blue],
                                         startPoint: .top, endPoint: .bottom))
                    .clipShape(NoopGlassShape())
                NoopGlassShape().stroke(Color.white.opacity(0.22), lineWidth: 2)

                NoopGlassShape()
                    .fill(LinearGradient(colors: [Color.white.opacity(0.10), .clear], startPoint: .topLeading, endPoint: .center))
            }
        }
    }
}

struct NoopGlassShape: InsettableShape {
    var inset: CGFloat = 0

    func path(in rect: CGRect) -> Path {
        let r = rect.insetBy(dx: inset, dy: inset)
        let taper = r.width * 0.12
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX - taper, y: r.maxY - 10))
        p.addQuadCurve(to: CGPoint(x: r.maxX - taper - 10, y: r.maxY), control: CGPoint(x: r.maxX - taper, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX + taper + 10, y: r.maxY))
        p.addQuadCurve(to: CGPoint(x: r.minX + taper, y: r.maxY - 10), control: CGPoint(x: r.minX + taper, y: r.maxY))
        p.closeSubpath()
        return p
    }

    func inset(by amount: CGFloat) -> NoopGlassShape { NoopGlassShape(inset: inset + amount) }
}

struct NoopWaterShape: Shape {
    var level: Double
    var amplitude: Double
    var phase: Double

    var animatableData: Double {
        get { level }
        set { level = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let y0 = rect.maxY - rect.height * level
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX, y: y0))
        let steps = 24
        for i in 0...steps {
            let x = rect.minX + rect.width * Double(i) / Double(steps)
            let y = y0 + amplitude * sin(phase + Double(i) / Double(steps) * .pi * 2)
            p.addLine(to: CGPoint(x: x, y: level > 0 ? y : rect.maxY))
        }
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        p.closeSubpath()
        return p
    }
}

struct NoopWaterBottle: View {
    let fraction: Double
    let sloshSince: Date
    private static let sloshSeconds = 2.2

    var body: some View {
        NoopAnimatedTimeline(paused: Date().timeIntervalSince(sloshSince) > Self.sloshSeconds) { context in
            let t = context.date.timeIntervalSince(sloshSince)
            let amp = t < Self.sloshSeconds ? 4 * (1 - t / Self.sloshSeconds) : 0
            GeometryReader { geo in
                let capH: CGFloat = 14
                ZStack(alignment: .top) {
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(LinearGradient(colors: [Color.white.opacity(0.32), Color.white.opacity(0.16)], startPoint: .top, endPoint: .bottom))
                        .frame(width: geo.size.width * 0.42, height: capH)
                    ZStack {
                        NoopBottleShape().fill(Color.white.opacity(0.05))

                        NoopWaterShape(level: min(1, max(0, fraction)) * 0.86, amplitude: amp, phase: t * 7)
                            .fill(LinearGradient(colors: [NoopHTMLColor.blueLight, NoopHTMLColor.blue], startPoint: .top, endPoint: .bottom))
                            .clipShape(NoopBottleShape())
                        marks
                        NoopBottleShape().stroke(Color.white.opacity(0.22), lineWidth: 2)
                        NoopBottleShape().fill(LinearGradient(colors: [Color.white.opacity(0.12), .clear], startPoint: .leading, endPoint: .center))
                    }
                    .padding(.top, capH - 2)
                }
            }
        }
    }

    private var marks: some View {
        GeometryReader { geo in
            ForEach([0.25, 0.5, 0.75], id: \.self) { q in
                Capsule().fill(Color.white.opacity(fraction * 0.86 >= q * 0.86 ? 0.55 : 0.28))
                    .frame(width: q == 0.5 ? 14 : 9, height: 2)
                    .position(x: geo.size.width - 14, y: geo.size.height * (1 - q * 0.86))
            }
        }
        .allowsHitTesting(false)
    }
}

struct NoopBottleShape: Shape {
    func path(in r: CGRect) -> Path {
        let neckW = r.width * 0.46, neckH = r.height * 0.08, shoulder = r.height * 0.1, corner: CGFloat = 14
        let nx = r.midX - neckW / 2
        var p = Path()
        p.move(to: CGPoint(x: nx, y: r.minY))
        p.addLine(to: CGPoint(x: nx + neckW, y: r.minY))
        p.addLine(to: CGPoint(x: nx + neckW, y: r.minY + neckH))
        p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.minY + neckH + shoulder), control: CGPoint(x: r.maxX, y: r.minY + neckH))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - corner))
        p.addQuadCurve(to: CGPoint(x: r.maxX - corner, y: r.maxY), control: CGPoint(x: r.maxX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX + corner, y: r.maxY))
        p.addQuadCurve(to: CGPoint(x: r.minX, y: r.maxY - corner), control: CGPoint(x: r.minX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX, y: r.minY + neckH + shoulder))
        p.addQuadCurve(to: CGPoint(x: nx, y: r.minY + neckH), control: CGPoint(x: r.minX, y: r.minY + neckH))
        p.closeSubpath()
        return p
    }
}

struct NoopWaterPorthole: View {
    let fraction: Double
    let sloshSince: Date
    private static let sloshSeconds = 2.2

    var body: some View {
        NoopAnimatedTimeline(paused: Date().timeIntervalSince(sloshSince) > Self.sloshSeconds) { context in
            let t = context.date.timeIntervalSince(sloshSince)
            let amp = t < Self.sloshSeconds ? 4 * (1 - t / Self.sloshSeconds) : 0
            ZStack {
                Circle().stroke(NoopHTMLColor.blue.opacity(0.16), lineWidth: 6)
                Circle()
                    .trim(from: 0, to: min(1, max(0, fraction)))
                    .stroke(NoopHTMLColor.blueLight, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                ZStack {
                    Circle().fill(Color.white.opacity(0.05))
                    NoopWaterShape(level: min(1, max(0, fraction)), amplitude: amp, phase: t * 7)
                        .fill(LinearGradient(colors: [NoopHTMLColor.blueLight, NoopHTMLColor.blue], startPoint: .top, endPoint: .bottom))
                    Circle().fill(LinearGradient(colors: [Color.white.opacity(0.14), .clear], startPoint: .topLeading, endPoint: .center))
                }
                .clipShape(Circle())
                .padding(11)
            }
            .noopAnimation(NoopMotion.glide, value: fraction)
        }
    }
}

struct NoopWaterDrops: View {
    let totalMl: Double
    let cupMl: Double
    let goalMl: Double
    let pour: () -> Void

    private var count: Int { max(4, min(12, Int((goalMl / max(1, cupMl)).rounded(.up)))) }

    var body: some View {
        let per = goalMl / Double(count)
        HStack(spacing: 6) {
            ForEach(0..<count, id: \.self) { i in
                let level = min(1, max(0, (totalMl - per * Double(i)) / per))
                ZStack {
                    NoopDropShape().fill(Color.white.opacity(0.06))
                    NoopWaterShape(level: level, amplitude: 0, phase: 0)
                        .fill(LinearGradient(colors: [NoopHTMLColor.blueLight, NoopHTMLColor.blue], startPoint: .top, endPoint: .bottom))
                        .clipShape(NoopDropShape())
                        .noopAnimation(.spring(duration: 0.55, bounce: 0.2).delay(Double(i) * 0.03), value: level)
                    NoopDropShape().stroke(Color.white.opacity(level > 0 ? 0 : 0.14), lineWidth: 1.5)
                }
                .aspectRatio(0.72, contentMode: .fit)
                .frame(maxWidth: .infinity)
            }
        }
        .frame(height: 40)
        .contentShape(Rectangle())
        .onTapGesture { pour() }
    }
}

struct NoopDropShape: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        let w = r.width, h = r.height
        p.move(to: CGPoint(x: r.midX, y: r.minY))
        p.addCurve(to: CGPoint(x: r.maxX, y: r.minY + h * 0.64),
                   control1: CGPoint(x: r.midX + w * 0.18, y: r.minY + h * 0.2), control2: CGPoint(x: r.maxX, y: r.minY + h * 0.38))
        p.addArc(center: CGPoint(x: r.midX, y: r.minY + h * 0.64), radius: w / 2, startAngle: .degrees(0), endAngle: .degrees(180), clockwise: false)
        p.addCurve(to: CGPoint(x: r.midX, y: r.minY),
                   control1: CGPoint(x: r.minX, y: r.minY + h * 0.38), control2: CGPoint(x: r.midX - w * 0.18, y: r.minY + h * 0.2))
        p.closeSubpath()
        return p
    }
}
