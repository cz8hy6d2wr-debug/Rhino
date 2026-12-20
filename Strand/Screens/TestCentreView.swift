import SwiftUI
import StrandDesign
import StrandAnalytics
import StrandImport
import OuraProtocol
import PolarProtocol
import WhoopStore
import WhoopProtocol

struct TestCentreView: View {
    @Environment(AppModel.self) var model
    @EnvironmentObject var live: LiveState

    @StateObject private var report = TestCentreReport()

    @State private var refreshToken = 0

    @State private var showRecalibrateConfirm = false
    @State private var infoTitle = ""
    @State private var infoMessage = ""
    @State private var showInfo = false

    @State private var skinTempBackfillRunning = false
    @State private var skinTempBackfillStatus: String?

    @State private var debugExportOn = ScheduledDebugExport.isEnabled
    @State private var debugExportMinutes = ScheduledDebugExport.timeMinutes

    @State private var debugExportKeep = ScheduledDebugExport.keepCount
    @State private var showClearExportsConfirm = false

    @AppStorage(PuffinExperiment.defaultsKey) private var puffinExperiments = false
    @AppStorage(PuffinFrameRecorder.enabledKey) private var puffinCapture = false
    @AppStorage(PuffinExperiment.deepDataKey) private var deepDataEnabled = false
    @AppStorage(PuffinExperiment.broadcastHrKey) private var broadcastHrEnabled = false
    @AppStorage(PuffinExperiment.ecgRawDataKey) private var ecgRawDataEnabled = false

    @AppStorage("selectedWhoopModel") private var selectedWhoopModelRaw = WhoopModel.whoop4.rawValue

    @AppStorage(AppModel.polarDebugLoggingKey) private var polarDebugLogging = false

    private var polarIdentity: String? {
        let name = model.deviceRegistry?.devices.first { PolarModel.isPolar(advertisedName: $0.model) }?.model
        return PolarModel.debugIdentification(advertisedName: name)
    }

    @AppStorage(AppModel.ouraOnsetKeyingKey) private var ouraOnsetKeying = false

    @AppStorage(AppModel.ouraNotifyMaskFullKey) private var ouraNotifyMaskFull = false
    private var ouraPaired: Bool { model.deviceRegistry?.devices.contains { $0.brand == "Oura" } ?? false }

    @Environment(ProfileStore.self) var profile

    @State private var userInfoField: OuraUserInfoField = .height
    @State private var userInfoValueText = ""
    @State private var userInfoRawHex = ""
    @State private var showUserInfoConfirm = false

    private var userInfoValueBytes: [UInt8]? {
        if userInfoField == .dateOfBirth {
            let cleaned = userInfoRawHex.filter { !$0.isWhitespace }
            guard cleaned.count == userInfoField.valueByteCount * 2 else { return nil }
            var out: [UInt8] = []
            var idx = cleaned.startIndex
            while idx < cleaned.endIndex {
                let next = cleaned.index(idx, offsetBy: 2)
                guard let b = UInt8(cleaned[idx..<next], radix: 16) else { return nil }
                out.append(b); idx = next
            }
            return out
        }
        guard let n = UInt32(userInfoValueText.trimmingCharacters(in: .whitespaces)) else { return nil }
        return try? OuraUserInfoWrite.encodeLE(n, width: userInfoField.valueByteCount)
    }

    private var userInfoFramePreview: String {
        guard let v = userInfoValueBytes, let cmd = try? OuraUserInfoWrite.command(userInfoField, value: v) else {
            return "enter a value"
        }
        return cmd.bytes.map { String(format: "%02x", $0) }.joined()
    }

    private func prefillUserInfoValue() {
        switch userInfoField {
        case .height: userInfoValueText = String(Int(profile.heightCm.rounded()))
        case .weight: userInfoValueText = String(Int(profile.weightKg.rounded()))
        case .gender: userInfoValueText = String(OuraUserInfoWrite.genderCode(forSex: profile.sex))
        case .unit:   userInfoValueText = "0"
        case .dateOfBirth: userInfoValueText = ""
        }
    }

    private struct PendingFeatureWrite: Identifiable {
        let feature: UInt8
        let mode: UInt8
        var id: String { "\(feature)-\(mode)" }
        var framePreview: String {
            OuraCommands.setFeatureMode(feature, mode: mode).bytes.map { String(format: "%02x", $0) }.joined()
        }
    }
    @State private var pendingFeatureWrite: PendingFeatureWrite?

    @AppStorage(PuffinExperiment.ppgHrSubLagInterpKey) private var ppgHrSubLagInterpEnabled = false
    @AppStorage(PuffinExperiment.hrvReadinessKey) private var hrvReadinessEnabled = false

    private var is5MG: Bool { selectedWhoopModelRaw == WhoopModel.whoop5mg.rawValue }

    static let masterReportMode = TestMode(
        domain: .master, title: String(localized: "Bug report"), blurb: "", icon: "ladybug", priority: .high,
        captures: [], questionnaire: [], liveReadout: [],
        capture: .toggle, includesScreenshot: false, requires5MG: false)

    var body: some View {
        ScreenScaffold(title: "Test Centre",
                       subtitle: "Turn on a test for the thing that's wrong, wear the strap, then tap Report. All on \(Platform.deviceNounPhrase).") {
            VStack(alignment: .leading, spacing: NoopMetrics.sectionSpacing) {
                domainModesCard.staggeredAppear(index: 0)
                diagnosticToolsCard.staggeredAppear(index: 1)
                if is5MG { rawDataCollectorCard.staggeredAppear(index: 2) }
                if is5MG { fiveMGProtocolDiagnosticsCard.staggeredAppear(index: 3) }
                if ouraPaired { ouraCard.staggeredAppear(index: 2) }
                exportCard.staggeredAppear(index: 2)
                experimentalAlgorithmsCard.staggeredAppear(index: 3)
            }
        }
        .id(refreshToken)
        .onAppear {
            refreshToken &+= 1
            ScheduledDebugExport.activateIfEnabled()
        }
        .sheet(item: $report.pending) { _ in
            ReportReviewSheet(report: report)
        }
        .confirmationDialog("Recalibrate your Charge baseline?",
                            isPresented: $showRecalibrateConfirm, titleVisibility: .visible) {
            Button("Recalibrate") { recalibrateCharge() }
            Button("Cancel", role: .cancel) { }
        } message: {
            Text("This restarts the roughly 4-night build-up for Charge and your HRV baseline. Your history stays.")
        }
        .confirmationDialog("Clear scheduled exports?",
                            isPresented: $showClearExportsConfirm, titleVisibility: .visible) {
            Button("Clear", role: .destructive) { clearScheduledExports() }
            Button("Cancel", role: .cancel) { }
        } message: {
            Text("This deletes every scheduled strap-log and raw-capture file NOOP has saved. This can't be undone.")
        }
        .alert(infoTitle, isPresented: $showInfo) {
            Button("OK", role: .cancel) { }
        } message: {
            Text(infoMessage)
        }
    }

    @ViewBuilder private var domainModesCard: some View {
        NoopCard {
            VStack(alignment: .leading, spacing: NoopMetrics.space3) {
                Text("TEST MODES")
                    .font(StrandFont.overline).tracking(StrandFont.overlineTracking)
                    .foregroundStyle(StrandPalette.textSecondary)
                Text("Each test logs extra detail for one part of the app while you wear the strap, then bundles it for a bug report.")
                    .font(StrandFont.caption).foregroundStyle(StrandPalette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                let modes = TestCentreLayout.visibleModes(is5MG: is5MG)
                ForEach(Array(modes.enumerated()), id: \.element.id) { idx, mode in
                    if idx > 0 { Divider().overlay(StrandPalette.hairline) }
                    TestModeRow(mode: mode, report: report)
                }
            }
        }
    }

    @ViewBuilder private var rawDataCollectorCard: some View {
        NoopCard {
            VStack(alignment: .leading, spacing: NoopMetrics.space3) {
                Text("5/MG RAW DATA COLLECTOR")
                    .font(StrandFont.overline).tracking(StrandFont.overlineTracking)
                    .foregroundStyle(StrandPalette.textSecondary)
                Text("Record, review, export, and delete bounded 100 Hz motion sessions. Normal sync is unchanged.")
                    .font(StrandFont.caption).foregroundStyle(StrandPalette.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
                NavigationLink {
                    RawDataCollectorView()
                } label: {
                    Label("Open raw-data collector", systemImage: "waveform.path.ecg")
                }
                .buttonStyle(NoopButtonStyle(.primary, fullWidth: true))
                Text(live.connected ? "WHOOP 5/MG connected." : "Connect your WHOOP 5/MG to start a raw-data session.")
                    .font(StrandFont.caption)
                    .foregroundStyle(live.connected ? StrandPalette.textSecondary : StrandPalette.statusWarning)
            }
        }
    }

    @ViewBuilder private var fiveMGProtocolDiagnosticsCard: some View {
        NoopCard {
            VStack(alignment: .leading, spacing: NoopMetrics.space3) {
                Text("5/MG PROTOCOL DIAGNOSTICS")
                    .font(StrandFont.overline).tracking(StrandFont.overlineTracking)
                    .foregroundStyle(StrandPalette.textSecondary)
                Text("Developer tools for unmapped protocol features. None of these are required for normal WHOOP 5/MG recording, history sync, or the bounded Raw Data Collector.")
                    .font(StrandFont.caption).foregroundStyle(StrandPalette.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)

                Toggle("Protocol probes", isOn: $puffinExperiments)
                    .toggleStyle(.switch).tint(StrandPalette.accent)
                Text("Sends experimental protocol queries and records replies in the strap log. Also enables the experimental 5/MG strap alarm.")
                    .font(StrandFont.caption).foregroundStyle(StrandPalette.textTertiary)

                Divider().overlay(StrandPalette.hairline)
                Toggle("Broadcast heart rate from the strap", isOn: $broadcastHrEnabled)
                    .toggleStyle(.switch).tint(StrandPalette.accent)
                    .onChangeCompat(of: broadcastHrEnabled) { model.ble.setBroadcastHr($0) }
                Text("Writes the reversible 5/MG advertising flag for Garmin, Zwift, and compatible gym equipment.")
                    .font(StrandFont.caption).foregroundStyle(StrandPalette.textTertiary)

                Divider().overlay(StrandPalette.hairline)
                Toggle("Legacy R22 feature-flag experiment", isOn: $deepDataEnabled)
                    .toggleStyle(.switch).tint(StrandPalette.accent)
                Text("The strap accepts these writes, but NOOP has not observed them enabling a separate live stream. This is not the Raw Data Collector.")
                    .font(StrandFont.caption).foregroundStyle(StrandPalette.textTertiary)
                if deepDataEnabled {
                    NoopButton("Send legacy R22 enable sequence", systemImage: "bolt.badge.automatic", kind: .secondary) {
                        model.ble.enableWhoop5DeepData()
                    }
                    .disabled(!live.encryptedBond || !live.worn)
                }
                NoopButton("Clear legacy R22 flags on strap", systemImage: "bolt.slash", kind: .secondary) {
                    model.ble.disableWhoop5DeepData()
                }
                .disabled(!live.encryptedBond || live.r22DisableReport == BLEManager.deviceConfigProbeWaiting)
                if let result = live.r22DisableReport {
                    Text(result).font(StrandFont.caption).foregroundStyle(StrandPalette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Divider().overlay(StrandPalette.hairline)
                Toggle("WHOOP MG ECG raw-data gate", isOn: $ecgRawDataEnabled)
                    .toggleStyle(.switch).tint(StrandPalette.accent)
                Text("MG-only protocol instrumentation, not a medical ECG feature.")
                    .font(StrandFont.caption).foregroundStyle(StrandPalette.textTertiary)
                if ecgRawDataEnabled {
                    HStack(spacing: NoopMetrics.space3) {
                        NoopButton("Gate on", systemImage: "waveform.path.ecg", kind: .secondary) {
                            model.ble.setEcgRawDataGate(true)
                        }
                        NoopButton("Gate off", systemImage: "arrow.uturn.backward", kind: .secondary) {
                            model.ble.setEcgRawDataGate(false)
                        }
                    }
                    .disabled(!live.encryptedBond || live.whoop5Variant != Whoop5Variant.mg.label)
                    if let result = live.ecgRawDataGate {
                        Text(result.summary).font(StrandFont.caption).foregroundStyle(StrandPalette.textSecondary)
                    }
                }

                Divider().overlay(StrandPalette.hairline)
                Toggle("Passive history/protocol trace", isOn: $puffinCapture)
                    .toggleStyle(.switch).tint(StrandPalette.accent)
                Text("Records frames that already arrive. It does not start sensors and can create large files. Use the export section below to save the trace with its strap log.")
                    .font(StrandFont.caption).foregroundStyle(StrandPalette.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    @ViewBuilder private var diagnosticToolsCard: some View {
        NoopCard {
            VStack(alignment: .leading, spacing: NoopMetrics.space3) {
                Text("DIAGNOSTIC TOOLS")
                    .font(StrandFont.overline).tracking(StrandFont.overlineTracking)
                    .foregroundStyle(StrandPalette.textSecondary)

                HStack(spacing: 12) {
                    Text("STRAP LOG").font(StrandFont.overline).tracking(StrandFont.overlineTracking)
                        .foregroundStyle(StrandPalette.textSecondary)
                    Spacer()
                    Button("Copy") { PlatformPasteboard.copy(live.exportableLogText()) }
                        .buttonStyle(.plain).font(StrandFont.mono).foregroundStyle(StrandPalette.accent)
                    Button("Save…") {
                        Task {
                            let extra = await DebugDataDiagnostics.dynamicLines(repo: model.repo)
                            FileExport.exportText(live.exportableLogText(extraHeaderLines: extra),
                                                  suggestedName: FileExport.timestampedName("noop-strap-log", ext: "txt"))
                        }
                    }
                    .buttonStyle(.plain).font(StrandFont.mono).foregroundStyle(StrandPalette.accent)
                }
                Text("Grab this when you report a bug. It tells me what the app saw.")
                    .font(StrandFont.caption).foregroundStyle(StrandPalette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)

                Divider().overlay(StrandPalette.hairline)

                NoopButton("Recalibrate Charge baseline", systemImage: "arrow.triangle.2.circlepath", kind: .secondary) {
                    showRecalibrateConfirm = true
                }
                Text("Re-anchors every baseline that feeds Charge to your recent nights. No stored day is deleted.")
                    .font(StrandFont.caption).foregroundStyle(StrandPalette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)

                Divider().overlay(StrandPalette.hairline)

                NoopButton("Backfill skin-temp absolutes", systemImage: "thermometer.medium",
                           kind: .secondary) {
                    runSkinTempBackfill()
                }
                .disabled(skinTempBackfillRunning)
                Text("Re-derives the absolute °C for nights the 21-night rescore window never reaches, using the same funnel as the scoring pass. Fill-only: it never overwrites a measured value. Watch the strap log for the result.")
                    .font(StrandFont.caption).foregroundStyle(StrandPalette.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
                if let status = skinTempBackfillStatus {
                    Text(status)
                        .font(StrandFont.caption).foregroundStyle(StrandPalette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Divider().overlay(StrandPalette.hairline)

                NoopButton("Copy environment dump", systemImage: "info.circle", kind: .secondary) {
                    PlatformPasteboard.copy(live.exportableLogText())
                }

                if let identity = polarIdentity {
                    Divider().overlay(StrandPalette.hairline)
                    Toggle(isOn: $polarDebugLogging) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Polar debug logging").font(StrandFont.body)
                            Text("\(identity). Logs this to the strap log on each connect, so a Polar bug report shows the model NOOP resolved your strap to.")
                                .font(StrandFont.caption).foregroundStyle(StrandPalette.textTertiary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .tint(StrandPalette.accent)
                }
            }
        }
    }

    @ViewBuilder private var ouraCard: some View {
        NoopCard {
            VStack(alignment: .leading, spacing: NoopMetrics.space3) {
                Text("OURA")
                    .font(StrandFont.overline).tracking(StrandFont.overlineTracking)
                    .foregroundStyle(StrandPalette.textSecondary)

                Toggle(isOn: $ouraOnsetKeying) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Oura onset keying (experimental)").font(StrandFont.body)
                        Text("Keys each Oura sleep night on its stable 0x49 onset and suppresses duplicate re-serves at the source, instead of the shipped end-anchored persist (#1284). Off by default — a hardware-validation toggle. Watch the strap log for \u{201C}onset-key(#1284)\u{201D} lines.")
                            .font(StrandFont.caption).foregroundStyle(StrandPalette.textTertiary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .tint(StrandPalette.accent)

                Toggle(isOn: $ouraNotifyMaskFull) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Oura notification mask ff (experimental)").font(StrandFont.body)
                        Text("Sends the official app\u{2019}s SetNotification mask (1c 01 ff) instead of NOOP\u{2019}s 3f at the next connect. The ring packs ~10 packets per notification for the official app and one for NOOP (9\u{00D7} slower drains); this is the first candidate switch. Off by default; the next connect after turning it off is back on 3f. Watch the strap log for \u{201C}-> notify_all(ff)\u{201D} and compare notification sizes in the raw capture.")
                            .font(StrandFont.caption).foregroundStyle(StrandPalette.textTertiary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .tint(StrandPalette.accent)

                Divider().overlay(StrandPalette.hairline)
                ouraUserInfoWriteBlock

                Divider().overlay(StrandPalette.hairline)
                ouraEnableFeatureBlock
            }
        }
    }

    @ViewBuilder
    private var ouraUserInfoWriteBlock: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Oura user-info write (experimental)").font(StrandFont.body)
            Text("Writes one 0x20 user-info field to the ring and logs what comes back. The ring reports 0x5c as firmware defaults (40 y, 75 kg, sex unset, 176 cm) even though your Oura app profile is correct, and the Oura app never writes it. Whether 0x20 lands in 0x5c is UNKNOWN, and so is the value encoding: try 175 for cm, then 1750 for mm. Age has no setter, only date-of-birth, whose 9-byte layout is unknown, so it is raw hex only. Tested only on Gen 3 so far — Gen 5 validation is open.")
                .font(StrandFont.caption).foregroundStyle(StrandPalette.textTertiary)
                .fixedSize(horizontal: false, vertical: true)

            Picker("Field", selection: $userInfoField) {
                Text("Height").tag(OuraUserInfoField.height)
                Text("Sex").tag(OuraUserInfoField.gender)
                Text("Weight").tag(OuraUserInfoField.weight)
                Text("DOB (raw)").tag(OuraUserInfoField.dateOfBirth)
            }
            .pickerStyle(.segmented)
            .onChange(of: userInfoField) { _ in prefillUserInfoValue() }

            if userInfoField == .dateOfBirth {
                TextField("18 hex chars (9 bytes)", text: $userInfoRawHex)
                    .font(StrandFont.body).textFieldStyle(.roundedBorder)
            } else {
                TextField("value", text: $userInfoValueText)
                    .font(StrandFont.body).textFieldStyle(.roundedBorder)
            }

            Text("Frame: \(userInfoFramePreview)")
                .font(StrandFont.caption).foregroundStyle(StrandPalette.textSecondary)

            HStack(spacing: 12) {
                Button("Write to ring") { showUserInfoConfirm = true }
                    .disabled(userInfoValueBytes == nil)
                Button("Write zeros") {
                    _ = model.sourceCoordinator?.ouraSource?.writeUserInfo(
                        field: userInfoField,
                        value: [UInt8](repeating: 0, count: userInfoField.valueByteCount))
                }
            }
            .font(StrandFont.body).tint(StrandPalette.accent)
        }
        .onAppear { if userInfoValueText.isEmpty { prefillUserInfoValue() } }
        .alert("Write to the ring?", isPresented: $showUserInfoConfirm) {
            Button("Cancel", role: .cancel) { }
            Button("Write", role: .destructive) {
                guard let v = userInfoValueBytes else { return }
                if model.sourceCoordinator?.ouraSource?.writeUserInfo(field: userInfoField, value: v) != true {
                    infoTitle = "Not written"
                    infoMessage = "No connected Oura ring. Connect the ring, then try again."
                    showInfo = true
                }
            }
        } message: {
            Text("Sends \(userInfoFramePreview) to the ring. This changes ring-side config. Restore with the firmware default (height 176, weight 75, sex 2) or write zeros.")
        }
    }

    @ViewBuilder
    private var ouraEnableFeatureBlock: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Oura feature enable (experimental)").font(StrandFont.body)
            Text("Enables or disables SpO2, real-steps, exercise HR, or the CVA PPG sampler directly via SetFeatureMode, then re-reads the feature's status. Unvalidated on NOOP's own hardware (OURA_PROTOCOL.md \u{00A7}7.5) — a third-party report is what these buttons exist to test. Daytime HR and resting HR are deliberately not offered here: daytime HR has its own dedicated live-HR path, and resting HR has no app-level toggle at all.")
                .font(StrandFont.caption).foregroundStyle(StrandPalette.textTertiary)
                .fixedSize(horizontal: false, vertical: true)

            ouraFeatureEnableRow(label: "SpO2", feature: OuraCommands.featureSpO2)
            ouraFeatureEnableRow(label: "Real steps", feature: OuraCommands.featureRealSteps)
            ouraFeatureEnableRow(label: "Exercise HR", feature: OuraCommands.featureExerciseHR)
            ouraFeatureEnableRow(label: "CVA PPG sampler", feature: OuraCommands.featureCvaPpg)
        }
        .alert("Write to the ring?", isPresented: Binding(
            get: { pendingFeatureWrite != nil },
            set: { if !$0 { pendingFeatureWrite = nil } }
        ), presenting: pendingFeatureWrite) { pending in
            Button("Cancel", role: .cancel) { }
            Button("Write", role: .destructive) {
                if model.sourceCoordinator?.ouraSource?.writeFeatureMode(feature: pending.feature, mode: pending.mode) != true {
                    infoTitle = "Not written"
                    infoMessage = "No connected Oura ring. Connect the ring, then try again."
                    showInfo = true
                }
            }
        } message: { pending in
            Text("Sends \(pending.framePreview) to the ring. Unvalidated on NOOP's own hardware (OURA_PROTOCOL.md \u{00A7}7.5). Watch the strap log for the follow-up feature-status read.")
        }
    }

    @ViewBuilder
    private func ouraFeatureEnableRow(label: LocalizedStringKey, feature: UInt8) -> some View {
        HStack(spacing: 12) {
            Text(label).font(StrandFont.body)
            Spacer()
            Text(ouraFeatureStatusLabel(feature))
                .font(StrandFont.caption)
                .foregroundStyle(ouraFeatureStatusIsOn(feature) ? StrandPalette.statusPositive : StrandPalette.textTertiary)
            Button("Enable") { pendingFeatureWrite = PendingFeatureWrite(feature: feature, mode: 0x01) }
            Button("Disable") { pendingFeatureWrite = PendingFeatureWrite(feature: feature, mode: 0x00) }
        }
        .tint(StrandPalette.accent)
    }

    private func ouraFeatureStatusLabel(_ feature: UInt8) -> String {
        guard let st = model.ouraFeatureStatuses[Int(feature)] else { return String(localized: "Unknown") }
        let mode = ouraFeatureModeLabel(st.mode)
        guard let qualifier = ouraFeatureStatusQualifier(st.status) else { return mode }
        return "\(mode) \u{00B7} \(qualifier)"
    }

    private func ouraFeatureModeLabel(_ mode: Int) -> String {
        switch mode {
        case 0: return String(localized: "Off")
        case 1: return String(localized: "Automatic")
        case 2: return String(localized: "Requested")
        case 3: return String(localized: "Connected live")
        default: return String(localized: "Unknown")
        }
    }

    private func ouraFeatureStatusQualifier(_ status: Int) -> String? {
        switch status {
        case 0: return nil
        case 1: return String(localized: "active")
        case 2: return String(localized: "searching")
        case 3: return String(localized: "no PPG")
        case 4: return String(localized: "cold")
        case 5: return String(localized: "movement")
        case 6: return String(localized: "identifying")
        default: return String(localized: "unknown")
        }
    }

    private func ouraFeatureStatusIsOn(_ feature: UInt8) -> Bool {
        model.ouraFeatureStatuses[Int(feature)]?.mode == 1
    }

    @ViewBuilder private var exportCard: some View {
        NoopCard {
            VStack(alignment: .leading, spacing: NoopMetrics.space3) {
                Text("EXPORT")
                    .font(StrandFont.overline).tracking(StrandFont.overlineTracking)
                    .foregroundStyle(StrandPalette.textSecondary)

                NoopButton("Report a bug with my log", systemImage: "paperplane", kind: .primary) {

                    report.start(mode: TestCentreView.masterReportMode, live: live, repo: model.repo)
                }
                Text("Builds a redacted .zip, shows you exactly what it contains, then opens a prefilled GitHub issue. You attach the file on the next screen.")
                    .font(StrandFont.caption).foregroundStyle(StrandPalette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)

                if let status = report.lastStatus {
                    Text(status)
                        .font(StrandFont.caption).foregroundStyle(StrandPalette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if let reportText = report.copyableReport {
                    Button {
                        PlatformPasteboard.copy(reportText)
                    } label: {
                        Label("Copy report.txt", systemImage: "doc.on.clipboard")
                            .font(StrandFont.subhead)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityLabel("Copy the redacted report to the clipboard")
                }

                Divider().overlay(StrandPalette.hairline)

                Toggle(isOn: $debugExportOn) {
                    Text("Daily auto-export of the strap log")
                        .font(StrandFont.subhead).foregroundStyle(StrandPalette.textPrimary)
                }
                .toggleStyle(.switch).appleInspiredTint("testCentre")
                .onChangeCompat(of: debugExportOn) { on in ScheduledDebugExport.setEnabled(on) }

                if debugExportOn {
                    HStack {
                        Text("Time of day").font(StrandFont.subhead).foregroundStyle(StrandPalette.textPrimary)
                        Spacer()
                        DatePicker("", selection: debugExportTimeBinding, displayedComponents: .hourAndMinute)
                            .labelsHidden()
                            .accessibilityLabel("Daily auto-export time")
                    }

                    HStack {
                        Text("Keep last exports").font(StrandFont.subhead).foregroundStyle(StrandPalette.textPrimary)
                        Spacer()
                        Picker("Keep last exports", selection: $debugExportKeep) {
                            ForEach(ScheduledDebugExport.keepOptions, id: \.self) { n in Text("\(n)").tag(n) }
                        }
                        .labelsHidden().pickerStyle(.menu).appleInspiredTint("testCentre")
                        .onChangeCompat(of: debugExportKeep) { n in ScheduledDebugExport.keepCount = n }
                    }
                    Text("Older scheduled exports beyond this many are pruned automatically, oldest first.")
                        .font(StrandFont.caption).foregroundStyle(StrandPalette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                    NoopButton("Run now", systemImage: "square.and.arrow.down.on.square", kind: .secondary) {
                        runScheduledExportNow()
                    }
                    Text("On iPhone this is best-effort (iOS decides when background tasks run). Everything stays on \(Platform.deviceNounPhrase).")
                        .font(StrandFont.caption).foregroundStyle(StrandPalette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                NoopButton("Clear scheduled exports", systemImage: "trash", kind: .destructive) {
                    showClearExportsConfirm = true
                }
            }
        }
    }

    @ViewBuilder private var experimentalAlgorithmsCard: some View {
        NoopCard {
            VStack(alignment: .leading, spacing: NoopMetrics.space3) {
                Text("EXPERIMENTAL ALGORITHMS")
                    .font(StrandFont.overline).tracking(StrandFont.overlineTracking)
                    .foregroundStyle(StrandPalette.textSecondary)
                Text("Research-grade alternatives / precision tweaks. Opt-in, off by default, non-clinical.")
                    .font(StrandFont.caption).foregroundStyle(StrandPalette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)

                Toggle(isOn: $ppgHrSubLagInterpEnabled) {
                    Text("HR-from-PPG sub-lag interpolation (v26 gap-fill)")
                        .font(StrandFont.subhead).foregroundStyle(StrandPalette.textPrimary)
                }
                .toggleStyle(.switch).appleInspiredTint("testCentre")
                Text("When NOOP reconstructs heart rate from the WHOOP 5/MG v26 optical waveform (the seconds the strap stored no HR), refine the autocorrelation peak with a parabolic sub-lag fit so the estimate is not quantized to roughly 16 bpm steps near a high HR. It only fills seconds the strap never reported; it never overrides a stored HR. 5/MG only, off by default.")
                    .font(StrandFont.caption).foregroundStyle(StrandPalette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)

                Divider().overlay(StrandPalette.hairline)

                Toggle(isOn: $hrvReadinessEnabled) {
                    Text("HRV readiness (Plews/Altini)")
                        .font(StrandFont.subhead).foregroundStyle(StrandPalette.textPrimary)
                }
                .toggleStyle(.switch).appleInspiredTint("testCentre")
                Text("A read-only Plews/Altini smallest-worthwhile-change reading of your nightly HRV: it shows whether your 7-night HRV baseline sits above, inside, or below your personal normal band. It changes nothing else - the Charge ring is identical whether this is on or off. This is rough / early testing, not yet validated against varying real data (n=1).")
                    .font(StrandFont.caption).foregroundStyle(StrandPalette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)

                if hrvReadinessEnabled { hrvReadinessReadout }
            }
        }
    }

    @ViewBuilder private var hrvReadinessReadout: some View {
        let result = HRVReadiness.evaluate(avgHrv: model.repo.days.map { $0.avgHrv })
        VStack(alignment: .leading, spacing: 2) {
            if let r = result {
                let label = hrvTierLabel(r.tier)
                Text("HRV readiness (experimental): \(label.word)")
                    .font(StrandFont.subhead).foregroundStyle(label.color)
                let base = Int(r.baseline7Ms.rounded())
                let lo = Int(r.normalLowMs.rounded())
                let hi = Int(r.normalHighMs.rounded())
                let watch = r.overreachingWatch ? ", overreaching watch" : ""
                Text("7-night baseline \(base) ms, normal \(lo) to \(hi) ms\(watch)")
                    .font(StrandFont.caption).foregroundStyle(StrandPalette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text("HRV readiness (experimental)")
                    .font(StrandFont.subhead).foregroundStyle(StrandPalette.textTertiary)
                Text("Calibrating (\(hrvValidNightCount)/\(HRVReadiness.minNights) nights)")
                    .font(StrandFont.caption).foregroundStyle(StrandPalette.textSecondary)
            }
        }
    }

    private func hrvTierLabel(_ tier: ReadinessTier) -> (word: String, color: Color) {
        switch tier {
        case .primed:     return ("primed", StrandPalette.statusPositive)
        case .normal:     return ("normal", StrandPalette.textPrimary)
        case .suppressed: return ("suppressed", StrandPalette.statusWarning)
        }
    }

    private var hrvValidNightCount: Int {
        let cfg = Baselines.hrvCfg
        return model.repo.days.reduce(0) { acc, d in
            if let v = d.avgHrv, cfg.minVal <= v && v <= cfg.maxVal { return acc + 1 }
            return acc
        }
    }

    private func recalibrateCharge() {
        Baselines.recalibrateRecoveryBaselines()
        Task {
            await model.intelligence.analyzeRecent()
            await model.repo.refresh()
        }
        infoTitle = String(localized: "Charge baseline recalibrating")
        infoMessage = String(localized: "NOOP will re-learn your baseline from tonight's data onward. Your history is kept, and it takes a few nights to settle.")
        showInfo = true
    }

    private func clearScheduledExports() {
        let removed = ScheduledDebugExport.clearScheduledExports()
        infoTitle = String(localized: "Scheduled exports cleared")
        infoMessage = removed > 0
            ? String(localized: "Removed \(removed) file(s).")
            : String(localized: "No scheduled exports to clear.")
        showInfo = true
    }

    private func runSkinTempBackfill() {
        guard !skinTempBackfillRunning else { return }
        skinTempBackfillRunning = true
        skinTempBackfillStatus = String(localized: "Backfilling…")
        Task { @MainActor in
            guard let store = await model.repo.storeHandle() else {
                skinTempBackfillStatus = String(localized: "No on-device store yet.")
                skinTempBackfillRunning = false
                return
            }
            let walker = SkinTempBackfillWalker(store: store)
            let result = await walker.runBackfill()
            let anchorNote = result.windowAnchorRaw != nil
                ? "anchor from current window"
                : "no 4.0 anchor (5/MG or too few worn samples)"
            let endNote = result.reachedEnd ? "reached end" : "hit page budget"
            let line = "skin-temp backfill (#1853): filled \(result.filledCount), " +
                       "declined \(result.declinedCount), no raw data \(result.noRawDataCount) " +
                       "(\(anchorNote), \(endNote))"
            live.append(log: line)
            skinTempBackfillStatus = line
            skinTempBackfillRunning = false

            await model.repo.refresh()
        }
    }

    private var debugExportTimeBinding: Binding<Date> {
        Binding(
            get: {
                var c = DateComponents()
                c.hour = debugExportMinutes / 60
                c.minute = debugExportMinutes % 60
                return Calendar.current.date(from: c) ?? Date()
            },
            set: { date in
                let c = Calendar.current.dateComponents([.hour, .minute], from: date)
                let m = (c.hour ?? 7) * 60 + (c.minute ?? 0)
                debugExportMinutes = m
                ScheduledDebugExport.setTimeMinutes(m)
            }
        )
    }

    private func runScheduledExportNow() {
        Task { @MainActor in
            await model.ble.flushPuffinCaptures()
            let url = ScheduledDebugExport.runNow(captureURL: live.puffinCaptureURL)
            if let url {
                infoTitle = String(localized: "Strap log exported")
                infoMessage = String(localized: "Saved \(url.lastPathComponent) to NOOP's folder in the Files app.")
            } else {
                infoTitle = String(localized: "Export failed")
                infoMessage = String(localized: "Couldn't write the strap log right now.")
            }
            showInfo = true
        }
    }
}

private struct TestModeRow: View {
    let mode: TestMode
    @ObservedObject var report: TestCentreReport
    @EnvironmentObject var live: LiveState
    @Environment(AppModel.self) var model
    @State private var on: Bool = false

    private var elapsed: Double? {
        TestCentre.startedAt(mode.domain).map { Date().timeIntervalSince($0) }
    }

    private var capturedUnits: Int? {
        guard on, case .guided = mode.capture else { return nil }
        return CaptureAccumulator.capturedDays(domain: mode.domain,
                                               reportText: live.exportableLogText(),
                                               tzOffsetSeconds: TimeZone.current.secondsFromGMT())
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 12) {
                Image(systemName: mode.icon)
                    .appleInspiredForeground("testCentre").frame(width: 24)
                VStack(alignment: .leading, spacing: 2) {
                    Text(mode.title).font(StrandFont.body).foregroundStyle(StrandPalette.textPrimary)
                    Text(TestCentreLayout.statusText(for: mode, active: on, elapsedSeconds: elapsed,
                                                     capturedUnits: capturedUnits))
                        .font(StrandFont.caption).foregroundStyle(StrandPalette.textSecondary)
                }
                Spacer()
                Toggle("", isOn: $on)
                    .labelsHidden()
                    .appleInspiredTint("testCentre")
                    .accessibilityLabel("\(mode.title) test mode")
                    .onChangeCompat(of: on) { isOn in
                        if isOn { TestCentre.activate(mode.domain) } else { TestCentre.deactivate(mode.domain) }

                        if mode.domain == .display {
                            if isOn { startDisplayMonitor() } else { DisplayPerformanceMonitor.shared.stop() }
                        }
                    }
            }
            Text(mode.blurb)
                .font(StrandFont.caption).foregroundStyle(StrandPalette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)

            if on, mode.domain == .sleep {
                SleepReadoutPanel(live: live)
            }
            if on, mode.domain == .battery {
                BatteryReadoutPanel(live: live)
            }
            if on, mode.domain == .connection {
                ConnectionReadoutPanel(live: live)
            }
            if on, mode.domain == .recovery {
                RecoveryReadoutPanel(live: live)
            }
            if on, mode.domain == .hrv {
                HrvReadoutPanel(live: live)
            }
            if on, mode.domain == .steps {
                StepsReadoutPanel(live: live)
            }
            if on, mode.domain == .workouts {
                WorkoutsReadoutPanel(live: live)
            }
            if on, mode.domain == .dataImport {
                ImportReadoutPanel(live: live)
            }
            if on, mode.domain == .display {
                DisplayReadoutPanel(live: live)
            }
            HStack {
                Spacer()

                Button("Share") { report.start(mode: mode, live: live, repo: model.repo) }
                    .buttonStyle(.plain).font(StrandFont.mono).foregroundStyle(StrandPalette.accent)
            }
        }
        .onAppear {
            on = TestCentre.active(mode.domain)

            if mode.domain == .display, on { startDisplayMonitor() }
        }

    }

    private func startDisplayMonitor() {
        DisplayPerformanceMonitor.shared.emit = { [weak live] line in
            live?.append(log: line, domain: .display)
        }

        DisplayPerformanceMonitor.shared.dataVolumeProvider = { [weak model] in
            await model?.repo.dataVolumeSnapshot()
        }
        DisplayPerformanceMonitor.shared.start()
    }
}

private struct SleepReadoutPanel: View {
    @ObservedObject var live: LiveState

    var body: some View {
        let hrDensity = SleepReadout.hrDensityPerMinute(hr: live.recentHrSamples)
        let gravCoverage = SleepReadout.gravityCoverageFraction(gravity: live.recentGravitySamples, hr: live.recentHrSamples)
        let lastGate = SleepReadout.lastGateFired(taggedTail: live.taggedTail(domain: .sleep))
        VStack(alignment: .leading, spacing: 4) {
            ReadoutRow(label: String(localized: "HR density (per min)"),
                       value: live.recentHrSamples.isEmpty ? String(localized: "no live HR yet") : String(format: "%.1f", hrDensity))
            ReadoutRow(label: String(localized: "Gravity coverage"),
                       value: live.recentGravitySamples.isEmpty ? String(localized: "no live gravity yet") : String(format: "%.0f%%", gravCoverage * 100))
            ReadoutRow(label: String(localized: "Last gate fired"), value: lastGate ?? String(localized: "no night yet"))
        }
        .padding(.top, 2)
    }
}

private struct BatteryReadoutPanel: View {
    @ObservedObject var live: LiveState

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ReadoutRow(label: String(localized: "Current charge"), value: live.batteryReadout("currentSoc"))
            ReadoutRow(label: String(localized: "Estimated runtime left"), value: live.batteryReadout("estimateDaysLeft"))
            ReadoutRow(label: String(localized: "Slope source"), value: live.batteryReadout("slopeSource"))
        }
        .padding(.top, 2)
    }
}

private struct ConnectionReadoutPanel: View {
    @ObservedObject var live: LiveState

    var body: some View {
        let tail = live.taggedTail(domain: .connection)
        let now = Int(Date().timeIntervalSince1970)

        let uptime = live.connected
            ? ConnectionReadout.uptimeLabel(taggedTail: tail, nowUnix: now)
            : String(localized: "not connected")
        let reconnects = ConnectionReadout.reconnectCount(taggedTail: tail)
        let lastOffload = ConnectionReadout.lastOffloadResult(taggedTail: tail)

        let sessionRows = ConnectionReadout.sessionRows(taggedTail: tail)
        let allTimeRows = TestCentre.cumulativeDrainedRows()

        let deviceClock = ConnectionReadout.clockCorrelatedDevice(logLines: live.log)
        let rtcWarning = ConnectionReadout.rtcWarning(deviceClockUnix: deviceClock,
                                                      strapNewestUnix: live.strapRange?.newestUnix,
                                                      batteryPct: live.batterySamples.last?.soc)
        VStack(alignment: .leading, spacing: 4) {
            ReadoutRow(label: String(localized: "Connection uptime"), value: uptime)
            ReadoutRow(label: String(localized: "Reconnects this run"), value: String(reconnects))
            ReadoutRow(label: String(localized: "Last offload result"), value: lastOffload ?? String(localized: "no offload yet"))
            ReadoutRow(label: String(localized: "Rows drained (session)"),
                       value: sessionRows.map(String.init) ?? String(localized: "no offload yet"))
            ReadoutRow(label: String(localized: "Rows drained (all time)"), value: String(allTimeRows))
            ReadoutRow(label: String(localized: "Clock latched"),
                       value: ConnectionReadout.clockLatchedLabel(deviceClockUnix: deviceClock,
                                                                  strapNewestUnix: live.strapRange?.newestUnix))
            ReadoutRow(label: String(localized: "Last frame"),
                       value: ConnectionReadout.lastFrameLabel(lastFrameUnix: live.lastFrameAtUnix, nowUnix: now))
            if let rtcWarning {

                Text(rtcWarning)
                    .font(StrandFont.caption)
                    .foregroundStyle(StrandPalette.statusWarning)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityLabel(rtcWarning)
            }
        }
        .padding(.top, 2)
    }
}

private struct RecoveryReadoutPanel: View {
    @ObservedObject var live: LiveState

    var body: some View {
        let last = TestReadout.lastChargeBreakdown(taggedTail: live.taggedTail(domain: .recovery))
        VStack(alignment: .leading, spacing: 4) {
            ReadoutRow(label: String(localized: "Last Charge breakdown"), value: last ?? String(localized: "no night scored yet"))
        }
        .padding(.top, 2)
    }
}

private struct HrvReadoutPanel: View {
    @ObservedObject var live: LiveState

    var body: some View {
        let last = TestReadout.lastHrvComputation(taggedTail: live.taggedTail(domain: .hrv))
        VStack(alignment: .leading, spacing: 4) {
            ReadoutRow(label: String(localized: "Last HRV reading"), value: last ?? String(localized: "no reading yet"))
        }
        .padding(.top, 2)
    }
}

private struct StepsReadoutPanel: View {
    @ObservedObject var live: LiveState

    var body: some View {
        let tail = live.taggedTail(domain: .steps)
        let steps = StepsReadout.stepsToday(taggedTail: tail)
        let calState = StepsReadout.calibrationState(taggedTail: tail)
        VStack(alignment: .leading, spacing: 4) {
            ReadoutRow(label: String(localized: "Steps today"), value: steps.map(String.init) ?? String(localized: "no estimate yet"))
            ReadoutRow(label: String(localized: "Calibration"), value: calState ?? String(localized: "no calibration yet"))
        }
        .padding(.top, 2)
    }
}

private struct WorkoutsReadoutPanel: View {
    @ObservedObject var live: LiveState

    var body: some View {
        let summary = WorkoutsReadout.lastSessionSummary(taggedTail: live.taggedTail(domain: .workouts))
        VStack(alignment: .leading, spacing: 4) {
            ReadoutRow(label: String(localized: "Last session"), value: summary ?? String(localized: "no session yet"))
        }
        .padding(.top, 2)
    }
}

private struct ImportReadoutPanel: View {
    @ObservedObject var live: LiveState

    var body: some View {
        let summary = ImportReadout.lastImportSummary(taggedTail: live.taggedTail(domain: .dataImport))
        VStack(alignment: .leading, spacing: 4) {
            ReadoutRow(label: String(localized: "Last import"), value: summary ?? String(localized: "no import yet"))
        }
        .padding(.top, 2)
    }
}

private struct DisplayReadoutPanel: View {
    @ObservedObject var live: LiveState

    var body: some View {
        let tail = live.taggedTail(domain: .display)
        let metrics = DisplayReadout.deviceMetricsNow(taggedTail: tail)
        let frames = DisplayReadout.frameSummaryNow(taggedTail: tail)
        VStack(alignment: .leading, spacing: 4) {
            ReadoutRow(label: String(localized: "Device metrics"), value: metrics ?? String(localized: "reading…"))
            ReadoutRow(label: String(localized: "Frame summary"), value: frames ?? String(localized: "no window yet"))
        }
        .padding(.top, 2)
    }
}

private struct ReadoutRow: View {
    let label: String
    let value: String
    var body: some View {
        HStack {
            Text(label).font(StrandFont.caption).foregroundStyle(StrandPalette.textTertiary)
            Spacer()
            Text(value).font(StrandFont.mono).foregroundStyle(StrandPalette.textSecondary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(label): \(value)")
    }
}

private struct ReportReviewSheet: View {
    @ObservedObject var report: TestCentreReport
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let preview = report.pending?.gate.previewText ?? ""
        return ScreenScaffold(title: "Review before sharing",
                              subtitle: "This is exactly what your report will contain. Nothing leaves \(Platform.deviceNounPhrase) until you tap Share.") {
            VStack(alignment: .leading, spacing: NoopMetrics.sectionSpacing) {
                if report.pending?.modeInactive == true {

                    Text("Heads up: this test mode is off, so the report has no capture for it. For a useful report, turn the mode on, reproduce the problem while wearing the strap, then report again.")
                        .font(StrandFont.caption)
                        .foregroundStyle(StrandPalette.statusWarning)
                        .fixedSize(horizontal: false, vertical: true)
                }
                NoopCard {
                    ScrollView {
                        Text(preview.isEmpty ? String(localized: "(nothing to share yet)") : preview)
                            .font(StrandFont.mono)
                            .foregroundStyle(StrandPalette.textSecondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                    }
                    #if os(iOS)
                    .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
                    #endif
                    .frame(maxHeight: 360)
                }
                HStack(spacing: NoopMetrics.space3) {
                    NoopButton("Cancel", systemImage: "xmark", kind: .secondary) {
                        report.cancel(); dismiss()
                    }
                    NoopButton("Share", systemImage: "square.and.arrow.up", kind: .primary) {
                        report.confirm(); dismiss()
                    }
                }
            }
        }
    }
}
