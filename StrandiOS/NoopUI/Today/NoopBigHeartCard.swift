import SwiftUI
import StrandAnalytics
import StrandDesign

struct NoopBigHeartCard: View {
    @Environment(\.noopSkyBehind) private var skyBehind

    enum Style { case line, zones }

    var style: Style = .line

    let liveBPM: Int?

    let lastToday: (ts: Int, bpm: Double)?
    let zones: HRZoneSet
    let open: () -> Void

    @Environment(Repository.self) private var repo
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var onScreen = true

    @State private var trace: [(ts: Int, bpm: Double)] = []

    private var window: Int { style == .line ? 30 * 60 : 2 * 3600 }

    private var live: Int? {
        #if DEBUG
        if Self.demo { return Self.demoOff ? nil : Self.demoBPM }
        #endif
        return liveBPM.flatMap { $0 > 0 ? $0 : nil }
    }
    private var last: (ts: Int, bpm: Double)? { trace.last ?? lastToday }
    private var shown: Int? { live ?? last.map { Int($0.bpm.rounded()) } }
    private var zone: Int { shown.map { zones.zoneNumber(forBPM: Double($0)) } ?? 0 }
    private var tone: Color { shown == nil ? NoopHTMLColor.muted : Self.color(zone) }

    static func color(_ zone: Int) -> Color {
        zone <= 0 ? NoopTodayTile.heart.tint.0 : NoopSessionHeart.zoneColors[min(zone, 5)]
    }

    var body: some View {
        Button {
            NoopHaptics.play(.tick)
            open()
        } label: {
            VStack(alignment: .leading, spacing: 12) {
                if style == .line || shown == nil { header }
                if shown == nil {

                    HStack(spacing: 10) {
                        heart
                        Text("Put the strap on to see your pulse live.")
                            .font(NoopHTMLFont.sans(NoopType.footnote)).foregroundStyle(NoopHTMLColor.copy)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                } else {
                    switch style {
                    case .line:
                        reading
                        if windowed.count > 1 { line }
                    case .zones: zonesFace
                    }
                }
            }
            .padding(style == .line ? 18 : 0)
            .padding(.vertical, style == .line ? 0 : 8)
            .frame(maxWidth: .infinity, alignment: .leading)

            .background {
                if style == .line {
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .fill(LinearGradient(colors: [tone.opacity(live == nil ? 0.08 : 0.18), NoopHTMLColor.card(sky: skyBehind)],
                                             startPoint: .topLeading, endPoint: .bottomTrailing))
                }
            }
            .overlay {
                if style == .line {
                    RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(tone.opacity(0.25), lineWidth: 0.5)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(NoopHTMLPressStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
        .accessibilityHint(String(localized: "Opens heart rate now"))
        .modifier(NoopSlotVisibility(onScreen: $onScreen))
        .task(id: repo.refreshSeq) { await load() }
        .onChange(of: live) { _, bpm in
            guard let bpm else { return }
            let now = Int(Date().timeIntervalSince1970)
            noopWithAnimation(NoopMotion.settle) { trace = Self.trimmed(trace + [(now, Double(bpm))], now: now, window: window) }
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text("Heart rate".noopLocalized.uppercased())
                .font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold)).tracking(1.2)
                .foregroundStyle(NoopHTMLColor.copy)
            if live != nil {
                Circle().fill(NoopHTMLColor.red).frame(width: 6, height: 6)
                    .accessibilityHidden(true)
            }
            Spacer()
            chip
        }
    }

    private var chip: some View {
        let text: String = live != nil ? (zone == 0 ? String(localized: "Below Zone 1") : NoopZoneSource.name(zone))
            : String(localized: "Strap off")
        return Text(text)
            .font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold))
            .foregroundStyle(live != nil ? tone : NoopHTMLColor.copy)
            .padding(.horizontal, 10).padding(.vertical, 4)
            .background((live != nil ? tone : NoopHTMLColor.muted).opacity(0.16), in: Capsule())
            .contentTransition(.opacity)
    }

    private var reading: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            heart
            Text(shown.map(String.init) ?? "—")
                .font(NoopHTMLFont.outfit(88, weight: .light)).monospacedDigit()
                .foregroundStyle(live != nil ? NoopHTMLColor.ink : NoopHTMLColor.copy)
                .contentTransition(.numericText(value: Double(shown ?? 0)))
                .noopAnimation(onScreen ? NoopMotion.settle : nil, value: shown)
                .lineLimit(1).minimumScaleFactor(0.6)
            if shown != nil {
                Text("bpm").font(NoopHTMLFont.sans(NoopType.subhead, weight: .semibold)).foregroundStyle(NoopHTMLColor.copy)
            }
            Spacer(minLength: 0)
            if live == nil, let last {
                Text(Self.clock.string(from: Date(timeIntervalSince1970: TimeInterval(last.ts))))
                    .font(NoopHTMLFont.sans(NoopType.caption)).monospacedDigit().foregroundStyle(NoopHTMLColor.copy)
            }
        }
    }

    @ViewBuilder private var heart: some View {
        let glyph = Image(systemName: "heart.fill").font(.system(size: 26, weight: .semibold))
            .foregroundStyle(tone.opacity(live == nil ? 0.55 : 1))

        NoopBeat(bpm: reduceMotion ? nil : live) { glyph }
            .alignmentGuide(.firstTextBaseline) { $0[.bottom] - 6 }
            .accessibilityHidden(true)
    }

    private var windowed: [(ts: Int, bpm: Double)] {
        Self.trimmed(trace, now: Int(Date().timeIntervalSince1970), window: window)
    }

    static let red = Color(hex: 0xF0605D)

    static let zoneWords = [String(localized: "Rest"), String(localized: "Easy"), String(localized: "Aerobic"),
                            String(localized: "Threshold"), String(localized: "Max")]

    private var zonesFace: some View {
        VStack(spacing: 0) {
            ZStack {

                RadialGradient(colors: [Self.red.opacity(live == nil ? 0.05 : 0.14), .clear], center: .center,
                               startRadius: 0, endRadius: 190)
                    .padding(-60)
                    .allowsHitTesting(false)
                NoopHeartEmbers(bpm: live, paused: reduceMotion)
                VStack(spacing: 10) {
                    beatingNumber
                    Text(live == nil ? String(localized: "Strap off") : "B P M")
                        .font(NoopHTMLFont.sans(NoopType.subhead, weight: .medium))
                        .foregroundStyle(NoopHTMLColor.copy)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 6)
            zoneTrack.padding(.top, 28)
            Text(zoneRunText).font(NoopHTMLFont.sans(NoopType.subhead)).monospacedDigit()
                .foregroundStyle(NoopHTMLColor.copy)
                .frame(maxWidth: .infinity).padding(.top, 22).padding(.bottom, 4)
        }
    }

    @ViewBuilder private var beatingNumber: some View {
        Text(shown.map(String.init) ?? "—")
            .font(NoopHTMLFont.outfit200(128)).monospacedDigit()
            .foregroundStyle(live != nil ? NoopHTMLColor.ink : NoopHTMLColor.copy)
            .contentTransition(.numericText(value: Double(shown ?? 0)))
            .noopAnimation(onScreen ? NoopMotion.settle : nil, value: shown)
            .lineLimit(1).minimumScaleFactor(0.6)
    }

    private var zoneTrack: some View {
        let bands = zones.zones.sorted { $0.number < $1.number }
        let lit = max(1, zone)
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 6) {
                ForEach(bands, id: \.number) { band in
                    let on = band.number == lit
                    Capsule().fill(Self.red.opacity(on ? 1 : 0.2)).frame(height: 8)
                        .animation(reduceMotion ? nil : .smooth(duration: 0.6), value: on)
                        .overlay {
                            if on, let bpm = shown {
                                GeometryReader { g in
                                    let f = min(1, max(0, (Double(bpm) - band.lower) / max(1, band.upper - band.lower)))
                                    Capsule().fill(Color.white).frame(width: 5, height: 22)
                                        .position(x: max(2.5, min(g.size.width - 2.5, g.size.width * f)), y: g.size.height / 2)
                                        .animation(reduceMotion ? nil : .spring(duration: 0.9, bounce: 0.1), value: bpm)
                                }
                            }
                        }
                }
            }
            HStack(spacing: 6) {
                ForEach(bands, id: \.number) { band in
                    Text(Self.zoneWords[min(4, max(0, band.number - 1))])
                        .font(NoopHTMLFont.sans(NoopType.footnote, weight: band.number == lit ? .semibold : .regular))
                        .foregroundStyle(band.number == lit ? NoopHTMLColor.ink : NoopHTMLColor.copy)
                        .animation(reduceMotion ? nil : .smooth(duration: 0.6), value: lit)
                        .lineLimit(1).fixedSize()
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    private var zoneRunText: String {
        let name = NoopZoneSource.name(max(1, zone))
        guard live != nil, let minutes = Self.minutesInZone(windowed, zones: zones), minutes >= 1 else { return name }
        return String(localized: "\(name) · for \(Self.duration(minutes))")
    }

    static func minutesInZone(_ points: [(ts: Int, bpm: Double)], zones: HRZoneSet) -> Int? {
        guard let last = points.last else { return nil }
        let zone = max(1, zones.zoneNumber(forBPM: last.bpm))
        var start = last.ts
        for p in points.reversed() {
            guard max(1, zones.zoneNumber(forBPM: p.bpm)) == zone else { break }
            start = p.ts
        }
        return (last.ts - start) / 60
    }

    static func duration(_ minutes: Int) -> String {
        minutes < 60 ? String(localized: "\(minutes) min") : String(localized: "\(minutes / 60) h \(minutes % 60) min")
    }

    private var line: some View {
        let points = windowed
        let bpms = points.map(\.bpm)
        let low = bpms.min() ?? 0, high = bpms.max() ?? 0
        let floor = low - 4, ceiling = max(high + 4, floor + 10)
        let now = Int(Date().timeIntervalSince1970)
        let start = now - window
        return VStack(alignment: .leading, spacing: 6) {
            GeometryReader { geo in
                let point: ((ts: Int, bpm: Double)) -> CGPoint = { p in
                    CGPoint(x: geo.size.width * CGFloat(p.ts - start) / CGFloat(window),
                            y: geo.size.height * CGFloat(1 - (p.bpm - floor) / (ceiling - floor)))
                }
                Path { path in
                    for (i, p) in points.enumerated() {
                        i == 0 ? path.move(to: point(p)) : path.addLine(to: point(p))
                    }
                }
                .stroke(zoneGradient(floor: floor, ceiling: ceiling),
                        style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                if let end = points.last {
                    Circle().fill(Self.color(zones.zoneNumber(forBPM: end.bpm)))
                        .frame(width: 7, height: 7).position(point(end))
                }
            }
            .frame(height: 64)
            HStack {
                Text("30 min ago").monospacedDigit()
                Spacer()
                Text("Low \(Int(low.rounded())) · High \(Int(high.rounded()))").monospacedDigit()
                Spacer()
                Text("Now")
            }
            .font(NoopHTMLFont.sans(NoopType.eyebrow)).foregroundStyle(NoopHTMLColor.muted)
        }
    }

    private func zoneGradient(floor: Double, ceiling: Double) -> LinearGradient {
        func at(_ bpm: Double) -> Double { min(1, max(0, (bpm - floor) / (ceiling - floor))) }
        var stops: [Gradient.Stop] = [.init(color: Self.color(zones.zoneNumber(forBPM: floor)), location: 0)]
        for z in zones.zones where z.lower > floor && z.lower < ceiling {
            stops.append(.init(color: Self.color(z.number - 1), location: at(z.lower)))
            stops.append(.init(color: Self.color(z.number), location: at(z.lower)))
        }
        stops.append(.init(color: Self.color(zones.zoneNumber(forBPM: ceiling)), location: 1))
        return LinearGradient(stops: stops, startPoint: .bottom, endPoint: .top)
    }

    private var accessibilityText: String {
        guard let shown else { return String(localized: "Heart rate, strap not on") }
        if live != nil { return String(localized: "Heart rate \(shown) beats a minute, \(zone == 0 ? String(localized: "Below Zone 1") : NoopZoneSource.name(zone))") }
        return String(localized: "Heart rate, last reading \(shown) beats a minute")
    }

    private func load() async {
        let now = Int(Date().timeIntervalSince1970)
        #if DEBUG
        if Self.demo {
            let n = window / 30
            trace = (0...n).map { i in (now - window + i * 30, 104 + 30 * sin(Double(i) / 8) + Double(i % 4)) }
            return
        }
        #endif
        let buckets = await repo.wornHrBuckets(from: now - window, to: now, bucketSeconds: 30)
            .filter { $0.bpm.isFinite && $0.bpm > 0 }
            .map { (ts: $0.ts, bpm: $0.bpm) }

        let newest = buckets.last?.ts ?? 0
        let kept = trace.filter { $0.ts > newest }
        trace = Self.trimmed(buckets + kept, now: now, window: window)
    }

    static func trimmed(_ points: [(ts: Int, bpm: Double)], now: Int, window: Int) -> [(ts: Int, bpm: Double)] {
        points.filter { $0.ts >= now - window }
    }

    private static let clock: DateFormatter = {
        let f = DateFormatter(); f.setLocalizedDateFormatFromTemplate("jj:mm"); return f
    }()

    #if DEBUG

    static let demo = CommandLine.arguments.contains("--noop-big-heart-demo") || demoOff

    static let demoOff = CommandLine.arguments.contains("--noop-big-heart-off")

    static let demoBPM: Int = {
        let a = CommandLine.arguments
        guard let i = a.firstIndex(of: "--noop-big-heart-bpm"), i + 1 < a.count, let v = Int(a[i + 1]) else { return 128 }
        return v
    }()
    #endif
}

struct NoopHeartEmbers: View {
    let bpm: Int?
    var paused: Bool

    private static let life = 5.0

    private static func noise(_ n: Int, _ salt: UInt64) -> Double {
        var x = UInt64(bitPattern: Int64(n)) &* 0x9E37_79B9_7F4A_7C15 &+ salt
        x = (x ^ (x >> 31)) &* 0xBF58_476D_1CE4_E5B9
        x ^= x >> 27
        return Double(x % 10_000) / 10_000
    }

    var body: some View {
        if let bpm, !paused {
            let period = 60 / Double(min(200, max(30, bpm)))
            NoopAnimatedTimeline(minimumInterval: 1.0 / 30.0, paused: false) { timeline in
                let t = timeline.date.timeIntervalSinceReferenceDate
                Canvas { ctx, size in
                    let newest = Int(floor(t / period))
                    let count = Int(ceil(Self.life / period))
                    for n in (newest - count)...newest {
                        let age = t - Double(n) * period
                        guard age >= 0, age < Self.life else { continue }
                        let p = age / Self.life
                        let x0 = 0.15 + 0.7 * Self.noise(n, 1)
                        let sway = 10 * sin(age * 1.6 + 6 * Self.noise(n, 2))
                        let x = x0 * size.width + sway
                        let y = size.height * (0.82 - 0.55 * p)
                        let r = 1.5 + 2.2 * Self.noise(n, 3)

                        let alpha = min(1, p / 0.15) * (1 - p) * 0.7
                        ctx.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)),
                                 with: .color(NoopBigHeartCard.red.opacity(alpha)))
                    }
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }
}
