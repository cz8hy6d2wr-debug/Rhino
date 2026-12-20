import StrandDesign
import SwiftUI
import WidgetKit

struct StressEntry: TimelineEntry {
    let date: Date
    let snap: WidgetSnapshot?
}

struct StressProvider: TimelineProvider {
    func placeholder(in context: Context) -> StressEntry {
        StressEntry(date: Date(), snap: nil)
    }

    func getSnapshot(in context: Context, completion: @escaping (StressEntry) -> Void) {
        completion(StressEntry(date: Date(), snap: WidgetSnapshot.load()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<StressEntry>) -> Void) {
        let entry = StressEntry(date: Date(), snap: WidgetSnapshot.load())

        let next = Calendar.current.date(byAdding: .minute, value: 30, to: Date())
            ?? Date().addingTimeInterval(1_800)
        completion(Timeline(entries: [entry], policy: .after(next)))
    }
}

private struct StressCurveShape: Shape {
    let series: [StressPoint]
    let filled: Bool

    func path(in rect: CGRect) -> Path {
        var path = Path()
        for run in StressTrace.segments(series, width: rect.width, height: rect.height) {
            guard let first = run.first else { continue }
            if run.count == 1 {

                guard !filled else { continue }
                let r: CGFloat = 2.5
                path.addEllipse(in: CGRect(x: max(first.x, r) - r, y: first.y - r,
                                           width: r * 2, height: r * 2))
                continue
            }
            path.move(to: CGPoint(x: first.x, y: first.y))
            for p in run.dropFirst() { path.addLine(to: CGPoint(x: p.x, y: p.y)) }
            if filled {
                path.addLine(to: CGPoint(x: run[run.count - 1].x, y: rect.maxY))
                path.addLine(to: CGPoint(x: first.x, y: rect.maxY))
                path.closeSubpath()
            }
        }
        return path
    }
}

private struct StressHighDotsShape: Shape {
    let series: [StressPoint]

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let r: CGFloat = 2
        for p in StressTrace.highPoints(series, width: rect.width, height: rect.height) {

            let y = max(p.y - 5, r)
            path.addEllipse(in: CGRect(x: min(max(p.x, r), rect.maxX - r) - r, y: y - r,
                                       width: r * 2, height: r * 2))
        }
        return path
    }
}

private struct StressMovingMarksShape: Shape {
    let series: [StressPoint]

    func path(in rect: CGRect) -> Path {
        var path = Path()

        let minWidth: CGFloat = 6
        let radius = rect.height / 2
        for span in StressTrace.movingSpans(series, width: rect.width) {
            let lo = min(max(span.lowerBound, 0), rect.width)
            let hi = min(max(span.upperBound, 0), rect.width)

            let x1 = max(hi, min(lo + minWidth, rect.width))
            let x0 = min(lo, max(x1 - minWidth, 0))
            path.addRoundedRect(
                in: CGRect(x: x0, y: rect.minY, width: x1 - x0, height: rect.height),
                cornerSize: CGSize(width: radius, height: radius),
            )
        }
        return path
    }
}

struct StressWidgetView: View {
    let entry: StressEntry
    private let scaleWidth: CGFloat = 14
    private let scaleGap: CGFloat = 6

    private var series: [StressPoint] {
        entry.snap?.stressCurve(now: entry.date) ?? []
    }
    private var stats: StressTrace.Stats? { StressTrace.stats(series) }
    private var latest: Double? { series.last(where: { $0.level != nil })?.level }

    private var calm: Color { StrandPalette.accent }
    private var steady: Color { StrandPalette.statusPositive }
    private var tense: Color { StrandPalette.statusWarning }

    private var rampGradient: LinearGradient {
        LinearGradient(colors: [tense, steady, calm], startPoint: .top, endPoint: .bottom)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Stress")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(StrandPalette.textPrimary)

            HStack(alignment: .lastTextBaseline, spacing: 4) {
                Text(latest.map { StressTrace.formatLevel($0) } ?? "—")
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                    .foregroundStyle(StrandPalette.textPrimary)
                if latest != nil {
                    Text("of 3")
                        .font(.system(size: 12))
                        .foregroundStyle(StrandPalette.textSecondary)
                }
                if let stats, let peak = stats.peak.level {

                    let peakTime = Date(timeIntervalSince1970: TimeInterval(stats.peak.ts))
                        .formatted(date: .omitted, time: .shortened)
                    HStack(spacing: 4) {
                        Text("Peak")
                        Text(verbatim: StressTrace.formatLevel(peak) + " · " + peakTime)
                    }
                    .font(.system(size: 11))
                    .foregroundStyle(StrandPalette.textPrimary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(tense.opacity(0.18), in: Capsule())
                    .padding(.leading, 6)
                }
            }

            if stats != nil {
                HStack(alignment: .top, spacing: scaleGap) {

                    let ticks = StressTrace.levelTicks()
                    VStack(alignment: .trailing) {
                        ForEach(Array(ticks.enumerated()), id: \.offset) { index, tick in
                            Text("\(tick)")
                                .font(.system(size: 10))
                                .foregroundStyle(StrandPalette.textSecondary)
                            if index < ticks.count - 1 { Spacer(minLength: 0) }
                        }
                    }
                    .frame(width: scaleWidth)
                    StressCurveChart(series: series, ramp: rampGradient,
                                     fillTint: steady, dotTint: tense)
                }
                StressTimeAxis(series: series)
                    .padding(.leading, scaleWidth + scaleGap)
            }

            Spacer(minLength: 0)
            if let updated = entry.snap?.updated, updated != .distantPast {
                HStack {
                    Spacer()

                    if let stats {
                        HStack(spacing: 0) {
                            Text("avg \(StressTrace.formatLevel(stats.mean))")
                            Text(verbatim: " · ")
                            Text("Updated \(updated, format: .dateTime.hour().minute())")
                        }
                        .font(.system(size: 10))
                        .foregroundStyle(StrandPalette.textSecondary)
                    } else {
                        Text("Updated \(updated, format: .dateTime.hour().minute())")
                            .font(.system(size: 10))
                            .foregroundStyle(StrandPalette.textSecondary)
                    }
                    Spacer()
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityText)
    }

    private var accessibilityText: String {
        guard let latest else { return String(localized: "Stress, no reading today") }
        let now = StressTrace.formatLevel(latest)
        guard let stats, let peak = stats.peak.level else {
            return String(localized: "Stress \(now) of 3")
        }
        let peakText = StressTrace.formatLevel(peak)
        let meanText = StressTrace.formatLevel(stats.mean)
        return String(localized: "Stress \(now) of 3, average \(meanText), peak \(peakText)")
    }
}

private struct StressCurveChart: View {
    let series: [StressPoint]
    let ramp: LinearGradient
    let fillTint: Color
    let dotTint: Color

    private var hasMarks: Bool { series.contains(where: \.moving) }

    var body: some View {
        VStack(spacing: 2) {
            ZStack {
                StressCurveShape(series: series, filled: true)
                    .fill(LinearGradient(
                        colors: [fillTint.opacity(0.3), fillTint.opacity(0)],
                        startPoint: .top, endPoint: .bottom,
                    ))
                StressCurveShape(series: series, filled: false)
                    .stroke(ramp, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                StressHighDotsShape(series: series)
                    .fill(dotTint)
            }
            if hasMarks {
                StressMovingMarksShape(series: series)
                    .fill(StrandPalette.textSecondary.opacity(0.45))
                    .frame(height: 3)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct StressTimeAxis: View {
    let series: [StressPoint]

    var body: some View {
        let ticks = StressTrace.timeTicks(series)

        if ticks.count >= 2 {
            HStack {
                ForEach(Array(ticks.enumerated()), id: \.offset) { i, ts in
                    Text(Date(timeIntervalSince1970: TimeInterval(ts)),
                         format: .dateTime.hour().minute())
                        .font(.system(size: 9))
                        .foregroundStyle(StrandPalette.textSecondary)
                    if i < ticks.count - 1 { Spacer(minLength: 0) }
                }
            }
        }
    }
}

struct StressWidget: Widget {
    static let kind = NoopWidgetFamilyRegistry.family(.stress).configurationKind

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: Self.kind, provider: StressProvider()) { entry in
            if #available(iOS 17.0, *) {
                StressWidgetView(entry: entry).widgetURL(WidgetLink.stress.url).noopStorageGate()
                    .containerBackground(StrandPalette.surfaceBase, for: .widget)
            } else {
                StressWidgetView(entry: entry).widgetURL(WidgetLink.stress.url)
                    .padding()
                    .background(StrandPalette.surfaceBase)
            }
        }
        .configurationDisplayName(NoopWidgetFamilyRegistry.family(.stress).title)
        .description("Today's stress as an hour-by-hour curve.")
        .supportedFamilies([.systemMedium])
    }
}
