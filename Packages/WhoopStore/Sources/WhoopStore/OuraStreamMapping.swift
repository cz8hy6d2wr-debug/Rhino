import Foundation
import WhoopProtocol
import OuraProtocol

public enum OuraStreamMapping {

    public static let hrvEventKind = "OURA_HRV"

    public static let sleepPhaseEventKind = "OURA_SLEEP_PHASE"

    public static let motionEventKind = "OURA_MOTION"

    public static func streams(from events: [OuraEvent], at ts: Int) -> Streams {
        var out = Streams()
        for e in events {
            switch e {
            case .hr(let v):

                out.hr.append(HRSample(ts: ts, bpm: v.bpm))

            case .ibi(let v):

                out.rr.append(RRInterval(ts: ts, rrMs: v.ibiMs, srcChannel: rrChannel(v.channel)))

            case .hrv(let v):

                let bucketTs = ts - (v.count - v.index) * 300
                out.events.append(WhoopEvent(ts: bucketTs, kind: hrvEventKind, payload: [
                    "pair_index": .int(v.index),
                    "hr_bpm": .int(v.hrBpm),
                    "rmssd_ms": .int(v.rmssdMs),
                ]))

            case .spo2(let v):

                guard v.unit == "raw" else { continue }

                let sampleTs = ts - max(0, v.count - 1 - v.index)
                out.spo2.append(SpO2Sample(ts: sampleTs, red: v.value, ir: 0, unit: v.unit))

            case .temp(let v):

                out.skinTemp.append(SkinTempSample(ts: ts, raw: Int((v.celsius * 100).rounded()), unit: "centi_c"))

            case .sleepPhase(let v):

                out.events.append(WhoopEvent(ts: ts, kind: sleepPhaseEventKind, payload: [
                    "phase": .int(v.stage.rawValue),
                    "index": .int(v.index),
                ]))

            case .battery(let v):
                out.battery.append(BatterySample(
                    ts: ts,
                    soc: Double(v.percent),
                    mv: v.voltageMv,
                    charging: v.charging))

            case .motionEvent(let m):

                var payload: [String: ParsedValue] = [
                    "orientation": .int(m.orientation),
                    "motion_seconds": .int(m.motionSeconds),
                    "x": .int(m.avgX), "y": .int(m.avgY), "z": .int(m.avgZ),
                ]
                if let lo = m.lowIntensity { payload["low_intensity"] = .int(lo) }
                if let hi = m.highIntensity { payload["high_intensity"] = .int(hi) }
                out.events.append(WhoopEvent(ts: ts, kind: motionEventKind, payload: payload))

            case .sleepPeriodInfo(let v):

                out.resp.append(RespSample(ts: ts,
                                           raw: OuraRespScale.milliBpm(fromBreathsPerMin: v.breathsPerMin),
                                           unit: OuraRespScale.unitTag))

            case .motion, .state, .timeSync, .rtcBeacon, .debugText, .tierB, .activityInfo,
                 .realStepsFields:

                continue
            }
        }
        return out
    }

    public static func batched(_ stamped: [(event: OuraEvent, ts: Int)]) -> [(ts: Int, events: [OuraEvent])] {
        var order: [Int] = []
        var byTs: [Int: [OuraEvent]] = [:]
        for s in stamped {
            if byTs[s.ts] == nil {
                order.append(s.ts)
                byTs[s.ts] = []
            }
            byTs[s.ts]?.append(s.event)
        }
        return order.map { (ts: $0, events: byTs[$0] ?? []) }
    }

    public static func rrChannel(_ c: OuraIBIChannel?) -> RRSourceChannel? {
        switch c {
        case .greenQuality:  return .greenQuality
        case .spo2Ibi:       return .spo2Ibi
        case .ibiAmplitude:  return .ibiAmplitude
        case .ibiBare:       return .ibiBare
        case nil:            return nil
        }
    }
}
