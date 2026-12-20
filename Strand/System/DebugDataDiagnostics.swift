import Foundation
import StrandAnalytics
import WhoopProtocol
import WhoopStore

enum DebugDataDiagnostics {

    static let spo2CandidateAuxLimit = 200_000

    static func strapProvidesLine(hr: Bool, rr: Bool, motion: Bool, steps: Bool,
                                  deviceId: String) -> String {
        func mark(_ b: Bool) -> String { b ? "yes" : "NO" }

        return "Provides:    HR \(mark(hr)) · R-R \(mark(rr)) · motion \(mark(motion)) · steps \(mark(steps))"
            + " (\(deviceId), last 48h)"
    }

    static func funnelFallbackNote(chosenDay: String, newestDay: String) -> String {
        chosenDay == newestDay ? "" : " (NOT the latest night: \(newestDay) carried no skin temperature)"
    }

    static func strapStateLines() -> [String] {
        var lines: [String] = []
        lines.append(String(repeating: "─", count: 40))
        lines.append("Strap & data")
        let d = UserDefaults.standard

        let model = WhoopModel(rawValue: d.string(forKey: "selectedWhoopModel") ?? "")?.displayName
            ?? "unknown (never paired)"
        lines.append("Model:       \(model)")

        lines.append("Firmware:    \(d.string(forKey: "noop.lastFirmware") ?? "unknown (connect to record)")")

        let syncSec = d.double(forKey: "lastSyncedAt")
        lines.append("Last sync:   \(syncSec > 0 ? relTime(Date().timeIntervalSince1970 - syncSec) : "never")")

        let now = Date().timeIntervalSince1970
        let okAt = d.double(forKey: "sync.lastWriteOkAt")
        let stalledAt = d.double(forKey: "sync.lastWriteStalledAt")
        let restoreAt = d.double(forKey: "backup.lastRestoreAt")

        lines.append("Offload:     " + (okAt > 0
            ? "rows last landed \(relTime(now - okAt))"
            : "no history rows ever persisted (live HR/R-R are not counted here)"))
        if stalledAt > 0, stalledAt >= okAt {
            lines.append("             ⚠ history NOT persisting — last offload STALLED \(relTime(now - stalledAt)) "
                + "(if you restored a backup, fully restart the app — #57)")
        }
        if restoreAt > 0 { lines.append("Last restore: \(relTime(now - restoreAt))") }
        if let error = d.string(forKey: DataBackup.lastFailureKey) { lines.append("Backup error: \(error)") }
        #if os(iOS)

        lines.append(WidgetTelemetry.snapshot().render())
        #endif
        #if os(iOS)

        let pickEvent = d.string(forKey: "backupPicker.lastEvent") ?? "never used"
        let pickAt = d.double(forKey: "backupPicker.lastEventAt")
        lines.append("Folder picker: \(pickEvent)\(pickAt > 0 ? " (\(relTime(now - pickAt)))" : "")")
        let openFor = d.double(forKey: "backupPicker.lastOpenSeconds")
        if openFor > 0 {
            let startedIn = d.string(forKey: "backupPicker.lastStart") ?? ""
            lines.append("             open for \(String(format: "%.1f", openFor))s"
                + (startedIn.isEmpty ? "" : ", opened on \(startedIn)"))
        }
        if pickEvent == "picked" {
            let scoped = d.bool(forKey: "backupPicker.lastScopedOpen")
            let bmOk = d.bool(forKey: "backupPicker.lastBookmarkOk")
            lines.append("             scoped-access \(scoped ? "ok" : "FAILED"), bookmark \(bmOk ? "ok" : "FAILED")")
        }
        lines.append("Backup mode:  \(FolderBackup.useInternalFolder ? "NOOP's own folder (#52 fallback)" : (FolderBackup.hasFolder ? "external folder" : "none chosen"))")
        #endif
        lines.append("Timezone:    \(tzLine())")
        return lines
    }

    @MainActor static func dynamicLines(repo: Repository) async -> [String] {
        var lines = strapStateLines()

        if let presenceStore = await repo.storeHandle(),
           let present = try? await presenceStore.streamPresence(
               deviceId: repo.deviceId,
               from: Int(Date().timeIntervalSince1970) - 48 * 3600,
               to: Int(Date().timeIntervalSince1970)) {
            lines.append(strapProvidesLine(hr: present.hr, rr: present.rr,
                                           motion: present.gravity, steps: present.steps,
                                           deviceId: repo.deviceId))
        }

        let days = repo.days
        lines.append("History:     \(days.count) day rows")
        if let s = days.last(where: { ($0.totalSleepMin ?? 0) > 0 }) {
            lines.append("Last sleep:  \(s.day) · \(Int(s.totalSleepMin ?? 0)) min")
        } else { lines.append("Last sleep:  none") }
        if let r = days.last(where: { $0.recovery != nil }) {
            lines.append("Last recov.: \(r.day) · \(Int(r.recovery ?? 0))%")
        } else { lines.append("Last recov.: none") }

        var clockPeripheralId: String?
        var clockPairedCount = 1
        if let invStore = await repo.storeHandle() {
            let invRegistry = DeviceRegistryStore(dbQueue: invStore.registryWriter)

            let invDevices = (try? invRegistry.all()) ?? []
            let invRows = invDevices.map {

                InventoryRow(id: $0.id, brand: $0.brand, model: $0.model,
                             status: $0.status.rawValue, lastSeenAt: $0.lastSeenAt,
                             firmware: FirmwareAttribution.resolve(
                                 live: nil,
                                 perDevice: FirmwareAttribution.prefKey(peripheralId: $0.peripheralId)
                                     .flatMap { UserDefaults.standard.string(forKey: $0) },
                                 legacyGlobal: UserDefaults.standard.string(forKey: "noop.lastFirmware"),
                                 pairedCount: invDevices.count))
            }
            let invActive = (try? invRegistry.activeDeviceId()) ?? nil
            clockPeripheralId = invDevices.first { $0.id == invActive }?.peripheralId
            clockPairedCount = max(1, invDevices.count)
            lines.append(contentsOf: deviceInventoryLines(rows: invRows,
                                                          activeId: invActive,
                                                          nowSec: Int(Date().timeIntervalSince1970),
                                                          relTime: { relTime($0) }))
        }

        lines += await workoutSourceLines(repo: repo)
        lines += await dailyDataLines(repo: repo)
        lines += alarmLines(activePeripheralId: clockPeripheralId, pairedCount: clockPairedCount)

        lines.append(String(repeating: "─", count: 40))
        lines.append("Analytics funnels (latest night, best-effort)")
        let nowSec = Int(Date().timeIntervalSince1970)
        guard let store = await repo.storeHandle() else {
            lines.append("(on-device store not open yet)")
            return lines
        }
        let did = repo.deviceId

        var recent = await repo.sleepSessions(from: nowSec - 14 * 86400, to: nowSec, limit: 200)
        if recent.isEmpty {

            recent = await repo.computedSleepSessions(from: nowSec - 14 * 86400, to: nowSec, limit: 200)
        }

        recent.sort { $0.startTs < $1.startTs }
        guard let newest = recent.last else {
            lines.append("(no sleep session in the last 14 days to analyze)")
            return lines
        }
        var cs = newest
        var skin: [SkinTempSample] = []
        for s in recent.reversed() {
            let sk = (try? await store.skinTempSamples(deviceId: did, from: s.startTs, to: s.endTs, limit: 200_000)) ?? []
            if !sk.isEmpty { cs = s; skin = sk; break }
        }
        let grav = (try? await store.gravitySamples(deviceId: did, from: cs.startTs, to: cs.endTs, limit: 200_000)) ?? []
        let hr = await repo.hrSamples(from: cs.startTs, to: cs.endTs, limit: 200_000)

        let rr = (try? await store.rawRrIntervals(deviceId: did, from: cs.startTs, to: cs.endTs, limit: 200_000)) ?? []
        let resp = (try? await store.respSamples(deviceId: did, from: cs.startTs, to: cs.endTs, limit: 200_000)) ?? []
        lines.append("Night \(dayStamp(cs.startTs))"
                     + funnelFallbackNote(chosenDay: dayStamp(cs.startTs),
                                          newestDay: dayStamp(newest.startTs))
                     + ": grav=\(grav.count) hr=\(hr.count) rr=\(rr.count) resp=\(resp.count) skin=\(skin.count)")
        if grav.isEmpty && hr.isEmpty {

            let elsewhere = ((try? await store.rawSampleCountsByDevice(from: cs.startTs, to: cs.endTs)) ?? [])
                .filter { $0.0 != did }

            let otherStraps = Set(
                ((try? DeviceRegistryStore(dbQueue: store.registryWriter).all()) ?? [])
                    .filter { $0.status != .archived && $0.id != did }
                    .map(\.id))
            lines.append(orphanedSamplesLine(activeId: did, othersWithSamples: elsewhere,
                                             otherLiveStrapIds: otherStraps))
            return lines
        }
        if let rem = SleepStager.remFunnelDiagnostic(start: cs.startTs, end: cs.endTs, grav: grav, hr: hr, rr: rr, resp: resp) {

            let screenStager = PuffinExperiment.experimentalSleepV2Enabled ? "V2" : "V1"
            var summary = rem.summary + " · funnel replays V1; screen staged by \(screenStager)"
            if screenStager != "V1" {
                summary += " — totals can differ"
            }
            lines.append(summary)
        } else {
            lines.append("REM funnel: insufficient motion data (<2 gravity samples)")
        }
        let det = SleepSession(start: cs.startTs, end: cs.endTs, efficiency: cs.efficiency ?? 0,
                               stages: [], restingHR: cs.restingHr, avgHRV: cs.avgHrv)

        let family: DeviceFamily =
            WhoopModel(rawValue: UserDefaults.standard.string(forKey: "selectedWhoopModel") ?? "") == .whoop5mg
            ? .whoop5 : .whoop4

        var devAnchor: Double?
        if family == .whoop4 {
            let windowSkin = (try? await store.skinTempSamples(deviceId: did, from: nowSec - 14 * 86400,
                                                               to: nowSec, limit: 200_000)) ?? []
            devAnchor = Whoop4SkinTemp.deviceAnchorRaw(windowSkin.map { $0.raw })
        }
        lines.append(AnalyticsEngine.skinTempFunnel([det], hr: hr, skinTemp: skin,
                                                    family: family, anchorRaw: devAnchor).summary)

        let auxRead = try? await store.v18AuxSamples(deviceId: did, from: cs.startTs, to: cs.endTs,
                                                     limit: spo2CandidateAuxLimit)
        if auxRead == nil {
            lines.append("SpO₂ candidate @82: could not read the aux stream for this night — "
                         + "a read failure, NOT an absence of readings.")
        } else if let cand = AnalyticsEngine.nightlySpo2CandidateMean([det], aux: auxRead ?? []) {
            lines.append("SpO₂ candidate @82 (5/MG): mean \(cand.mean) over \(cand.samples) in-band readings "
                         + "— UNVERIFIED, compare against the WHOOP app's figure for this night (#103).")
        } else if family == .whoop5 {
            lines.append("SpO₂ candidate @82 (5/MG): no in-band readings inside this night's span.")
        } else {
            lines.append("SpO₂ candidate @82: not carried by a WHOOP 4.0 (raw red/IR ADC only).")
        }
        return lines
    }

    @MainActor static func workoutSourceLines(repo: Repository) async -> [String] {
        var lines: [String] = []
        lines.append(String(repeating: "─", count: 40))
        lines.append("Workouts by source")
        let did = repo.deviceId
        lines.append("Active deviceId: \(did)\(did == "my-whoop" ? "" : "  (imports + spine under my-whoop)")")
        guard let store = await repo.storeHandle() else {
            lines.append("(on-device store not open yet)")
            return lines
        }
        let nowSec = Int(Date().timeIntervalSince1970)
        var seen = Set<String>()
        let ids = [did, "my-whoop", "\(did)-noop", "my-whoop-noop",
                   "activity-file", "lifting", "apple-health", "health-connect"].filter { seen.insert($0).inserted }
        var parts: [String] = []
        var latestTs = -1
        var latestDesc = ""
        for id in ids {
            let rows = (try? await store.workouts(deviceId: id, from: 0, to: nowSec, limit: 100_000)) ?? []
            parts.append("\(id)=\(rows.count)")
            if let m = rows.max(by: { $0.startTs < $1.startTs }), m.startTs > latestTs {
                latestTs = m.startTs
                latestDesc = "\(dayStamp(m.startTs)) · \(m.sport) (\(m.source))"
            }
        }
        lines.append("Stored: " + parts.joined(separator: "  "))
        lines.append(latestTs >= 0 ? "Latest: \(latestDesc)" : "Latest: none")
        return lines
    }

    @MainActor static func dailyDataLines(repo: Repository) async -> [String] {
        var lines: [String] = []
        lines.append(String(repeating: "─", count: 40))
        lines.append("Daily data by source")
        let did = repo.deviceId
        guard let store = await repo.storeHandle() else {
            lines.append("(on-device store not open yet)")
            return lines
        }
        var seen = Set<String>()
        let ids = [did, "my-whoop", "\(did)-noop", "my-whoop-noop",
                   "apple-health", "health-connect"].filter { seen.insert($0).inserted }
        var parts: [String] = []
        var spine: [DailyMetric] = []
        var activeRows: [DailyMetric] = []
        var computedActive: [DailyMetric] = []
        var computedSpine: [DailyMetric] = []
        for id in ids {
            let rows = (try? await store.dailyMetrics(deviceId: id, from: "0000-01-01", to: "9999-12-31")) ?? []
            parts.append("\(id)=\(rows.count)")
            if id == "my-whoop" { spine = rows }
            if id == did { activeRows = rows }
            if id == "\(did)-noop" { computedActive = rows }
            if id == "my-whoop-noop" { computedSpine = rows }
        }
        lines.append("Days: " + parts.joined(separator: "  "))

        func recentLine(_ rows: [DailyMetric], id: String) -> String? {
            let recent = Array(rows.suffix(7))
            guard !recent.isEmpty else { return nil }
            let n = recent.count
            let span = (recent.first?.day ?? "?") + "…" + (recent.last?.day ?? "?")
            return "Recent \(n) rows (\(id), \(span)): "
                + "sleep=\(recent.filter { ($0.totalSleepMin ?? 0) > 0 }.count)/\(n)  "
                + "recovery=\(recent.filter { $0.recovery != nil }.count)/\(n)  "
                + "steps=\(recent.filter { $0.steps != nil }.count)/\(n)  "
                + "kcal=\(recent.filter { $0.activeKcalEst != nil }.count)/\(n)"
        }
        var emitted = false
        if let l = recentLine(activeRows, id: did) { lines.append(l); emitted = true }
        if did != "my-whoop", let l = recentLine(spine, id: "my-whoop") { lines.append(l); emitted = true }

        if let l = recentLine(computedActive, id: "\(did)-noop") { lines.append(l); emitted = true }
        if did != "my-whoop", let l = recentLine(computedSpine, id: "my-whoop-noop") { lines.append(l); emitted = true }
        if !emitted {
            lines.append("Recent: no day rows")
        }
        if let dv = await repo.dataVolumeSnapshot() {
            lines.append("Volume: rawRows=\(dv.dbRows)  importedDays=\(dv.importedDays)  workouts=\(dv.workouts)")
        }
        return lines
    }

    static func alarmLines(activePeripheralId: String? = nil, pairedCount: Int = 1) -> [String] {
        var lines: [String] = []
        lines.append(String(repeating: "─", count: 40))
        lines.append("Alarm")
        let d = UserDefaults.standard
        let on = d.bool(forKey: "behavior.smartAlarmEnabled")
        let mins = (d.object(forKey: "behavior.smartAlarmMinutes") as? Int) ?? 7 * 60
        lines.append("Enabled: \(on ? "yes" : "no") · set \(String(format: "%02d:%02d", mins / 60, mins % 60))")

        switch WhoopModel(rawValue: d.string(forKey: "selectedWhoopModel") ?? "") {
        case .whoop5mg:

            lines.append("Model: \(WhoopModel.whoop5mg.displayName) · Protocol probes (Test Centre): "
                         + (PuffinExperiment.isEnabled ? "on" : "off → firmware alarm NOT armed"))
        case .whoop4:
            lines.append("Model: \(WhoopModel.whoop4.displayName)")
        case nil:
            lines.append("Model: unknown (family not yet detected)")
        }

        let attributedNewest = LastSyncAttribution.resolveStrapClockTs(
            perDevice: LastSyncAttribution.strapClockPrefKey(peripheralId: activePeripheralId)
                .flatMap { d.object(forKey: $0) as? Int },
            legacyGlobal: d.object(forKey: "strap.newestRecordTs") as? Int,
            pairedCount: pairedCount)
        if attributedNewest == nil, pairedCount > 1 {

            lines.append("Strap clock: not known for this strap (no range reply recorded against it; the "
                         + "legacy shared reading is not attributable with \(pairedCount) straps paired)")
        }
        if let newest = attributedNewest, newest > 0 {
            let behind = Int(Date().timeIntervalSince1970) - newest
            if behind > 3 * 86400 {
                lines.append("Strap clock: \(behind / 86400)d behind wall (reset/stale — alarm unreliable; recent sleep may be filed ~\(behind / 86400)d in the past, #67)")
            } else if behind < -3 * 86400 {
                lines.append("Strap clock: \(-behind / 86400)d AHEAD of wall (future-dated — alarm unreliable; recent sleep may be misdated, #67)")
            } else {

                lines.append("Strap clock: OK (from record timestamps, not the alarm readback)")
            }
        }
        if let sent = d.object(forKey: "alarm.lastArmSentEpoch") as? Int {

            var line = "Last arm: for \(alarmStamp(sent))"
            let armedAt = d.object(forKey: "alarm.lastArmAt") as? Double
            if let armedAt {
                line += " · sent \(relTime(Date().timeIntervalSince1970 - armedAt))"
            }
            if !d.bool(forKey: "alarm.lastArmConnected") { line += " · strap NOT connected (queued)" }

            if let skew = d.object(forKey: "alarm.lastArmClockSkew") as? Int, abs(skew) > 3600 {
                let mag = abs(skew) >= 86400 ? "\(skew / 86400)d" : "\(skew / 3600)h"
                line += " · strap clock at arm \(skew > 0 ? "+" : "")\(mag)"
            }

            if let hr = d.object(forKey: "alarm.lastArmHeartRate") as? Int {
                line += " · HR \(hr) bpm at arm"
            }
            lines.append(line)
            if let reported = d.object(forKey: "alarm.lastReportedEpoch") as? Int {

                let readAt = d.object(forKey: "alarm.lastReportedAt") as? Double
                let verdict = AlarmReadback.verdict(
                    sentEpoch: sent,
                    reportedEpoch: reported,
                    sentDeviceId: d.string(forKey: "alarm.lastArmDeviceId"),
                    reportedDeviceId: d.string(forKey: "alarm.lastReportedDeviceId"),
                    sentAt: armedAt,
                    reportedAt: readAt)
                var rline = "Strap reports: \(alarmStamp(reported))" + AlarmReadback.suffix(verdict)

                if let readAt { rline += " · read \(relTime(Date().timeIntervalSince1970 - readAt))" }

                let streak = d.integer(forKey: "alarm.rejectStreak")
                if streak >= 2 { rline += " · \(streak) in a row (register likely needs a reset, #34)" }
                lines.append(rline)

                let reportedRaw = d.string(forKey: "alarm.lastReportedRaw")?
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if let reportedRaw, !reportedRaw.isEmpty {
                    lines.append("Readback frame: \(reportedRaw)")
                } else {
                    lines.append("Readback frame: not stored (this readback predates the frame capture, or "
                        + "the write failed), so a genuinely-stored stale alarm cannot be told from a "
                        + "misdecode of a fixed response field here")
                }
            } else {
                lines.append("Strap reports: (no readback)")
            }
        } else {
            lines.append("Last arm: never")
        }

        if let firedAt = d.object(forKey: "alarm.lastFiredAt") as? Double {
            lines.append("Last fired: \(relTime(Date().timeIntervalSince1970 - firedAt))")
        } else {
            lines.append("Last fired: never observed")
        }
        return lines
    }

    private static func alarmStamp(_ epochSec: Int) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH:mm"
        return f.string(from: Date(timeIntervalSince1970: TimeInterval(epochSec)))
    }

    private static func relTime(_ deltaSec: Double) -> String {
        if deltaSec < 60 { return "just now" }
        let min = Int(deltaSec / 60)
        switch true {
        case min < 60:   return "\(min)m ago"
        case min < 1440: return "\(min / 60)h \(min % 60)m ago"
        default:         return "\(min / 1440)d ago"
        }
    }

    private static func tzLine() -> String {
        let tz = TimeZone.current
        let offMin = tz.secondsFromGMT() / 60
        let a = abs(offMin)
        return "\(tz.identifier) (UTC\(offMin >= 0 ? "+" : "-")\(a / 60):\(String(format: "%02d", a % 60)))"
    }

    private static func dayStamp(_ epochSec: Int) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: Date(timeIntervalSince1970: TimeInterval(epochSec)))
    }

    static func orphanedSamplesLine(activeId: String, othersWithSamples: [(String, Int)],
                                    otherLiveStrapIds: Set<String> = []) -> String {
        if othersWithSamples.isEmpty {
            return "(no raw biometric samples under '\(activeId)' for this night — expected on a freshly "
                + "re-added strap; reconnect + let a history sync run, then re-export)"
        }
        let ownedByAnotherStrap = othersWithSamples.filter { otherLiveStrapIds.contains($0.0) }
        if !ownedByAnotherStrap.isEmpty {
            let who = ownedByAnotherStrap.sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.0 < $1.0 }
                .map { "'\($0.0)' (\($0.1) rows)" }
                .joined(separator: ", ")
            return "(no raw biometric samples under the ACTIVE id '\(activeId)' for this night — they are "
                + "under \(who), another registered strap. If you wore THAT strap this night, this is expected "
                + "and the dayOwner line for this date names the owner. If you wore BOTH, the active strap "
                + "banked nothing for this night and its sync is what to check, not this line.)"
        }

        let named = othersWithSamples.sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.0 < $1.0 }
            .map { "'\($0.0)' (\($0.1) rows)" }
            .joined(separator: ", ")
        return "(no raw biometric samples under the ACTIVE id '\(activeId)' for this night — they are under "
            + "\(named) instead. The history spine and the raw stream are on different device ids (#1193); this "
            + "is NOT a fresh re-add, the samples exist and are not being read.)"
    }
}
