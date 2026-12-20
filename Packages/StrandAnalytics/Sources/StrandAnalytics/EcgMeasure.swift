import Foundation

public struct EcgMeasurements: Equatable, Sendable {

    public let beatIndices: [Int]

    public let rrMs: [Double]

    public let rrNormal: [Bool]
    public let heartRate: Double?
    public let rmssdMs: Double?
    public let sdnnMs: Double?
    public let pnn50: Double?

    public let irregularBeats: Int

    public let inverted: Bool
    public let medianBeat: MedianBeat?
    public let intervals: Intervals?

    public struct MedianBeat: Equatable, Sendable {

        public let samples: [Double]

        public let rIndex: Int
        public let beatsAveraged: Int

        public let consistency: Double
    }

    public struct Intervals: Equatable, Sendable {
        public let prMs: Double?
        public let qrsMs: Double?
        public let qtMs: Double?

        public let qtcMs: Double?
    }
}

public enum EcgMeasure {
    public static let sampleRate = 100.0

    static let minBeatsForRhythm = 8

    static let minBeatsForMedian = 8

    public static let mgHighPassHz = 1.5

    public static func measure(segments: [[Int16]], sampleRate: Double = sampleRate,
                               compensateHighPassHz: Double? = mgHighPassHz) -> EcgMeasurements {
        measure(segments: segments.map { $0.map(Double.init) }, sampleRate: sampleRate,
                compensateHighPassHz: compensateHighPassHz)
    }

    public static func measure(segments: [[Double]], sampleRate fs: Double = sampleRate,
                               compensateHighPassHz: Double? = nil) -> EcgMeasurements {
        var cleaned: [[Double]] = []
        var shaped: [[Double]] = []
        var peaksPerSegment: [[Int]] = []
        var polarityVotes: [Double] = []

        for raw in segments {
            let x = removeBaseline(raw, fs: fs)
            let peaks = raw.count >= Int(fs * 2) ? detectBeats(x, fs: fs) : []
            cleaned.append(x)
            shaped.append(compensateHighPassHz.map { removeBaseline(undoHighPass(raw, cutoffHz: $0, fs: fs), fs: fs) } ?? x)
            peaksPerSegment.append(peaks)
            polarityVotes += peaks.map { x[$0] }
        }

        let inverted = (polarityVotes.sorted().middle ?? 0) < 0

        var beatIndices: [Int] = []
        var rr: [Double] = []
        var offset = 0
        var beats: [(segment: Int, index: Int)] = []
        for (s, peaks) in peaksPerSegment.enumerated() {
            let x = cleaned[s]
            let refined = peaks.map { refinePeak(x, at: $0, inverted: inverted, fs: fs) }
            let unique = dedupe(refined, minGap: Int(0.25 * fs))
            beatIndices += unique.map { $0 + offset }
            beats += unique.map { (s, $0) }
            for i in unique.indices.dropFirst() { rr.append(Double(unique[i] - unique[i - 1]) / fs * 1000) }
            offset += x.count
        }

        let normal = classifyRR(rr)
        let irregular = normal.filter { !$0 }.count
        var hr: Double?
        var rmssd: Double?
        var sdnn: Double?
        var pnn50: Double?
        if beatIndices.count >= minBeatsForRhythm, !rr.isEmpty {
            let nn = zip(rr, normal).filter(\.1).map(\.0)
            let basis = nn.count >= rr.count / 2 ? nn : rr
            hr = 60_000 / mean(basis)

            if nn.count >= 6, Double(irregular) <= 0.2 * Double(rr.count) {
                sdnn = standardDeviation(nn)
                var diffs: [Double] = []
                for i in rr.indices.dropFirst() where normal[i] && normal[i - 1] { diffs.append(rr[i] - rr[i - 1]) }
                if diffs.count >= 5 {
                    rmssd = sqrt(mean(diffs.map { $0 * $0 }))
                    pnn50 = Double(diffs.filter { abs($0) > 50 }.count) / Double(diffs.count)
                }
            }
        }

        let median = medianBeat(cleaned: shaped, beats: beats, rr: rr, normal: normal, inverted: inverted, fs: fs)
        let intervals = median.flatMap { intervalsOn($0, meanRRms: hr.map { 60_000 / $0 }, fs: fs) }
        return EcgMeasurements(beatIndices: beatIndices, rrMs: rr, rrNormal: normal, heartRate: hr, rmssdMs: rmssd,
                               sdnnMs: sdnn, pnn50: pnn50, irregularBeats: irregular, inverted: inverted,
                               medianBeat: median, intervals: intervals)
    }

    static func removeBaseline(_ x: [Double], fs: Double) -> [Double] {
        let first = medianFilter(x, window: oddWindow(0.2 * fs))
        let wander = medianFilter(first, window: oddWindow(0.6 * fs))
        return zip(x, wander).map { $0 - $1 }
    }

    private static func oddWindow(_ n: Double) -> Int { max(3, Int(n.rounded()) | 1) }

    static func medianFilter(_ x: [Double], window w: Int) -> [Double] {
        guard x.count > 1 else { return x }
        let h = w / 2
        var out = [Double](repeating: 0, count: x.count)
        var buf: [Double] = []
        buf.reserveCapacity(w)
        for i in x.indices {
            let lo = max(0, i - h), hi = min(x.count - 1, i + h)
            buf.removeAll(keepingCapacity: true)
            buf.append(contentsOf: x[lo...hi])
            buf.sort()
            out[i] = buf[buf.count / 2]
        }
        return out
    }

    static func undoHighPass(_ y: [Double], cutoffHz: Double, fs: Double) -> [Double] {
        guard y.count > 1 else { return y }
        let rc = 1 / (2 * Double.pi * cutoffHz), a = rc / (rc + 1 / fs)
        let leak = exp(-2 * Double.pi * 0.05 / fs)
        var x = [Double](repeating: 0, count: y.count)
        for k in 1..<y.count { x[k] = leak * x[k - 1] + (y[k] - a * y[k - 1]) / a }
        return x
    }

    static func detectBeats(_ x: [Double], fs: Double) -> [Int] {
        let n = x.count
        guard n > Int(fs) else { return [] }

        let smooth = movingAverage(x, window: 3)

        var energy = [Double](repeating: 0, count: n)
        for i in 2..<(n - 2) {
            let d = (2 * smooth[i + 2] + smooth[i + 1] - smooth[i - 1] - 2 * smooth[i - 2]) / 8
            energy[i] = d * d
        }
        let integrated = movingAverage(energy, window: Int(0.15 * fs))

        var candidates: [Int] = []
        let minGap = Int(0.2 * fs)
        for i in 1..<(n - 1) where integrated[i] > integrated[i - 1] && integrated[i] >= integrated[i + 1] {
            if let last = candidates.last, i - last < minGap {
                if integrated[i] > integrated[last] { candidates[candidates.count - 1] = i }
            } else {
                candidates.append(i)
            }
        }
        guard !candidates.isEmpty else { return [] }

        let head = integrated.prefix(Int(2 * fs))
        var signalLevel = (head.max() ?? 0) * 0.5
        var noiseLevel = mean(Array(head)) * 0.5
        var threshold = noiseLevel + 0.25 * (signalLevel - noiseLevel)
        var beats: [Int] = []
        var rrAverage: Double?
        let refractory = Int(0.25 * fs)

        func accept(_ i: Int) {
            if let last = beats.last {
                let rr = Double(i - last)
                rrAverage = rrAverage.map { 0.875 * $0 + 0.125 * rr } ?? rr
            }
            beats.append(i)
            signalLevel = 0.125 * integrated[i] + 0.875 * signalLevel
        }

        for c in candidates {
            if let last = beats.last, c - last < refractory { continue }

            if let last = beats.last, let avg = rrAverage, Double(c - last) > 1.66 * avg {
                let between = candidates.filter { $0 > last + refractory && $0 < c - refractory }
                if let best = between.max(by: { integrated[$0] < integrated[$1] }),
                   integrated[best] > threshold * 0.5 {
                    accept(best)
                }
            }
            if integrated[c] > threshold {
                accept(c)
            } else {
                noiseLevel = 0.125 * integrated[c] + 0.875 * noiseLevel
            }
            threshold = noiseLevel + 0.25 * (signalLevel - noiseLevel)
        }
        return beats
    }

    static func refinePeak(_ x: [Double], at i: Int, inverted: Bool, fs: Double) -> Int {
        let lo = max(0, i - Int(0.15 * fs)), hi = min(x.count - 1, i + Int(0.05 * fs))
        guard lo <= hi else { return i }
        let sign: Double = inverted ? -1 : 1
        return (lo...hi).max { sign * x[$0] < sign * x[$1] } ?? i
    }

    private static func dedupe(_ peaks: [Int], minGap: Int) -> [Int] {
        var out: [Int] = []
        for p in peaks.sorted() {
            if let last = out.last, p - last < minGap { continue }
            out.append(p)
        }
        return out
    }

    static func classifyRR(_ rr: [Double]) -> [Bool] {
        rr.indices.map { i in
            let lo = max(0, i - 2), hi = min(rr.count - 1, i + 2)
            let local = Array(rr[lo...hi]).sorted()
            guard let m = local.middle, m > 0 else { return true }
            return abs(rr[i] - m) / m <= 0.2
        }
    }

    static let beatBefore = 0.4
    static let beatAfter = 0.6

    static func medianBeat(cleaned: [[Double]], beats: [(segment: Int, index: Int)], rr: [Double],
                           normal: [Bool], inverted: Bool, fs: Double) -> EcgMeasurements.MedianBeat? {
        let pre = Int(beatBefore * fs), post = Int(beatAfter * fs)
        let sign: Double = inverted ? -1 : 1
        var windows: [[Double]] = []
        for b in beats {
            let x = cleaned[b.segment]
            guard b.index - pre >= 0, b.index + post < x.count else { continue }
            windows.append(x[(b.index - pre)...(b.index + post)].map { $0 * sign })
        }
        guard windows.count >= minBeatsForMedian else { return nil }

        let core = (pre - Int(0.25 * fs))...(pre + Int(0.45 * fs))
        let first = pointwiseMedian(windows)
        let correlations = windows.map { correlation(Array($0[core]), Array(first[core])) }
        let kept = zip(windows, correlations).filter { $0.1 >= 0.9 }.map(\.0)
        guard kept.count >= minBeatsForMedian else { return nil }
        let result = pointwiseMedian(kept)
        let consistency = kept.map { correlation(Array($0[core]), Array(result[core])) }.sorted().middle ?? 0
        return .init(samples: result, rIndex: pre, beatsAveraged: kept.count, consistency: consistency)
    }

    private static func pointwiseMedian(_ windows: [[Double]]) -> [Double] {
        guard let n = windows.first?.count else { return [] }
        return (0..<n).map { i in windows.map { $0[i] }.sorted().middle ?? 0 }
    }

    static let qrsSlopeFraction = 0.06
    static let pOnsetFraction = 0.12

    static func intervalsOn(_ beat: EcgMeasurements.MedianBeat, meanRRms: Double?, fs: Double)
        -> EcgMeasurements.Intervals? {
        let up = 4
        let z = upsample(beat.samples, by: up)
        let r = beat.rIndex * up
        let ufs = fs * Double(up)
        func n(_ seconds: Double) -> Int { Int(seconds * ufs) }
        func ms(_ samples: Double) -> Double { samples / ufs * 1000 }
        guard r > n(0.3), r < z.count - n(0.3) else { return nil }
        let slope = derivative(z)
        let maxSlope = (max(0, r - n(0.08))...min(z.count - 1, r + n(0.08))).map { abs(slope[$0]) }.max() ?? 0
        guard maxSlope > 0 else { return nil }
        let flat = qrsSlopeFraction * maxSlope
        let hold = n(0.02)

        var onset: Int?
        var i = r
        while i > max(hold, r - n(0.12)) {
            if (i - hold...i).allSatisfy({ abs(slope[$0]) < flat }) { onset = i; break }
            i -= 1
        }
        var end: Int?
        i = r
        while i < min(z.count - hold - 1, r + n(0.14)) {
            if (i...i + hold).allSatisfy({ abs(slope[$0]) < flat }) { end = i; break }
            i += 1
        }
        guard let qOn = onset, let jPoint = end else { return nil }
        let qrs = ms(Double(jPoint - qOn))
        let isoWindow = Array(z[max(0, qOn - n(0.03))...max(0, qOn - n(0.005))]).sorted()
        let iso = isoWindow[isoWindow.count / 2]
        let rHeight = z[r] - iso

        var pr: Double?
        let pLo = max(0, qOn - n(0.30)), pHi = max(0, qOn - n(0.06))
        if pHi > pLo, let pPeak = (pLo...pHi).max(by: { z[$0] < z[$1] }), z[pPeak] - iso > 0.02 * rHeight {
            let level = iso + pOnsetFraction * (z[pPeak] - iso)
            let floor = max(0, qOn - n(0.36))
            var k = pPeak
            while k > floor, z[k] > level { k -= 1 }
            if k > floor { pr = ms(Double(qOn - k)) }
        }

        var qt: Double?
        let rrSamples = (meanRRms ?? 1000) / 1000 * ufs
        let tLo = min(z.count - 1, jPoint + n(0.06))
        let tHi = min(z.count - 2, r + Int(min(0.62 * rrSamples, Double(n(0.55)))))
        if tHi > tLo {
            let tPeak = (tLo...tHi).max { abs(z[$0] - iso) < abs(z[$1] - iso) } ?? tLo
            let up = z[tPeak] >= iso
            let fallEnd = min(z.count - 2, tPeak + n(0.15))
            if fallEnd > tPeak,
               let steep = (tPeak...fallEnd).max(by: { (up ? -slope[$0] : slope[$0]) < (up ? -slope[$1] : slope[$1]) }),
               (up ? slope[steep] < 0 : slope[steep] > 0) {
                let crossing = Double(steep) + (iso - z[steep]) / slope[steep]
                if crossing > Double(tPeak), crossing < Double(z.count) {
                    qt = ms(crossing - Double(qOn))
                }
            }
        }
        var qtc: Double?
        if let qt, let rrMs = meanRRms, rrMs > 0 { qtc = qt / cbrt(rrMs / 1000) }
        return .init(prMs: pr, qrsMs: qrs, qtMs: qt, qtcMs: qtc)
    }

    static func movingAverage(_ x: [Double], window: Int) -> [Double] {
        let w = max(1, window)
        var out = [Double](repeating: 0, count: x.count)
        var sum = 0.0
        for i in x.indices {
            sum += x[i]
            if i >= w { sum -= x[i - w] }
            out[i] = sum / Double(min(i + 1, w))
        }

        let shift = w / 2
        return (0..<x.count).map { out[min(x.count - 1, $0 + shift)] }
    }

    private static func upsample(_ x: [Double], by k: Int) -> [Double] {
        guard x.count > 1 else { return x }
        var out: [Double] = []
        out.reserveCapacity((x.count - 1) * k + 1)
        for i in 0..<(x.count - 1) {
            for j in 0..<k { out.append(x[i] + (x[i + 1] - x[i]) * Double(j) / Double(k)) }
        }
        out.append(x[x.count - 1])
        return out
    }

    private static func derivative(_ x: [Double]) -> [Double] {
        guard x.count > 2 else { return [Double](repeating: 0, count: x.count) }
        return x.indices.map { i in
            let a = x[max(0, i - 1)], b = x[min(x.count - 1, i + 1)]
            return (b - a) / 2
        }
    }

    static func mean(_ x: [Double]) -> Double { x.isEmpty ? 0 : x.reduce(0, +) / Double(x.count) }

    private static func standardDeviation(_ x: [Double]) -> Double {
        let m = mean(x)
        return sqrt(x.map { ($0 - m) * ($0 - m) }.reduce(0, +) / Double(max(1, x.count - 1)))
    }

    private static func correlation(_ a: [Double], _ b: [Double]) -> Double {
        let ma = mean(a), mb = mean(b)
        var num = 0.0, da = 0.0, db = 0.0
        for i in a.indices {
            num += (a[i] - ma) * (b[i] - mb)
            da += (a[i] - ma) * (a[i] - ma)
            db += (b[i] - mb) * (b[i] - mb)
        }
        return da > 0 && db > 0 ? num / sqrt(da * db) : 0
    }
}

private extension Array where Element == Double {
    var middle: Double? { isEmpty ? nil : self[count / 2] }
}
