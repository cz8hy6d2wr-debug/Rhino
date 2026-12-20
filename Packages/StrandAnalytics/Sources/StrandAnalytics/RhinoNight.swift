import Foundation
import WhoopProtocol

/// Experimental data completeness rules. No clinical accuracy estimate.
enum RhinoNight {
    struct Result {
        let eligible: Int
        let accepted: Int
        let value: Double?
    }

    // Only complete five-minute blocks. Intervals use second-resolution timestamps.
    static func analyze(_ sorted: [RRInterval], spans: [(Int, Int)],
                        include: (Int) -> Bool = { _ in true }) -> Result {
        var count = 0, values = [Double]()
        var acceptedIndices = [Int]()
        var i = 0, lastEnd = Int.min
        for (start, end) in spans.sorted(by: { $0.0 < $1.0 }) {
            var t = max(lastEnd, start)
            while end - t >= 300 {
                defer { t += 300 }
                guard include(t + 150) else { continue }
                count += 1
                while i < sorted.count && sorted[i].ts < t { i += 1 }
                let first = i
                while i < sorted.count && sorted[i].ts < t + 300 { i += 1 }
                if let x = window(sorted[first..<i]) { values.append(x); acceptedIndices.append(count - 1) }
            }
            lastEnd = max(lastEnd, end)
        }
        let distributed = (0..<3).allSatisfy { third in
            let range = (third * count / 3)..<((third + 1) * count / 3)
            return acceptedIndices.filter { range.contains($0) }.count * 3 >= range.count
        }
        let ok = distributed && values.count >= 3 && values.count * 2 >= count
        return Result(eligible: count, accepted: values.count,
                      value: ok ? values.reduce(0,+) / Double(values.count) : nil)
    }

    static func window(_ rows: ArraySlice<RRInterval>) -> Double? {
        guard rows.count >= HRVAnalyzer.minBeats,
              let first = rows.first, let last = rows.last, last.ts - first.ts >= 240 else { return nil }
        var previous = first.ts
        var ms = [Double]()
        for r in rows {
            // Reject incomplete blocks rather than joining separate runs.
            guard r.ts >= previous, r.ts - previous <= 3 else { return nil }
            previous = r.ts
            ms.append(Double(r.rrMs))
        }
        let clean = HRVAnalyzer.cleanRRGapAware(ms)
        let duration = clean.nn.reduce(0, +)
        guard clean.nn.count >= HRVAnalyzer.minBeats,
              clean.nn.count * 10 >= rows.count * 9,
              (240000...330000).contains(duration),
              ms.reduce(0,+) <= 330000 else { return nil }
        return HRVAnalyzer.rmssdGapAware(clean.nn, clean.contiguous)
    }
}
