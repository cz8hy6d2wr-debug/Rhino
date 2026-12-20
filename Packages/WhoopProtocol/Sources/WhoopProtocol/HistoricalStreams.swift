import Foundation

let expectedUnhandledHistoricalTypes: Set<String> = ["METADATA", "CONSOLE_LOGS"]

public let histStaleClockThresholdSec = 86_400

public let MIN_PLAUSIBLE_UNIX = 1_700_000_000
public let FUTURE_MARGIN = 86_400

public let SESSION_RANGE_MARGIN = 7 * 86_400

public let dynAccelStillThresholdG = 0.01

public func isPlausibleHistoricalUnix(_ ts: Int, wallNow: Int) -> Bool {
    ts >= MIN_PLAUSIBLE_UNIX && ts <= wallNow + FUTURE_MARGIN
}

public func isPlausibleHistoricalUnix(_ ts: Int, wallNow: Int,
                                      sessionOldestUnix: Int?, sessionNewestUnix: Int?) -> Bool {
    guard isPlausibleHistoricalUnix(ts, wallNow: wallNow) else { return false }

    guard let oldest = sessionOldestUnix, let newest = sessionNewestUnix,
          oldest >= MIN_PLAUSIBLE_UNIX, newest >= oldest else { return true }
    return ts >= oldest - SESSION_RANGE_MARGIN && ts <= newest + SESSION_RANGE_MARGIN
}

public func rejectedHistoricalRecords(_ rawFrames: [[UInt8]], family: DeviceFamily) -> [[UInt8]] {

    let typeIndex = family == .whoop5 ? 8 : 4
    let versionIndex = family == .whoop5 ? 9 : 5
    return rawFrames.filter { f in

        guard f.count > typeIndex, Int(f[typeIndex]) == 47 else { return false }

        if family == .whoop5, f.count > versionIndex, Int(f[versionIndex]) == 26 {
            let p = parseFrame(f, family: family)
            return !(p.ok && p.crcOK != false)
        }

        if family == .whoop5, isUnmappedWhoop5HistoricalRecord(f) { return true }
        let p = parseFrame(f, family: family)

        if !p.ok || p.crcOK == false { return true }

        return p.parsed["unix"]?.intValue == nil
            || (p.parsed["heart_rate"]?.intValue == nil && p.parsed["gravity_x"]?.doubleValue == nil)
    }
}

public func isEmptyRecordFrame(_ frame: [UInt8]) -> Bool {
    guard frame.count > 25 else { return false }
    return frame[21..<(frame.count - 4)].allSatisfy { $0 == 0 }
}

public func extractHistoricalStreams(_ parsed: [ParsedFrame],
                                     deviceClockRef: Int, wallClockRef: Int,
                                     family: DeviceFamily? = nil,

                                     sessionOldestUnix: Int? = nil,
                                     sessionNewestUnix: Int? = nil,

                                     subLagInterp: Bool = false,

                                     wallNow wallNowOverride: Int? = nil) -> Streams {
    func wall(_ deviceTs: Int?) -> Int? {
        guard let d = deviceTs else { return nil }
        return wallClockRef + (d - deviceClockRef)
    }

    let staleThreshold = histStaleClockThresholdSec
    let snapGranularity = 300
    let clockOffset = wallClockRef - deviceClockRef

    let wallNow = wallNowOverride ?? max(wallClockRef, Int(Date().timeIntervalSince1970))

    func correctedWall(_ rawTs: Int) -> Int? {
        let candidate: Int
        if abs(clockOffset) <= staleThreshold {
            candidate = rawTs
        } else {

            let snapped = (clockOffset >= 0
                ? (clockOffset + snapGranularity / 2)
                : (clockOffset - snapGranularity / 2)) / snapGranularity * snapGranularity
            let corrected = rawTs + snapped

            candidate = corrected <= wallClockRef + snapGranularity ? corrected : rawTs
        }

        guard isPlausibleHistoricalUnix(candidate, wallNow: wallNow,
                                        sessionOldestUnix: sessionOldestUnix,
                                        sessionNewestUnix: sessionNewestUnix) else {
            droppedImplausible += 1

            droppedOldest = min(droppedOldest ?? candidate, candidate)
            droppedNewest = max(droppedNewest ?? candidate, candidate)
            return nil
        }
        return candidate
    }

    var droppedImplausible = 0

    var droppedOldest: Int? = nil
    var droppedNewest: Int? = nil
    var out = Streams()

    var ppgRecords: [(ts: Int, samples: [Int])] = []

    var unhandledTypes: [String: Int] = [:]
    for r in parsed {

        if !r.ok || r.crcOK == false { continue }
        let p = r.parsed
        switch r.typeName {
        case "HISTORICAL_DATA":

            guard let rawTs = p["unix"]?.intValue, let ts = correctedWall(rawTs) else { continue }

            if let samples = p["ppg_waveform"]?.intArrayValue, !samples.isEmpty {
                ppgRecords.append((ts: ts, samples: samples))
                out.ppgWaveform.append(PpgWaveformSample(ts: ts, samples: samples,
                                                         burstIndex: p["burst_index"]?.intValue,
                                                         baseCode: p["ppg_base_code"]?.intValue))
            }
            if let bpm = p["heart_rate"]?.intValue, bpm != 0 {
                out.hr.append(HRSample(ts: ts, bpm: bpm))
            }
            if let rrs = p["rr_intervals"]?.intArrayValue {

                let source = p["rr_source_channel"]?.intValue.flatMap(RRSourceChannel.init(rawValue:))
                    ?? (family == .whoop4 ? .whoop4Historical : family == .whoop5 ? .whoop5Historical : nil)
                for rr in rrs { out.rr.append(RRInterval(ts: ts, rrMs: rr, srcChannel: source)) }
            }
            if let red = p["spo2_red"]?.intValue {
                out.spo2.append(SpO2Sample(ts: ts, red: red, ir: p["spo2_ir"]?.intValue ?? 0))
            }

            if let raw = p["skin_temp_raw"]?.intValue {
                out.skinTemp.append(SkinTempSample(ts: ts, raw: raw,
                                                   aux1Raw: p["temp_aux_1_raw"]?.intValue,
                                                   aux2Raw: p["temp_aux_2_raw"]?.intValue))
            }

            if let c = p["step_motion_counter"]?.intValue {

                out.steps.append(StepSample(ts: ts, counter: c, activityClass: p["activity_class"]?.intValue))
            }

            if let st = p["sleep_state"]?.intValue {
                out.sleepState.append(SleepStateSample(ts: ts, state: st,
                                                       rawByte: p["sleep_state_byte"]?.intValue))
            }

            if family != .whoop4, let raw = p["resp_rate_raw"]?.intValue {
                out.resp.append(RespSample(ts: ts, raw: raw))
            }

            if let gx = p["gravity_x"]?.doubleValue {
                out.gravity.append(GravitySample(ts: ts, x: gx,
                    y: p["gravity_y"]?.doubleValue ?? 0, z: p["gravity_z"]?.doubleValue ?? 0,
                    dynAccel: p["dynamic_acceleration"]?.doubleValue))
            }

            if let dyn = p["dynamic_acceleration"]?.doubleValue {
                out.dynAccel.add(dyn, threshold: dynAccelStillThresholdG)
            }

            if p["hist_version"]?.intValue == 18 {

                func slot(_ s: V18AuxSlot) -> Int? { p[s.decoderKey]?.intValue }
                let aux = V18AuxSample(
                    ts: ts,
                    recordIndex: slot(.recordIndex),
                    rrCount: slot(.rrCount),
                    cardiacFlags: slot(.cardiacFlags),
                    hrQualityFlags: slot(.hrQualityFlags),
                    heartRateAlt: slot(.heartRateAlt),
                    rrPacked: slot(.rrPacked),
                    cardiacStatus: slot(.cardiacStatus),
                    stepCadence: slot(.stepCadence),
                    statusWord: slot(.statusWord),
                    statusWord1: slot(.statusWord1),
                    statusWord2: slot(.statusWord2),
                    auxByte82: slot(.auxByte82),
                    opticalBaselineA: slot(.opticalBaselineA),
                    opticalBaselineB: slot(.opticalBaselineB),
                    opticalAmpA: slot(.opticalAmpA),
                    opticalAmpB: slot(.opticalAmpB),

                    unknownF32Bits: p[V18AuxSlot.unknownF32At113.decoderKey]?.doubleValue.map {
                        Int(Float($0).bitPattern)
                    })

                if !aux.isEmpty { out.v18Aux.append(aux) }
            }
        case "REALTIME_RAW_DATA":

            var rtTs: Int?
            if let w = wall(p["timestamp"]?.intValue) {
                if isPlausibleHistoricalUnix(w, wallNow: wallNow,
                                             sessionOldestUnix: sessionOldestUnix,
                                             sessionNewestUnix: sessionNewestUnix) { rtTs = w }
                else { droppedImplausible += 1 }
            }
            if let ts = rtTs, let bpm = p["heart_rate"]?.intValue, bpm > 0 {
                out.hr.append(HRSample(ts: ts, bpm: bpm))
            }
            if let ts = rtTs, let rrs = p["rr_intervals"]?.intArrayValue {

                for rr in rrs { out.rr.append(RRInterval(ts: ts, rrMs: rr, srcChannel: .whoop5Historical)) }
            }
        case "EVENT":

            guard let rawTs = p["event_timestamp"]?.intValue else { continue }
            let kind = p["event"]?.stringValue ?? ""
            guard let ts = correctedWall(rawTs) else {

                if DroppedRtcEvent.isRtcStateKind(kind) {
                    out.droppedRtcEvents.append(DroppedRtcEvent(kind: kind, rawTs: rawTs))
                }
                continue
            }
            if kind.hasPrefix("BATTERY_LEVEL") { appendBattery(&out, ts: ts, p: p) }
            var payload = p
            payload.removeValue(forKey: "event")
            payload.removeValue(forKey: "event_timestamp")
            out.events.append(WhoopEvent(ts: ts, kind: kind, payload: payload))
        case "COMMAND_RESPONSE":

            appendBattery(&out, ts: wallClockRef, p: p)
        default:

            if !expectedUnhandledHistoricalTypes.contains(r.typeName) {
                unhandledTypes[r.typeName, default: 0] += 1
            }
            continue
        }
    }

    out.ppgHr = PpgHr.derivePpgHr(records: ppgRecords, subLagInterp: subLagInterp)
    out.unhandledPacketTypes = unhandledTypes
    out.droppedImplausible = droppedImplausible
    out.droppedImplausibleOldestTs = droppedOldest
    out.droppedImplausibleNewestTs = droppedNewest
    return out
}

public func ppgWaveformAbsolute(baseCode: Int?, deltas: [Int]) -> [Int]? {
    guard let baseCode else { return nil }
    var out: [Int] = [baseCode]
    out.reserveCapacity(deltas.count + 1)
    var acc = baseCode
    for d in deltas {
        acc += d
        out.append(acc)
    }
    return out
}

public func isSaturatedPpgDelta(_ delta: Int) -> Bool {
    delta == Int(Int16.min) || delta == Int(Int16.max)
}

public func ppgWaveformCensusLine(windows: Int, withBase: Int, saturatedWindows: Int,
                                  baseMin: Int?, baseMax: Int?) -> String? {
    guard windows > 0 else { return nil }
    let range: String = {
        guard let baseMin, let baseMax else { return " base n/a" }
        return " base \(baseMin)..\(baseMax)"
    }()
    let note = saturatedWindows > 0 ? " (a saturated window reconstructs only approximately)" : ""
    return "Backfill: v26 optical census: \(windows) window(s), \(withBase) with a base, "
        + "\(saturatedWindows) saturated,\(range)\(note)"
}
