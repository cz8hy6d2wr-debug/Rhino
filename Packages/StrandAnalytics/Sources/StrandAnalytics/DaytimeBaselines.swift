import Foundation
import WhoopProtocol

public extension DaytimeStress {

    static let daytimeHRAggregatePercentile: Double = 0.10

    static let daytimeRMSSDAggregatePercentile: Double = 0.50

    struct DaytimeDayStreams: Equatable {
        public let hr: [HRSample]
        public let rr: [RRInterval]
        public let tzOffsetSeconds: Int
        public init(hr: [HRSample], rr: [RRInterval], tzOffsetSeconds: Int) {
            self.hr = hr; self.rr = rr; self.tzOffsetSeconds = tzOffsetSeconds
        }
    }

    static func dayDaytimeAggregate(hr: [HRSample], rr: [RRInterval],
                                    tzOffsetSeconds: Int) -> (hr: Double?, rmssd: Double?) {
        guard !hr.isEmpty else { return (nil, nil) }

        var hrByBucket: [Int: [Double]] = [:]
        for s in hr {
            let local = s.ts + tzOffsetSeconds
            let bucket = floorDiv(local, bucketSeconds) * bucketSeconds
            hrByBucket[bucket, default: []].append(Double(s.bpm))
        }
        var rrByBucket: [Int: [Double]] = [:]
        for s in rr {
            let local = s.ts + tzOffsetSeconds
            let bucket = floorDiv(local, bucketSeconds) * bucketSeconds
            rrByBucket[bucket, default: []].append(Double(s.rrMs))
        }

        var wakingMeanHRs: [Double] = []
        var wakingRMSSDs: [Double] = []
        for (bucket, hrs) in hrByBucket where isWakingHour(bucket) {
            if hrs.count >= minHourHRSamples, let m = mean(hrs) { wakingMeanHRs.append(m) }
            if let rmssd = HRVAnalyzer.analyze(rawRR: rrByBucket[bucket] ?? []).rmssd {
                wakingRMSSDs.append(rmssd)
            }
        }

        let hrAgg = wakingMeanHRs.isEmpty
            ? nil : quantile(wakingMeanHRs.sorted(), daytimeHRAggregatePercentile)
        let rmssdAgg = wakingRMSSDs.isEmpty
            ? nil : quantile(wakingRMSSDs.sorted(), daytimeRMSSDAggregatePercentile)
        return (hrAgg, rmssdAgg)
    }

    static func foldDaytimeBaselines(days: [DaytimeDayStreams]) -> (hr: BaselineState, rmssd: BaselineState?) {
        foldAggregates(days.map {
            dayDaytimeAggregate(hr: $0.hr, rr: $0.rr, tzOffsetSeconds: $0.tzOffsetSeconds)
        })
    }

    static func foldAggregates(_ aggregates: [(hr: Double?, rmssd: Double?)])
        -> (hr: BaselineState, rmssd: BaselineState?) {
        var hrAggs: [Double?] = []
        var rmssdAggs: [Double?] = []
        hrAggs.reserveCapacity(aggregates.count)
        rmssdAggs.reserveCapacity(aggregates.count)
        for agg in aggregates {
            hrAggs.append(agg.hr)
            rmssdAggs.append(agg.rmssd)
        }
        let hrState = Baselines.foldHistory(hrAggs, cfg: Baselines.daytimeHRCfg)
        let rmssdState = Baselines.foldHistory(rmssdAggs, cfg: Baselines.daytimeRMSSDCfg)
        return (hrState, rmssdState.usable ? rmssdState : nil)
    }

    static func scoringMode(history days: [DaytimeDayStreams]) -> ScoringMode {
        scoringModeFromAggregates(days.map {
            dayDaytimeAggregate(hr: $0.hr, rr: $0.rr, tzOffsetSeconds: $0.tzOffsetSeconds)
        })
    }

    static func scoringModeFromAggregates(_ aggregates: [(hr: Double?, rmssd: Double?)]) -> ScoringMode {
        let baselines = foldAggregates(aggregates)
        guard baselines.hr.usable else { return .dayRelative }

        let rmssd = DaytimeStress.daytimeRMSSDScoringEnabled ? baselines.rmssd : nil
        return .baselineRelative(hr: baselines.hr, rmssd: rmssd)
    }
}
