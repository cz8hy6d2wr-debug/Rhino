import Foundation
import WhoopProtocol
import WhoopStore
import StrandAnalytics

@MainActor
public final class FrameRouter {
    private let state: LiveState

    var onStrapSerial: ((String) -> Void)?

    var onSyncTrigger: (() -> Void)?

    var deviceId: String?

    var family: DeviceFamily = .whoop4 {

        didSet {
            rawDumpedRespCmds.removeAll(); loggedFirmwareGate = nil; deviceId = nil
            resetLinkTally()
        }
    }

    func resetLinkTally() {
        rejectTally = FrameRejectTally(); loggedRejectReasons.removeAll()
    }

    public private(set) var rejectTally = FrameRejectTally()

    private var loggedRejectReasons: Set<FrameRejectReason> = []

    private var loggedFirmwareGate: String?

    private var rawDumpedRespCmds: Set<String> = []

    public init(state: LiveState) {
        self.state = state
    }

    public func handle(frame: [UInt8]) {
        handle(parsed: parseFrame(frame, family: family), frame: frame)
    }

    public func handle(parsed: ParsedFrame, frame: [UInt8]) {
        #if DEBUG

        assert(parsed == parseFrame(frame, family: family),
               "FrameRouter.handle: threaded ParsedFrame != fresh parse (#47 parse-once invariant)")
        #endif

        guard parsed.ok else {
            noteRejectedFrame(parsed)
            return
        }

        state.noteFrameRouted()

        if state.lastFrameType != parsed.typeName {

            if TestCentre.active(.connection) {
                state.append(log: "frameTiming type=\(parsed.typeName) t=\(Int(Date().timeIntervalSince1970))s",
                             domain: .connection)
            }
            state.lastFrameType = parsed.typeName
        }

        switch parsed.typeName {
        case "REALTIME_DATA", "REALTIME_RAW_DATA":

            if let hr = parsed.parsed["heart_rate"]?.intValue, hr >= 30, hr <= 220 { state.noteReadableHeartRate() }
            if let hr = parsed.parsed["heart_rate"]?.intValue, hr >= 30, hr <= 220, state.heartRate != hr {
                state.heartRate = hr

                if TestCentre.active(.sleep) {
                    state.recordSleepLiveHr(ts: Int(Date().timeIntervalSince1970), bpm: hr)
                }
            }

            if let rr = parsed.parsed["rr_intervals"]?.intArrayValue, !rr.isEmpty {
                state.setRRIntervals(rr)
            }

        case "COMMAND_RESPONSE":
            if let pct = parsed.parsed["battery_pct"]?.doubleValue {
                state.setBattery(pct)
            }

            if let mv = parsed.parsed["battery_mV"]?.intValue {
                state.batteryMv = mv
            }

            if let fw = parsed.parsed["fw_version"]?.stringValue ?? parsed.parsed["fw_harvard"]?.stringValue,
               state.strapFirmware != fw {
                state.strapFirmware = fw

                UserDefaults.standard.set(fw, forKey: "noop.lastFirmware")
            }

            if let gate = parsed.parsed["fw_gate"]?.stringValue, loggedFirmwareGate != gate {
                loggedFirmwareGate = gate
                state.append(log: gate, domain: .connection)
            }

            if let cmd = parsed.cmdName, cmd.hasPrefix("REBOOT_STRAP") || cmd.hasPrefix("POWER_CYCLE_STRAP") {

                let r = Self.commandResultByte(in: frame, family: family)
                let rhex = r.map { String(format: "0x%02x", UInt8(truncatingIfNeeded: $0)) } ?? "none"
                let accepted = (family == .whoop5) ? (r == 1) : (r == 0)
                let verdict = r == nil ? "no result byte" : (accepted ? "accepted" : "REJECTED")
                state.append(log: "reboot: strap acked result=\(rhex) (\(verdict))")
            }

            if let cmd = parsed.cmdName, cmd.hasPrefix("SET_CLOCK") || cmd.hasPrefix("GET_CLOCK") {

                let r = Self.commandResultByte(in: frame, family: family)
                let rhex = r.map { String(format: "0x%02x", UInt8(truncatingIfNeeded: $0)) } ?? "none"
                state.append(log: "clock: \(cmd) reply byte@resultOffset=\(rhex) "
                                + "frame=\(Self.fullFrameHex(frame))",
                             domain: .connection)
            }
            if family == .whoop4, let cmd = parsed.cmdName {
                if cmd.hasPrefix("TOGGLE_GENERIC_HR_PROFILE") {

                    let r = Self.commandResultByte(in: frame, family: family)
                    let rhex = r.map { String(format: "0x%02x", UInt8(truncatingIfNeeded: $0)) } ?? "none"
                    state.append(log: "Broadcast HR: WHOOP 4 command response received "
                                 + "resultByte=\(rhex), effect not confirmed "
                                 + "frame=\(Self.fullFrameHex(frame))")
                } else if cmd.hasPrefix("GET_ADVERTISING_NAME_HARVARD") {
                    if let name = Self.advertisingName(in: frame), !name.isEmpty {
                        state.advertisingName = name
                    }
                } else if cmd.hasPrefix("SET_ADVERTISING_NAME_HARVARD") {
                    state.renameStatus = Self.renameAck(for: Self.commandResultByte(in: frame))
                } else if cmd.hasPrefix("GET_ALARM_TIME") {

                    if let epoch = Self.armedAlarmEpoch(in: frame) {

                        let raw = Self.commandResponsePayloadHex(in: frame) ?? "empty"
                        state.append(log: "Alarm: strap reports armed for \(Self.alarmLocalTime(epoch: epoch)) (epoch \(epoch)) [raw \(raw)]")

                        let d = UserDefaults.standard
                        d.set(Int(epoch), forKey: "alarm.lastReportedEpoch")

                        d.set(deviceId, forKey: "alarm.lastReportedDeviceId")
                        d.set(raw, forKey: "alarm.lastReportedRaw")
                        d.set(Date().timeIntervalSince1970, forKey: "alarm.lastReportedAt")

                        if let sent = d.object(forKey: "alarm.lastArmSentEpoch") as? Int {
                            let verdict = AlarmReadback.verdict(
                                sentEpoch: sent,
                                reportedEpoch: Int(epoch),
                                sentDeviceId: d.string(forKey: "alarm.lastArmDeviceId"),
                                reportedDeviceId: deviceId,

                                sentAt: d.object(forKey: "alarm.lastArmAt") as? Double,
                                reportedAt: Date().timeIntervalSince1970)
                            if AlarmReadback.countsAsRejection(verdict) {
                                d.set(d.integer(forKey: "alarm.rejectStreak") + 1, forKey: "alarm.rejectStreak")
                            } else if AlarmReadback.clearsRejectionStreak(verdict) {
                                d.set(0, forKey: "alarm.rejectStreak")
                            } else if verdict == .staleReadback {

                            } else if verdict == .unattributed {

                                d.set(0, forKey: "alarm.rejectStreak")
                            }
                        }
                    } else if Self.readbackReportsNoAlarm(in: frame) {

                        let raw = Self.commandResponsePayloadHex(in: frame) ?? "empty"
                        state.append(log: "Alarm: strap reports NO alarm currently stored (epoch 0) — the arm did not persist on the strap (raw \(raw))")
                    } else {
                        state.append(log: "Alarm: strap answered the alarm readback with an unrecognised payload (raw \(Self.commandResponsePayloadHex(in: frame) ?? "empty")) - layout undocumented, log-only")
                    }
                } else if cmd.hasPrefix("SET_ALARM_TIME") {

                    let r = Self.commandResultByte(in: frame)
                    let rhex = r.map { String(format: "0x%02x", UInt8(truncatingIfNeeded: $0)) } ?? "none"
                    state.append(log: "Alarm: strap answered the arm (SET_ALARM_TIME) with result=\(rhex) — log-only, 4.0 result-code meaning unverified")
                } else if cmd.hasPrefix("GET_HELLO_HARVARD") {

                    let helloPay = Self.commandResponsePayload(in: frame) ?? []

                    if let serial = Whoop4HelloSerial.decode(payload: helloPay) { onStrapSerial?(serial) }
                    if TestCentre.active(.connection) {
                        state.append(log: HelloIdentityProbe.report(payload: helloPay,
                                                                    block: "HELLO_HARVARD(35)",
                                                                    knownNameOffset: -1)
                                     + " — locate the strap serial offset (#1303)")
                    }
                }
            }

            if family == .whoop5, let cmd = parsed.cmdName,
               cmd.hasPrefix("GET_HELLO("),
               TestCentre.active(.connection),
               let pay = Self.commandResponsePayload(in: frame, family: family) {
                state.append(log: HelloIdentityProbe.report(payload: pay) + " — locate the strap serial (#1303)")
            }

            if family == .whoop5, let cmd = parsed.cmdName, cmd.hasPrefix("GET_BATTERY_PACK_INFO("),
               TestCentre.active(.connection) {
                if let info = BatteryPackInfo.decode(frame: frame) {
                    let soc = info.socPct.map { String(format: "%.1f%%", $0) } ?? "—"

                    state.append(log: "[pack] present=\(info.present) soc=\(soc) "
                                 + "serial=\(WhoopSerialIdentity.logSafe(serial: info.serial)) "
                                 + "displayable=\(info.displayable) (#1303)")
                } else {
                    state.append(log: "[pack] cmd 151 replied but did not decode — offsets may have moved")
                }
            }

            if let result = parsed.parsed["result"]?.stringValue, !result.hasPrefix("SUCCESS") {
                let cmdName = parsed.cmdName ?? "?"
                let note: String
                if let pct = parsed.parsed["battery_pct"]?.doubleValue {
                    note = " (the reply still carried a value: battery \(String(format: "%.1f", pct))%"
                         + " — the result byte on this reply is not established, see #900)"
                } else {
                    note = ""
                }
                state.append(log: "Command response: \(cmdName) → \(result)\(note)")

                if !rawDumpedRespCmds.contains(cmdName), !cmdName.hasPrefix("GET_HELLO_HARVARD") {
                    rawDumpedRespCmds.insert(cmdName)
                    state.append(log: "  raw frame (#900 — [seq][result] provenance): \(Self.fullFrameHex(frame))")
                }
            }

        case "CONSOLE_LOGS":

            appendStrapConsole(parsed)

        case "EVENT":
            if let ev = parsed.parsed["event"]?.stringValue {

                if !ev.hasPrefix("BLE_REALTIME_HR") {
                    state.lastEvent = ev
                }

                if ev.hasPrefix("DOUBLE_TAP") {
                    dispatchDoubleTapOnce(eventTimestamp: parsed.parsed["event_timestamp"]?.intValue)
                }

                onSyncTrigger?()

                if ev.hasPrefix("BLE_BONDED") {
                    state.bonded = true
                }

                if ev.hasPrefix("BATTERY_LEVEL"),
                   let ch = parsed.parsed["battery_charging"]?.intValue {

                    state.batteryLevelChargingBit(ch != 0)
                }

                if ev.hasPrefix("BATTERY_LEVEL"), let mv = parsed.parsed["battery_mV"]?.intValue {
                    state.batteryMv = mv
                }

                if ev.hasPrefix("BATTERY_LEVEL"), let pct = parsed.parsed["battery_pct"]?.doubleValue {
                    state.setBattery(pct)
                }

                if ev.hasPrefix("CHARGING_ON") {
                    state.chargeEdge(.on)
                } else if ev.hasPrefix("CHARGING_OFF") {
                    state.chargeEdge(.off)
                }

                if ev.hasPrefix("BATTERY_PACK_CONNECTED") {
                    state.chargeEdge(.packConnected)
                } else if ev.hasPrefix("BATTERY_PACK_REMOVED") {
                    state.chargeEdge(.packRemoved)
                }

                if ev.hasPrefix("WRIST_ON") {
                    handleWrist(on: true, duringSync: false)
                } else if ev.hasPrefix("WRIST_OFF") {
                    handleWrist(on: false, duringSync: false)
                } else if ev.hasPrefix("STRAP_DRIVEN_ALARM_EXECUTED") {

                    state.append(log: "Alarm: strap-driven wake fired (event 57), re-arming the next day's instant")
                    UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: "alarm.lastFiredAt")

                    state.onSmartAlarmFired?()
                }
            }

        default:
            break
        }
    }

    private static let whoop4InnerOffset = 4

    static func advertisingName(in frame: [UInt8]) -> String? {
        guard frame.count > 2 else { return nil }
        let length = Int(frame[1]) | (Int(frame[2]) << 8)
        let start = whoop4InnerOffset + 5
        guard length <= frame.count, start < length else { return nil }
        let printable = frame[start..<length].filter { $0 >= 32 && $0 < 127 }
        return String(decoding: printable, as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func commandResultByte(in frame: [UInt8], family: DeviceFamily = .whoop4) -> Int? {
        let inner = (family == .whoop5) ? 8 : whoop4InnerOffset
        let idx = inner + 4
        return idx < frame.count ? Int(frame[idx]) : nil
    }

    nonisolated static func commandResponsePayload(in frame: [UInt8],
                                                   family: DeviceFamily = .whoop4) -> [UInt8]? {
        guard frame.count > 2 else { return nil }
        let length = Int(frame[1]) | (Int(frame[2]) << 8)
        let inner = (family == .whoop5) ? 8 : whoop4InnerOffset
        let start = inner + 5
        guard length <= frame.count, start < length else { return nil }
        return Array(frame[start..<length])
    }

    nonisolated static func commandResponsePayloadHex(in frame: [UInt8],
                                                      family: DeviceFamily = .whoop4) -> String? {
        guard let payload = commandResponsePayload(in: frame, family: family), !payload.isEmpty else { return nil }
        return payload.map { String(format: "%02x", $0) }.joined(separator: " ")
    }

    nonisolated static func fullFrameHex(_ frame: [UInt8]) -> String {
        frame.map { String(format: "%02x", $0) }.joined()
    }

    nonisolated static func isPlausibleAlarmEpoch(_ epoch: UInt32) -> Bool {

        (1_500_000_000...4_102_444_800).contains(epoch)
    }

    nonisolated static func armedAlarmEpoch(in frame: [UInt8]) -> UInt32? {
        guard let payload = commandResponsePayload(in: frame) else { return nil }
        func u32le(at i: Int) -> UInt32? {
            guard payload.count >= i + 4 else { return nil }
            return UInt32(payload[i])
                | (UInt32(payload[i + 1]) << 8)
                | (UInt32(payload[i + 2]) << 16)
                | (UInt32(payload[i + 3]) << 24)
        }

        if payload.count == 11, payload.first == 0x01 {
            if let e = u32le(at: 2), isPlausibleAlarmEpoch(e) { return e }
            return nil
        }
        if payload.first == 0x01, let e = u32le(at: 1), isPlausibleAlarmEpoch(e) { return e }
        if let e = u32le(at: 0), isPlausibleAlarmEpoch(e) { return e }
        return nil
    }

    nonisolated static func readbackReportsNoAlarm(in frame: [UInt8]) -> Bool {
        guard let payload = commandResponsePayload(in: frame) else { return false }
        func u32le(at i: Int) -> UInt32? {
            guard payload.count >= i + 4 else { return nil }
            return UInt32(payload[i])
                | (UInt32(payload[i + 1]) << 8)
                | (UInt32(payload[i + 2]) << 16)
                | (UInt32(payload[i + 3]) << 24)
        }
        if payload.count == 11, payload.first == 0x01, let e = u32le(at: 2) { return e == 0 }
        if payload.first == 0x01, let e = u32le(at: 1) { return e == 0 }
        if let e = u32le(at: 0) { return e == 0 }
        return false
    }

    nonisolated static func alarmLocalTime(epoch: UInt32) -> String {
        let fmt = DateFormatter()
        fmt.dateFormat = "EEE HH:mm zzz"
        return fmt.string(from: Date(timeIntervalSince1970: TimeInterval(epoch)))
    }

    static func renameAck(for result: Int?) -> String {
        switch result {
        case 1:  return "Renamed, your strap reboots to apply the new name."
        case 0:  return "The strap rejected the rename (failure)."
        case 2:  return "Rename pending…"
        case 3:  return "This strap firmware doesn't support renaming."
        default: return "Rename sent - re-scan to confirm the new name."
        }
    }

    static let liveGestureWindowSeconds = 45

    static let lateGestureLogSeconds = 600

    func mirrorStrapConsoleIfPresent(frame: [UInt8]) {
        guard frameTypeName(frame, family: family) == "CONSOLE_LOGS" else { return }
        let parsed = parseFrame(frame, family: family)

        guard parsed.ok else { return }
        appendStrapConsole(parsed)
    }

    private func noteRejectedFrame(_ parsed: ParsedFrame) {
        let hadAdmittedClass = rejectTally.payloadCRCOKButEnvelopeRejected > 0
        let reason = rejectTally.note(parsed)
        if !hadAdmittedClass && rejectTally.payloadCRCOKButEnvelopeRejected > 0 {
            state.append(log: "Frame rejected while its payload CRC32 verified "
                         + "(reason=\(reason.rawValue), type=\(parsed.typeName), \(parsed.lenBytes) bytes) "
                         + "— the frame class that reached live state before the integrity gate.")
        }
        if TestCentre.active(.connection), loggedRejectReasons.insert(reason).inserted {
            state.append(log: "frameReject reason=\(reason.rawValue) type=\(parsed.typeName) "
                         + "bytes=\(parsed.lenBytes)", domain: .connection)
        }
    }

    func noteOffloadFrameVerdict(_ check: FrameCheck) {
        let hadAdmittedClass = rejectTally.payloadCRCOKButEnvelopeRejected > 0
        let reason = rejectTally.note(check)
        guard reason != .none else { return }
        if !hadAdmittedClass && rejectTally.payloadCRCOKButEnvelopeRejected > 0 {
            state.append(log: "Frame rejected while its payload CRC32 verified "
                         + "(reason=\(reason.rawValue), during a history offload) "
                         + "— the frame class that reached live state before the integrity gate.")
        }
        if TestCentre.active(.connection), loggedRejectReasons.insert(reason).inserted {
            state.append(log: "frameReject reason=\(reason.rawValue) offload=true", domain: .connection)
        }
    }

    func noteReassemblerDrops(_ monotonicTotal: Int) {
        rejectTally.absorbReassemblerDrops(monotonicTotal)
    }

    func noteReassemblerHeaderDrops(_ monotonicTotal: Int) {
        rejectTally.absorbReassemblerHeaderDrops(monotonicTotal)
    }

    private func appendStrapConsole(_ parsed: ParsedFrame) {
        guard parsed.typeName == "CONSOLE_LOGS",
              let txt = parsed.parsed["log"]?.stringValue, !txt.isEmpty else { return }
        state.append(log: "strap: \(String(txt.prefix(300)))")
        if let lock = FrameRouter.lockStatus(inConsole: txt), state.strapLockStatus != lock {
            state.strapLockStatus = lock
        }
    }

    nonisolated static func lockStatus(inConsole text: String) -> String? {
        guard let range = text.range(of: "Lock status updated to ") else { return nil }
        let word = text[range.upperBound...].prefix { $0.isLetter || $0 == "_" }
        return word.isEmpty ? nil : word.uppercased()
    }

    func dispatchLiveGestureIfFresh(frame: [UInt8], now: Int = Int(Date().timeIntervalSince1970)) {

        guard frameTypeName(frame, family: family) == "EVENT" else { return }
        let parsed = parseFrame(frame, family: family)

        guard parsed.ok else { return }
        guard parsed.typeName == "EVENT", let ev = parsed.parsed["event"]?.stringValue else { return }
        guard let ts = parsed.parsed["event_timestamp"]?.intValue, ts > 0 else { return }
        let age = now - ts
        guard abs(age) <= FrameRouter.liveGestureWindowSeconds else {

            if ev.hasPrefix("DOUBLE_TAP"), age > 0, age <= FrameRouter.lateGestureLogSeconds {
                state.append(log: AppModel.stamped(
                    "Double-tap (strap time \(ts)) arrived \(age) s late during a sync; "
                    + "not acted on (live window \(FrameRouter.liveGestureWindowSeconds) s)"))
            }
            return
        }
        if ev.hasPrefix("DOUBLE_TAP") {
            dispatchDoubleTapOnce(eventTimestamp: ts)
        } else if ev.hasPrefix("WRIST_ON") {
            handleWrist(on: true, duringSync: true)
        } else if ev.hasPrefix("WRIST_OFF") {
            handleWrist(on: false, duringSync: true)
        }
    }

    private func handleWrist(on: Bool, duringSync: Bool) {
        state.wristEventThisLink = on
        let changes = state.worn != on
        state.append(log: AppModel.stamped("Strap: \(on ? "WRIST_ON" : "WRIST_OFF")"
                                           + (duringSync ? " during a sync" : "")
                                           + (changes && !on ? "; live heart rate cleared" : "")))
        guard changes else { return }
        state.worn = on
        if !on { state.clearLiveHeartRate() }
        state.onWristChange?(on)
    }

    private var dispatchedDoubleTapEventTs: [Int] = []

    private static let dispatchedDoubleTapMemory = 32

    private func dispatchDoubleTapOnce(eventTimestamp ts: Int?) {
        if let ts {
            guard !dispatchedDoubleTapEventTs.contains(ts) else {

                state.append(log: AppModel.stamped(
                    "Double-tap (strap time \(ts)) not dispatched: that event was already handled"))
                return
            }

            dispatchedDoubleTapEventTs.removeAll {
                abs(ts - $0) > FrameRouter.liveGestureWindowSeconds
            }
            dispatchedDoubleTapEventTs.append(ts)
            if dispatchedDoubleTapEventTs.count > FrameRouter.dispatchedDoubleTapMemory {
                dispatchedDoubleTapEventTs.removeFirst(
                    dispatchedDoubleTapEventTs.count - FrameRouter.dispatchedDoubleTapMemory)
            }
        }
        state.onDoubleTap?()
    }
}
