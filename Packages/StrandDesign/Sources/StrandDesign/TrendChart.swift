#if !os(watchOS)

import SwiftUI
import Charts

public func hrGapRuns(segments: [String]) -> [ClosedRange<Int>] {
    guard !segments.isEmpty else { return [] }
    var runs: [ClosedRange<Int>] = []
    var start = 0
    for i in 1..<segments.count where segments[i] != segments[i - 1] {
        runs.append(start...(i - 1))
        start = i
    }
    runs.append(start...(segments.count - 1))
    return runs
}

public func hrGapSegments(bucketTs: [Int], bucketSeconds: Int) -> [String] {
    var segment = 0
    return bucketTs.enumerated().map { i, ts in
        if i > 0, ts - bucketTs[i - 1] > bucketSeconds { segment += 1 }
        return String(segment)
    }
}

public struct TrendPoint: Identifiable, Sendable {
    public var date: Date
    public var value: Double

    public var segment: String

    public var id: Date { date }

    public init(date: Date, value: Double, segment: String = "default") {
        self.date = date
        self.value = value
        self.segment = segment
    }
}

private struct WorkoutTimeAxisModifier: ViewModifier {
    let range: ClosedRange<Date>?

    init(_ range: ClosedRange<Date>?) { self.range = range }

    func body(content: Content) -> some View {
        if let range {
            content
                .chartXScale(domain: range)
                .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 5)) { value in
                    AxisGridLine().foregroundStyle(StrandPalette.hairline.opacity(0.4))
                    AxisValueLabel {
                        if let date = value.as(Date.self) {
                            Text(elapsedLabel(date, start: range.lowerBound))
                        }
                    }
                    .foregroundStyle(StrandPalette.textTertiary)
                    .font(StrandFont.footnote)
                }
            }
        } else {
            content
        }
    }

    private func elapsedLabel(_ date: Date, start: Date) -> String {
        let elapsed = max(0, Int(date.timeIntervalSince(start)))
        let minutes = elapsed / 60
        if minutes >= 60 { return String(format: "%d:%02d", minutes / 60, minutes % 60) }
        return String(format: String(localized: "%lld minutes"), Int64(minutes))
    }
}

func nearestTrendPoint(to date: Date, in points: [TrendPoint]) -> TrendPoint? {
    guard !points.isEmpty else { return nil }
    var lower = 0, upper = points.count
    while lower < upper {
        let middle = (lower + upper) / 2
        if points[middle].date < date { lower = middle + 1 } else { upper = middle }
    }
    if lower == 0 { return points[0] }
    if lower == points.count { return points[lower - 1] }
    let before = points[lower - 1], after = points[lower]
    return date.timeIntervalSince(before.date) <= after.date.timeIntervalSince(date) ? before : after
}

public struct TrendChart: View {

    public var points: [TrendPoint]

    public var gradient: Gradient

    public var valueRange: ClosedRange<Double>

    public var showsArea: Bool

    public var showsBars: Bool
    public var yAxisStep: Double?
    public var showsBarValues: Bool
    public var largeSelection: Bool
    @State private var selectedPoint: TrendPoint?
    @State private var holdingBar = false

    public var baselineValue: Double?
    public var height: CGFloat

    public var showsHover: Bool

    public var valueFormat: (Double) -> String

    public var dateFormat: (Date) -> String

    public var accessibilityLabel: String?

    public var nowCapColor: Color?

    public var yDomain: ClosedRange<Double>?

    public var workoutTimeAxis: ClosedRange<Date>?

    private let averageValue: Double

    private let a11ySummary: String

    public init(
        points: [TrendPoint],
        gradient: Gradient = StrandPalette.recoveryGradient,
        valueRange: ClosedRange<Double> = 0...100,
        showsArea: Bool = true,
        showsBars: Bool = false,
        baselineValue: Double? = nil,
        height: CGFloat = 220,
        showsHover: Bool = true,
        valueFormat: @escaping (Double) -> String = { String(Int($0.rounded())) },
        dateFormat: @escaping (Date) -> String = { TrendChart.defaultDateString($0) },
        accessibilityLabel: String? = nil,
        nowCapColor: Color? = nil,
        yDomain: ClosedRange<Double>? = nil,
        workoutTimeAxis: ClosedRange<Date>? = nil,
        yAxisStep: Double? = nil,
        showsBarValues: Bool = false,
        largeSelection: Bool = false
    ) {
        let sorted = points.sorted { $0.date < $1.date }
        self.points = sorted
        self.gradient = gradient
        self.valueRange = valueRange
        self.showsArea = showsArea
        self.showsBars = showsBars
        self.baselineValue = baselineValue
        self.height = height
        self.showsHover = showsHover
        self.valueFormat = valueFormat
        self.dateFormat = dateFormat
        self.accessibilityLabel = accessibilityLabel
        self.nowCapColor = nowCapColor
        self.yDomain = yDomain
        self.workoutTimeAxis = workoutTimeAxis
        self.yAxisStep = yAxisStep
        self.showsBarValues = showsBarValues
        self.largeSelection = largeSelection
        let avg = sorted.isEmpty
            ? valueRange.lowerBound
            : sorted.map(\.value).reduce(0, +) / Double(sorted.count)
        self.averageValue = avg

        self.displayPoints = ChartDownsample.minMaxBucketed(sorted, threshold: ChartDownsample.markThreshold,
                                                            targetCount: ChartDownsample.targetVertices)

        if sorted.isEmpty {
            self.a11ySummary = String(localized: "No data", bundle: .module)
        } else {
            let vals = sorted.map(\.value)
            let lo = vals.min()!, hi = vals.max()!
            self.a11ySummary = String(localized: "\(sorted.count) points, mean \(valueFormat(avg)), range \(valueFormat(lo)) to \(valueFormat(hi))", bundle: .module)
        }
    }

    private var audioGraphPlan: AudioGraphPlan {
        AudioGraphPlan.series(
            title: accessibilityLabel ?? String(localized: "Trend", bundle: .module),
            xLabel: String(localized: "Date", bundle: .module),
            yLabel: accessibilityLabel ?? String(localized: "Value", bundle: .module),
            points: points.map {
                AudioGraphPoint(x: $0.date.timeIntervalSince1970,
                                y: $0.value,
                                label: "\(dateFormat($0.date)), \(valueFormat($0.value))")
            }
        )
    }

    @State private var hoverX: CGFloat? = nil

    private let displayPoints: [TrendPoint]

    private static let sharedDateFormatter: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "EEE d MMM"; return f
    }()

    public static func defaultDateString(_ date: Date) -> String {
        sharedDateFormatter.string(from: date)
    }

    private static func axisNumberLabel(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0)))
    }

    private func nearestPoint(toX x: CGFloat, proxy: ChartProxy, plot: CGRect) -> TrendPoint? {
        guard !points.isEmpty else { return nil }

        let relX = x - plot.minX
        guard let date: Date = proxy.value(atX: relX) else { return nil }
        return nearestTrendPoint(to: date, in: points)
    }

    private var axisDays: [Date] { ChartAxisDays.spanning(displayPoints.map(\.date)) }

    private func unit(_ value: Double) -> Double {
        let lo = valueRange.lowerBound, hi = valueRange.upperBound
        guard hi > lo else { return 0 }
        return min(max((value - lo) / (hi - lo), 0), 1)
    }

    private var valueGradient: LinearGradient {
        LinearGradient(gradient: gradient, startPoint: .bottom, endPoint: .top)
    }

    var resolvedYDomain: ClosedRange<Double> { yDomain ?? valueRange }

    var plotYDomain: ClosedRange<Double> {
        if let step = yAxisStep, step > 0 {
            return 0...max(step, ceil((points.map(\.value).max() ?? 0) / step) * step)
        }
        return showsBars ? min(0, resolvedYDomain.lowerBound)...resolvedYDomain.upperBound : resolvedYDomain
    }

    public var body: some View {

        let currentSelection = selectedPoint.flatMap { selected in points.first { $0.date == selected.date } }

        let stops = gradient.toStops()
        let areaFill = LinearGradient(
            colors: [StrandPalette.sample(stops: stops, at: unit(averageValue)).opacity(0.28), .clear],
            startPoint: .top, endPoint: .bottom)
        let lineStroke = valueGradient
        VStack(alignment: .leading, spacing: 8) {
        if largeSelection {
            let point = currentSelection ?? points.last
            VStack(alignment: .leading, spacing: 3) {
                Text(point.map { dateFormat($0.date) } ?? "—").font(.headline)
                Text(point.map { valueFormat($0.value) } ?? "—").font(.title2.bold()).monospacedDigit()
            }
            .foregroundStyle(StrandPalette.textPrimary)
        }
        Chart {
            if let baselineValue {
                RuleMark(y: .value("Baseline", baselineValue))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                    .foregroundStyle(.secondary.opacity(0.45))
            }
            if showsBars {

                ForEach(displayPoints) { p in
                    BarMark(
                        x: .value("Date", p.date),
                        y: .value("Value", p.value)
                    )

                    .foregroundStyle(StrandPalette.sample(stops: gradient.toStops(), at: unit(p.value)))
                    .cornerRadius(min(2, max(0, CGFloat(p.value / max(1, plotYDomain.upperBound)) * height * 0.2)))
                    .opacity(holdingBar && currentSelection != nil && currentSelection?.date != p.date ? 0.3 : 1)
                    .annotation(position: .top, spacing: 3) {
                        if showsBarValues {
                            Text(p.value.formatted(.number.precision(.fractionLength(0))))
                                .font(.system(size: 9, weight: .medium)).monospacedDigit()
                                .foregroundStyle(StrandPalette.textSecondary)
                        }
                    }
                }
                if showsHover, let selectedPoint = currentSelection {
                    RuleMark(x: .value("Date", selectedPoint.date))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                        .foregroundStyle(StrandPalette.textSecondary)
                }
            } else {
                if showsArea {
                    ForEach(displayPoints) { p in
                        AreaMark(
                            x: .value("Date", p.date),
                            y: .value("Value", p.value),
                            series: .value("Segment", p.segment)
                        )
                        .interpolationMethod(.catmullRom)
                        .foregroundStyle(areaFill)
                    }
                }
                ForEach(displayPoints) { p in
                    LineMark(
                        x: .value("Date", p.date),
                        y: .value("Value", p.value),
                        series: .value("Segment", p.segment)
                    )
                    .interpolationMethod(.catmullRom)
                    .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                    .foregroundStyle(lineStroke)
                }

                if points.count <= 60 {
                    ForEach(displayPoints) { p in
                        PointMark(
                            x: .value("Date", p.date),
                            y: .value("Value", p.value)
                        )
                        .symbolSize(18)
                        .foregroundStyle(StrandPalette.sample(stops: stops, at: unit(p.value)))
                    }
                }
            }
        }

        .chartYScale(domain: plotYDomain)

        .chartPlotStyle { plotArea in
            if showsBarValues { plotArea.padding(.top, 18) } else { plotArea.clipped() }
        }

        .chartXAxis {
            AxisMarks(values: axisDays) { _ in
                AxisGridLine().foregroundStyle(StrandPalette.hairline.opacity(0.4))
                AxisValueLabel(format: ChartAxisDays.labelFormat(for: axisDays))
                    .foregroundStyle(StrandPalette.textTertiary)
                    .font(StrandFont.footnote)
            }
        }
        .modifier(WorkoutTimeAxisModifier(workoutTimeAxis))
        .chartYAxis {
            if let step = yAxisStep, step > 0 {
                AxisMarks(position: .leading, values: Array(stride(from: 0.0, through: plotYDomain.upperBound, by: step))) { value in
                    if let number = value.as(Double.self), number > 0, number < plotYDomain.upperBound {
                        AxisGridLine(stroke: StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
                            .foregroundStyle(StrandPalette.textSecondary.opacity(0.45))
                    }
                    AxisValueLabel {
                        if let number = value.as(Double.self) {
                            Text(TrendChart.axisNumberLabel(number))
                                .font(StrandFont.footnote).foregroundStyle(StrandPalette.textTertiary)
                        }
                    }
                }
            } else {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { _ in
                AxisGridLine().foregroundStyle(StrandPalette.hairline.opacity(0.4))
                AxisValueLabel().foregroundStyle(StrandPalette.textTertiary)
                    .font(StrandFont.footnote)
            }
            }
        }
        .chartOverlay { proxy in
            GeometryReader { geo in
                let plot = proxy.plotRectCompat(in: geo)
                ZStack(alignment: .topLeading) {
                    if showsHover,
                       let hx = hoverX,
                       let p = nearestPoint(toX: hx, proxy: proxy, plot: plot),
                       let px = proxy.position(forX: p.date),
                       let py = proxy.position(forY: p.value) {
                        let cx = px + plot.minX
                        let cy = py + plot.minY
                        let color = StrandPalette.sample(stops: gradient.toStops(), at: unit(p.value))

                        CrosshairRule(x: cx, height: geo.size.height)

                        HighlightDot(color: color)
                            .position(x: cx, y: cy)

                        PositionedTooltip(
                            anchor: CGPoint(x: cx, y: cy),
                            container: geo.size,
                            tooltip: ChartTooltip(
                                value: valueFormat(p.value),
                                label: dateFormat(p.date),
                                accent: color
                            )
                        )
                    }

                    if !showsBars, let capColor = nowCapColor, let last = points.last,
                       let px = proxy.position(forX: last.date),
                       let py = proxy.position(forY: last.value) {
                        NowCapDot(color: capColor)
                            .position(x: px + plot.minX, y: py + plot.minY)
                            .allowsHitTesting(false)
                    }
                }
                .animation(StrandMotion.fade, value: hoverX)
                .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        guard showsHover, showsBars else { return }
                        let x = min(max(value.location.x, plot.minX), plot.maxX)
                        selectedPoint = nearestPoint(toX: x, proxy: proxy, plot: plot)
                        holdingBar = true
                        hoverX = largeSelection ? nil : x
                    }
                    .onEnded { _ in holdingBar = false; hoverX = nil },
                    including: showsHover && showsBars ? .all : .none)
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
            }
        }
        .frame(height: height)

        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel.map(Text.init) ?? Text("Trend", bundle: .module))
        .accessibilityValue(Text(a11ySummary))
        .accessibilityHidden(!showsHover && accessibilityLabel == nil)

        .audioGraph(audioGraphPlan)
        }
        .onChange(of: points.map(\.date)) { _ in
            selectedPoint = nil
            holdingBar = false
            hoverX = nil
        }
    }
}

public enum ChartDownsample {

    public static let markThreshold = 120

    public static let targetVertices = 400

    public static func minMaxBucketed(_ points: [TrendPoint], threshold: Int, targetCount: Int) -> [TrendPoint] {
        minMaxBucketed(points, threshold: threshold, targetCount: targetCount,
                       date: { $0.date }, value: { $0.value })
    }

    public static func minMaxBucketed<Point>(
        _ points: [Point],
        threshold: Int,
        targetCount: Int,
        date: (Point) -> Date,
        value: (Point) -> Double
    ) -> [Point] {
        let n = points.count
        guard n > threshold, n > 2, targetCount >= 4 else { return points }

        let first = points[0]
        let last = points[n - 1]
        let interior = n - 2
        let bucketCount = max(1, (targetCount - 2) / 2)
        guard bucketCount < interior else { return points }

        var out: [Point] = []
        out.reserveCapacity(targetCount)
        out.append(first)

        var lastEmittedDate = date(first)
        for b in 0..<bucketCount {

            let lo = 1 + (b * interior) / bucketCount
            let hi = 1 + ((b + 1) * interior) / bucketCount
            guard lo < hi else { continue }

            var minIdx = lo, maxIdx = lo
            var i = lo + 1
            while i < hi {
                if value(points[i]) < value(points[minIdx]) { minIdx = i }
                if value(points[i]) > value(points[maxIdx]) { maxIdx = i }
                i += 1
            }

            let lowFirst = minIdx <= maxIdx
            let aIdx = lowFirst ? minIdx : maxIdx
            let bIdx = lowFirst ? maxIdx : minIdx
            for idx in [aIdx, bIdx] {
                let p = points[idx]
                let d = date(p)
                if d > lastEmittedDate {
                    out.append(p)
                    lastEmittedDate = d
                }
            }
        }

        if date(last) > lastEmittedDate { out.append(last) }
        return out
    }
}

extension Gradient {

    func toStops() -> [Gradient.Stop] {

        self.stops
    }
}

#if DEBUG
private func sampleTrend(days: Int, base: Double, swing: Double) -> [TrendPoint] {
    let cal = Calendar.current
    let today = Date()
    return (0..<days).map { i in
        let date = cal.date(byAdding: .day, value: -(days - 1 - i), to: today)!
        let v = base + swing * sin(Double(i) / 3.0) + Double((i * 17) % 9) - 4
        return TrendPoint(date: date, value: max(0, v))
    }
}

#Preview("TrendChart — recovery") {
    VStack(alignment: .leading, spacing: 12) {
        Text("Recovery — 30 days").strandOverline()
        Text("Hover the line: crosshair + dot + date/value tooltip.")
            .font(StrandFont.footnote).foregroundStyle(StrandPalette.textTertiary)
        TrendChart(points: sampleTrend(days: 30, base: 62, swing: 22))
    }
    .padding(28)
    .frame(width: 720, height: 340)
    .background(StrandPalette.surfaceBase)
    .preferredColorScheme(.dark)
}

#Preview("TrendChart — HRV") {
    VStack(alignment: .leading, spacing: 12) {
        Text("HRV (ms) — 30 days").strandOverline()
        Text("Hover to read each day's HRV in ms.")
            .font(StrandFont.footnote).foregroundStyle(StrandPalette.textTertiary)
        TrendChart(
            points: sampleTrend(days: 30, base: 58, swing: 14),
            gradient: StrandPalette.recoveryGradient,
            valueRange: 20...100,
            showsArea: true,
            valueFormat: { "\(Int($0.rounded())) ms" }
        )
    }
    .padding(28)
    .frame(width: 720, height: 340)
    .background(StrandPalette.surfaceBase)
    .preferredColorScheme(.dark)
}
#endif
#endif
