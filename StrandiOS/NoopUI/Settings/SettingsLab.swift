import Foundation
import SwiftUI
import UIKit
import UserNotifications
import PhotosUI
import AVFoundation
import StrandAnalytics
import StrandDesign
import WhoopStore

extension NoopAct5Screens {
    var r22WriteReady: Bool {
        live.connected && live.encryptedBond && live.worn
    }

    var ecgWriteReady: Bool {
        live.connected && live.encryptedBond && live.whoop5Variant == "MG"
    }

    func labControlIsOn(_ title: String) -> Bool {
        switch title {
        case "Broadcast heart rate": broadcastHrEnabled
        case "R22 deep data": deepDataEnabled
        case "ECG raw data": ecgRawDataEnabled
        default: isEnabled(title)
        }
    }

    func labGateCopy(_ title: String, fallback: String) -> String {
        switch title {
        case "R22 deep data":
            if !live.connected || !live.encryptedBond {
                return "Needs the full encrypted bond — close the official app and pair to Aura first."
            }
            if !live.worn {
                return "Put the strap on first. The deeper stream is only available while it is worn."
            }
            return "Full encrypted bond ready. Aura can write the sixteen flags now."
        case "ECG raw data":
            if !live.connected || !live.encryptedBond {
                return "Needs the full encrypted bond — close the official app and pair to Aura first."
            }
            if live.whoop5Variant != "MG" {
                return "Waiting for your strap to identify itself as an MG. Only an MG has the electrodes, so Aura will not write this to anything else."
            }
            return "Attested MG and full encrypted bond ready. Aura will write the key and read it back."
        default:
            return fallback
        }
    }

    func toggleLabControl(_ title: String) {
        switch title {
        case "Broadcast heart rate":
            let newValue = !broadcastHrEnabled
            broadcastHrEnabled = newValue
            model.ble.setBroadcastHr(newValue)

        case "R22 deep data":
            if deepDataEnabled {

                deepDataEnabled = false
                labFlagToClear = title
            } else if r22WriteReady {
                deepDataEnabled = true
                model.ble.enableWhoop5DeepData()
            } else {
                actionNotice = labGateCopy(title, fallback: "")
            }

        case "ECG raw data":
            if ecgRawDataEnabled {

                ecgRawDataEnabled = false
                labFlagToClear = title
            } else if ecgWriteReady {
                ecgRawDataEnabled = true
                model.ble.setEcgRawDataGate(true)
            } else {
                actionNotice = labGateCopy(title, fallback: "")
            }

        default:
            flip(title)
        }
    }

    func clearStoredLabFlag(_ title: String) {
        switch title {
        case "R22 deep data":
            guard live.connected, live.encryptedBond else {
                actionNotice = "Reconnect with the full encrypted bond, then turn R22 on and off again to clear the stored flags. Aura is already off."
                return
            }
            model.ble.disableWhoop5DeepData()
        case "ECG raw data":
            guard ecgWriteReady else {
                actionNotice = "Reconnect the attested MG with the full encrypted bond, then turn ECG raw data on and off again to clear the stored key. Aura is already off."
                return
            }

            UserDefaults.standard.set(true, forKey: PuffinExperiment.ecgRawDataKey)
            model.ble.setEcgRawDataGate(false)
            UserDefaults.standard.set(false, forKey: PuffinExperiment.ecgRawDataKey)
        default:
            break
        }
    }

    @ViewBuilder
    func labToggle(_ title: String, detail: String, badge: String? = nil, gate: String? = nil, persistent: Bool = false, tint: Color = Self.lavender,
                   symbol: String? = nil) -> some View {
        if settingsSurface {

            VStack(alignment: .leading, spacing: 0) {
                settingsSwitchLine(title, detail: detail, badge: badge, symbol: symbol, tint: tint) {
                    NoopA5TintToggle(isOn: labControlIsOn(title), tint: NoopSettingsColor.on, label: title) { toggleLabControl(title) }
                }
                if let gate { settingsGateNote(labGateCopy(title, fallback: gate)) }
                if title == "R22 deep data", let report = live.r22DisableReport { settingsGateNote(report) }
                if title == "ECG raw data", let report = live.ecgRawDataGate { settingsGateNote(report.summary) }
            }
        } else {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 13) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 7) {
                        Text(title.noopLocalized).font(NoopHTMLFont.sans(NoopType.footnote))
                        if let badge {
                            Text(badge.noopLocalized.noopCaps)
                                .font(NoopHTMLFont.sans(NoopType.eyebrow, weight: .semibold))
                                .noopCapsTracking(0.6)
                                .foregroundStyle(badge == "writes to strap" ? Color(hex: 0xF6DCB4) : Color(hex: 0xC9D0EE))
                                .padding(.horizontal, 7).frame(minHeight: 21)
                                .background((badge == "writes to strap" ? Self.warm : Self.lavender).opacity(0.14), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                        }
                    }
                    Text(detail.noopLocalized).font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopSettingsColor.note).lineSpacing(3)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                NoopA5TintToggle(isOn: labControlIsOn(title), tint: tint, label: title) {
                    toggleLabControl(title)
                }
            }
            if let gate {
                Text(labGateCopy(title, fallback: gate)).font(NoopHTMLFont.sans(NoopType.eyebrow)).foregroundStyle(NoopSettingsColor.gate).lineSpacing(3)
            }
            if title == "R22 deep data", let report = live.r22DisableReport {
                Text(report.noopLocalized).font(NoopHTMLFont.sans(NoopType.eyebrow)).foregroundStyle(NoopHTMLColor.faint).lineSpacing(3)
            }
            if title == "ECG raw data", let report = live.ecgRawDataGate {
                Text(report.summary.noopLocalized).font(NoopHTMLFont.sans(NoopType.eyebrow)).foregroundStyle(NoopHTMLColor.faint).lineSpacing(3)
            }
        }
        .padding(.vertical, 14)
        }
    }

    func runLabAction(_ title: String) {
        switch title {
        case "Copy the strap log":
            PlatformPasteboard.copy(live.exportableLogText())
            actionNotice = "Strap log copied. Paste it into a message or a note."
        case "Share the strap log":
            Task { await NoopDataExports.shareLog(repo: model.repo, live: live) }
        case "Export raw sensor data", "Export raw and log together":
            guard !labExportBusy else { return }
            exportRangeFor = title
        case "Mark an experiment phase":
            showPhasePicker = true
        case "This phone’s environment":
            FileExport.exportText(IOSDiagnostics.capture().summaryLines().joined(separator: "\n"),
                                  suggestedName: FileExport.timestampedName("noop-environment", ext: "txt"))
        case "Test Centre":
            sheet = .testCentre
        default:
            break
        }
    }

    func backUpNow() {
        let flow = NoopDataFlow.shared
        guard FolderBackup.hasFolder else { flow.exportBackup(repo: model.repo); return }
        Task { @MainActor in
            let ok = await FolderBackup.backupNow(checkpoint: { await model.repo.checkpointForBackup() })
            let place = FolderBackup.folderLabel() ?? String(localized: "your folder")
            flow.notice = ok ? (String(localized: "Backed up"), String(localized: "A snapshot is in \(place)."))
                             : (String(localized: "The backup was not written"), String(localized: "Check the folder can still be reached, or choose it again."))
        }
    }

    func runRawExport(_ title: String, range: String) {
        guard !labExportBusy else { return }
        labExportBusy = true
        Task { @MainActor in
            defer { labExportBusy = false }
            if let failure = await NoopDataExports.raw(range: range, withLog: title == "Export raw and log together",
                                                        repo: model.repo, live: live) {
                actionNotice = failure
            }
        }
    }

}
