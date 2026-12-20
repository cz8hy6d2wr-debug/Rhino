import StrandDesign
import SwiftUI
import WidgetKit

struct HeartRateEntry: TimelineEntry {
    let date: Date
    let snap: WidgetSnapshot?
}

struct HeartRateProvider: TimelineProvider {
    func placeholder(in context: Context) -> HeartRateEntry {
        HeartRateEntry(date: Date(), snap: nil)
    }

    func getSnapshot(in context: Context, completion: @escaping (HeartRateEntry) -> Void) {
        completion(HeartRateEntry(date: Date(), snap: WidgetSnapshot.load()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<HeartRateEntry>) -> Void) {
        let entry = HeartRateEntry(date: Date(), snap: WidgetSnapshot.load())

        let next = Calendar.current.date(byAdding: .minute, value: 15, to: Date())
            ?? Date().addingTimeInterval(900)
        completion(Timeline(entries: [entry], policy: .after(next)))
    }
}

private struct HrTraceShape: Shape {
    let series: [HrPoint]

    let filled: Bool

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let pts = HrTrace.points(series, width: rect.width, height: rect.height)
        guard let first = pts.first else { return path }
        if pts.count == 1 {

            guard !filled else { return path }
            let r: CGFloat = 2.5
            path.addEllipse(in: CGRect(x: max(first.x, r) - r, y: first.y - r, width: r * 2, height: r * 2))
            return path
        }

        for run in HrTrace.runs(pts) {
            let head = pts[run.lowerBound]
            guard run.lowerBound != run.upperBound else {

                if !filled {

                    let dot: CGFloat = 2.5
                    let cx = min(max(head.x, dot), max(rect.maxX - dot, dot))
                    path.addEllipse(in: CGRect(x: cx - dot, y: head.y - dot,
                                               width: dot * 2, height: dot * 2))
                }
                continue
            }

            if filled {
                path.move(to: CGPoint(x: head.x, y: rect.maxY))
                path.addLine(to: CGPoint(x: head.x, y: head.y))
            } else {
                path.move(to: CGPoint(x: head.x, y: head.y))
            }
            for i in (run.lowerBound + 1)...run.upperBound {
                path.addLine(to: CGPoint(x: pts[i].x, y: pts[i].y))
            }
            if filled {
                path.addLine(to: CGPoint(x: pts[run.upperBound].x, y: rect.maxY))
                path.closeSubpath()
            }
        }
        return path
    }
}

struct HeartRateWidgetView: View {
    let entry: HeartRateEntry
    private let scaleWidth: CGFloat = 28
    private let scaleGap: CGFloat = 6

    private var series: [HrPoint] {
        HrTrace.prune(entry.snap?.hrSeries ?? [], nowSec: Int64(entry.date.timeIntervalSince1970))
    }
    private var stats: HrTrace.Stats? { HrTrace.stats(series) }

    private var shown: (bpm: Int?, stale: Bool) {
        HrDisplay.resolve(bpm: entry.snap?.bpm, newestPointTs: series.last?.ts, now: entry.date)
    }

    private var accent: Color { StrandPalette.zone5 }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "heart.fill")
                    .font(.system(size: 12))
                    .foregroundStyle(accent)
                Text("Heart rate")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(StrandPalette.textPrimary)
            }

            HStack(alignment: .lastTextBaseline, spacing: 4) {
                Text(shown.bpm.map(String.init) ?? "—")
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                    .foregroundStyle(shown.stale ? StrandPalette.textSecondary : StrandPalette.textPrimary)
                if shown.bpm != nil {
                    Text("bpm")
                        .font(.system(size: 12))
                        .foregroundStyle(StrandPalette.textSecondary)
                }
                if let stats {
                    Text("Min \(stats.min) • Max \(stats.max)")
                        .font(.system(size: 11))
                        .foregroundStyle(StrandPalette.textPrimary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(accent.opacity(0.18), in: Capsule())
                        .padding(.leading, 6)
                }
            }

            if !series.isEmpty {
                HStack(alignment: .top, spacing: scaleGap) {
                    HrTraceChart(series: series, accent: accent)

                    if let stats, stats.max > stats.min {

                        let ticks = HrTrace.bpmTicks(stats)
                        VStack(alignment: .trailing) {
                            ForEach(Array(ticks.enumerated()), id: \.offset) { index, tick in
                                Text("\(tick)")
                                    .font(.system(size: 10))
                                    .foregroundStyle(StrandPalette.textSecondary)
                                if index < ticks.count - 1 { Spacer(minLength: 0) }
                            }
                        }
                        .frame(width: scaleWidth)
                    }
                }
                HrTimeAxis(series: series)
                    .padding(.trailing, stats.map { $0.max > $0.min } == true ? scaleWidth + scaleGap : 0)
            }

            Spacer(minLength: 0)
            if let updated = entry.snap?.updated, updated != .distantPast {
                HStack {
                    Spacer()
                    Text("Updated \(updated, format: .dateTime.hour().minute())")
                        .font(.system(size: 10))
                        .foregroundStyle(StrandPalette.textSecondary)
                    Spacer()
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityText)
    }

    private var accessibilityText: String {

        guard let bpm = shown.bpm else { return String(localized: "Heart rate, no reading") }
        guard let stats else { return String(localized: "Heart rate \(bpm) bpm") }
        return String(localized: "Heart rate \(bpm) bpm, minimum \(stats.min), maximum \(stats.max)")
    }
}

private struct HrTraceChart: View {
    let series: [HrPoint]
    let accent: Color

    var body: some View {
        ZStack {
            HrTraceShape(series: series, filled: true)
                .fill(LinearGradient(
                    colors: [accent.opacity(0.35), accent.opacity(0)],
                    startPoint: .top, endPoint: .bottom,
                ))
            HrTraceShape(series: series, filled: false)
                .stroke(accent, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct HrTimeAxis: View {
    let series: [HrPoint]

    var body: some View {
        let ticks = HrTrace.timeTicks(series)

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

struct HeartRateWidget: Widget {
    static let kind = NoopWidgetFamilyRegistry.family(.liveHeartRate).configurationKind

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: Self.kind, provider: HeartRateProvider()) { entry in
            if #available(iOS 17.0, *) {
                HeartRateWidgetView(entry: entry).widgetURL(WidgetLink.heart.url).noopStorageGate()
                    .containerBackground(StrandPalette.surfaceBase, for: .widget)
            } else {
                HeartRateWidgetView(entry: entry).widgetURL(WidgetLink.heart.url)
                    .padding()
                    .background(StrandPalette.surfaceBase)
            }
        }
        .configurationDisplayName(NoopWidgetFamilyRegistry.family(.liveHeartRate).title)
        .description("Live heart rate with the last three hours as a trace.")
        .supportedFamilies([.systemMedium])
    }
}
