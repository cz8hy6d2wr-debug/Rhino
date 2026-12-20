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
    static var blush: Color { Color(hex: 0xE08A9B) }
    static var blushLight: Color { Color(hex: 0xF6D3DA) }
    static var blushLabel: Color { Color(hex: 0xC08E98) }
    static var green: Color { Color(hex: 0x2ECC80) }
    static var lavender: Color { Color(hex: 0x8B99D6) }
    static var warm: Color { Color(hex: 0xF2B45C) }

    var imperial: Bool { preferences["Units"] == "Imperial" }

    var monthName: String {
        let names = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"]
        return names[max(0, min(11, birthMonth - 1))]
    }

    func isEnabled(_ key: String) -> Bool {
        liveToggle(key)?.wrappedValue ?? false
    }

    func flip(_ key: String) {
        guard let binding = liveToggle(key) else { return }
        binding.wrappedValue.toggle()
        toggleSideEffect(key)
    }

    func isLater(_ key: String) -> Bool { liveToggle(key) == nil }

    func liveToggle(_ key: String) -> Binding<Bool>? {
        switch key {
        case "Reduce motion in Aura": $quietMotionOn
        case "Goals":
            Binding(get: { goalsStore.goalsOn }, set: { on in
                if on { goalsStore.setGoals(true); goalsChanged() } else { turningOff = .goals }
            })
        case "Streaks":
            Binding(get: { goalsStore.streaksOn }, set: { on in
                if on { goalsStore.setStreaks(true); goalsChanged() } else { turningOff = .streaks }
            })
        case "Hide the tab bar while scrolling": $tabBarHidesOn
        case "Food tracking": $foodTrackingOn
        case "ECG beat shape": $ecgTimingsOn
        case "Live heart rate in the Dynamic Island": $liveActivityOn
        case "Sync on the Lock Screen": $syncActivityOn
        case "Hourly sync at any charge": $hourlySyncOn
        case "Recharge tonight": $behavior.batteryPredictiveAlerts
        case "Strain target reached": $behavior.strainTargetNudge
        case "Battery alerts": $behavior.batteryAlerts
        case "Off-wrist reminder": $behavior.wearAlerts
        case "Sync reminder": $behavior.syncReminder
        case "Your night is in": noticeBinding(.morning)
        case "Bedtime nudge": noticeBinding(.bedtime)
        case "A new best": noticeBinding(.best)
        case "Weekly read": noticeBinding(.weekly)
        case "Body age on Sunday": noticeBinding(.bodyAgeWeek)
        case "Streak reminder": noticeBinding(.streak)
        case "Monday goals": noticeBinding(.goalsWeek)
        case "Backup reminder": noticeBinding(.backup)
        case "Water reminders": noticeBinding(.water)
        case "Water Live Activity": noticeBinding(.waterActivity)
        case "Tell me when one ends": $activityNoticesOn
        case "Find workouts you didn't start": $autoLogOn

        case "Morning stack after waking": Binding(get: { stacks.remind && stacks.afterWake }, set: { on in
            stacks.setAfterWake(on)
            if on && !stacks.remind { stacks.setRemind(true) }
        })
        case "Morning stack missed, 3 h after waking": Binding(get: { stacks.followUp }, set: { stacks.setFollowUp($0) })
        case "Power saving": $powerSavingOn

        case "Pause the HRV stream when low": Binding(get: { !pauseHrvDisabled }, set: { pauseHrvDisabled = !$0 })
        case "Weather on sessions": $weatherOn
        case "Auto-pause runs": $autoPauseRunOn
        case "Auto-pause rides": $autoPauseRideOn
        case "Voice cues": $voiceCuesOn
        case "Heart rate in voice cues": $voiceCuesHeartRate
        case "Journal reminder": $journalReminderOn
        case "Weather sky": $weatherSkyOn
        case "Keep the screen on in a workout": $keepScreenOn
        case "Lift on the Lock Screen": $liftActivityOn
        case "Fitness Focus during sessions": $fitnessFocusOn
        case "Quiet hours": $quietHoursOn
        case "Move reminder": $inactivityOn
        case "Stress check-ins": $behavior.stressCheckIn
        case "Illness early warning": $behavior.illnessWatch
        case "Buzz if I go over": $behavior.zoneCoaching
        case "Continuous HRV capture": $continuousHrvOn
        case "Overnight only": $hrvOvernightOnly
        case "SpO₂ strap estimate": $spo2EstimateOn
        case "Exponential strain": $exponentialEffortOn
        case "Strength in Strain": $strengthEffortOn
        case "Body shape in body age": $bodyShapeOn
        case "Record protocol frames": $frameRecorderOn
        default: nil
        }
    }

    func goalsChanged() {
        Task {
            await goalsStore.refresh(repo: model.repo)
            await AuraNotices.refresh(repo: model.repo)
            await WidgetPanelsPublisher.publish(from: model, force: true)
        }
    }

    var goalsOffWarning: String {
        let days = goalsStore.streak?.current ?? 0
        let run = days > 0 ? String(localized: "Your \(days)-day streak ends. If you turn it on again, it starts over from day one.") : String(localized: "If you turn it on again, your streak starts from day one.")
        let chests = goalsStore.chests.isEmpty ? "" : String(localized: " Your chests and rewards are kept but hidden.")
        guard turningOff == .goals else { return run + chests }
        let goals = goalsStore.goals.isEmpty ? "" : String(localized: "Your goals are kept but hidden.") + " "
        return goals + (goalsStore.streaksOn ? run + chests : String(localized: "Quests stop too."))
    }

    func noticeBinding(_ kind: AuraNotices.Kind) -> Binding<Bool> {
        Binding(get: { AuraNotices.isOn(kind) }, set: { on in
            AuraNotices.set(kind, on)
            Task { await AuraNotices.refresh(repo: model.repo) }
        })
    }

    func toggleSideEffect(_ key: String) {
        switch key {
        case "Continuous HRV capture": model.ble.setKeepRealtimeForData(continuousHrvOn)
        case "Overnight only": model.ble.setKeepRealtimeForData(PuffinExperiment.keepRealtimeForDataEnabled)
        case "SpO₂ strap estimate", "Exponential strain", "Strength in Strain": Task { await model.intelligence.analyzeRecent(); await model.repo.refresh() }
        case "Illness early warning": if behavior.illnessWatch { IllnessNotifier.requestAuthorization() }

        case "Body shape in body age": Task { await model.repo.refresh() }

        case "Food tracking": Task { await WidgetPanelsPublisher.publish(from: model, force: true) }
        case "Power saving", "Hourly sync at any charge": model.applyPowerSaving()
        case "Recharge tonight": if behavior.batteryPredictiveAlerts { BatteryNotifier.requestAuthorization() }
        case "Strain target reached":
            if behavior.strainTargetNudge {
                StrainTargetNotifier.requestAuthorization()
                model.evaluateStrainTarget()
            }
        case "Sync reminder":
            if behavior.syncReminder { SyncReminder.requestAuthorization() }
            model.rearmSyncReminder()
        default: break
        }
    }

    func liveChoice(_ title: String) -> Binding<String>? {
        switch title {
        case "Units":
            Binding(get: { UnitSystem(rawValue: unitSystemRaw) == .imperial ? "Imperial" : "Metric" },
                    set: { unitSystemRaw = ($0 == "Imperial" ? UnitSystem.imperial : .metric).rawValue })
        case "Temperature":
            Binding(get: {
                UnitPrefs.resolveTemperature(system: UnitSystem(rawValue: unitSystemRaw) ?? .metric,
                                             override: temperatureRaw) == .fahrenheit ? "°F" : "°C"
            }, set: { temperatureRaw = ($0 == "°F" ? TemperatureUnit.fahrenheit : .celsius).rawValue })
        case "Streak alarm":
            Binding(get: { StreakAlarm.time?.noopClock ?? "Off" },
                    set: { label in
                        let time = StreakAlarm.times.first { $0.noopClock == label }
                        Task {
                            await StreakAlarm.set(time)
                            await AuraNotices.refresh(repo: model.repo)
                        }
                    })
        case "Fourth tab":
            Binding(get: { NoopFourthTab.resolved(fourthTabRaw, foodOn: foodTrackingOn).title },
                    set: { label in fourthTabRaw = (NoopFourthTab.allCases.first { $0.title == label } ?? .nutrition).rawValue })
        case "Day ends at":
            Binding(get: { DayCycleMode.persisted(dayCycleModeRaw) == .midnight ? "Midnight" : "Sleep" },
                    set: { setDayCycle($0 == "Midnight" ? .midnight : .sleepOnset) })
        case "Clock":
            Binding(get: {
                switch ClockFormatPreference.from(stored: clockRaw) {
                case .system: "iPhone"
                case .twelveHour: "12-hour"
                case .twentyFourHour: "24-hour"
                }
            }, set: {
                clockRaw = ($0 == "12-hour" ? ClockFormatPreference.twelveHour
                            : $0 == "24-hour" ? .twentyFourHour : .system).rawValue
            })
        case "Speak every":
            Binding(get: { Self.voiceIntervalChoices.first { $0.0.rawValue == voiceCuesIntervalRaw }?.1 ?? "1 km" },
                    set: { label in voiceCuesIntervalRaw = (Self.voiceIntervalChoices.first { $0.1 == label }?.0 ?? .km).rawValue })
        case "Strain":
            Binding(get: { UnitPrefs.resolveEffortScale(effortScaleRaw) == .whoop ? "0–21" : "0–100" },
                    set: { effortScaleRaw = ($0 == "0–21" ? EffortScale.whoop : .hundred).rawValue })
        case "Power saving at":
            Binding(get: { "\(powerSavingPct)%" },
                    set: { powerSavingPct = Int($0.dropLast()) ?? powerSavingPct; model.applyPowerSaving() })

        case "Appearance": .constant("Dark")
        case "Language":
            Binding(get: {
                let choice = AppLanguage.resolve(appLanguageRaw)
                return choice == .system ? "iPhone" : choice.autonym
            }, set: { label in
                let choice = AppLanguage.shipped.first { $0 != .system && $0.autonym == label } ?? .system
                appLanguageRaw = choice.rawValue
                AppLanguage.apply(choice.rawValue)
            })
        default: nil
        }
    }

    func pageCopy(_ copy: String) -> some View {
        Text(copy.noopLocalized)
            .font(NoopHTMLFont.sans(NoopType.footnote))
            .tracking(-0.15)
            .foregroundStyle(NoopHTMLColor.copy)
            .lineSpacing(4)
    }

    @ViewBuilder
    func dividedCard<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        let card = NoopHTMLCard(radius: 22, padding: 0) {
            VStack(spacing: 0) {
                content()
            }
            .padding(.horizontal, NoopSpace.cardPadding)
        }
        if settingsSurface {

            card.clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        } else {
            card
        }
    }

    func act5BackHeader(_ label: String, action: @escaping () -> Void) -> some View {
        NoopBackHeader(label: label, action: action)

            .padding(.horizontal, -2)

            .padding(.bottom, -10)
    }

    func copyRow(_ title: String, detail: String?, symbol: String? = nil, tint: Color = NoopHTMLColor.blue, value: String? = nil, action: (() -> Void)? = nil) -> some View {
        Button { action?() } label: {
            HStack(spacing: 13) {
                if let symbol { NoopIconTile(symbol: symbol, tint: tint) }
                if settingsSurface {

                    NoopSettingsTitleValue(title: title, value: value)
                } else {
                    VStack(alignment: .leading, spacing: 2) {
                        NoopRowTitle(text: title)
                        if let detail { NoopRowDetail(text: detail) }
                    }
                    Spacer(minLength: 8)
                    if let value {
                        Text(value.noopLocalized).font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.copy)
                    }
                }
                if action != nil { NoopChevron() }
            }
            .padding(.vertical, settingsSurface ? NoopSettingsRow.verticalPadding : 13)
            .frame(minHeight: settingsSurface ? NoopSettingsRow.minHeight : 58)
        }
        .noopRowPressStyle(settings: settingsSurface)
    }

    func toggleRow(_ title: String, detail: String, gate: String? = nil, persistent: Bool = false, badge: String? = nil,
                   symbol: String? = nil, tint: Color = .clear) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            settingsSwitchLine(title, detail: detail, badge: badge, symbol: symbol, tint: tint) {
                if isLater(title) {
                    NoopLaterChip()
                } else {
                    NoopA5TintToggle(isOn: isEnabled(title), tint: NoopSettingsColor.on, label: title) {
                        if persistent, isEnabled(title) {
                            labFlagToClear = title
                        } else {
                            flip(title)
                        }
                    }
                }
            }
            if let gate { settingsGateNote(gate) }
        }
    }

    func settingsSwitchLine<Trailing: View>(_ title: String, detail: String, badge: String? = nil,
                                            symbol: String? = nil, tint: Color = .clear,
                                            @ViewBuilder trailing: () -> Trailing) -> some View {
        HStack(spacing: 13) {
            if let symbol { NoopSettingsTile(symbol: symbol, tint: tint) }
            VStack(alignment: .leading, spacing: 3) {
                if let badge {

                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 2) {
                            NoopRowTitle(text: title)
                            NoopRowInfo(title: title, text: detail)
                            settingsBadge(badge).padding(.leading, 5)
                        }
                        VStack(alignment: .leading, spacing: 5) {
                            HStack(spacing: 2) {
                                NoopRowTitle(text: title)
                                NoopRowInfo(title: title, text: detail)
                            }
                            settingsBadge(badge)
                        }
                    }
                } else {
                    HStack(spacing: 2) {
                        NoopRowTitle(text: title)
                        NoopRowInfo(title: title, text: detail)
                    }
                }
                NoopRowDetail(text: detail)
            }
            Spacer(minLength: 8)
            trailing()
        }
        .padding(.vertical, settingsSurface ? NoopSettingsRow.verticalPadding : 13)
        .frame(minHeight: settingsSurface ? NoopSettingsRow.minHeight : nil)
    }

    func settingsBadge(_ badge: String) -> some View {
        let strap = badge == "writes to strap"
        return Text(badge.noopLocalized.noopCaps)
            .font(NoopHTMLFont.sans(NoopType.eyebrow, weight: .semibold))
            .noopCapsTracking(0.6)
            .foregroundStyle(strap ? Color(hex: 0xF6DCB4) : Color(hex: 0xC9D0EE))
            .padding(.horizontal, 7).frame(minHeight: 21)
            .background((strap ? Self.warm : Self.lavender).opacity(0.14), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            .fixedSize()
    }

    func settingsGateNote(_ text: String) -> some View {
        Text(text.noopLocalized)
            .font(NoopHTMLFont.sans(NoopType.eyebrow))
            .foregroundStyle(NoopSettingsColor.gate)
            .lineSpacing(3)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.bottom, 13)
    }

    func segmentRow(
        _ title: String,
        detail: String,
        choices: [String],
        disabledChoices: Set<String> = [],
        symbol: String? = nil,
        tint: Color? = nil
    ) -> some View {
        let live = liveChoice(title)
        let current = live?.wrappedValue ?? preferences[title] ?? ""
        let selection = Binding<String>(get: { current }, set: { choice in
            guard !disabledChoices.contains(choice) else { return }
            if let live {
                live.wrappedValue = choice
            } else {
                preferences[title] = choice
            }
        })
        return VStack(alignment: .leading, spacing: 9) {
            if let symbol {

                HStack(spacing: 13) {
                    NoopSettingsTile(symbol: symbol, tint: tint ?? NoopHTMLColor.blue)
                    HStack(spacing: 2) {
                        segmentTitle(title)
                        NoopRowInfo(title: title, text: detail)
                    }
                    Spacer(minLength: 0)
                }
            } else {

                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        segmentTitle(title)
                        Spacer()
                        segmentDetail(detail).multilineTextAlignment(.trailing)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        segmentTitle(title)
                        segmentDetail(detail)
                    }
                }
            }
            NoopTabs(options: choices.map { ($0, $0) }, selection: selection, disabled: disabledChoices, settingsTint: tint)
        }
        .padding(.vertical, 13)
    }

    private func segmentTitle(_ title: String) -> some View {
        Text(title.noopLocalized).font(.body).foregroundStyle(.white)
    }

    private func segmentDetail(_ detail: String) -> some View {
        Text(detail.noopLocalized).font(.footnote).foregroundStyle(NoopSettingsColor.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

extension NoopAct5Screens {

    var liveStrapDetail: String? {
        guard let registry = model.deviceRegistry else { return nil }
        let paired = NoopStraps.paired(registry.devices)

        guard let active = paired.first(where: { $0.id == registry.activeDeviceId }) ?? paired.first else { return nil }
        return active.displayName
    }

    func setSleepNeed(_ minutes: Int) {
        sleepNeedUserMinutes = minutes
        Task { await model.intelligence.analyzeRecent(); await model.repo.refresh() }
    }

}

struct NoopSettingsSearchMatch: ViewModifier {
    let id: String
    let namespace: Namespace.ID
    let enabled: Bool

    func body(content: Content) -> some View {
        if enabled {
            content.matchedGeometryEffect(id: id, in: namespace, properties: .position)
        } else {
            content
        }
    }
}

struct NoopA5TintToggle: View {
    let isOn: Bool
    let tint: Color

    var label: String? = nil
    let action: () -> Void

    var body: some View { NoopSwitch(isOn: isOn, label: label, action: action) }
}

struct NoopFourthTabPicker: View {
    let choices: [NoopFourthTab]
    let selected: NoopFourthTab
    let pick: (NoopFourthTab) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 2) {
                NoopRowTitle(text: "Fourth tab")
                NoopRowInfo(title: "Fourth tab", text: "the last tab in the bar")
            }
            HStack(spacing: 8) {
                ForEach(choices, id: \.self) { tab in tile(tab) }
            }
        }
        .padding(.vertical, 13)
        .sensoryFeedback(.selection, trigger: selected)
    }

    private func tile(_ tab: NoopFourthTab) -> some View {
        let on = tab == selected
        return Button { noopWithAnimation(NoopMotion.pop) { pick(tab) } } label: {
            VStack(spacing: 6) {
                Image(systemName: tab.symbol)
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(tab.tint)
                Text(tab.title.noopLocalized)
                    .font(.subheadline.weight(on ? .semibold : .regular))
                    .foregroundStyle(on ? .white : NoopSettingsColor.secondary)
                    .lineLimit(1).minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity).padding(.vertical, 12)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(on ? tab.tint.opacity(0.18) : NoopSettingsColor.track))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(on ? tab.tint.opacity(0.75) : .clear, lineWidth: 1.5))
            .contentShape(Rectangle())
        }
        .buttonStyle(NoopHTMLPressStyle())
        .accessibilityLabel(tab.title.noopLocalized)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}
