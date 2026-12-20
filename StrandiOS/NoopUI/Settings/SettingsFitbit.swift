import SwiftUI
import StrandDesign

extension NoopAct5Screens {

    var fitbitScreen: some View {
        NoopScreen(topInset: 56) {
            VStack(alignment: .leading, spacing: 14) {
                act5BackHeader("Settings") { navigation.back(or: .settings) }
                NoopFitbitCard(openAlarm: { navigation.push(.alarm) },
                               openGoogle: { navigation.enter(.googleHealth, from: .settingsData) })
                NoopSectionLabel("Connections")
                NoopFitbitConnections()
            }
        }
    }
}

struct NoopFitbitCard: View {
    let openAlarm: () -> Void
    let openGoogle: () -> Void
    @ObservedObject private var link = GoogleHealthLink.shared
    @ObservedObject private var air = FitbitAirLink.shared
    @ObservedObject private var liveLink = FitbitLiveLink.shared

    private let relative = RelativeDateTimeFormatter()

    var body: some View {
        NoopHTMLCard(radius: NoopRadius.card, padding: NoopSpace.cardPadding) {
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(Repository.fitbitHealthName).font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold))
                    Text(statusLine)
                        .font(NoopHTMLFont.sans(NoopType.caption))
                        .foregroundStyle(NoopHTMLColor.faint)
                }
                VStack(spacing: 0) {
                    batteryFact
                    if let firmware = FitbitLiveLink.firmware { fact("Firmware", firmware) }
                    fact("Synced to Google", link.trackerLastSync.map { relative.localizedString(for: $0, relativeTo: Date()) }
                         ?? String(localized: "Not yet"), action: openGoogle)
                    alarmFact
                }
                if FitbitAirLink.available && liveLink.bluetoothSwitch {
                    buzzButton
                }
                if let note = airNote {
                    Text(note.text)
                        .font(NoopHTMLFont.sans(NoopType.caption))
                        .foregroundStyle(note.failed ? Color(hex: 0xFF9F8A) : NoopHTMLColor.faint)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private var statusLine: String {
        if liveLink.streaming { return String(localized: "Sending live heart rate now") }
        switch link.state {
        case .connected: return String(localized: "Through Google Health")
        case .needsSignIn: return String(localized: "Google Health needs you to sign in again")
        case .signedOut: return String(localized: "Not linked to Google Health")
        }
    }

    @ViewBuilder private var batteryFact: some View {
        let battery = FitbitAirLink.battery
        let value: String = {
            if air.status == .working(.battery) { return String(localized: "Checking\u{2026}") }
            guard let battery else { return String(localized: "Unknown") }
            var text = battery.charging ? String(localized: "\(battery.level)%, charging") : String(localized: "\(battery.level)%")
            if let at = battery.at { text += " · " + relative.localizedString(for: at, relativeTo: Date()) }
            return text
        }()
        if FitbitAirLink.available && liveLink.bluetoothSwitch {
            fact("Battery", value) {
                NoopHaptics.play(.tick)
                air.readBattery()
            }
            .disabled(air.isBusy)
            .accessibilityHint("Checks the battery on your Fitbit")
        } else {
            fact("Battery", value)
        }
    }

    private var alarmFact: some View {
        let value = FitbitAlarm.plannedWake.map { AppClock.hourMinute($0) } ?? String(localized: "Not buzzing")
        return fact("Buzzes for the alarm", value, action: openAlarm)
    }

    @ViewBuilder private func fact(_ title: String, _ value: String, action: (() -> Void)? = nil) -> some View {
        let row = HStack(spacing: 8) {
            Text(title.noopLocalized)
                .font(NoopHTMLFont.sans(NoopType.caption))
                .foregroundStyle(NoopHTMLColor.copy)
            Spacer(minLength: 8)
            Text(value)
                .font(NoopHTMLFont.sans(NoopType.caption))
                .monospacedDigit()
                .foregroundStyle(NoopHTMLColor.faint)
                .multilineTextAlignment(.trailing)
            if action != nil { NoopChevron() }
        }
        .frame(minHeight: NoopControlSize.small.height)
        .contentShape(Rectangle())
        if let action {
            Button(action: action) { row }.buttonStyle(.plain)
        } else {
            row
        }
    }

    private var buzzButton: some View {
        Button {
            NoopHaptics.play(.tick)
            air.buzz()
        } label: {
            Text(air.status == .working(.buzz) ? String(localized: "Buzzing\u{2026}") : String(localized: "Buzz my Fitbit"))
                .font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold))
                .foregroundStyle(NoopHTMLColor.inkSoft)
                .frame(maxWidth: .infinity).frame(minHeight: NoopControlSize.medium.height)
                .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: NoopRadius.button, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: NoopRadius.button, style: .continuous)
                    .stroke(Color.white.opacity(0.08), lineWidth: 0.5))
        }
        .buttonStyle(NoopHTMLPressStyle())
        .disabled(air.isBusy)
    }

    private var airNote: (text: String, failed: Bool)? {
        switch air.status {
        case .done(.buzz): return (String(localized: "Sent. You should feel one pulse."), false)
        case .failed(let why): return (why, true)
        default: return nil
        }
    }
}

struct NoopFitbitConnections: View {
    @ObservedObject private var live = FitbitLiveLink.shared
    @ObservedObject private var google = GoogleHealthLink.shared
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: NoopSpace.s) {
            NoopHTMLCard(radius: NoopSettingsRow.cardRadius, padding: 0) {
                VStack(spacing: 0) {
                    row("Bluetooth", detail: "Live heart rate and alarm buzz",
                        symbol: "dot.radiowaves.left.and.right", tint: NoopSettingsColor.tileBlue,
                        isOn: live.bluetoothSwitch) {
                        live.setBluetooth(!live.bluetoothSwitch)

                        model.applySmartAlarm()
                    }
                    Divider().overlay(NoopHTMLColor.border).padding(.leading, NoopSettingsRow.separatorInset)
                    row("Google Health", detail: "Nights, HRV and steps",
                        symbol: "cloud.fill", tint: NoopSettingsColor.tileGreen,
                        isOn: google.enabledSwitch) { google.setEnabled(!google.enabledSwitch) }
                }
                .padding(.horizontal, NoopSpace.cardPadding)
            }
            if FitbitLiveLink.strapHasConnected && live.bluetoothSwitch {
                Text("Your strap already measures heart rate. Bluetooth off keeps your phone cooler.")
                    .font(NoopHTMLFont.sans(NoopType.caption))
                    .foregroundStyle(NoopHTMLColor.faint)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, NoopSpace.xs)
            }
        }
    }

    private func row(_ title: String, detail: String, symbol: String, tint: Color, isOn: Bool,
                     flip: @escaping () -> Void) -> some View {
        HStack(spacing: NoopSettingsRow.spacing) {
            NoopSettingsTile(symbol: symbol, tint: tint)
            VStack(alignment: .leading, spacing: NoopSpace.xxs) {
                NoopRowTitle(text: title)
                NoopRowDetail(text: detail)
            }
            Spacer(minLength: NoopSpace.xs)
            NoopA5TintToggle(isOn: isOn, tint: NoopSettingsColor.on, label: title) {
                NoopHaptics.play(.tick)
                flip()
            }
        }
        .padding(.vertical, NoopSettingsRow.verticalPadding)
        .frame(minHeight: NoopSettingsRow.minHeight)
    }
}
