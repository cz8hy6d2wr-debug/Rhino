import Foundation

public enum ElevationProfile {

    public struct Point: Sendable, Equatable {
        public var distanceM: Double
        public var heightM: Double
        public init(distanceM: Double, heightM: Double) {
            self.distanceM = distanceM
            self.heightM = heightM
        }
    }

    public struct Sample: Sendable, Equatable {
        public let distanceM: Double
        public let heightM: Double
        public let grade: Double
        public init(distanceM: Double, heightM: Double, grade: Double) {
            self.distanceM = distanceM
            self.heightM = heightM
            self.grade = grade
        }
    }

    public struct Climb: Sendable, Equatable {
        public let gainM: Double
        public let lossM: Double
    }

    public struct Hill: Sendable, Equatable {
        public enum Category: String, Sendable, CaseIterable { case four = "4", three = "3", two = "2", one = "1", hc = "HC" }
        public let startM: Double
        public let endM: Double
        public let riseM: Double
        public var lengthM: Double { endM - startM }
        public var grade: Double { lengthM > 0 ? riseM / lengthM : 0 }
        public let category: Category?
    }

    static let smoothing = 0.3
    static let stepM = 3.0

    static let gradeWindowM = 50.0

    public static func climb(barometric heights: [Double]) -> Climb {
        guard var smoothed = heights.first(where: \.isFinite) else { return Climb(gainM: 0, lossM: 0) }
        var reference = smoothed
        var gain = 0.0, loss = 0.0
        for h in heights.dropFirst() where h.isFinite {
            smoothed += smoothing * (h - smoothed)
            let delta = smoothed - reference
            guard abs(delta) >= stepM else { continue }
            let steps = (abs(delta) / stepM).rounded(.down) * stepM
            if delta > 0 { gain += steps; reference += steps } else { loss += steps; reference -= steps }
        }
        return Climb(gainM: gain, lossM: loss)
    }

    public static func samples(_ points: [Point], count: Int = 160) -> [Sample] {
        let clean = points.filter { $0.distanceM.isFinite && $0.heightM.isFinite }.sorted { $0.distanceM < $1.distanceM }
        guard clean.count >= 2, let first = clean.first, let last = clean.last,
              last.distanceM - first.distanceM >= 100, count >= 2 else { return [] }
        let span = last.distanceM - first.distanceM
        var out: [Sample] = []
        out.reserveCapacity(count)
        for i in 0..<count {
            let d = first.distanceM + span * Double(i) / Double(count - 1)
            let lo = max(first.distanceM, d - gradeWindowM), hi = min(last.distanceM, d + gradeWindowM)
            let run = hi - lo
            let grade = run > 0 ? (height(at: hi, in: clean) - height(at: lo, in: clean)) / run : 0
            out.append(Sample(distanceM: d - first.distanceM, heightM: height(at: d, in: clean), grade: grade))
        }
        return out
    }

    public static func steepest(_ samples: [Sample]) -> Double? {
        guard let g = samples.map(\.grade).max(), g > 0.01 else { return nil }
        return g
    }

    public static func hills(_ samples: [Sample]) -> [Hill] {
        guard samples.count >= 3 else { return [] }
        var spans: [(Int, Int)] = []
        var start: Int?
        for (i, s) in samples.enumerated() {
            if s.grade >= 0.02 { if start == nil { start = i } } else if let st = start { spans.append((st, i - 1)); start = nil }
        }
        if let st = start { spans.append((st, samples.count - 1)) }

        var merged: [(Int, Int)] = []
        for span in spans {
            if let last = merged.last, samples[span.0].distanceM - samples[last.1].distanceM < 100 {
                merged[merged.count - 1].1 = span.1
            } else {
                merged.append(span)
            }
        }
        return merged.compactMap { a, b in
            let length = samples[b].distanceM - samples[a].distanceM
            let rise = samples[b].heightM - samples[a].heightM
            guard length >= 300, rise >= 15, rise / length >= 0.03 else { return nil }
            return Hill(startM: samples[a].distanceM, endM: samples[b].distanceM, riseM: rise,
                        category: category(score: length * (rise / length * 100)))
        }
    }

    static func category(score: Double) -> Hill.Category? {
        switch score {
        case 80_000...: .hc
        case 64_000...: .one
        case 32_000...: .two
        case 16_000...: .three
        case 8_000...: .four
        default: nil
        }
    }

    public static func gradeAdjustedPace(_ samples: [Sample], seconds: Double) -> Double? {
        guard samples.count >= 2, seconds > 0, let total = samples.last?.distanceM, total > 0 else { return nil }
        var flatEquivalent = 0.0
        for i in 1..<samples.count {
            let run = samples[i].distanceM - samples[i - 1].distanceM
            flatEquivalent += run * runningCost(samples[i].grade) / runningCost(0)
        }
        guard flatEquivalent > 0 else { return nil }
        return seconds / (flatEquivalent / 1000)
    }

    static func runningCost(_ grade: Double) -> Double {
        let i = min(0.45, max(-0.45, grade))
        return 155.4 * pow(i, 5) - 30.4 * pow(i, 4) - 43.3 * pow(i, 3) + 46.3 * i * i + 19.5 * i + 3.6
    }

    static func height(at d: Double, in points: [Point]) -> Double {
        var lo = 0, hi = points.count - 1
        if d <= points[lo].distanceM { return points[lo].heightM }
        if d >= points[hi].distanceM { return points[hi].heightM }
        while hi - lo > 1 {
            let mid = (lo + hi) / 2
            if points[mid].distanceM <= d { lo = mid } else { hi = mid }
        }
        let a = points[lo], b = points[hi]
        let t = b.distanceM > a.distanceM ? (d - a.distanceM) / (b.distanceM - a.distanceM) : 0
        return a.heightM + t * (b.heightM - a.heightM)
    }
}
