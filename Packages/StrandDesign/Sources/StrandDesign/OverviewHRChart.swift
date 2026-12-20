#if !os(watchOS)

import SwiftUI
import Charts

public struct OverviewHRChart: View {

    public struct SleepSpan: Sendable {
        public var start: Date
        public var end: Date
        public var label: String?
        public init(start: Date, end: Date, label: String? = nil) {
            self.start = start; self.end = end; self.label = label
        }
    }

    public struct WorkoutSpan: Identifiable, Sendable {
        public let id = UUID()
        public var start: Date
        public var end: Date
        public var symbol: String
        public init(start: Date, end: Date, symbol: String) {
            self.start = start; self.end = end; self.symbol = symbol
        }
    }

    public struct EdgeMarker: Sendable {
        public var date: Date
        public var label: String
        public var color: Color
        public var alignment: HorizontalAlignment
        public init(date: Date, label: String, color: Color, alignment: HorizontalAlignment = .leading) {
            self.date = date; self.label = label; self.color = color; self.alignment = alignment
        }
    }

    public var points: [TrendPoint]
    public var sleep: SleepSpan?
    public var workouts: [WorkoutSpan]
    public var recovery: EdgeMarker?
    public var effort: EdgeMarker?
    public var gradient: Gradient
    public var valueRange: ClosedRange<Double>

    public var xRange: ClosedRange<Date>?
    public var height: CGFloat
    public var showsHover: Bool

    public var touchScrub: Bool
    public var valueFormat: (Double) -> String
    public var dateFormat: (Date) -> String

    @Binding public var zoomDomain: ClosedRange<Date>?
    public var zoomBounds: ClosedRange<Date>?

    public var workoutTint: Color

    private let averageValue: Double

    public init(
        points: [TrendPoint],
        sleep: SleepSpan? = nil,
        workouts: [WorkoutSpan] = [],
        recovery: EdgeMarker? = nil,
        effort: EdgeMarker? = nil,
        gradient: Gradient = Gradient(colors: [StrandPalette.metricRose.opacity(0.55), StrandPalette.metricRose]),
        valueRange: ClosedRange<Double> = 40...120,
        xRange: ClosedRange<Date>? = nil,
        height: CGFloat = 220,
        showsHover: Bool = true,
        touchScrub: Bool = false,
        workoutTint: Color = StrandPalette.strain033,
        zoomDomain: Binding<ClosedRange<Date>?> = .constant(nil),
        zoomBounds: ClosedRange<Date>? = nil,
        valueFormat: @escaping (Double) -> String = { String(Int($0.rounded())) },
        dateFormat: @escaping (Date) -> String = { TrendChart.defaultDateString($0) }
    ) {
        let sorted = points.sorted { $0.date < $1.date }
        self.points = sorted
        self.sleep = sleep
        self.workouts = workouts
        self.recovery = recovery
        self.effort = effort
        self.gradient = gradient
        self.valueRange = valueRange
        self.xRange = xRange
        self.height = height
        self.showsHover = showsHover
        self.touchScrub = touchScrub
        self.workoutTint = workoutTint
        self._zoomDomain = zoomDomain
        self.zoomBounds = zoomBounds
        self.valueFormat = valueFormat
        self.dateFormat = dateFormat
        self.averageValue = sorted.isEmpty
            ? valueRange.lowerBound
            : sorted.map(\.value).reduce(0, +) / Double(sorted.count)

        self.displayPoints = (zoomBounds != nil)
            ? sorted
            : ChartDownsample.minMaxBucketed(sorted, threshold: ChartDownsample.markThreshold,
                                             targetCount: ChartDownsample.targetVertices)
    }

    @State private var hoverX: CGFloat? = nil

    @State private var gestureAnchorDomain: ClosedRange<Date>? = nil
    #if os(iOS)

    @State private var scrubEngaged = false
    #endif

    private let displayPoints: [TrendPoint]

    public static let minZoomSpan: TimeInterval = 60

    public static func zoomed(_ base: ClosedRange<Date>, scale: Double, anchorFraction: Double,
                              bounds: ClosedRange<Date>, minSpan: TimeInterval = minZoomSpan) -> ClosedRange<Date> {
        let lo = base.lowerBound.timeIntervalSince1970
        let hi = base.upperBound.timeIntervalSince1970
        let span = hi - lo
        guard span > 0, scale > 0 else { return base }
        let pivot = lo + span * min(max(anchorFraction, 0), 1)
        let boundsSpan = bounds.upperBound.timeIntervalSince1970 - bounds.lowerBound.timeIntervalSince1970
        let newSpan = min(max(span / scale, minSpan), max(boundsSpan, minSpan))
        var newLo = pivot - (pivot - lo) * (newSpan / span)
        var newHi = newLo + newSpan

        if newLo < bounds.lowerBound.timeIntervalSince1970 {
            newLo = bounds.lowerBound.timeIntervalSince1970; newHi = newLo + newSpan
        }
        if newHi > bounds.upperBound.timeIntervalSince1970 {
            newHi = bounds.upperBound.timeIntervalSince1970; newLo = newHi - newSpan
        }
        newLo = max(newLo, bounds.lowerBound.timeIntervalSince1970)
        return Date(timeIntervalSince1970: newLo)...Date(timeIntervalSince1970: max(newLo + 1, newHi))
    }

    public static func mainSleep(_ candidates: [SleepSpan], overlapping window: ClosedRange<Date>) -> SleepSpan? {
        candidates
            .filter { $0.end > window.lowerBound && $0.start < window.upperBound }
            .max(by: { $0.end.timeIntervalSince($0.start) < $1.end.timeIntervalSince($1.start) })
    }

    public static func workouts(_ candidates: [WorkoutSpan], overlapping window: ClosedRange<Date>) -> [WorkoutSpan] {
        candidates.filter { $0.end >= window.lowerBound && $0.start <= window.upperBound }
    }

    public static func panned(_ base: ClosedRange<Date>, deltaSeconds: Double,
                              bounds: ClosedRange<Date>) -> ClosedRange<Date> {
        let lo = base.lowerBound.timeIntervalSince1970
        let hi = base.upperBound.timeIntervalSince1970
        let span = hi - lo
        var newLo = lo + deltaSeconds
        newLo = min(max(newLo, bounds.lowerBound.timeIntervalSince1970),
                    bounds.upperBound.timeIntervalSince1970 - span)
        newLo = max(newLo, bounds.lowerBound.timeIntervalSince1970)
        return Date(timeIntervalSince1970: newLo)...Date(timeIntervalSince1970: newLo + span)
    }

    private var xDomain: ClosedRange<Date> {

        if let zoomDomain, zoomDomain.upperBound > zoomDomain.lowerBound { return zoomDomain }
        if let xRange, xRange.upperBound > xRange.lowerBound { return xRange }
        let lo = points.first?.date ?? Date(timeIntervalSince1970: 0)
        let hi = points.last?.date ?? lo.addingTimeInterval(3600)
        return hi > lo ? lo...hi : lo...lo.addingTimeInterval(3600)
    }

    private var zoomClampBounds: ClosedRange<Date> {
        if let zoomBounds, zoomBounds.upperBound > zoomBounds.lowerBound { return zoomBounds }
        if let xRange, xRange.upperBound > xRange.lowerBound { return xRange }
        let lo = points.first?.date ?? Date(timeIntervalSince1970: 0)
        let hi = points.last?.date ?? lo.addingTimeInterval(3600)
        return hi > lo ? lo...hi : lo...lo.addingTimeInterval(3600)
    }

    private func clampX(_ d: Date) -> Date {
        min(max(d, xDomain.lowerBound), xDomain.upperBound)
    }

    private func unit(_ value: Double) -> Double {
        let lo = valueRange.lowerBound, hi = valueRange.upperBound
        guard hi > lo else { return 0 }
        return min(max((value - lo) / (hi - lo), 0), 1)
    }

    private var valueGradient: LinearGradient {
        LinearGradient(gradient: gradient, startPoint: .bottom, endPoint: .top)
    }

    private func peak(in w: WorkoutSpan) -> TrendPoint? {
        points
            .filter { $0.date >= w.start && $0.date <= w.end }
            .max(by: { $0.value < $1.value })
    }

    private func nearestPoint(toX x: CGFloat, proxy: ChartProxy, plot: CGRect) -> TrendPoint? {
        guard !points.isEmpty else { return nil }
        let relX = x - plot.minX
        guard let date: Date = proxy.value(atX: relX) else { return nil }
        return nearestTrendPoint(to: date, in: points)
    }

    @ChartContentBuilder private var marks: some ChartContent {

        let areaFill = LinearGradient(
            colors: [StrandPalette.sample(stops: gradient.toStops(), at: unit(averageValue)).opacity(0.28), .clear],
            startPoint: .top, endPoint: .bottom)
        let lineStroke = valueGradient

        if let sleep, sleep.end > xDomain.lowerBound {
            RectangleMark(
                xStart: .value("Sleep start", clampX(sleep.start)),
                xEnd: .value("Sleep end", clampX(sleep.end))
            )
            .foregroundStyle(StrandPalette.sleepDeep.opacity(0.32))
        }

        ForEach(displayPoints) { p in
            AreaMark(x: .value("Time", p.date), y: .value("BPM", p.value))
                .interpolationMethod(.catmullRom)
                .foregroundStyle(areaFill)
        }
        ForEach(displayPoints) { p in
            LineMark(x: .value("Time", p.date), y: .value("BPM", p.value))
                .interpolationMethod(.catmullRom)
                .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                .foregroundStyle(lineStroke)
        }

        if let sleep, sleep.end > xDomain.lowerBound, sleep.end < xDomain.upperBound {
            RuleMark(x: .value("Wake", clampX(sleep.end)))
                .foregroundStyle(StrandPalette.sleepLight.opacity(0.5))
                .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
        }
        if let recovery {
            RuleMark(x: .value("Recovery", clampX(recovery.date)))
                .foregroundStyle(recovery.color.opacity(0.85))
                .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
        }
        if let effort {
            RuleMark(x: .value("Effort", clampX(effort.date)))
                .foregroundStyle(effort.color.opacity(0.85))
                .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
        }
    }

    private func xPos(_ date: Date, _ proxy: ChartProxy, _ plot: CGRect) -> CGFloat? {
        proxy.position(forX: date).map { $0 + plot.minX }
    }

    private func estWidth(_ s: String, extra: CGFloat = 18) -> CGFloat { CGFloat(s.count) * 6.5 + extra }

    @ViewBuilder
    private func placed<V: View>(_ view: V, atX x: CGFloat, topY: CGFloat, width: CGFloat, plot: CGRect) -> some View {
        let half = width / 2
        let cx = min(max(x, plot.minX + half + 4), plot.maxX - half - 4)
        view.position(x: cx, y: topY)
    }

    @ViewBuilder
    private func markerLabels(proxy: ChartProxy, plot: CGRect) -> some View {
        let topY = plot.minY + 12
        if let sleep, let label = sleep.label, sleep.end > xDomain.lowerBound {
            placed(SleepBandLabel(text: label),
                   atX: xPos(clampX(sleep.start), proxy, plot) ?? plot.minX,
                   topY: topY, width: estWidth(label, extra: 34), plot: plot)
        }
        if let recovery, let rx = xPos(clampX(recovery.date), proxy, plot) {
            placed(MarkerLabel(text: recovery.label, color: recovery.color),
                   atX: rx, topY: topY, width: estWidth(recovery.label), plot: plot)
        }
        if let effort, let sx = xPos(clampX(effort.date), proxy, plot) {
            placed(MarkerLabel(text: effort.label, color: effort.color),
                   atX: sx, topY: topY, width: estWidth(effort.label), plot: plot)
        }
        ForEach(workouts) { w in
            if let pk = peak(in: w),
               let px = xPos(pk.date, proxy, plot),
               let pyRel = proxy.position(forY: pk.value) {
                let cx = min(max(px, plot.minX + 14), plot.maxX - 14)
                WorkoutBadge(symbol: w.symbol, tint: workoutTint)
                    .position(x: cx, y: max(topY + 26, pyRel + plot.minY - 20))
            }
        }
    }

    @ViewBuilder
    private func hoverLayer(proxy: ChartProxy, plot: CGRect, container: CGSize) -> some View {
        if showsHover, let hx = hoverX,
           let p = nearestPoint(toX: hx, proxy: proxy, plot: plot),
           let pxRel = proxy.position(forX: p.date),
           let pyRel = proxy.position(forY: p.value) {
            let cx = pxRel + plot.minX
            let cy = pyRel + plot.minY
            let color = StrandPalette.sample(stops: gradient.toStops(), at: unit(p.value))
            CrosshairRule(x: cx, height: container.height)
            HighlightDot(color: color).position(x: cx, y: cy)
            PositionedTooltip(
                anchor: CGPoint(x: cx, y: cy),
                container: container,
                tooltip: ChartTooltip(value: valueFormat(p.value), label: dateFormat(p.date), accent: color)
            )
        }
    }

    #if os(iOS)

    private var touchScrubGesture: some Gesture {
        LongPressGesture(minimumDuration: 0.25, maximumDistance: 8)
            .sequenced(before: DragGesture(minimumDistance: 0, coordinateSpace: .local))
            .onChanged { value in
                guard case .second(true, let drag) = value else { return }
                if !scrubEngaged {
                    scrubEngaged = true
                    StrandHaptic.selection.play()
                }
                if let drag {

                    var tx = Transaction()
                    tx.disablesAnimations = true
                    withTransaction(tx) { hoverX = drag.location.x }
                }
            }
            .onEnded { _ in
                scrubEngaged = false
                var tx = Transaction()
                tx.disablesAnimations = true
                withTransaction(tx) { hoverX = nil }
            }
    }
    #endif

    private var xTicks: [Date] {
        chartTimeTicks(start: xDomain.lowerBound, end: xDomain.upperBound,
                       deepZoom: zoomBounds != nil)
    }

    public var body: some View {
        Chart { marks }
        .chartXScale(domain: xDomain)
        .chartYScale(domain: valueRange)

        .chartPlotStyle { plotArea in plotArea.clipped() }
        .chartXAxis {

            AxisMarks(values: xTicks) { _ in
                AxisGridLine().foregroundStyle(StrandPalette.hairline.opacity(0.4))
                AxisValueLabel().foregroundStyle(StrandPalette.textTertiary)
                    .font(StrandFont.footnote)
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { _ in
                AxisGridLine().foregroundStyle(StrandPalette.hairline.opacity(0.4))
                AxisValueLabel().foregroundStyle(StrandPalette.textTertiary)
                    .font(StrandFont.footnote)
            }
        }
        .chartOverlay { proxy in
            GeometryReader { geo in
                let plot = proxy.plotRectCompat(in: geo)
                ZStack(alignment: .topLeading) {
                    markerLabels(proxy: proxy, plot: plot)
                    hoverLayer(proxy: proxy, plot: plot, container: geo.size)
                }
                .animation(StrandMotion.fade, value: hoverX)
                .contentShape(Rectangle())
                .onContinuousHover(coordinateSpace: .local) { phase in
                    guard showsHover else { return }

                    var tx = Transaction()
                    tx.disablesAnimations = true
                    withTransaction(tx) {
                        switch phase {
                        case .active(let location): hoverX = location.x
                        case .ended: hoverX = nil
                        }
                    }
                }
                #if os(iOS)

                .gesture(touchScrubGesture, including: (touchScrub && showsHover) ? .all : .subviews)
                #endif
            }
        }
        .frame(height: height)

        .modifier(ZoomPanModifier(
            isActive: zoomBounds != nil,
            scrubActive: {
                #if os(iOS)
                scrubEngaged
                #else
                false
                #endif
            },
            isZoomed: { zoomDomain != nil },
            current: { xDomain },
            bounds: zoomClampBounds,
            anchor: $gestureAnchorDomain,
            apply: { newDomain in
                zoomDomain = (newDomain.lowerBound <= zoomClampBounds.lowerBound
                              && newDomain.upperBound >= zoomClampBounds.upperBound) ? nil : newDomain
            },
            reset: { zoomDomain = nil },
            zoom: { base, scale, frac, bounds in Self.zoomed(base, scale: scale, anchorFraction: frac, bounds: bounds) },
            pan: { base, dx, plotWidth, bounds in

                let span = base.upperBound.timeIntervalSince1970 - base.lowerBound.timeIntervalSince1970
                let secPerPoint = plotWidth > 0 ? span / Double(plotWidth) : 0
                return Self.panned(base, deltaSeconds: -dx * secPerPoint, bounds: bounds)
            }
        ))

        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Heart rate, 24 hours"))
        .accessibilityValue(Text(accessibilitySummary))
    }

    private var accessibilitySummary: String {
        guard !points.isEmpty else { return String(localized: "No heart-rate data", bundle: .module) }
        let values = points.map(\.value)
        let lo = values.min() ?? valueRange.lowerBound
        let hi = values.max() ?? valueRange.upperBound
        var parts = [String(localized: "\(points.count) readings", bundle: .module),
                     String(localized: "average \(valueFormat(averageValue)) bpm", bundle: .module),
                     String(localized: "range \(valueFormat(lo)) to \(valueFormat(hi))", bundle: .module)]
        if let sleep {
            parts.append(String(localized: "asleep \(Self.hoursMinutes(sleep.end.timeIntervalSince(sleep.start)))", bundle: .module))
        }
        if let recovery { parts.append(recovery.label) }
        if let effort { parts.append(effort.label) }
        if !workouts.isEmpty {
            parts.append(workouts.count == 1 ? String(localized: "1 workout", bundle: .module) : String(localized: "\(workouts.count) workouts", bundle: .module))
        }
        return parts.joined(separator: ", ")
    }

    private static func hoursMinutes(_ interval: TimeInterval) -> String {
        let total = max(0, Int(interval.rounded()))
        let h = total / 3_600, m = (total % 3_600) / 60
        if h > 0 && m > 0 { return "\(h)h \(m)m" }
        return h > 0 ? "\(h)h" : "\(m)m"
    }
}

public func chartTimeTicks(start: Date, end: Date, calendar: Calendar = .current,
                           deepZoom: Bool = false) -> [Date] {
    guard end > start else { return [] }
    let spanMinutes = end.timeIntervalSince(start) / 60.0

    let stepMinutes: Int = {
        switch spanMinutes {
        case (20 * 60)...: return 360
        case (10 * 60)...: return 180
        case (5 * 60)...:  return 120
        case (2 * 60)...:  return 60
        default: break
        }

        guard deepZoom else { return 15 }
        switch spanMinutes {
        case 60...: return 15
        case 30...: return 5
        case 10...: return 2
        default:    return 1
        }
    }()

    var components = calendar.dateComponents([.year, .month, .day], from: start)
    components.hour = 0; components.minute = 0; components.second = 0
    var tick = calendar.date(from: components) ?? start
    var out: [Date] = []
    var last = Date.distantPast

    var steps = 0
    while steps < 4096 {
        steps += 1
        if tick > end { break }
        if tick >= start && tick > last {
            out.append(tick)
            last = tick
        }
        tick = calendar.date(byAdding: .minute, value: stepMinutes, to: tick) ?? end
    }
    return out
}

private struct WorkoutBadge: View {
    let symbol: String
    let tint: Color
    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 11, weight: .bold))
            .foregroundStyle(StrandPalette.textPrimary)
            .frame(width: 22, height: 22)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(tint)
            )
            .shadow(color: tint.opacity(0.5), radius: 4, y: 1)
            .allowsHitTesting(false)
    }
}

private struct MarkerLabel: View {
    let text: String
    let color: Color
    var body: some View {
        Text(text)
            .font(StrandFont.footnote)
            .fontWeight(.semibold)
            .foregroundStyle(color)
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(NoopPanelSurface(cornerRadius: 6, elevated: true, surfaceOpacity: 0.92))
            .fixedSize()
            .allowsHitTesting(false)
    }
}

private struct SleepBandLabel: View {
    let text: String
    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "moon.fill").font(.system(size: 9))
            Text(text).font(StrandFont.footnote).fontWeight(.semibold)
        }
        .foregroundStyle(StrandPalette.sleepLight)
        .padding(.horizontal, 6)
        .padding(.vertical, 3)
        .background(NoopPanelSurface(cornerRadius: 6, elevated: true, surfaceOpacity: 0.92))
        .fixedSize()
        .allowsHitTesting(false)
    }
}

private struct ZoomPanModifier: ViewModifier {
    let isActive: Bool

    let scrubActive: () -> Bool

    let isZoomed: () -> Bool
    let current: () -> ClosedRange<Date>
    let bounds: ClosedRange<Date>
    @Binding var anchor: ClosedRange<Date>?
    let apply: (ClosedRange<Date>) -> Void

    let reset: () -> Void
    let zoom: (ClosedRange<Date>, Double, Double, ClosedRange<Date>) -> ClosedRange<Date>
    let pan: (ClosedRange<Date>, CGFloat, CGFloat, ClosedRange<Date>) -> ClosedRange<Date>

    @State private var plotWidth: CGFloat = 1

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private func resetZoom() {
        guard isZoomed() else { return }
        withAnimation(NoopMotion.gated(StrandMotion.interactive, reduced: reduceMotion)) { reset() }
    }

    func body(content: Content) -> some View {
        guard isActive else { return AnyView(content) }

        let drag = DragGesture(minimumDistance: 10)
            .onChanged { value in
                let base = anchor ?? current()
                if anchor == nil { anchor = base }
                apply(pan(base, value.translation.width, plotWidth, bounds))
            }
            .onEnded { _ in anchor = nil }

        let magnify = MagnificationGesture()
            .onChanged { scale in
                let base = anchor ?? current()
                if anchor == nil { anchor = base }

                apply(zoom(base, Double(scale), 0.5, bounds))
            }
            .onEnded { _ in anchor = nil }

        let doubleTapReset = TapGesture(count: 2).onEnded { resetZoom() }

        let measured = content.background(
            GeometryReader { geo in
                Color.clear.onAppear { plotWidth = geo.size.width }
                    .onChangeCompat(of: geo.size.width) { plotWidth = $0 }
            }
        )

        #if os(macOS)

        return AnyView(measured.gesture(drag).simultaneousGesture(doubleTapReset))
        #else

        return AnyView(measured.gesture(magnify)
            .simultaneousGesture(drag, including: scrubActive() ? .subviews : .all)
            .simultaneousGesture(doubleTapReset))
        #endif
    }
}

#if DEBUG
#Preview("OverviewHRChart") {
    let now = Date(timeIntervalSince1970: 1_700_000_000)
    let pts: [TrendPoint] = (0..<288).map { i in
        let t = now.addingTimeInterval(Double(i) * 300 - 288 * 300)
        let base = 58.0 + 18 * abs(sin(Double(i) / 30.0))
        let spike = (i > 200 && i < 215) ? 75.0 : 0
        return TrendPoint(date: t, value: base + spike)
    }
    return VStack(alignment: .leading, spacing: 12) {
        Text("Overview HR").strandOverline()
        OverviewHRChart(
            points: pts,
            sleep: .init(start: pts.first!.date, end: pts.first!.date.addingTimeInterval(6 * 3600 + 6 * 60), label: "6:06"),
            workouts: [.init(start: pts[200].date, end: pts[215].date, symbol: "figure.run")],
            recovery: .init(date: pts.first!.date.addingTimeInterval(6 * 3600), label: "67% Recovery", color: StrandPalette.recoveryColor(67)),
            effort: .init(date: pts.last!.date, label: "12.5 Effort", color: StrandPalette.strainColor(12.5), alignment: .trailing),
            valueRange: 45...140
        )
    }
    .padding(28)
    .frame(width: 760, height: 360)
    .background(StrandPalette.surfaceBase)
    .preferredColorScheme(.dark)
}
#endif
#endif
