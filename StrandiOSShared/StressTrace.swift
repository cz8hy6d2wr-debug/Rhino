import Foundation

public struct StressPoint: Codable, Equatable, Sendable {
    public let ts: Int64
    public let level: Double?
    public let moving: Bool
    public init(ts: Int64, level: Double?, moving: Bool = false) {
        self.ts = ts
        self.level = level
        self.moving = moving
    }
}

public enum StressTrace {

    public static let domainMax: Double = 3.0

    public static let highBandFloor: Double = 2.0

    public struct Pt: Equatable, Sendable {
        public let x: CGFloat
        public let y: CGFloat
        public init(x: CGFloat, y: CGFloat) {
            self.x = x
            self.y = y
        }
    }

    public struct Stats: Equatable, Sendable {

        public let mean: Double

        public let peak: StressPoint

        public let scoredHours: Int

        public let movingHours: Int
    }

    public static func stats(_ series: [StressPoint]) -> Stats? {
        let scored = series.filter { $0.level != nil }
        guard let first = scored.first else { return nil }
        var peak = first
        var sum = 0.0
        for p in scored {
            sum += p.level ?? 0
            if (p.level ?? 0) > (peak.level ?? 0) { peak = p }
        }
        return Stats(mean: sum / Double(scored.count),
                     peak: peak,
                     scoredHours: scored.count,
                     movingHours: series.filter(\.moving).count)
    }

    public static func formatLevel(_ value: Double) -> String {
        let domainTenths = Int((domainMax * 10).rounded(.toNearestOrAwayFromZero))
        let tenths = min(max(Int((value * 10).rounded(.toNearestOrAwayFromZero)), 0), domainTenths)
        return "\(tenths / 10).\(tenths % 10)"
    }

    public static func formatRatio(_ value: Double) -> String {
        let tenths = max(Int((value * 10).rounded(.toNearestOrAwayFromZero)), 0)
        return "\(tenths / 10).\(tenths % 10)"
    }

    private static func place(ts: Int64, level: Double, t0: Int64, span: CGFloat,
                              width: CGFloat, height: CGFloat) -> Pt {
        let x = span <= 0 ? 0 : CGFloat(ts - t0) / span * width
        let fraction = min(max(CGFloat(level / domainMax), 0), 1)
        return Pt(x: x, y: height - fraction * height)
    }

    public static func segments(_ series: [StressPoint], width: CGFloat, height: CGFloat) -> [[Pt]] {
        guard let firstPoint = series.first, let lastPoint = series.last,
              width > 0, height > 0 else { return [] }
        let t0 = firstPoint.ts
        let span = CGFloat(lastPoint.ts - t0)
        var out: [[Pt]] = []
        var run: [Pt] = []
        for p in series {
            guard let level = p.level else {
                if !run.isEmpty { out.append(run); run = [] }
                continue
            }
            run.append(place(ts: p.ts, level: level, t0: t0, span: span, width: width, height: height))
        }
        if !run.isEmpty { out.append(run) }
        return out
    }

    public static func highPoints(_ series: [StressPoint], width: CGFloat, height: CGFloat) -> [Pt] {
        guard let firstPoint = series.first, let lastPoint = series.last,
              width > 0, height > 0 else { return [] }
        let t0 = firstPoint.ts
        let span = CGFloat(lastPoint.ts - t0)
        return series.compactMap { p in
            guard let level = p.level, level >= highBandFloor else { return nil }
            return place(ts: p.ts, level: level, t0: t0, span: span, width: width, height: height)
        }
    }

    public static func movingSpans(_ series: [StressPoint], width: CGFloat) -> [ClosedRange<CGFloat>] {
        guard let firstPoint = series.first, let lastPoint = series.last, width > 0 else { return [] }
        let t0 = firstPoint.ts
        let span = CGFloat(lastPoint.ts - t0)
        let xs = series.map { span <= 0 ? CGFloat(0) : CGFloat($0.ts - t0) / span * width }
        let last = series.count - 1
        func leftEdge(_ i: Int) -> CGFloat { i == 0 ? xs[0] : (xs[i - 1] + xs[i]) / 2 }
        func rightEdge(_ i: Int) -> CGFloat { i == last ? xs[last] : (xs[i] + xs[i + 1]) / 2 }
        var out: [ClosedRange<CGFloat>] = []
        var runStart: Int?
        for i in series.indices {
            let moving = series[i].moving
            if moving, runStart == nil { runStart = i }

            if let from = runStart, !moving || i == last {
                let lo = leftEdge(from)
                out.append(lo...max(rightEdge(moving ? i : i - 1), lo))
                runStart = nil
            }
        }
        return out
    }

    public static func levelTicks() -> [Int] { [3, 2, 1, 0] }

    public static func timeTicks(_ series: [StressPoint]) -> [Int64] {
        guard let first = series.first?.ts, let last = series.last?.ts else { return [] }
        if first == last { return [first] }
        let mid = first + (last - first) / 2
        return (mid == first || mid == last) ? [first, last] : [first, mid, last]
    }
}
