import SwiftUI
import Charts

struct NoopChartReadout {
    var value: String
    var detail: String? = nil

    var y: Double? = nil

    var tint: Color = .white
}

extension View {

    func noopChart<X: Plottable & Comparable>(x: X.Type, snap: [X]? = nil, zoom: Bool = true,
                                              readout: ((X) -> NoopChartReadout?)? = nil) -> some View {
        modifier(NoopChartScrubber(snap: snap, readout: readout))
            .modifier(NoopChartZoom(enabled: zoom))
    }

    func noopChartZoom(maxZoom: CGFloat = 6) -> some View {
        modifier(NoopChartZoom(maxZoom: maxZoom))
    }
}

struct NoopChartZoomReader<Content: View>: View {
    @ViewBuilder var content: (CGFloat) -> Content
    @Environment(\.noopChartZoomLevel) private var zoom

    var body: some View { content(zoom) }
}

enum NoopChartAxis {

    static func ticks(_ base: Int, _ zoom: CGFloat) -> Int {
        max(base, Int((CGFloat(base) * zoom).rounded()))
    }

    static func yValues(_ domain: ClosedRange<Double>, count: Int = 4) -> [Double] {
        let span = domain.upperBound - domain.lowerBound
        guard span > 0, count > 0 else { return [] }
        let raw = span / Double(count)
        let power = pow(10, floor(log10(raw)))
        let step = [1, 2, 5, 10].map { $0 * power }
            .min { abs(span / $0 - Double(count)) < abs(span / $1 - Double(count)) } ?? raw
        var v = (domain.lowerBound / step).rounded(.up) * step
        var values: [Double] = []
        while v <= domain.upperBound + step * 1e-9 { values.append(v); v += step }
        return values
    }
}

struct NoopPinnedYAxisLabels: View {
    let proxy: ChartProxy
    let values: [Double]
    let label: (Double) -> String

    @Environment(\.noopChartWindow) private var window

    var body: some View {
        if let window {
            GeometryReader { geo in
                if let frame = proxy.plotFrame {
                    let plot = geo[frame]
                    ForEach(values, id: \.self) { v in
                        if let y = proxy.position(forY: v) {
                            Text(label(v))
                                .font(NoopHTMLFont.sans(NoopType.eyebrow)).monospacedDigit()
                                .foregroundStyle(NoopHTMLColor.muted)
                                .padding(.horizontal, 4)
                                .background(NoopHTMLColor.card.opacity(0.85), in: Capsule())
                                .fixedSize()
                                .position(x: window.upperBound - 22, y: plot.minY + y)
                        }
                    }
                }
            }
            .allowsHitTesting(false)
        }
    }
}

private struct NoopChartWindowKey: EnvironmentKey {

    static let defaultValue: ClosedRange<CGFloat>? = nil
}

private struct NoopChartScrubbingKey: EnvironmentKey {
    static let defaultValue: Binding<Bool>? = nil
}

private struct NoopChartZoomLevelKey: EnvironmentKey { static let defaultValue: CGFloat = 1 }

private extension EnvironmentValues {
    var noopChartZoomLevel: CGFloat {
        get { self[NoopChartZoomLevelKey.self] }
        set { self[NoopChartZoomLevelKey.self] = newValue }
    }
    var noopChartWindow: ClosedRange<CGFloat>? {
        get { self[NoopChartWindowKey.self] }
        set { self[NoopChartWindowKey.self] = newValue }
    }
    var noopChartScrubbing: Binding<Bool>? {
        get { self[NoopChartScrubbingKey.self] }
        set { self[NoopChartScrubbingKey.self] = newValue }
    }
}

private struct NoopChartScrubber<X: Plottable & Comparable>: ViewModifier {
    let snap: [X]?
    let readout: ((X) -> NoopChartReadout?)?

    @State private var selected: X?
    @State private var lastTickX: CGFloat?
    @State private var bubbleSize: CGSize = .zero
    @Environment(\.noopChartWindow) private var window
    @Environment(\.noopChartScrubbing) private var scrubbing
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.chartOverlay { proxy in
            GeometryReader { geo in
                let plot = proxy.plotFrame.map { geo[$0] } ?? CGRect(origin: .zero, size: geo.size)
                ZStack(alignment: .topLeading) {
                    Color.clear
                        .contentShape(Rectangle())
                        .modifier(NoopScrubGesture(
                            began: { x in begin(); move(to: x - plot.minX, proxy: proxy) },
                            changed: { x in move(to: x - plot.minX, proxy: proxy) },
                            ended: { end() },
                            fallback: press(proxy: proxy, plot: plot)))
                    if let selected, let x = proxy.position(forX: selected) {
                        let text = readout?(selected) ?? defaultReadout(selected, proxy: proxy)
                        rule(at: plot.minX + x, plot: plot)
                        if let y = text?.y, let py = proxy.position(forY: y) {
                            Circle().fill(.white)
                                .frame(width: 9, height: 9)
                                .shadow(color: text?.tint ?? .white, radius: 6)
                                .position(x: plot.minX + x, y: plot.minY + py)
                                .allowsHitTesting(false)
                                .transition(.scale(scale: 0.4).combined(with: .opacity))
                        }
                    }
                }

                .overlay(alignment: .topLeading) {
                    if let selected, let x = proxy.position(forX: selected),
                       let text = readout?(selected) ?? defaultReadout(selected, proxy: proxy) {
                        bubble(text, at: plot.minX + x, plot: plot, width: geo.size.width)
                    }
                }
            }
        }
    }

    private func begin() {
        if scrubbing?.wrappedValue != true {
            scrubbing?.wrappedValue = true
            NoopHaptics.play(.grab)
        }
    }

    private func end() {
        scrubbing?.wrappedValue = false
        lastTickX = nil
        withAnimation(reduceMotion ? nil : NoopMotion.fade) { selected = nil }
    }

    private func press(proxy: ChartProxy, plot: CGRect) -> some Gesture {
        LongPressGesture(minimumDuration: window == nil ? 0.14 : 0, maximumDistance: 14)
            .sequenced(before: DragGesture(minimumDistance: 0))
            .onChanged { value in
                guard case .second(true, let drag) = value else { return }
                if scrubbing?.wrappedValue != true {
                    scrubbing?.wrappedValue = true
                    NoopHaptics.play(.grab)
                }
                guard let drag else { return }
                move(to: drag.location.x - plot.minX, proxy: proxy)
            }
            .onEnded { _ in
                scrubbing?.wrappedValue = false
                lastTickX = nil
                withAnimation(reduceMotion ? nil : NoopMotion.fade) { selected = nil }
            }
    }

    private func move(to x: CGFloat, proxy: ChartProxy) {
        let clamped = min(max(0, x), proxy.plotSize.width)
        if let snap, !snap.isEmpty {
            guard let nearest = snap.min(by: { a, b in
                abs((proxy.position(forX: a) ?? .infinity) - clamped) < abs((proxy.position(forX: b) ?? .infinity) - clamped)
            }) else { return }
            if nearest != selected {
                NoopHaptics.play(.tick)
                withAnimation(reduceMotion ? nil : .interactiveSpring(response: 0.18, dampingFraction: 0.86)) { selected = nearest }
            }
        } else if let value: X = proxy.value(atX: clamped) {

            if lastTickX.map({ abs($0 - clamped) >= 9 }) ?? true {
                if lastTickX != nil { NoopHaptics.play(.tick) }
                lastTickX = clamped
            }
            selected = value
        }
    }

    private func rule(at x: CGFloat, plot: CGRect) -> some View {
        Rectangle()
            .fill(LinearGradient(colors: [.white.opacity(0.0), .white.opacity(0.55), .white.opacity(0.55), .white.opacity(0.0)],
                                 startPoint: .top, endPoint: .bottom))
            .frame(width: 1, height: plot.height + 12)
            .position(x: x, y: plot.midY)
            .allowsHitTesting(false)
            .transition(.opacity)
    }

    private func bubble(_ text: NoopChartReadout, at px: CGFloat, plot: CGRect, width: CGFloat) -> some View {
        let visible = window ?? 0...width
        let w = bubbleSize.width
        let left = min(max(px - w / 2, visible.lowerBound + 2), max(visible.lowerBound + 2, visible.upperBound - w - 2))
        return NoopChartBubble(readout: text)
            .fixedSize()
            .onGeometryChange(for: CGSize.self) { $0.size } action: { bubbleSize = $0 }
            .offset(x: left, y: plot.minY - bubbleSize.height - 6)
            .opacity(w > 0 ? 1 : 0)
            .allowsHitTesting(false)
            .transition(.opacity.combined(with: .scale(scale: 0.92, anchor: .bottom)))
    }

    private func defaultReadout(_ x: X, proxy: ChartProxy) -> NoopChartReadout? {
        guard let date = x as? Date else { return nil }
        let first: Date? = proxy.value(atX: 0)
        let last: Date? = proxy.value(atX: proxy.plotSize.width)
        let span = (last ?? date).timeIntervalSince(first ?? date)
        return NoopChartReadout(value: span < 36 * 3600
                                ? date.formatted(date: .omitted, time: .shortened)
                                : date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)))
    }
}

struct NoopChartBubble: View {
    let readout: NoopChartReadout

    var body: some View {
        VStack(spacing: 1) {
            Text(readout.value.noopLocalized)
                .font(NoopHTMLFont.sans(NoopType.caption, weight: .semibold))
                .foregroundStyle(NoopHTMLColor.ink)
                .monospacedDigit()
                .contentTransition(.numericText())
            if let detail = readout.detail {
                Text(detail.noopLocalized)
                    .font(NoopHTMLFont.sans(NoopType.eyebrow))
                    .foregroundStyle(NoopHTMLColor.copy)
                    .monospacedDigit()
            }
        }
        .padding(.horizontal, 9).padding(.vertical, 4)
        .background(NoopHTMLColor.cardRaised, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Color.white.opacity(0.08), lineWidth: 0.5))
        .shadow(color: .black.opacity(0.35), radius: 8, y: 3)
    }
}

private struct NoopChartZoom: ViewModifier {
    var enabled = true
    var maxZoom: CGFloat = 6

    @State private var width: CGFloat = 0
    @State private var zoom: CGFloat = 1

    @State private var offset: CGFloat = 0
    @State private var pinchStart: (zoom: CGFloat, offset: CGFloat)?
    @State private var panStart: CGFloat?
    @State private var scrubbing = false
    @State private var showsBar = false
    @State private var hitEdge = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var zoomed: Bool { zoom > 1.001 }
    private var maxOffset: CGFloat { max(0, width * (zoom - 1)) }

    func body(content: Content) -> some View {
        if !enabled {
            content
        } else {
            let base = NoopZoomLayout(zoom: zoom, offset: offset) {
                content
                    .environment(\.noopChartWindow, zoomed ? offset...(offset + width) : nil)
                    .environment(\.noopChartZoomLevel, zoom)
                    .environment(\.noopChartScrubbing, $scrubbing)
            }

            .mask(Rectangle().padding(.vertical, -80))
            .overlay(alignment: .bottom) { if showsBar { bar } }
            .background(GeometryReader { g in Color.clear.onAppear { width = g.size.width }
                .onChange(of: g.size.width) { _, w in width = w } })
            .contentShape(Rectangle())
            .simultaneousGesture(TapGesture(count: 2).onEnded { reset() }, including: zoomed ? .all : .subviews)

            if #available(iOS 18.0, *) {
                base
                    .gesture(NoopTwoFingerPinch { phase in pinchChanged(phase) })
                    .gesture(NoopTwoFingerPan { phase in panChanged(phase) })
            } else {
                base.simultaneousGesture(magnify)
            }
        }
    }

    private var bar: some View {
        let track = width * 0.36
        let thumb = max(14, track / zoom)
        let progress = maxOffset > 0 ? offset / maxOffset : 0
        return Capsule().fill(Color.white.opacity(0.10))
            .frame(width: track, height: 3)
            .overlay(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.55))
                    .frame(width: thumb, height: 3)
                    .offset(x: (track - thumb) * progress)
            }
            .offset(y: 10)
            .transition(.opacity)
            .allowsHitTesting(false)
    }

    private func pinchChanged(_ phase: NoopTwoFingerPhase) {
        switch phase {
        case let .changed(scale, centroid, startCentroid):
            let start = pinchStart ?? (zoom, offset)
            if pinchStart == nil {
                pinchStart = start
                withAnimation(NoopMotion.fade) { showsBar = true }
            }
            var next = start.zoom * scale

            if next > maxZoom { next = maxZoom + (next - maxZoom) * 0.2 }
            if next < 1 { next = 1 - (1 - next) * 0.25 }
            let atEdge = next >= maxZoom
            if atEdge && !hitEdge { NoopHaptics.play(.edge) }
            hitEdge = atEdge
            let point = (start.offset + startCentroid.x) / start.zoom
            zoom = next
            offset = clampOffset(point * next - centroid.x, rubber: true)
        case let .ended(velocityX):
            guard pinchStart != nil else { return }
            pinchStart = nil
            hitEdge = false
            if zoom < 1.12 { reset(); return }
            settle(velocityX: velocityX, zoomTo: min(zoom, maxZoom))
        }
    }

    private func panChanged(_ phase: NoopTwoFingerPhase) {
        guard zoomed || panStart != nil, pinchStart == nil else { return }
        switch phase {
        case let .changed(_, centroid, startCentroid):
            let start = panStart ?? offset
            if panStart == nil {
                panStart = start
                withAnimation(NoopMotion.fade) { showsBar = true }
            }
            offset = clampOffset(start - (centroid.x - startCentroid.x), rubber: true)
        case let .ended(velocityX):
            guard panStart != nil else { return }
            panStart = nil
            settle(velocityX: velocityX, zoomTo: zoom)
        }
    }

    private func settle(velocityX: CGFloat, zoomTo target: CGFloat) {
        let projected = offset - velocityX / 1000 * 0.998 / (1 - 0.998)
        let maxAtTarget = max(0, width * (target - 1))
        let land = min(max(0, projected), maxAtTarget)
        withAnimation(reduceMotion ? NoopMotion.fade : .spring(response: 0.5, dampingFraction: 0.9)) {
            zoom = target
            offset = land
        }
        hideBarSoon()
    }

    private var magnify: some Gesture {
        MagnifyGesture(minimumScaleDelta: 0.01)
            .onChanged { value in
                pinchChanged(.changed(scale: value.magnification, centroid: value.startLocation,
                                      startCentroid: value.startLocation))
            }
            .onEnded { _ in pinchChanged(.ended(velocityX: 0)) }
    }

    private var spring: Animation {
        reduceMotion ? NoopMotion.fade : .spring(response: 0.42, dampingFraction: 0.86)
    }

    private func clampOffset(_ x: CGFloat, rubber: Bool) -> CGFloat {
        if x < 0 { return rubber ? -rubberBand(-x) : 0 }
        if x > maxOffset { return rubber ? maxOffset + rubberBand(x - maxOffset) : maxOffset }
        return x
    }

    private func rubberBand(_ over: CGFloat) -> CGFloat {
        let d = max(width, 1)
        return over * d * 0.55 / (d + 0.55 * over)
    }

    private func reset() {
        guard zoom != 1 || offset != 0 else { return }
        NoopHaptics.play(.settle)
        withAnimation(spring) { zoom = 1; offset = 0 }
        hideBarSoon()
    }

    private func hideBarSoon() {
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.2))
            guard pinchStart == nil, panStart == nil else { return }
            withAnimation(NoopMotion.fadeOut) { showsBar = false }
        }
    }
}

private struct NoopZoomLayout: Layout {
    var zoom: CGFloat
    var offset: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(zoom, offset) }
        set { zoom = newValue.first; offset = newValue.second }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        subviews.first?.sizeThatFits(proposal) ?? .zero
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: CGPoint(x: bounds.minX - offset, y: bounds.minY), anchor: .topLeading,
                              proposal: ProposedViewSize(width: bounds.width * zoom, height: bounds.height))
    }
}

enum NoopTwoFingerPhase {
    case changed(scale: CGFloat, centroid: CGPoint, startCentroid: CGPoint)
    case ended(velocityX: CGFloat)
}

@available(iOS 18.0, *)
private struct NoopTwoFingerPinch: UIGestureRecognizerRepresentable {
    let onPhase: (NoopTwoFingerPhase) -> Void

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var start: CGPoint = .zero
        var last: (x: CGFloat, t: TimeInterval) = (0, 0)
        var velocity: CGFloat = 0
        func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPinchGestureRecognizer {
        let g = UIPinchGestureRecognizer()
        g.delegate = context.coordinator
        return g
    }

    func handleUIGestureRecognizerAction(_ g: UIPinchGestureRecognizer, context: Context) {
        let c = context.coordinator
        let at = context.converter.localLocation
        let now = ProcessInfo.processInfo.systemUptime
        switch g.state {
        case .began:
            c.start = at
            c.last = (at.x, now)
            c.velocity = 0
            onPhase(.changed(scale: g.scale, centroid: at, startCentroid: at))
        case .changed:

            guard g.numberOfTouches == 2 else { return }
            let dt = now - c.last.t
            if dt > 0 { c.velocity = c.velocity * 0.6 + (at.x - c.last.x) / dt * 0.4 }
            c.last = (at.x, now)
            onPhase(.changed(scale: g.scale, centroid: at, startCentroid: c.start))
        case .ended, .cancelled, .failed:
            onPhase(.ended(velocityX: c.velocity))
        default:
            break
        }
    }
}

@available(iOS 18.0, *)
private struct NoopTwoFingerPan: UIGestureRecognizerRepresentable {
    let onPhase: (NoopTwoFingerPhase) -> Void

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var start: CGPoint = .zero
        func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let g = UIPanGestureRecognizer()
        g.minimumNumberOfTouches = 2
        g.maximumNumberOfTouches = 2
        g.delegate = context.coordinator
        return g
    }

    func handleUIGestureRecognizerAction(_ g: UIPanGestureRecognizer, context: Context) {
        let at = context.converter.localLocation
        switch g.state {
        case .began:
            context.coordinator.start = at
            onPhase(.changed(scale: 1, centroid: at, startCentroid: at))
        case .changed:
            onPhase(.changed(scale: 1, centroid: at, startCentroid: context.coordinator.start))
        case .ended, .cancelled, .failed:
            onPhase(.ended(velocityX: context.converter.localVelocity?.x ?? 0))
        default:
            break
        }
    }
}

enum NoopChartGaps {

    static func threshold(_ dates: [Date], minimum: TimeInterval = 3600) -> TimeInterval {
        guard dates.count > 2 else { return .infinity }
        let steps = zip(dates.dropFirst(), dates).map { $0.timeIntervalSince($1) }.sorted()
        return max(steps[steps.count / 2] * 4, minimum)
    }

    static func runs(_ dates: [Date], minimum: TimeInterval = 3600, breaks: Set<Date> = []) -> [Int] {
        let limit = threshold(dates, minimum: minimum)
        var run = 0
        return dates.indices.map { i in
            if i > 0, dates[i].timeIntervalSince(dates[i - 1]) > limit || breaks.contains(dates[i]) { run += 1 }
            return run
        }
    }

    static func runs(indices: [Int]) -> [Int] {
        var run = 0
        return indices.indices.map { i in
            if i > 0, indices[i] - indices[i - 1] > 1 { run += 1 }
            return run
        }
    }

    static let bridgeStyle = Color.white.opacity(0.22)
    static let bridgeStroke = StrokeStyle(lineWidth: 1.4, lineCap: .round, dash: [2, 4])
}

struct NoopGapAwareLine: ChartContent {
    let points: [(date: Date, value: Double)]
    let tint: Color

    var floor: Double? = nil
    var lineWidth: CGFloat = 2
    var interpolation: InterpolationMethod = .monotone

    var minimumGap: TimeInterval = 3600

    var lineStyle: AnyShapeStyle? = nil
    var areaStyle: AnyShapeStyle? = nil

    var breaks: Set<Date> = []

    var body: some ChartContent {
        let runs = NoopChartGaps.runs(points.map(\.date), minimum: minimumGap, breaks: breaks)
        let bridges = runs.indices.dropFirst().filter { runs[$0] != runs[$0 - 1] }

        let series = runs.map { "r\($0)" }
        let area = areaStyle ?? AnyShapeStyle(LinearGradient(colors: [tint.opacity(0.26), tint.opacity(0)],
                                                             startPoint: .top, endPoint: .bottom))
        let line = lineStyle ?? AnyShapeStyle(tint)
        ForEach(points.indices, id: \.self) { i in
            if let floor {
                AreaMark(x: .value("Date", points[i].date), yStart: .value("Floor", floor),
                         yEnd: .value("Value", points[i].value), series: .value("Run", series[i]))
                    .foregroundStyle(area)
                    .interpolationMethod(interpolation)
            }
            LineMark(x: .value("Date", points[i].date), y: .value("Value", points[i].value),
                     series: .value("Run", series[i]))
                .foregroundStyle(line)
                .lineStyle(StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round))
                .interpolationMethod(interpolation)
        }
        ForEach(bridges, id: \.self) { i in
            ForEach([i - 1, i], id: \.self) { j in
                LineMark(x: .value("Date", points[j].date), y: .value("Value", points[j].value),
                         series: .value("Run", "gap\(i)"))
                    .foregroundStyle(NoopChartGaps.bridgeStyle)
                    .lineStyle(NoopChartGaps.bridgeStroke)
            }
        }
    }
}

struct NoopGapAwareIndexLine: ChartContent {
    let points: [(i: Int, value: Double)]
    let tint: Color
    var floor: Double? = nil
    var lineWidth: CGFloat = 2
    var interpolation: InterpolationMethod = .monotone

    var body: some ChartContent {
        let runs = NoopChartGaps.runs(indices: points.map(\.i))
        let bridges = runs.indices.dropFirst().filter { runs[$0] != runs[$0 - 1] }
        ForEach(points.indices, id: \.self) { k in
            if let floor {
                AreaMark(x: .value("Bucket", points[k].i), yStart: .value("Floor", floor),
                         yEnd: .value("Value", points[k].value), series: .value("Run", "r\(runs[k])"))
                    .foregroundStyle(LinearGradient(colors: [tint.opacity(0.26), tint.opacity(0)], startPoint: .top, endPoint: .bottom))
                    .interpolationMethod(interpolation)
            }
            LineMark(x: .value("Bucket", points[k].i), y: .value("Value", points[k].value),
                     series: .value("Run", "r\(runs[k])"))
                .foregroundStyle(tint)
                .lineStyle(StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round))
                .interpolationMethod(interpolation)
        }
        ForEach(bridges, id: \.self) { k in
            ForEach([k - 1, k], id: \.self) { j in
                LineMark(x: .value("Bucket", points[j].i), y: .value("Value", points[j].value),
                         series: .value("Run", "gap\(k)"))
                    .foregroundStyle(NoopChartGaps.bridgeStyle)
                    .lineStyle(NoopChartGaps.bridgeStroke)
            }
        }
    }
}

struct NoopScrubGesture<Fallback: Gesture>: ViewModifier {
    let began: (CGFloat) -> Void
    let changed: (CGFloat) -> Void
    let ended: () -> Void
    let fallback: Fallback

    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content.gesture(NoopHorizontalPan(
                onChanged: { phase, location, _ in phase == .began ? began(location.x) : changed(location.x) },
                onEnded: { _ in ended() }))
        } else {
            content.gesture(fallback)
        }
    }
}

@available(iOS 18.0, *)
struct NoopHorizontalPan: UIGestureRecognizerRepresentable {
    enum Phase { case began, changed }
    var onChanged: (Phase, CGPoint, CGFloat) -> Void = { _, _, _ in }

    var onEnded: (CGFloat) -> Void = { _ in }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
            guard let pan = g as? UIPanGestureRecognizer else { return false }

            let v = pan.velocity(in: pan.view), t = pan.translation(in: pan.view)
            return abs(v.x) + abs(t.x) > (abs(v.y) + abs(t.y)) * 1.2
        }

        func gestureRecognizer(_ g: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            other.view is UIScrollView && other is UIPanGestureRecognizer
        }
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let g = UIPanGestureRecognizer()
        g.maximumNumberOfTouches = 1
        g.delegate = context.coordinator
        return g
    }

    func handleUIGestureRecognizerAction(_ g: UIPanGestureRecognizer, context: Context) {
        let dx = g.translation(in: g.view).x
        switch g.state {
        case .began: onChanged(.began, context.converter.localLocation, dx)
        case .changed: onChanged(.changed, context.converter.localLocation, dx)
        case .ended, .cancelled, .failed: onEnded(dx)
        default: break
        }
    }
}

