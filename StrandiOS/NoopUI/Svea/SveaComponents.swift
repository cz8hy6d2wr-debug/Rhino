import Biscuit
import Combine
import StrandDesign
import SwiftUI

struct NoopKeyboardDismissOnTap: UIViewRepresentable {
    final class Host: UIView, UIGestureRecognizerDelegate {
        private lazy var tap: UITapGestureRecognizer = {
            let tap = UITapGestureRecognizer(target: self, action: #selector(tapped))
            tap.cancelsTouchesInView = false
            tap.delegate = self
            return tap
        }()

        override func willMove(toWindow newWindow: UIWindow?) {
            window?.removeGestureRecognizer(tap)
            newWindow?.addGestureRecognizer(tap)
        }

        @objc private func tapped() { window?.endEditing(true) }

        func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            !(touch.view is UITextInput)
        }

        func gestureRecognizer(_ recognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
    }

    func makeUIView(context: Context) -> Host {
        let host = Host()
        host.isUserInteractionEnabled = false
        return host
    }

    func updateUIView(_ view: Host, context: Context) {}
}

struct NoopSveaScrollRequest: Equatable {
    let id: String
    let topClearance: CGFloat?

    var animated = true
    private let token = UUID()

    init(id: String, topClearance: CGFloat?, animated: Bool = true) {
        self.id = id
        self.topClearance = topClearance
        self.animated = animated
    }
}

struct NoopSveaScrollScreen<Content: View>: View {
    let bottomInset: CGFloat
    var scroll: NoopSveaScrollRequest? = nil

    var startsAtEnd = false
    @ViewBuilder let content: Content

    var body: some View {
        GeometryReader { proxy in
            let width = min(proxy.size.width, UIScreen.main.bounds.width)
            ScrollViewReader { reader in
            ScrollView {
                content
                    .frame(width: width, alignment: .topLeading)
                    .padding(.bottom, bottomInset)
                    .id("noop-svea-top")
            }
            .onChange(of: scroll) { _, request in
                guard let request, proxy.size.height > 0 else { return }

                let anchor = request.topClearance.map { UnitPoint(x: 0.5, y: $0 / proxy.size.height) }
                    ?? UnitPoint(x: 0.5, y: 1 - bottomInset / proxy.size.height)
                if request.animated {
                    withAnimation(NoopMotion.dock) { reader.scrollTo(request.id, anchor: anchor) }
                } else {
                    reader.scrollTo(request.id, anchor: anchor)
                }
            }
            .defaultScrollAnchor(startsAtEnd ? .bottom : nil)
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .frame(width: width)
            .background(Color.clear)
            .background(NoopKeyboardDismissOnTap())
            }
        }
        .frame(width: UIScreen.main.bounds.width)
        .background(Color.clear)
    }
}

struct NoopSveaRouteHeader: View {
    let label: String
    let action: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            NoopBackButton(action: action)
            NoopBackTitle(label)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 18)
        .padding(.top, 56)
        .padding(.bottom, 6)
    }
}

struct NoopSveaRouteTitle: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text.noopLocalized)
            .font(NoopHTMLFont.outfit(25, weight: .light))
            .tracking(-0.75)
            .foregroundStyle(NoopHTMLColor.ink)
            .frame(minHeight: 30, alignment: .top)
    }
}

struct NoopSveaPlainCard<Content: View>: View {
    let radius: CGFloat
    let horizontalPadding: CGFloat
    let topPadding: CGFloat
    let bottomPadding: CGFloat
    @ViewBuilder let content: Content

    var body: some View {
        content
            .padding(.horizontal, horizontalPadding + 1)
            .padding(.top, topPadding + 1)
            .padding(.bottom, bottomPadding + 1)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(NoopHTMLColor.card, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).stroke(Color.white.opacity(0.06), lineWidth: 0.5))
    }
}

struct NoopSveaGradientCard<Content: View>: View {
    let tint: Color
    let startOpacity: Double
    let endOpacity: Double
    let angle: Double
    let borderOpacity: Double
    let radius: CGFloat
    let horizontalPadding: CGFloat
    let topPadding: CGFloat
    let bottomPadding: CGFloat
    @ViewBuilder let content: Content

    var body: some View {
        content
            .padding(.horizontal, horizontalPadding + 1)
            .padding(.top, topPadding + 1)
            .padding(.bottom, bottomPadding + 1)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                NoopCSSLinearGradient(
                    colors: [tint.opacity(startOpacity), tint.opacity(endOpacity)],
                    degrees: angle
                )
                .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            }
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).stroke(tint.opacity(borderOpacity), lineWidth: 0.5))
    }
}

struct NoopSveaEyebrow: View {
    let text: String
    let size: CGFloat
    let tracking: CGFloat
    let color: Color

    init(_ text: String, size: CGFloat = 10, tracking: CGFloat? = nil, color: Color = NoopHTMLColor.muted) {
        self.text = text
        self.size = size
        self.tracking = tracking ?? size * 0.14
        self.color = color
    }

    var body: some View {
        Text(text.noopLocalized.noopCaps)
            .font(NoopHTMLFont.sans(size, weight: .semibold))
            .tracking(tracking)
            .foregroundStyle(color)
    }
}

struct NoopSveaRadioMark: View {
    let selected: Bool

    var body: some View {
        ZStack {
            Circle()
                .fill(selected ? NoopHTMLColor.night : .clear)
                .overlay(Circle().stroke(selected ? NoopHTMLColor.night : Color.white.opacity(0.22), lineWidth: 1.6))
            if selected {
                Circle().fill(Color(hex: 0xDDE3F6)).frame(width: 8, height: 8)
            }
        }
        .frame(width: 20.2, height: 20.2)
    }
}

struct NoopSveaToggle: View {
    let isOn: Bool
    let tint: Color
    let action: () -> Void

    var body: some View { NoopSwitch(isOn: isOn, action: action) }
}

struct NoopSveaFlowRow: View {
    let color: Color
    let title: String
    let detail: String

    var body: some View {
        HStack(alignment: .top, spacing: 11) {
            Circle()
                .fill(color)
                .shadow(color: color, radius: 5)
                .frame(width: 9, height: 9)
                .padding(.top, 5)
            VStack(alignment: .leading, spacing: 3) {
                Text(title.noopLocalized)
                    .font(NoopHTMLFont.sans(12.5, weight: .semibold))
                    .foregroundStyle(NoopHTMLColor.ink)
                Text(detail.noopLocalized)
                    .font(NoopHTMLFont.sans(11.5))
                    .foregroundStyle(Color(hex: 0xB7C3C9))
                    .noopSveaLineBox(fontSize: 11.5, ratio: 1.55)

                    .fixedSize(horizontal: false, vertical: true)
                    .frame(minHeight: 35.625, alignment: .top)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(minHeight: 53.625, alignment: .top)
    }
}

enum NoopSveaGlyphName {
    case key, lock, memory, pause
}

struct NoopSveaGlyph: View {
    let name: NoopSveaGlyphName
    let size: CGFloat
    let color: Color

    var body: some View {
        Canvas { context, canvasSize in
            let scale = min(canvasSize.width, canvasSize.height) / 24
            let path = glyphPath.applying(CGAffineTransform(scaleX: scale, y: scale))
            context.stroke(
                path,
                with: .color(color),
                style: StrokeStyle(lineWidth: 1.7 * scale, lineCap: .round, lineJoin: .round)
            )
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    private var glyphPath: Path {
        var path = Path()
        switch name {
        case .lock:
            path.addRect(CGRect(x: 6.5, y: 10.5, width: 11, height: 9))
            path.move(to: CGPoint(x: 8.8, y: 10.5))
            path.addLine(to: CGPoint(x: 8.8, y: 8))
            addCircularArc(
                &path,
                from: CGPoint(x: 8.8, y: 8),
                to: CGPoint(x: 15.2, y: 8),
                radius: 3.2,
                largeArc: false,
                sweep: true
            )
            path.addLine(to: CGPoint(x: 15.2, y: 10.5))
        case .pause:
            path.addEllipse(in: CGRect(x: 4.4, y: 4.4, width: 15.2, height: 15.2))
            path.move(to: CGPoint(x: 10.2, y: 9.4)); path.addLine(to: CGPoint(x: 10.2, y: 14.6))
            path.move(to: CGPoint(x: 13.8, y: 9.4)); path.addLine(to: CGPoint(x: 13.8, y: 14.6))
        case .memory:
            path.move(to: CGPoint(x: 12, y: 4.5))
            path.addCurve(to: CGPoint(x: 7.8, y: 8.7), control1: CGPoint(x: 9.7, y: 4.5), control2: CGPoint(x: 7.8, y: 6.4))
            path.addCurve(to: CGPoint(x: 8.7, y: 11.2), control1: CGPoint(x: 7.8, y: 9.7), control2: CGPoint(x: 8.1, y: 10.5))
            path.addCurve(to: CGPoint(x: 7.3, y: 14.3), control1: CGPoint(x: 7.8, y: 12), control2: CGPoint(x: 7.3, y: 13.1))
            path.addCurve(to: CGPoint(x: 12, y: 18.5), control1: CGPoint(x: 7.3, y: 17.1), control2: CGPoint(x: 9.5, y: 18.8))
            path.addCurve(to: CGPoint(x: 16.7, y: 14.3), control1: CGPoint(x: 14.5, y: 18.8), control2: CGPoint(x: 16.7, y: 17.1))
            path.addCurve(to: CGPoint(x: 15.3, y: 11.2), control1: CGPoint(x: 16.7, y: 13.1), control2: CGPoint(x: 16.2, y: 12))
            path.addCurve(to: CGPoint(x: 16.2, y: 8.7), control1: CGPoint(x: 15.9, y: 10.5), control2: CGPoint(x: 16.2, y: 9.7))
            path.addCurve(to: CGPoint(x: 12, y: 4.5), control1: CGPoint(x: 16.2, y: 6.4), control2: CGPoint(x: 14.3, y: 4.5))
            path.move(to: CGPoint(x: 12, y: 4.5)); path.addLine(to: CGPoint(x: 12, y: 18.5))
        case .key:
            path.move(to: CGPoint(x: 14.5, y: 4.5))
            addCircularArc(
                &path,
                from: CGPoint(x: 14.5, y: 4.5),
                to: CGPoint(x: 10.2, y: 12.1),
                radius: 5,
                largeArc: true,
                sweep: false
            )
            path.addLine(to: CGPoint(x: 4.5, y: 17.9))
            path.addLine(to: CGPoint(x: 4.5, y: 19.9))
            path.addLine(to: CGPoint(x: 6.5, y: 19.9))
            path.addLine(to: CGPoint(x: 7.5, y: 18.9))
            path.addLine(to: CGPoint(x: 9.5, y: 18.9))
            path.addLine(to: CGPoint(x: 9.5, y: 16.9))
            path.addLine(to: CGPoint(x: 11.5, y: 16.9))
            path.addLine(to: CGPoint(x: 11.5, y: 14.9))
            path.addLine(to: CGPoint(x: 12.7, y: 13.7))
            path.move(to: CGPoint(x: 15.5, y: 8.2)); path.addLine(to: CGPoint(x: 15.5, y: 8.3))
        }
        return path
    }

    private func addCircularArc(
        _ path: inout Path,
        from start: CGPoint,
        to end: CGPoint,
        radius requestedRadius: CGFloat,
        largeArc: Bool,
        sweep: Bool
    ) {
        let halfDX = (start.x - end.x) / 2
        let halfDY = (start.y - end.y) / 2
        let chordFactor = sqrt(halfDX * halfDX + halfDY * halfDY) / requestedRadius
        let radius = requestedRadius * max(1, chordFactor)
        let numerator = max(0, radius * radius - halfDX * halfDX - halfDY * halfDY)
        let denominator = max(.leastNonzeroMagnitude, halfDX * halfDX + halfDY * halfDY)
        let sign: CGFloat = largeArc == sweep ? -1 : 1
        let coefficient = sign * sqrt(numerator / denominator)
        let center = CGPoint(
            x: (start.x + end.x) / 2 + coefficient * halfDY,
            y: (start.y + end.y) / 2 - coefficient * halfDX
        )

        let startAngle = atan2((start.y - center.y) / radius, (start.x - center.x) / radius)
        var delta = atan2(
            (start.x - center.x) * (end.y - center.y) - (start.y - center.y) * (end.x - center.x),
            (start.x - center.x) * (end.x - center.x) + (start.y - center.y) * (end.y - center.y)
        )
        if sweep, delta < 0 { delta += 2 * .pi }
        if !sweep, delta > 0 { delta -= 2 * .pi }

        let segmentCount = max(1, Int(ceil(abs(delta) / (.pi / 2))))
        let segmentDelta = delta / CGFloat(segmentCount)
        for index in 0..<segmentCount {
            let angle0 = startAngle + CGFloat(index) * segmentDelta
            let angle1 = angle0 + segmentDelta
            let alpha = 4 / 3 * tan(segmentDelta / 4)
            let point0 = CGPoint(x: center.x + radius * cos(angle0), y: center.y + radius * sin(angle0))
            let point1 = CGPoint(x: center.x + radius * cos(angle1), y: center.y + radius * sin(angle1))
            let control0 = CGPoint(x: point0.x - alpha * radius * sin(angle0), y: point0.y + alpha * radius * cos(angle0))
            let control1 = CGPoint(x: point1.x + alpha * radius * sin(angle1), y: point1.y - alpha * radius * cos(angle1))
            path.addCurve(to: point1, control1: control0, control2: control1)
        }
    }
}

struct NoopSveaChevron: View {
    let size: CGFloat
    let color: Color

    var body: some View {
        Canvas { context, canvasSize in
            var path = Path()
            path.move(to: CGPoint(x: canvasSize.width * 0.16, y: 0))
            path.addLine(to: CGPoint(x: canvasSize.width, y: canvasSize.height * 0.5))
            path.addLine(to: CGPoint(x: canvasSize.width * 0.16, y: canvasSize.height))
            context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))
        }
        .frame(width: size, height: size)
    }
}

struct NoopSveaSendArrow: View {
    var color = Color(hex: 0x0C1024)

    var body: some View {
        Canvas { context, size in
            var path = Path()
            path.move(to: CGPoint(x: size.width * 0.14, y: size.height * 0.66))
            path.addLine(to: CGPoint(x: size.width * 0.5, y: size.height * 0.30))
            path.addLine(to: CGPoint(x: size.width * 0.86, y: size.height * 0.66))
            context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
        }
    }
}

struct NoopSveaGrant: Identifiable {
    let id: String
    let title: String
    let detail: String
    let loss: String
}

struct NoopSveaPrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(Rectangle())
            .font(NoopHTMLFont.sans(14, weight: .semibold))
            .foregroundStyle(Color(hex: 0x0C1024))
            .frame(maxWidth: .infinity)
            .frame(height: 52)
            .background(NoopHTMLColor.night, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .opacity(configuration.isPressed ? 0.82 : 1)
    }
}

struct NoopSveaSecondaryButtonStyle: ButtonStyle {
    let height: CGFloat
    let radius: CGFloat
    let fontSize: CGFloat

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(Rectangle())
            .font(NoopHTMLFont.sans(fontSize, weight: .semibold))
            .foregroundStyle(NoopHTMLColor.inkSoft)
            .frame(maxWidth: .infinity)
            .frame(height: height + 2)
            .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).stroke(Color.white.opacity(0.10), lineWidth: 0.5))
            .opacity(configuration.isPressed ? 0.82 : 1)
    }
}

struct NoopSveaTintButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(Rectangle())
            .font(NoopHTMLFont.sans(12.5, weight: .semibold))
            .foregroundStyle(Color(hex: 0xC9D0EE))
            .frame(maxWidth: .infinity)
            .frame(height: 46)
            .background(NoopHTMLColor.night.opacity(0.14), in: RoundedRectangle(cornerRadius: NoopRadius.button, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: NoopRadius.button, style: .continuous).stroke(NoopHTMLColor.night.opacity(0.34), lineWidth: 0.5))
            .opacity(configuration.isPressed ? 0.82 : 1)
    }
}

struct NoopSveaLineBoxModifier: ViewModifier {
    let fontSize: CGFloat
    let ratio: CGFloat

    func body(content: Content) -> some View {
        let native = fontSize * 1.22
        let target = fontSize * ratio
        let leading = max(0, target - native)
        content
            .lineSpacing(leading)
            .padding(.vertical, leading / 2)
            .fixedSize(horizontal: false, vertical: true)
    }
}

extension View {
    func noopSveaLineBox(fontSize: CGFloat, ratio: CGFloat) -> some View {
        modifier(NoopSveaLineBoxModifier(fontSize: fontSize, ratio: ratio))
    }
}

extension AIProvider {
    var noopDisplayName: String {
        switch self {
        case .anthropic: return "Anthropic"
        case .openAI: return "OpenAI"
        case .gemini: return "Gemini"
        case .openRouter: return "OpenRouter"
        case .custom: return "Custom"
        case .appleOnDevice: return "On this iPhone"
        }
    }

    init?(noopDisplayName: String) {
        switch noopDisplayName {
        case "Anthropic": self = .anthropic
        case "OpenAI": self = .openAI
        case "Gemini": self = .gemini
        case "OpenRouter": self = .openRouter
        case "Custom": self = .custom
        case "On this iPhone": self = .appleOnDevice
        default: return nil
        }
    }
}

extension CoachScreenContext {

    static func measure(_ metric: NoopMetric, points: [NoopMetricPoint], unit: String? = nil,
                        now: Date = Date()) -> CoachScreenContext? {
        let sorted = points.sorted { $0.date < $1.date }
        guard let last = sorted.last else { return nil }
        let shownUnit = unit ?? metric.shownUnit
        func value(_ x: Double) -> String { metric.format(x) + (shownUnit.isEmpty ? "" : " " + shownUnit) }
        let cal = Calendar.current
        func since(_ days: Int) -> [Double] {
            let start = cal.date(byAdding: .day, value: -days, to: now) ?? now
            return sorted.filter { $0.date >= start }.map(\.value)
        }
        var lines = ["Latest: \(value(last.value)) on \(last.date.formatted(date: .abbreviated, time: .omitted))"]
        if let normal = NoopMetricNormal(since(30)) {
            lines.append("Usual range, last 30 days: \(value(normal.low)) to \(value(normal.high)), average \(value(normal.mean))")
        }
        if let move = NoopMetricTrend.all(sorted, spans: [30]).first, let delta = move.delta, let change = move.change {
            lines.append("7-day average over 30 days: \(delta < 0 ? "down" : "up") \(value(abs(delta))) (\(Int((abs(change) * 100).rounded()))%)")
        }
        let quarter = since(90)
        if !quarter.isEmpty {
            lines.append("90-day average: \(value(quarter.reduce(0, +) / Double(quarter.count))), \(quarter.count) readings")
        }
        if let better = metric.higherIsBetter { lines.append(better ? "Higher is better." : "Lower is better.") }
        return CoachScreenContext(label: metric.title, text: lines.joined(separator: "\n"))
    }
}

enum NoopSveaPage: String, CaseIterable {
    case sleep, recovery, stress, fitness, ages, nutrition, water

    var label: String {
        switch self {
        case .sleep: String(localized: "Sleep")
        case .recovery: String(localized: "Recovery")
        case .stress: String(localized: "Stress")
        case .fitness: String(localized: "Fitness")
        case .ages: String(localized: "Body age")
        case .nutrition: String(localized: "Nutrition")
        case .water: String(localized: "Water")
        }
    }

    var grant: SveaDataGrant {
        switch self {
        case .sleep: .sleep
        case .recovery, .stress: .vitals
        case .fitness: .effort
        case .ages: .ages

        case .nutrition, .water: .journal
        }
    }

    @MainActor
    func figures(_ repo: Repository, coach: AICoachEngine) async -> String {
        guard SveaDataGrants.load().allows(grant) else { return "" }
        let metrics: [NoopMetric]
        switch self {
        case .sleep: metrics = [.asleep, .efficiency, .deep, .rem]
        case .recovery: metrics = [.recovery, .hrv, .restingHR, .respiration]

        case .stress: metrics = NoopMetric.stress

        case .fitness:
            let workouts = await coach.recentWorkoutsBlock(limit: 10, days: 30)
            guard !workouts.hasPrefix("Workout history: none") else { return "" }
            return workouts + "\n\n" + (await coach.zoneMinutesTool(days: 7))
        case .ages:
            let ages = await coach.sveaAgesBlock()
            return ages.hasPrefix("AGES: no ") ? "" : ages

        case .nutrition:
            return ""
        case .water:
            let days = await repo.hydrationHistory(days: 7, sex: ProfileStore().sex)
            guard days.contains(where: \.logged) else { return "" }

            let lines = days.map { d -> String in
                let isToday = Calendar.current.isDateInToday(d.date)
                let ml = isToday ? (d.totalMl / 250).rounded() * 250 : d.totalMl.rounded()
                return "\(isToday ? "today" : Repository.localDayKey(d.date)): \(Int(ml)) of \(d.needMl) ml\(d.hit ? " (goal hit)" : "")"
            }
            return "Water counted per day against that day's need (goal hit at 80%):\n" + lines.joined(separator: "\n")
        }
        return metrics.compactMap { metric -> String? in
            let points = metric.points?() ?? repo.days.compactMap { day in
                metric.value(day).flatMap { value in
                    NoopMetricSheet.dayFormatter.date(from: day.day).map { NoopMetricPoint(date: $0, value: value) }
                }
            }
            return CoachScreenContext.measure(metric, points: points).map { "\($0.label)\n\($0.text)" }
        }
        .joined(separator: "\n\n")
    }
}

enum NoopSveaChartsDigest {
    @MainActor
    static func build(_ repo: Repository, now: Date = Date()) async -> [SveaDataGrant: [String]] {
        var out: [SveaDataGrant: [String]] = [:]
        var titles = Set<String>()
        let recent = now.addingTimeInterval(-90 * 86_400)
        func add(_ grant: SveaDataGrant, _ metric: NoopMetric, _ points: [NoopMetricPoint]) {

            guard !titles.contains(metric.title), points.contains(where: { $0.date >= recent }),
                  let figures = CoachScreenContext.measure(metric, points: points, now: now) else { return }
            titles.insert(metric.title)
            out[grant, default: []].append(figures.label + ": " + figures.text.replacingOccurrences(of: "\n", with: "; "))
        }
        func daily(_ metric: NoopMetric) -> [NoopMetricPoint] {
            repo.days.compactMap { day in
                metric.value(day).flatMap { value in
                    NoopMetricSheet.dayFormatter.date(from: day.day).map { NoopMetricPoint(date: $0, value: value) }
                }
            }
        }
        for metric in NoopMetric.vitals { add(.vitals, metric, daily(metric)) }
        for metric in NoopMetric.sleep { add(.sleep, metric, daily(metric)) }
        for metric in NoopMetric.stress { add(.vitals, metric, metric.points?() ?? []) }
        let filled = await repo.nonEmptyMetricIDs(MetricCatalog.all)
        for descriptor in MetricCatalog.all where filled.contains(descriptor.id) {
            guard let grant = grant(for: descriptor) else { continue }
            let metric = NoopMetric(marker: descriptor)
            guard !titles.contains(metric.title) else { continue }
            let rows = await repo.exploreSeries(key: descriptor.key, source: descriptor.source, days: 120)
            add(grant, metric, rows.compactMap { row in
                NoopMetricSheet.dayFormatter.date(from: row.day).map {
                    NoopMetricPoint(date: $0, value: metric.series?.transform(row.value) ?? row.value)
                }
            })
        }
        return out
    }

    static func grant(for descriptor: MetricDescriptor) -> SveaDataGrant? {
        if let grant = SveaDataGrantPolicy.grantForMetric(descriptor.key) { return grant }
        switch descriptor.category {
        case "Rest": return .sleep
        case "Effort": return .effort
        case "Charge": return .vitals

        case "Nutrition": return .journal
        default: return nil
        }
    }
}

struct NoopSveaPageNotesUpkeep: ViewModifier {
    let coach: AICoachEngine
    @Environment(Repository.self) private var repo

    func body(content: Content) -> some View {
        content.task(id: repo.refreshSeq) {

            try? await Task.sleep(for: .seconds(5))
            guard !Task.isCancelled else { return }

            _ = await repo.personalInsights()
            if CoachBriefScheduler.coachMasterEnabled { coach.chartsDigest = await NoopSveaChartsDigest.build(repo) }
            for page in NoopSveaPage.allCases {
                await coach.writePageNote(page: page.rawValue, label: page.label, figures: await page.figures(repo, coach: coach), brief: true)
            }
        }
    }
}

extension EnvironmentValues {

    @Entry var noopNavigation: NoopNavigation? = nil

    @Entry var noopSveaInSheet = false
}

enum NoopSveaSheetNote {
    static func key(_ metric: NoopMetric) -> String { "sheet." + metric.id }

    static func grant(for metric: NoopMetric) -> SveaDataGrant? {
        if metric.id.hasPrefix("lab.") { return nil }
        if NoopMetric.sleep.contains(where: { $0.id == metric.id }) { return .sleep }
        if NoopMetric.vitals.contains(where: { $0.id == metric.id })
            || NoopMetric.stress.contains(where: { $0.id == metric.id }) { return .vitals }
        guard let series = metric.series else { return nil }
        if let grant = SveaDataGrantPolicy.grantForMetric(series.key) { return grant }

        if series.key.hasSuffix("_est"), let grant = SveaDataGrantPolicy.grantForMetric(String(series.key.dropLast(4))) {
            return grant
        }
        return MetricCatalog.all.first { $0.key == series.key && $0.source == series.source }
            .flatMap(NoopSveaChartsDigest.grant(for:))
    }

    static func figures(_ metric: NoopMetric, points: [NoopMetricPoint], grants: SveaDataGrants = .load()) -> String {
        guard let grant = grant(for: metric), grants.allows(grant),
              let screen = CoachScreenContext.measure(metric, points: points) else { return "" }
        return "\(screen.label)\n\(screen.text)"
    }
}

struct NoopSveaLiveOrb: View {
    let diameter: CGFloat
    var busy = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {

        NoopOwnGraph {
            NoopAnimatedTimeline(minimumInterval: 1.0 / 30.0, paused: reduceMotion) { context in
                let t = reduceMotion ? 0 : context.date.timeIntervalSinceReferenceDate * (busy ? 2.4 : 1)

                let wave = { (speed: Double, phase: Double) -> CGFloat in CGFloat(sin(t * speed + phase)) * 0.045 }
                let light = UnitPoint(x: 0.44 + 0.06 * sin(t * 0.7), y: 0.38 + 0.05 * cos(t * 0.9))
                NoopA4BlobShape(radii: .init(tlx: 0.58 + wave(1.1, 0), tly: 0.49 + wave(0.9, 1.3),
                                             trx: 0.42 + wave(1.3, 2.1), try_: 0.55 + wave(1.0, 0.4),
                                             brx: 0.46 + wave(0.8, 3.0), bry: 0.45 + wave(1.2, 1.9),
                                             blx: 0.54 + wave(1.0, 2.6), bly: 0.51 + wave(0.7, 0.8)))
                    .fill(RadialGradient(stops: [.init(color: Color(hex: 0xDDE3F6), location: 0),
                                                 .init(color: NoopHTMLColor.night, location: 0.58),
                                                 .init(color: Color(hex: 0x4A56A8), location: 1)],
                                         center: light, startRadius: 0, endRadius: diameter * 0.75))
                    .frame(width: diameter, height: diameter)
                    .scaleEffect(1 + 0.03 * sin(t * 1.3))
            }
        }
        .frame(width: diameter, height: diameter)
        .accessibilityHidden(true)
    }
}

struct NoopSveaEdge<S: InsettableShape>: ViewModifier {
    let shape: S
    let color: Color
    var busy = false

    var on = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.noopPageHidden) private var pageHidden

    func body(content: Content) -> some View {
        content
            .background {
                shape.fill(color.opacity(0.32))
                    .blur(radius: 10)
                    .padding(-2)
                    .opacity(on ? 1 : 0)
                    .allowsHitTesting(false)
            }
            .overlay {
                ZStack {
                    if reduceMotion {
                        shape.strokeBorder(color.opacity(0.4), lineWidth: 1.2)
                    } else {

                        NoopTurningLight(color: color, lap: busy ? 1.4 : 3.2, turning: on && !pageHidden)
                            .mask { shape.strokeBorder(lineWidth: 1.2) }

                        NoopTurningLight(color: color, lap: busy ? 1.4 : 3.2, turning: on && !pageHidden)
                            .mask { shape.strokeBorder(lineWidth: 3) }
                            .blur(radius: 3)
                            .opacity(0.6)
                    }
                }
                .opacity(on ? 1 : 0)
                .animation(NoopMotion.fade, value: on)
                .allowsHitTesting(false)
            }
    }
}

private struct NoopTurningLight: UIViewRepresentable {
    let color: Color
    let lap: Double
    let turning: Bool

    func makeUIView(context: Context) -> NoopTurningLightView { NoopTurningLightView() }

    func updateUIView(_ view: NoopTurningLightView, context: Context) {
        view.set(color: UIColor(color), lap: lap, turning: turning)
    }
}

final class NoopTurningLightView: UIView {
    private let disc = CAGradientLayer()
    private var lap = 3.2
    private var turning = false
    private var tint: UIColor?
    private static let turnKey = "turn"

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        backgroundColor = .clear
        disc.type = .conic
        disc.startPoint = CGPoint(x: 0.5, y: 0.5)
        disc.endPoint = CGPoint(x: 1, y: 0.5)
        disc.locations = [0, 0.7, 0.9, 0.97, 1]
        layer.addSublayer(disc)
        NotificationCenter.default.addObserver(self, selector: #selector(resume),
                                               name: UIApplication.willEnterForegroundNotification, object: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func set(color: UIColor, lap: Double, turning: Bool) {
        if color != tint {
            tint = color
            let clear = color.withAlphaComponent(0).cgColor
            disc.colors = [clear, clear, color.cgColor, UIColor.white.cgColor, clear]
        }
        let lapChanged = lap != self.lap
        guard lapChanged || turning != self.turning else { return }

        let from = lapChanged && self.turning ? disc.presentation()?.value(forKeyPath: "transform.rotation.z") as? Double : nil
        self.lap = lap
        self.turning = turning
        turn(from: from)
    }

    override func layoutSubviews() {
        super.layoutSubviews()

        let side = hypot(bounds.width, bounds.height) + 16
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        disc.bounds = CGRect(x: 0, y: 0, width: side, height: side)
        disc.position = CGPoint(x: bounds.midX, y: bounds.midY)
        CATransaction.commit()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil { turn(from: nil) }
    }

    @objc private func resume() { turn(from: nil) }

    private func turn(from angle: Double?) {
        disc.removeAnimation(forKey: Self.turnKey)
        guard turning, window != nil, lap > 0 else { return }
        let start = angle ?? CACurrentMediaTime().truncatingRemainder(dividingBy: lap) / lap * 2 * .pi
        let spin = CABasicAnimation(keyPath: "transform.rotation.z")
        spin.fromValue = start
        spin.toValue = start + 2 * .pi
        spin.duration = lap
        spin.repeatCount = .infinity
        spin.isRemovedOnCompletion = false
        disc.add(spin, forKey: Self.turnKey)
    }
}

struct NoopSveaFloat: View {
    let line: String
    var busy = false
    var folded = false
    let action: () -> Void
    @StateObject private var biscuit = BiscuitController(mood: .neutral)
    @State private var unfolded = false

    private var tint: Color { NoopAISwitches.biscuitOn ? biscuit.bodyColor.swiftUI : NoopHTMLColor.night }

    var body: some View {
        Group {
            if folded && !unfolded { bubble } else { pill }
        }
        .animation(NoopMotion.dock, value: folded && !unfolded)
        .onChange(of: folded) { _, now in if !now { unfolded = false } }
        .onChange(of: busy, initial: true) { _, now in
            biscuit.mood = now ? .focused : .neutral
            if now { biscuit.play(.think) }
        }

        .onChange(of: line) { old, new in if !busy, old != new { biscuit.play(.appear) } }
        .onAppear { NoopBiscuitStyle.shared.apply(to: biscuit) }
    }

    private var pill: some View {
        Button(action: action) {
            HStack(spacing: NoopSpace.xs) {
                if !NoopAISwitches.biscuitOn { NoopSveaLiveOrb(diameter: 18, busy: busy) }
                Text(line)
                    .font(NoopHTMLFont.sans(NoopType.footnote, weight: .medium))
                    .foregroundStyle(NoopHTMLColor.ink)
                    .lineLimit(1)
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(NoopHTMLColor.faint)
            }
            .padding(.horizontal, NoopSpace.m)
            .frame(minHeight: 40)

            .noopPopupGlass(Capsule(), tint: tint)
            .contentShape(Capsule())
        }
        .buttonStyle(NoopHTMLPressStyle())
        .modifier(NoopSveaEdge(shape: Capsule(), color: tint, busy: busy))
        .overlay(alignment: .top) {
            if NoopAISwitches.biscuitOn {
                BiscuitView(controller: biscuit)
                    .frame(width: 58, height: 58)
                    .offset(y: -42)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .padding(.top, NoopAISwitches.biscuitOn ? 34 : 0)
        .frame(maxWidth: .infinity)
        .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .bottom)))
        .accessibilityLabel(Text(line))
        .accessibilityHint(Text("Opens a chat with Svea"))
    }

    private var bubble: some View {
        Group {
            if NoopAISwitches.biscuitOn { BiscuitView(controller: biscuit) } else { NoopSveaLiveOrb(diameter: 27, busy: busy) }
        }
        .frame(width: 44, height: 44)
        .padding(4)
        .background {
            Color.clear.noopPopupGlass(Circle(), tint: tint)
                .modifier(NoopSveaEdge(shape: Circle(), color: tint, busy: busy))
        }
        .contentShape(Circle())
        .onTapGesture { withAnimation(NoopMotion.dock) { unfolded = true } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Svea"))
        .accessibilityAddTraits(.isButton)
        .accessibilityHint(Text("Shows what she has to say here"))
        .frame(maxWidth: .infinity, alignment: .trailing)
        .padding(.trailing, NoopSpace.l)
        .transition(.opacity.combined(with: .scale(scale: 0.9, anchor: .bottomTrailing)))
    }
}

struct NoopSveaSheetFloat: View {

    let key: String
    let label: String
    let reading: String
    let figures: String
    let folded: Bool

    let fallback: (text: String, question: String)?
    let open: (SveaPageNote) -> Void
    let ask: (String) -> Void
    @EnvironmentObject private var coach: AICoachEngine
    @ObservedObject private var store = SveaPageNotes.shared
    @State private var writing = false

    static func canWrite(_ coach: AICoachEngine) -> Bool {
        NoopAISwitches.companionOn && CoachBriefScheduler.coachMasterEnabled && coach.dataConsent && coach.isConfigured
            && coach.proactiveLevel != .off
    }

    private var writes: Bool { !figures.isEmpty && Self.canWrite(coach) }
    private var note: SveaPageNote? {
        store.notes[key].flatMap { $0.figures == figures ? $0 : nil }
    }

    var body: some View {

        VStack(spacing: 0) {
            Color.clear.frame(height: 0)
            if writes, let note {
                NoopSveaFloat(line: note.title, folded: folded) { open(note) }
            } else if writes, writing {
                NoopSveaFloat(line: String(localized: "Reading your \(reading)…"), busy: true, folded: folded) {}
            } else if let fallback {
                NoopSveaFloat(line: fallback.text, folded: folded) { ask(fallback.question) }
            }
        }
        .animation(NoopMotion.dock, value: note?.writtenAt)
        .task(id: figures) {
            guard writes, note == nil else { return }
            writing = true
            await coach.writePageNote(page: key, label: label, figures: figures, brief: true)
            writing = false
        }
    }
}

struct NoopSveaPageFloat: View {
    let page: NoopSveaPage
    var navigation: NoopNavigation
    var folded = false
    @EnvironmentObject private var coach: AICoachEngine
    @Environment(Repository.self) private var repo

    @Environment(\.noopNavigation) private var appNavigation
    @ObservedObject private var store = SveaPageNotes.shared
    @AppStorage(NoopAISwitches.companionKey) private var companionOn = false
    @State private var chatOpen = false

    var body: some View {
        Group {

            if !companionOn || coach.proactiveLevel == .off {
                EmptyView()
            } else if page == .ages, let pace = SveaAgesPlan.paceLine {
                NoopSveaFloat(line: pace, folded: folded) {
                    ask(String(localized: "How is my Get younger plan going this week, and what should I change?"))
                }
            } else if page == .ages, AgesTargets.shared.all.isEmpty, SveaAgesPlan.record?.currentInputs != nil {
                NoopSveaFloat(line: String(localized: "Make a plan with Svea"), folded: folded) {
                    ask(String(localized: "Suggest a Get younger plan for me from my data."))
                }
            } else if let note = store.notes[page.rawValue] {
                NoopSveaFloat(line: note.title, folded: folded) {
                    coach.openPageNote(note, label: page.label)
                    openChat()
                }
            }
        }
        .sheet(isPresented: $chatOpen) {
            NoopSveaCoach(navigation: appNavigation ?? navigation)
                .environment(\.noopSveaInSheet, true)
                .environment(repo)
                .presentationBackground(NoopHTMLColor.canvas)
                .presentationCornerRadius(32)
        }
    }

    private func openChat() {
        guard coach.isConfigured else {
            (appNavigation ?? navigation).openSvea(configured: false)
            return
        }
        chatOpen = true
    }

    private func ask(_ question: String) {
        guard coach.isConfigured else { openChat(); return }
        coach.newConversation(origin: String(localized: "Your plan"))
        coach.startSend(question)
        openChat()
    }
}

struct NoopSveaRoomBackground: View {
    let tint: Color
    var paintsCanvas = true

    var body: some View {
        ZStack(alignment: .top) {
            if paintsCanvas { NoopHTMLColor.canvas }
            LinearGradient(stops: [.init(color: tint.opacity(0.14), location: 0),
                                   .init(color: tint.opacity(0), location: 0.28)],
                           startPoint: .top, endPoint: .bottom)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
