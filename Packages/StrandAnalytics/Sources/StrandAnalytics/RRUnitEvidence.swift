import Foundation

public enum RRUnitEvidence {

    public static let tickRatio = 1_024.0 / 1_000.0

    public static let matchTolerance = 0.003

    public struct TimedValue: Equatable, Sendable {
        public let ts: Int
        public let value: Int

        public init(ts: Int, value: Int) {
            self.ts = ts
            self.value = value
        }
    }

    public struct Pair: Equatable, Sendable {

        public let ts: Int

        public let historicalTs: Int

        public let liveMs: Int

        public let historicalRaw: Int

        public init(ts: Int, liveMs: Int, historicalRaw: Int) {
            self.ts = ts
            self.historicalTs = ts
            self.liveMs = liveMs
            self.historicalRaw = historicalRaw
        }

        public init(liveTs: Int, historicalTs: Int, liveMs: Int, historicalStored: Int) {
            self.ts = liveTs
            self.historicalTs = historicalTs
            self.liveMs = liveMs
            self.historicalRaw = historicalStored
        }

        public var ratio: Double {
            liveMs > 0 ? Double(historicalRaw) / Double(liveMs) : 0
        }

        public var matchesTickConversion: Bool {
            abs(ratio - RRUnitEvidence.tickRatio) <= RRUnitEvidence.matchTolerance
        }

        public var matchesExactly: Bool { liveMs == historicalRaw }
    }

    public struct Verdict: Equatable, Sendable {
        public enum Conclusion: String, Equatable, Sendable {
            case noPairs = "no-pairs"
            case insufficient
            case ticks
            case identity
            case overConverted = "over-converted"
            case mixed
        }

        public let pairs: Int
        public let matchingTickConversion: Int

        public let matchingIdentity: Int

        public let matchingOverConversion: Int
        public let medianRatio: Double
        public let lowerQuartileRatio: Double
        public let upperQuartileRatio: Double
        public let minimumRatio: Double
        public let maximumRatio: Double
        public let exactValueMatches: Int

        public var fractionMatchingTicks: Double {
            pairs > 0 ? Double(matchingTickConversion) / Double(pairs) : 0
        }

        public var mismatches: Int { pairs - exactValueMatches }

        public var dominantClusterCount: Int {
            max(matchingTickConversion, matchingIdentity, matchingOverConversion)
        }

        public var dominantClusterFraction: Double {
            pairs > 0 ? Double(dominantClusterCount) / Double(pairs) : 0
        }

        public var conclusion: Conclusion {
            guard pairs > 0 else { return .noPairs }
            guard pairs >= RRUnitEvidence.minimumPairsForAVerdict else { return .insufficient }
            if fractionMatchingTicks >= 0.8 { return .ticks }
            if Double(matchingIdentity) / Double(pairs) >= 0.8 { return .identity }
            if Double(matchingOverConversion) / Double(pairs) >= 0.8 { return .overConverted }
            return .mixed
        }

        public init(pairs: Int, matchingTickConversion: Int, matchingIdentity: Int,
                    matchingOverConversion: Int = 0, medianRatio: Double,
                    lowerQuartileRatio: Double = 0, upperQuartileRatio: Double = 0,
                    minimumRatio: Double = 0, maximumRatio: Double = 0,
                    exactValueMatches: Int = 0) {
            self.pairs = pairs
            self.matchingTickConversion = matchingTickConversion
            self.matchingIdentity = matchingIdentity
            self.matchingOverConversion = matchingOverConversion
            self.medianRatio = medianRatio
            self.lowerQuartileRatio = lowerQuartileRatio
            self.upperQuartileRatio = upperQuartileRatio
            self.minimumRatio = minimumRatio
            self.maximumRatio = maximumRatio
            self.exactValueMatches = exactValueMatches
        }

        public var summary: String {
            guard pairs > 0 else {
                return "R-R units: no duplicate-transport pairs found — nothing to compare."
            }
            let percent = Int((fractionMatchingTicks * 100).rounded())
            let head = "R-R units: \(pairs) pair(s), ratio q1/median/q3 "
                + "\(String(format: "%.4f", lowerQuartileRatio))/"
                + "\(String(format: "%.4f", medianRatio))/"
                + "\(String(format: "%.4f", upperQuartileRatio)); exact \(exactValueMatches), "
                + "mismatch \(mismatches); "
                + "\(matchingTickConversion) at 1.024 (\(percent)%), \(matchingIdentity) at 1.000, "
                + "\(matchingOverConversion) at 0.977"
            if conclusion == .insufficient {
                return head + " — too few pairs to conclude anything."
            }
            if conclusion == .ticks {
                return head + " — the historical copy is 1/1024-s ticks."
            }
            if conclusion == .identity {

                return head + " — the two transports agree."
            }
            if conclusion == .overConverted {
                return head + " — the historical copy is 2.4% SHORT: the conversion is wrong, revert it."
            }
            return head + " — mixed; these are probably different beats, not two copies of one."
        }
    }

    public static let minimumPairsForAVerdict = 20

    public static func verdict(for pairs: [Pair]) -> Verdict {
        let usable = pairs.filter { $0.liveMs > 0 && $0.historicalRaw > 0 }
        guard !usable.isEmpty else {
            return Verdict(pairs: 0, matchingTickConversion: 0, matchingIdentity: 0, medianRatio: 0)
        }
        let ratios = usable.map(\.ratio).sorted()
        func quantile(_ fraction: Double) -> Double {
            let position = fraction * Double(ratios.count - 1)
            let lower = Int(position.rounded(.down))
            let upper = Int(position.rounded(.up))
            guard lower != upper else { return ratios[lower] }
            let weight = position - Double(lower)
            return ratios[lower] * (1 - weight) + ratios[upper] * weight
        }
        return Verdict(
            pairs: usable.count,
            matchingTickConversion: usable.filter(\.matchesTickConversion).count,
            matchingIdentity: usable.filter { abs($0.ratio - 1.0) <= matchTolerance }.count,
            matchingOverConversion: usable.filter { abs($0.ratio - 1.0 / tickRatio) <= matchTolerance }.count,
            medianRatio: quantile(0.5),
            lowerQuartileRatio: quantile(0.25),
            upperQuartileRatio: quantile(0.75),
            minimumRatio: ratios[0],
            maximumRatio: ratios[ratios.count - 1],
            exactValueMatches: usable.filter(\.matchesExactly).count
        )
    }

    public struct LagResult: Equatable, Sendable {
        public let lagSeconds: Int
        public let pairs: [Pair]
        public let liveSampleCount: Int
        public let historicalSampleCount: Int
        public let verdict: Verdict

        public init(lagSeconds: Int, pairs: [Pair], liveSampleCount: Int,
                    historicalSampleCount: Int) {
            self.lagSeconds = lagSeconds
            self.pairs = pairs
            self.liveSampleCount = liveSampleCount
            self.historicalSampleCount = historicalSampleCount
            self.verdict = RRUnitEvidence.verdict(for: pairs)
        }

        public var coverage: Double {
            let denominator = max(liveSampleCount, historicalSampleCount)
            return denominator > 0 ? Double(verdict.pairs) / Double(denominator) : 0
        }
    }

    public struct LagSearchResult: Equatable, Sendable {
        public let candidates: [LagResult]
        public let best: LagResult?

        public init(candidates: [LagResult], best: LagResult?) {
            self.candidates = candidates
            self.best = best
        }
    }

    public static func lagSearch(live: [TimedValue], historical: [TimedValue],
                                 lags: ClosedRange<Int> = -5...5) -> LagSearchResult {
        func stablySorted(_ values: [TimedValue]) -> [TimedValue] {
            values.enumerated().sorted { left, right in
                if left.element.ts != right.element.ts { return left.element.ts < right.element.ts }
                return left.offset < right.offset
            }.map(\.element)
        }

        func buckets(_ values: [TimedValue], shiftingTsBy lag: Int = 0) -> [Int: [TimedValue]] {
            var result: [Int: [TimedValue]] = [:]
            for value in values {
                let (shifted, overflow) = value.ts.addingReportingOverflow(lag)
                guard !overflow else { continue }
                result[shifted, default: []].append(value)
            }
            return result
        }

        let orderedLive = stablySorted(live)
        let orderedHistorical = stablySorted(historical)
        let liveBuckets = buckets(orderedLive)
        var candidates: [LagResult] = []
        for lag in lags {
            let historicalBuckets = buckets(orderedHistorical, shiftingTsBy: lag)
            let sharedTimes = Set(liveBuckets.keys).intersection(historicalBuckets.keys).sorted()
            var pairs: [Pair] = []
            for alignedTs in sharedTimes {
                guard let liveRows = liveBuckets[alignedTs],
                      let historicalRows = historicalBuckets[alignedTs] else { continue }
                for (liveRow, historicalRow) in zip(liveRows, historicalRows) {
                    pairs.append(Pair(liveTs: liveRow.ts, historicalTs: historicalRow.ts,
                                      liveMs: liveRow.value, historicalStored: historicalRow.value))
                }
            }
            candidates.append(LagResult(lagSeconds: lag, pairs: pairs,
                                        liveSampleCount: orderedLive.count,
                                        historicalSampleCount: orderedHistorical.count))
        }

        func isBetter(_ candidate: LagResult, than incumbent: LagResult) -> Bool {
            let candidateVerdict = candidate.verdict
            let incumbentVerdict = incumbent.verdict
            if candidateVerdict.dominantClusterCount != incumbentVerdict.dominantClusterCount {
                return candidateVerdict.dominantClusterCount > incumbentVerdict.dominantClusterCount
            }
            if candidateVerdict.dominantClusterFraction != incumbentVerdict.dominantClusterFraction {
                return candidateVerdict.dominantClusterFraction > incumbentVerdict.dominantClusterFraction
            }
            if candidateVerdict.exactValueMatches != incumbentVerdict.exactValueMatches {
                return candidateVerdict.exactValueMatches > incumbentVerdict.exactValueMatches
            }
            if candidateVerdict.pairs != incumbentVerdict.pairs {
                return candidateVerdict.pairs > incumbentVerdict.pairs
            }
            if candidate.coverage != incumbent.coverage { return candidate.coverage > incumbent.coverage }
            if abs(candidate.lagSeconds) != abs(incumbent.lagSeconds) {
                return abs(candidate.lagSeconds) < abs(incumbent.lagSeconds)
            }
            return candidate.lagSeconds < incumbent.lagSeconds
        }

        var best: LagResult?
        for candidate in candidates where candidate.verdict.pairs > 0 {
            if best == nil || isBetter(candidate, than: best!) { best = candidate }
        }
        return LagSearchResult(candidates: candidates, best: best)
    }
}
