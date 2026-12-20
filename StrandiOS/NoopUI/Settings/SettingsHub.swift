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

    var settingsFixtureFocus: String? {
        #if DEBUG
        guard let index = CommandLine.arguments.firstIndex(of: "--noop-settings-focus"),
              CommandLine.arguments.indices.contains(index + 1) else { return nil }
        return CommandLine.arguments[index + 1]
        #else
        nil
        #endif
    }

    var settingsInitialScrollID: String? {
        #if DEBUG
        CommandLine.arguments.contains("--noop-settings-icons") ? "settings-app-icon" : nil
        #else
        nil
        #endif
    }

    var settingsZoneDetail: String {
        switch NoopZoneSource.current(profile) {
        case .custom: return "five bands set by you"
        case .manualMax: return "five bands from the maximum you set"
        case .estimated: return "five bands from an estimated maximum"
        case .unconfirmed: return "five bands; confirm your profile to calculate the limits"
        }
    }

    var settingsScreen: some View {
        let query = navigation.settingsQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        return NoopScreen(topInset: 56) {
            VStack(alignment: .leading, spacing: 12) {
                act5BackHeader("Today") { navigation.back(or: .today) }

                if query.isEmpty {

                    NoopCoffeeCard(open: { sheet = .coffee }, roadmap: { navigation.push(.settingsLater) })
                        .padding(.top, 4)
                    .transition(.opacity)

                    settingsStrapCard
                        .transition(.opacity)

                    ForEach(NoopSettingsPage.Block.allCases, id: \.self) { block in
                        VStack(alignment: .leading, spacing: 8) {
                            dividedCard {
                                let pages = NoopSettingsPage.allCases.filter { $0.block == block }
                                ForEach(Array(pages.enumerated()), id: \.element) { index, page in
                                    if index > 0 { Divider().overlay(NoopHTMLColor.border).padding(.leading, NoopSettingsRow.separatorInset) }
                                    settingsHubRow(page)
                                }
                            }
                        }
                        .transition(.opacity)
                    }

                    settingsVersionFooter
                        .padding(.top, 6)
                        .transition(.opacity)
                } else {
                    settingsSearchResults
                        .transition(.opacity)
                }
            }

            .animation(settingsMotionOff ? .easeInOut(duration: 0.15) : .smooth(duration: 0.24), value: query.isEmpty)
        }

        .scrollDismissesKeyboard(.immediately)
        .simultaneousGesture(TapGesture().onEnded {
            UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        })
        .onAppear {

            navigation.settingsFocus = nil
            navigation.settingsFocusGlowed = false
            #if DEBUG

            if let index = CommandLine.arguments.firstIndex(of: "--noop-settings-query"),
               CommandLine.arguments.indices.contains(index + 1), navigation.settingsQuery.isEmpty {
                navigation.settingsQuery = CommandLine.arguments[index + 1]
            }
            #endif
        }
    }

    @ViewBuilder var settingsStrapCard: some View {
        let devices = model.deviceRegistry?.devices ?? []
        let fitbitOnly = NoopStraps.fitbitOnly(devices)
        let fitbit = fitbitOnly || NoopStraps.hasFitbit || FitbitAirLink.available
        dividedCard {
            if !fitbitOnly {
                settingsStrapLine
            }
            if fitbit {
                if !fitbitOnly { Divider().overlay(NoopHTMLColor.border).padding(.leading, NoopSettingsRow.separatorInset) }
                settingsFitbitLine
            }
            if fitbitOnly {
                Divider().overlay(NoopHTMLColor.border).padding(.leading, NoopSettingsRow.separatorInset)
                settingsLine("Pair a strap", symbol: "plus.circle.fill", tint: Self.green) {
                    navigation.push(.pair)
                }
            }
        }
    }

    private var settingsFitbitLine: some View {
        let value = FitbitAirLink.battery.map { "\($0.level)%" } ?? googleHealthStateValue
        return settingsLine(Repository.fitbitHealthName, symbol: "applewatch", tint: Self.green, value: value) {
            navigation.settingsFocus = nil
            navigation.push(.fitbit)
        }
        .accessibilityLabel("Fitbit. \(Repository.fitbitHealthName). \(value)")
    }

    private var settingsStrapLine: some View {
        let name = liveStrapDetail
        let percent = battery
        let value: String = {
            guard name != nil else { return String(localized: "Pair") }
            switch StrapStatus(live) {
            case .ready, .syncing: return percent.map { "\($0)%" } ?? String(localized: "Connected")
            case .connecting: return String(localized: "Connecting")
            case .liveHeartRateOnly: return String(localized: "Heart rate only")
            case .needsYou: return String(localized: "Needs you")
            case .offline: return String(localized: "Offline")
            }
        }()
        return settingsLine(name ?? "Your strap", symbol: "applewatch", tint: Self.green, value: value) {
            navigation.settingsFocus = nil
            navigation.push(.settingsStrap)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Strap settings. \(name ?? String(localized: "No strap paired")). \(value)")
    }

    var settingsMotionOff: Bool { systemReduceMotion || quietMotionOn }

    func settingsSearchMatch(_ page: NoopSettingsPage) -> NoopSettingsSearchMatch {
        NoopSettingsSearchMatch(id: "settings-page-\(page.rawValue)", namespace: settingsSearchSpace, enabled: !settingsMotionOff)
    }

    func settingsTile(_ page: NoopSettingsPage, size: CGFloat = 29) -> some View {
        NoopSettingsTile(symbol: page.symbol, tint: page.tint, size: size)
    }

    func settingsHubRow(_ page: NoopSettingsPage) -> some View {
        Button {
            navigation.settingsFocus = nil
            navigation.push(page.route)
        } label: {
            HStack(spacing: 13) {
                settingsTile(page)
                NoopSettingsTitleValue(title: page.title)
                    .modifier(settingsSearchMatch(page))
                NoopChevron()
            }
            .padding(.vertical, NoopSettingsRow.verticalPadding)
            .frame(minHeight: NoopSettingsRow.minHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(NoopSettingsRowPressStyle())
    }

    func settingsLine(_ title: String, symbol: String, tint: Color, value: String? = nil, asset: String? = nil,
                      chevron: Bool = true, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 13) {
                NoopSettingsTile(symbol: symbol, tint: tint, asset: asset)
                NoopSettingsTitleValue(title: title, value: value)

                if chevron { NoopChevron() }
            }
            .padding(.vertical, NoopSettingsRow.verticalPadding)
            .frame(minHeight: NoopSettingsRow.minHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(NoopSettingsRowPressStyle())
    }

    func lineItem(_ tint: Color, _ id: String, _ title: String, _ detail: String, symbol: String, value: String? = nil, asset: String? = nil,
                  keywords: String = "", action: @escaping () -> Void) -> NoopSettingsItem {
        NoopSettingsItem(id: id, title: title, detail: detail, keywords: keywords, hasIcon: true) {
            AnyView(settingsLine(title, symbol: symbol, tint: tint, value: value, asset: asset, action: action))
        }
    }

    func actionItem(_ tint: Color, _ id: String, _ title: String, _ detail: String, symbol: String,
                    keywords: String = "", action: @escaping () -> Void) -> NoopSettingsItem {
        NoopSettingsItem(id: id, title: title, detail: detail, keywords: keywords, hasIcon: true) {
            AnyView(settingsLine(title, symbol: symbol, tint: tint, chevron: false, action: action))
        }
    }

    static let settingsAlertTitles = [
        "Battery alerts", "Recharge tonight", "Off-wrist reminder", "Sync reminder", "Your night is in",
        "Bedtime nudge", "Strain target reached", "A new best", "Weekly read", "Body age on Sunday", "Streak reminder", "Monday goals", "Backup reminder",
        "Morning stack after waking", "Morning stack missed, 3 h after waking", "Water reminders", "Water Live Activity"
    ]

    func settingsChoice(_ title: String) -> String? {
        (liveChoice(title)?.wrappedValue) ?? preferences[title]
    }

    var settingsVersionFooter: some View {
        Text("Aura \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "") (\(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "")) · everything on this phone")
            .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.faint).lineSpacing(4).padding(.horizontal, 2)
    }

    func settingsPageScreen(_ page: NoopSettingsPage) -> some View {
        let focus = navigation.settingsFocus ?? settingsFixtureFocus

        let sections = settingsSections(page).filter { !$0.items.isEmpty }
        let items = page == .later ? [] : sections.flatMap(\.items)
        return NoopScreen(topInset: 56, initialScrollID: focus ?? (page == .look ? settingsInitialScrollID : nil)) {
            VStack(alignment: .leading, spacing: 12) {
                act5BackHeader("Settings") { navigation.back(or: .settings) }
                if page == .about {

                    NoopAboutHeader()
                        .padding(.vertical, 6)
                        .opacity(settingsEntered ? 1 : 0)
                    NoopCoffeeCard { sheet = .coffee }
                }

                ForEach(sections) { section in
                    VStack(alignment: .leading, spacing: 8) {
                        if let title = section.title {
                            NoopSectionLabel(title).padding(.horizontal, 2).padding(.top, 8)
                        }
                        if let note = section.note {
                            Text(note.noopLocalized)
                                .font(NoopHTMLFont.sans(NoopType.caption))
                                .foregroundStyle(NoopSettingsColor.note)
                                .lineSpacing(4)
                                .fixedSize(horizontal: false, vertical: true)
                                .padding(.horizontal, 2)
                                .padding(.bottom, 2)
                        }
                        dividedCard {
                            ForEach(Array(section.items.enumerated()), id: \.element.id) { index, item in
                                if index > 0 {

                                    Divider().overlay(NoopHTMLColor.border)
                                        .padding(.leading, section.items[index - 1].hasIcon ? NoopSettingsRow.separatorInset : 0)
                                }
                                item.row()
                                    .environment(\.noopCompactRows, true)
                                    .id(item.id)

                                    .background {

                                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                                            .fill(page.tint.opacity(settingsGlowID == item.id ? 0.14 : 0))
                                            .padding(.horizontal, -9)
                                            .padding(.vertical, 3)
                                    }
                            }
                        }
                    }
                    .padding(.top, section.title == nil ? 3 : 0)
                }

                if page == .about {
                    Text("Built at night, on one phone, with one strap and a lot of coffee. Thanks for wearing it with me. — \(NoopAuraLinks.maker)")
                        .font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopHTMLColor.faint)
                        .lineSpacing(4).padding(.horizontal, 2).padding(.top, 6)
                }

                settingsResetFooter(page, changed: items.map(\.title).filter(settingsChanged))
            }
        }

        .sensoryFeedback(trigger: settingsSignature(items)) { _, _ in settingsResetting ? nil : .selection }
        .task {
            if page == .alerts { await readNotificationAuth() }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
            guard page == .alerts else { return }
            Task { await readNotificationAuth() }
        }
        .onAppear {
            if systemReduceMotion || quietMotionOn {
                settingsEntered = true
            } else {
                noopWithAnimation(.spring(response: 0.46, dampingFraction: 0.78).delay(0.05)) { settingsEntered = true }
            }
        }

        .task(id: focus) {
            guard let focus, !navigation.settingsFocusGlowed else { return }
            navigation.settingsFocusGlowed = true
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { settingsGlowID = nil; return }
            noopWithAnimation(NoopMotion.fadeOut) { settingsGlowID = focus }
            try? await Task.sleep(for: .milliseconds(1400))
            guard !Task.isCancelled else { settingsGlowID = nil; return }
            noopWithAnimation(.easeInOut(duration: 0.9)) { settingsGlowID = nil }
        }
    }

    @ViewBuilder
    func aiSwitchRow(_ title: String, detail: String, isOn: Bool, tint: Color, symbol: String? = nil, flip: @escaping () -> Void) -> some View {
        if settingsSurface {
            settingsSwitchLine(title, detail: detail, symbol: symbol, tint: tint) {
                NoopA5TintToggle(isOn: isOn, tint: NoopSettingsColor.on, label: title, action: flip)
            }
        } else {
        HStack(spacing: 13) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title.noopLocalized).font(NoopHTMLFont.sans(NoopType.footnote)).foregroundStyle(NoopHTMLColor.ink)
                Text(detail.noopLocalized).font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopSettingsColor.note)
            }
            Spacer(minLength: 8)
            NoopA5TintToggle(isOn: isOn, tint: tint, label: title, action: flip)
        }
        .padding(.vertical, 13)
        }
    }

    func agreeToCompanion(includeSensitive: Bool) {
        var grants = SveaDataGrants.all
        if !includeSensitive { grants.allowed.remove(.tender) }
        grants.save()
        UserDefaults.standard.set(grants.allowed.count, forKey: "noop.html.svea-grant-count")
        coach.dataConsent = true
        setCompanion(true)
        if sheet == .aiAgreement { sheet = nil }
        if !coach.isConfigured { navigation.push(.setup) }
    }

    func setCompanion(_ on: Bool) {
        companionOn = on
        ModelWatchBackgroundTask.updateSchedule()
        if !on {
            UserDefaults.standard.set(false, forKey: SveaProactiveBackgroundTask.enabledKey)
            coach.proactiveLevel = .off
            SveaProactiveBackgroundTask.updateSchedule(enabled: false)
        }
        NoopCompanionPublish.publish(trainedToday: false)
    }

    func toggleItem(_ tint: Color, _ id: String, _ title: String, _ detail: String, badge: String? = nil,
                    keywords: String = "", symbol: String? = nil) -> NoopSettingsItem {
        NoopSettingsItem(id: id, title: title, detail: detail, keywords: keywords, hasIcon: symbol != nil) {
            AnyView(toggleRow(title, detail: detail, badge: badge, symbol: symbol, tint: tint))
        }
    }

    func labItem(_ tint: Color, _ id: String, _ title: String, _ detail: String, badge: String? = nil, gate: String? = nil,
                 keywords: String = "", symbol: String? = nil) -> NoopSettingsItem {
        NoopSettingsItem(id: id, title: title, detail: detail, keywords: keywords, hasIcon: symbol != nil) {
            AnyView(labToggle(title, detail: detail, badge: badge, gate: gate, tint: tint, symbol: symbol))
        }
    }

    func linkItem(_ tint: Color, _ id: String, _ title: String, _ detail: String, symbol: String, value: String? = nil,
                  keywords: String = "", action: @escaping () -> Void) -> NoopSettingsItem {
        NoopSettingsItem(id: id, title: title, detail: detail, keywords: keywords, hasIcon: true) {
            AnyView(copyRow(title, detail: detail, symbol: symbol, tint: tint, value: value, action: action))
        }
    }

    private var languageDetail: String {
        AppLanguage.resolve(appLanguageRaw) == AppLanguage.atLaunch
            ? "the words in Aura; units and clock stay as set" : "close and reopen Aura to switch"
    }

    func segmentItem(_ tint: Color, _ id: String, _ title: String, _ detail: String, choices: [String],
                     disabled: Set<String> = [], keywords: String = "", symbol: String? = nil) -> NoopSettingsItem {
        NoopSettingsItem(id: id, title: title, detail: detail, keywords: keywords, hasIcon: symbol != nil) {
            AnyView(segmentRow(title, detail: detail, choices: choices, disabledChoices: disabled,
                               symbol: symbol, tint: symbol == nil ? nil : tint))
        }
    }

    var fourthTabItem: NoopSettingsItem {
        NoopSettingsItem(id: "look-fourth-tab", title: "Fourth tab", detail: "the last tab in the bar",
                         keywords: "tab bar nutrition food water hydration sleep replace swap") {
            AnyView(NoopFourthTabPicker(choices: NoopFourthTab.choices(foodOn: foodTrackingOn),
                                        selected: NoopFourthTab.resolved(fourthTabRaw, foodOn: foodTrackingOn)) { tab in
                fourthTabRaw = tab.rawValue
            })
        }
    }

    func ghostChatsItem(tint: Color) -> NoopSettingsItem {
        let current = CoachGhostLifetime(rawValue: ghostLifetimeRaw) ?? .untilClose
        return NoopSettingsItem(id: "svea-ghost", title: "Ghost chats go", detail: "Svea keeps nothing from a ghost chat",
                                keywords: "ghost private incognito unsaved chat disappear delete", hasIcon: true) {
            AnyView(Menu {
                Picker("Ghost chats go".noopLocalized, selection: $ghostLifetimeRaw) {
                    ForEach(CoachGhostLifetime.allCases, id: \.self) { Text($0.title).tag($0.rawValue) }
                }
            } label: {
                HStack(spacing: 13) {
                    NoopSettingsTile(symbol: "eye.slash.fill", tint: tint)
                    NoopSettingsTitleValue(title: "Ghost chats go", value: current.title)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 12, weight: .semibold)).foregroundStyle(NoopSettingsColor.secondary)
                }
                .padding(.vertical, NoopSettingsRow.verticalPadding)
                .frame(minHeight: NoopSettingsRow.minHeight)
                .contentShape(Rectangle())
            }
            .buttonStyle(NoopSettingsRowPressStyle()))
        }
    }

    var languageItem: NoopSettingsItem {
        let choices = AppLanguage.shipped.map { $0 == .system ? "iPhone" : $0.autonym }
        let binding = liveChoice("Language")
        return NoopSettingsItem(id: "look-language", title: "Language", detail: languageDetail,
                                keywords: "language translate english georgian ქართული", hasIcon: true) {
            AnyView(VStack(alignment: .leading, spacing: 0) {
                Menu {
                    Picker("Language".noopLocalized, selection: binding ?? .constant("iPhone")) {
                        ForEach(choices, id: \.self) { Text($0.noopLocalized).tag($0) }
                    }
                } label: {
                    HStack(spacing: 13) {
                        NoopSettingsTile(symbol: "globe", tint: Color(hex: 0x6FCFB4))
                        NoopSettingsTitleValue(title: "Language", value: binding?.wrappedValue ?? "iPhone")
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.system(size: 12, weight: .semibold)).foregroundStyle(NoopSettingsColor.secondary)
                    }
                    .padding(.vertical, NoopSettingsRow.verticalPadding)
                    .frame(minHeight: NoopSettingsRow.minHeight)
                    .contentShape(Rectangle())
                }
                .buttonStyle(NoopSettingsRowPressStyle())

                if AppLanguage.resolve(appLanguageRaw) != AppLanguage.atLaunch { settingsGateNote(languageDetail) }
            })
        }
    }

    func settingsSections(_ page: NoopSettingsPage) -> [NoopSettingsSection] {

        return settingsBaseSections(page)
    }

    static let settingsToggleDefaults: [String: Bool] = [
        "Journal reminder": true,

        "Keep the screen on in a workout": false, "Find workouts you didn't start": true, "Weather on sessions": false, "Auto-pause runs": false, "Auto-pause rides": false, "Voice cues": false, "Heart rate in voice cues": true, "Lift on the Lock Screen": true, "Fitness Focus during sessions": true,
        "Live heart rate in the Dynamic Island": true, "Sync on the Lock Screen": true,
        "Hourly sync at any charge": false, "Recharge tonight": true, "Strain target reached": false,
        "Power saving": false, "Pause the HRV stream when low": true,
        "Continuous HRV capture": false, "Overnight only": true, "Broadcast heart rate": false,
        "Quiet hours": false, "Battery alerts": true, "Off-wrist reminder": true, "Sync reminder": true, "Exponential strain": false, "Strength in Strain": false, "Body shape in body age": false,
        "Your night is in": true, "Bedtime nudge": false, "A new best": false, "Weekly read": false, "Body age on Sunday": true, "Streak reminder": true, "Monday goals": true, "Hide the tab bar while scrolling": false, "Food tracking": true,
        "Backup reminder": true, "Tell me when one ends": true, "Morning stack after waking": false, "Morning stack missed, 3 h after waking": true, "Water reminders": true, "Water Live Activity": true,
        "Reduce motion in Aura": false
    ]

    func settingsChanged(_ title: String) -> Bool {
        if let start = Self.settingsToggleDefaults[title] { return labControlIsOn(title) != start }
        switch title {
        case "Units": return settingsChoice("Units") != (NoopDefaults.regionUnitSystem == .imperial ? "Imperial" : "Metric")
        case "Temperature":
            return settingsChoice("Temperature") != (settingsChoice("Units") == "Imperial" ? "°F" : "°C")
        case "Strain": return settingsChoice("Strain") == "0–21"
        case "Clock": return ClockFormatPreference.from(stored: clockRaw) != .system
        case "Day ends at": return DayCycleMode.persisted(dayCycleModeRaw) != .sleepOnset
        case "Fourth tab": return NoopFourthTab.resolved(fourthTabRaw, foodOn: foodTrackingOn) != NoopFourthTab.resolved("", foodOn: foodTrackingOn)
        case "Power saving at": return powerSavingPct != 20
        case "Speak every": return voiceCuesIntervalRaw != VoiceCues.Interval.km.rawValue
        default: return false
        }
    }

    func settingsReset(_ title: String) {
        if let start = Self.settingsToggleDefaults[title] {
            guard labControlIsOn(title) != start else { return }
            if title == "Broadcast heart rate" { toggleLabControl(title) } else { flip(title) }
            return
        }
        switch title {

        case "Units": UserDefaults.standard.removeObject(forKey: UnitPrefs.systemKey)
        case "Temperature": temperatureRaw = ""
        case "Strain": effortScaleRaw = ""
        case "Clock": clockRaw = ClockFormatPreference.system.rawValue
        case "Day ends at": setDayCycle(.sleepOnset)
        case "Fourth tab": fourthTabRaw = NoopFourthTab.nutrition.rawValue
        case "Power saving at": powerSavingPct = 20; model.applyPowerSaving()
        case "Speak every": voiceCuesIntervalRaw = VoiceCues.Interval.km.rawValue
        default: break
        }
    }

    func setDayCycle(_ mode: DayCycleMode) {
        guard DayCycleMode.persisted(dayCycleModeRaw) != mode else { return }
        dayCycleModeRaw = mode.rawValue
        Task { await model.intelligence.analyzeRecent(); await model.repo.refresh() }
    }

    func settingsSignature(_ items: [NoopSettingsItem]) -> String {
        items.map { labControlIsOn($0.title) ? "1" : "0" }.joined()
    }

    @ViewBuilder
    func settingsResetFooter(_ page: NoopSettingsPage, changed: [String]) -> some View {
        if !changed.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Button { confirmingSettingsReset = true } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "arrow.counterclockwise").font(.system(size: 13, weight: .semibold))
                        Text("Reset \(page.title) to how Aura starts")
                            .font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold))
                    }
                    .foregroundStyle(page.tint)
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: 48)
                    .background(page.tint.opacity(0.08), in: RoundedRectangle(cornerRadius: NoopRadius.button, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: NoopRadius.button, style: .continuous).stroke(page.tint.opacity(0.24), lineWidth: 0.5))
                }
                .buttonStyle(NoopHTMLPressStyle())
                Text("Changed from how Aura starts: \(changed.formatted(.list(type: .and))). Resetting puts them back; your data stays as it is.")
                    .font(NoopHTMLFont.sans(NoopType.caption))
                    .foregroundStyle(NoopSettingsColor.note)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 2)
            }
            .padding(.top, 14)
            .transition(.opacity)
            .confirmationDialog(String(localized: "Reset \(page.title)?"), isPresented: $confirmingSettingsReset, titleVisibility: .visible) {
                Button(changed.count == 1 ? String(localized: "Reset 1 setting") : String(localized: "Reset \(changed.count) settings"), role: .destructive) {
                    settingsResetting = true
                    noopWithAnimation(NoopMotion.reveal) { changed.forEach(settingsReset) }
                    NoopHaptics.play(.save)

                    Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(300))
                        settingsResetting = false
                    }
                }
                Button("Keep them", role: .cancel) {}
            } message: {
                Text(changed.joined(separator: ", "))
            }
        }
    }

    func settingsBaseSections(_ page: NoopSettingsPage) -> [NoopSettingsSection] {

        let tint = page.tint
        switch page {
        case .today:
            return [NoopSettingsSection(items: [
                toggleItem(tint, "today-journal", "Journal reminder", "The seven-day strip on Today. Off removes it entirely.",
                           keywords: "journal strip log behaviour today", symbol: "book.closed.fill"),
                toggleItem(tint, "today-sky", "Weather sky", "The weather outside behind the top of Today, as it is now and at this time of day. Uses the place below, shared with Water's hot days, and asks Open-Meteo at most every 30 minutes, sending only that place.",
                           keywords: "weather sky background rain sun clouds header", symbol: "cloud.sun.fill"),
                NoopSettingsItem(id: "today-sky-land", title: "Landscape", detail: "an optional scene under the weather sky",
                                 keywords: "weather sky landscape mountains sea city forest hills scene", hasIcon: true) {
                    AnyView(NoopSkyLandRow())
                },
                NoopSettingsItem(id: "today-sky-place", title: "Place", detail: "where the weather sky reads the weather",
                                 keywords: "weather sky city place location town", hasIcon: true) {
                    AnyView(NoopWeatherPlaceRow())
                },
                linkItem(NoopIntakeTone.water, "today-hydration", "Hydration", "a water log with a goal that follows your sex and the day’s strain",
                          symbol: "drop.fill", keywords: "water drink cups tracker") { navigation.push(.hydration) }
            ])]

        case .sleep:

            let night = NoopHTMLColor.night, wake = Color(hex: 0xF2B45C)
            let needSetByYou = SleepNeedPrefs.userMinutes() != nil
            var yourSleep = [linkItem(night, "sleep-need", "Your sleep need", needSetByYou ? "set by you" : "what sleep debt and Rest measure against",
                                      symbol: "moon.fill", value: NoopRestRecord.duration(you.needMin),
                                      keywords: "need target hours debt") { choosingSleepNeed = true }]
            if let onset = you.usualOnsetHour {
                yourSleep.append(NoopSettingsItem(id: "sleep-bedtime", title: "Your bedtime hour", detail: "learned from your nights", keywords: "bedtime onset usual", hasIcon: true) {
                    AnyView(copyRow("Your bedtime hour", detail: "learned from your nights", symbol: "bed.double.fill", tint: night, value: NoopYouRecord.clock(onset)))
                })
            }
            let deleted = model.repo.dismissedSleepManagementWindows().count + NotSleepMarks.all().count
            if deleted > 0 {
                yourSleep.append(linkItem(night, "sleep-deleted", "Deleted sleep", "nights you deleted or marked awake, to bring back",
                                          symbol: "trash.fill", value: "\(deleted)",
                                          keywords: "deleted removed restore bring back missing night") { sheet = .deletedSleep })
            }
            return [
                NoopSettingsSection(title: "Your sleep", items: yourSleep),
                NoopSettingsSection(title: "Alerts", items: [
                    alertsLinkItem("sleep-alerts", "Sleep alerts", titles: ["Your night is in", "Bedtime nudge"], focus: "alerts-night")
                ]),
                NoopSettingsSection(title: "Waking", items: [
                    linkItem(wake, "sleep-alarm", "Smart alarm", "a buzz on the strap at the time you set", symbol: "alarm.fill",
                             keywords: "alarm wake window wake-up") { navigation.push(.alarm) }
                ])
            ]

        case .fitness:

            let progress = Color(hex: 0xF2B45C), heart = NoopTodayTile.heart.tint.0, record = NoopHTMLColor.volt
            let voice = Color(hex: 0x4FB8E8), after = Color(hex: 0x8E9BFF), routes = Color(hex: 0xEF7A5A)
            var goalItems = [toggleItem(progress, "fitness-goals", "Goals", "Week, month and year goals, and three weekly quests. Still being finished.", badge: String(localized: "beta"),
                                        keywords: "goals quests targets opt in enable", symbol: "target")]
            if goalsStore.goalsOn {
                goalItems.append(toggleItem(progress, "fitness-streaks", "Streaks", "A daily streak that counts rest, with chests and rewards. It starts at day one the day you turn it on. Still being finished.", badge: String(localized: "beta"),
                                            keywords: "streak flame chest rewards gifts opt in enable", symbol: "flame.fill"))
            }
            return [NoopSettingsSection(title: "Goals and streaks", items: goalItems),
                    NoopSettingsSection(title: "Heart rate", items: [
                NoopSettingsItem(id: "fitness-max-hr", title: "Maximum heart rate",
                                 detail: "The top of your zones.", keywords: "max hr bpm zones override", hasIcon: true) {

                    AnyView(stepperRow("Maximum heart rate",
                                       detail: profile.hrMaxOverride > 0 ? (profile.hrMaxSource == "measured" ? String(localized: "held for 30 seconds, measured on you") : String(localized: "manual override")) : "",
                                       value: profile.hrMaxOverride > 0 || profileConfirmed ? String(localized: "\(profile.hrMax) bpm") : "\u{2014}",
                                       symbol: "bolt.heart.fill", tint: heart,
                                       minus: { profile.setManualMax(max(100, profile.hrMax - 1)) },
                                       plus: { profile.setManualMax(min(230, profile.hrMax + 1)) }))
                },
                linkItem(heart, "fitness-zones", "Your zones", settingsZoneDetail, symbol: "heart.circle.fill",
                         keywords: "heart rate training bands maximum") { navigation.enter(.zones, from: .settingsFitness) }
            ]), NoopSettingsSection(title: "Recording", items: [
                toggleItem(record, "fitness-screen-on", "Keep the screen on in a workout", "Holds the screen awake while a manual recording runs.",
                           keywords: "awake display lock", symbol: "sun.max.fill"),
                linkItem(record, "fitness-plates", "Plates and bars", "what the bar is loaded from in a workout", symbol: "scalemass.fill",
                         keywords: "plates bar barbell ez trap gym equipment kg lb weights") { sheet = .gymKit },
                toggleItem(record, "fitness-lift-activity", "Lift on the Lock Screen", "Your current set and the rest timer on the Lock Screen and in the Dynamic Island while you lift.",
                           keywords: "live activity dynamic island rest timer lifting", symbol: "dumbbell.fill"),
                toggleItem(record, "fitness-focus", "Fitness Focus during sessions", "Starts an Apple workout with each session, so a Fitness Focus set to follow workouts turns on. iOS 26 or later.",
                           keywords: "focus do not disturb workout session apple fitness", symbol: "moon.circle.fill"),
                toggleItem(record, "fitness-autopause-run", "Auto-pause runs", "Stops the clock and the route when you stop running, at a light or a gate, and starts them again when you move. Uses GPS and your step count, so it works with the phone in a pocket.",
                           keywords: "auto pause stop red light running", symbol: "figure.run"),
                toggleItem(record, "fitness-autopause-ride", "Auto-pause rides", "Stops the clock and the route when the bike stops, and starts them again when you ride on.",
                           keywords: "auto pause stop cycling bike", symbol: "figure.outdoor.cycle"),
                toggleItem(record, "fitness-weather", "Weather on sessions", "Temperature, wind and sky on runs and rides with a route. Asks Open-Meteo once per session, sending only the area where it started (about 1 km) and the date. Never while Route privacy hides all maps.",
                           keywords: "weather temperature wind rain open-meteo", symbol: "cloud.sun.fill")
            ]), NoopSettingsSection(title: "Voice cues", items: [
                toggleItem(voice, "fitness-voice", "Voice cues", "On runs and rides with GPS, says each split: distance, time, the split's pace and your heart rate, and when the session pauses or resumes. Music gets quieter while it speaks.",
                           keywords: "voice audio spoken announce split pace coach", symbol: "speaker.wave.2.fill"),
                segmentItem(voice, "fitness-voice-interval", "Speak every", "how often voice cues speak", choices: Self.voiceIntervalChoices.map(\.1),
                            keywords: "voice cue interval kilometre mile", symbol: "timer"),
                linkItem(voice, "fitness-voice-picker", "Voice", WorkoutVoiceCues.chosenName, symbol: "waveform",
                         keywords: "voice cue speaker premium siri natural") { sheet = .voicePicker },
                toggleItem(voice, "fitness-voice-hr", "Heart rate in voice cues", "Adds the strap's heart rate to each split.",
                           keywords: "voice cue heart rate bpm", symbol: "heart.fill")
            ]), NoopSettingsSection(title: "Activity detection", items: [
                toggleItem(after, "fitness-detect", "Find workouts you didn't start", "When your heart rate shows a workout you didn't record, Aura adds it as a detected activity you can rename, correct or delete.",
                           keywords: "auto detect workouts sessions detection detected activities automatic log", symbol: "sparkles")
            ] + (autoLogOn ? [
                toggleItem(after, "fitness-detect-notice", "Tell me when one ends", "One silent notice when a detected activity has finished, so you can say what it was. Unanswered, it waits in Fitness and on Today.",
                           keywords: "workout detected activity confirm notification notice", symbol: "bell.fill")
            ] : [])), NoopSettingsSection(title: "Routes and apps", items: [
                    linkItem(routes, "fitness-route-privacy", "Route privacy", "what others see of where you run and ride", symbol: "eye.slash.fill",
                             keywords: "privacy zone hide start finish home map gps location strava share") { sheet = .routePrivacy },
                    linkItem(routes, "fitness-hevy", "Hevy", HevySync.shared.hasKey ? "connected · workouts, routines and body in step" : "bring your Hevy workouts, routines and body in",
                             symbol: "dumbbell.fill", value: HevySync.shared.hasKey ? "On" : nil, keywords: "lifting workouts routines api key sync") { sheet = .hevy },
                    linkItem(routes, "fitness-strava", "Strava", StravaSync.shared.isConnected ? "connected · sessions out, activities and maps in" : "sessions to Strava, Strava activities and maps here",
                             symbol: "figure.run", value: StravaSync.shared.isConnected ? "On" : nil, keywords: "strava upload sync activities runs rides api") { sheet = .strava },
                    linkItem(routes, "fitness-intervals", "Intervals.icu", IntervalsSync.shared.isConnected ? "connected · sessions out as FIT files" : "sessions to Intervals.icu with heart rate, power and cadence",
                             symbol: "chart.xyaxis.line", value: IntervalsSync.shared.isConnected ? "On" : nil, keywords: "intervals icu upload fit training api key") { sheet = .intervals }
            ])]

        case .scores:

            return [NoopSettingsSection(items: [
                segmentItem(NoopHTMLColor.blue, "scores-effort", "Strain", "display only — Strain is stored 0–100", choices: ["0–100", "0–21"],
                            keywords: "strain scale 21 effort scale", symbol: "flame.fill"),
                toggleItem(Color(hex: 0x8E9BFF), "scores-exponential", "Exponential strain",
                           "Scores Strain on an exponential curve (Banister) instead of heart-rate zones, so hard minutes count far more and a lifting hour no longer reads near zero. Re-scores your history; both reach the same maximum.",
                           keywords: "banister trimp strain curve lifting intensity", symbol: "chart.line.uptrend.xyaxis"),
                toggleItem(NoopHTMLColor.aqua, "scores-waist", "Body shape in body age",
                           "Adds your waist against your height to body age, from the newest waist logged or from Apple Health in the last 90 days, or your profile's. Without a waist, your scale's body fat, averaged over at least three weigh-ins in 30 days, under 60. Only above the healthy range does either add years. Experimental.",
                           keywords: "waist height ratio body age shape belly tape measure scale", symbol: "figure.stand"),
                toggleItem(NoopHTMLColor.volt, "scores-strength", "Strength in Strain",
                           "Strength sessions you rate after training add to Strain beyond your heart rate, more for a harder or longer session. Experimental.",
                           keywords: "strength lifting rpe strain effort muscles", symbol: "dumbbell.fill"),
                NoopSettingsItem(id: "scores-recalibrate", title: "Recalibrate your baselines",
                                 detail: "Restart the four-night build-up if a bad week — being ill, a flight — set it wrong.",
                                 keywords: "baselines recovery charge hrv resting pulse respiration skin temperature restart reset", hasIcon: true) {
                    AnyView(recalibrateBaselinesRow)
                }
            ]),
            NoopSettingsSection(title: "Alerts", items: [
                alertsLinkItem("scores-alerts", "Progress alerts", titles: ["Strain target reached", "A new best", "Weekly read", "Body age on Sunday"], focus: "alerts-effort-target")
            ])]

        case .you:
            return [NoopSettingsSection(items: [
                linkItem(tint, "you-profile", "Profile", "photo, name, date of birth and sex", symbol: "person.crop.circle.fill",
                         keywords: "profile photo birth sex name") { navigation.profileSheetPresented = true },
                linkItem(Color(hex: 0xF2B45C), "you-body", "Body", "height, weight and waist", symbol: "ruler.fill",
                         keywords: "height weight waist measurements") { navigation.push(.fitnessBody) },
                NoopSettingsItem(id: "you-scale", title: "Smart scale",
                                 detail: "Adds Measure now to Body.", keywords: "scale weight body composition xiaomi s400 renpho eufy etekcity huawei yunmai beurer omron weigh", hasIcon: true) {
                    AnyView(VStack(alignment: .leading, spacing: 0) {
                        settingsSwitchLine("Smart scale",
                                           detail: "Adds Measure now to Body, to weigh in and read your body composition directly from the scale.",
                                           symbol: "scalemass.fill", tint: NoopHTMLColor.aqua) {
                            NoopA5TintToggle(isOn: smartScaleOn, tint: NoopSettingsColor.on, label: "Smart scale") { smartScaleOn.toggle() }
                        }
                        if smartScaleOn { NoopScaleToggle().padding(.bottom, 14) }
                    })
                },
            ])]

        case .strap:

            let power = Color(hex: 0x34C759), capture = Color(hex: 0x8E9BFF), log = Color(hex: 0x98A2A8)
            return [
                NoopSettingsSection(items: [
                    NoopSettingsItem(id: "strap-steps", title: "Step calibration",
                                     detail: "Counter ticks per step.", keywords: "steps counter ticks high", hasIcon: true) {
                        AnyView(stepperRow("Step calibration", detail: "counter ticks per step — leave at 1.0 unless steps run high",
                                           value: String(format: "%.1f", locale: AppLanguage.activeLocale, profile.stepTicksPerStep),
                                           symbol: "shoeprints.fill", tint: tint,
                                           minus: { profile.stepTicksPerStep = max(0.5, profile.stepTicksPerStep - 0.1) },
                                           plus: { profile.stepTicksPerStep = min(3, profile.stepTicksPerStep + 0.1) }))
                    },
                    linkItem(tint, "strap-device", "Your strap", "connection, battery, sensors and sync", symbol: "applewatch",
                             keywords: "connection battery sensors sync now") { navigation.push(.strap) },
                    linkItem(tint, "strap-manage", "Manage straps", "pair, switch or forget a strap", symbol: "arrow.left.arrow.right",
                             keywords: "pair switch forget rename band devices") { navigation.enter(.devices, from: .strap) },
                    linkItem(tint, "strap-automations", "Automations", "what the strap does on its own, and what a tap on it does", symbol: "sparkles",
                             keywords: "double tap move reminder stress check-ins illness zone buzz") { navigation.push(.automations) },
                    toggleItem(tint, "strap-island", "Live heart rate in the Dynamic Island", "All day, on the Lock Screen too. A workout or timer shows its own banner either way.",
                               keywords: "live activity lock screen bpm", symbol: "heart.fill"),
                    NoopSettingsItem(id: "strap-island-style", title: "Banner style", detail: "Pulse, Ring or Minimal",
                                     keywords: "live activity lock screen dynamic island banner look style ring minimal pulse") {
                        AnyView(NoopLiveStylePicker())
                    },
                    toggleItem(tint, "strap-sync-activity", "Sync on the Lock Screen", "A long sync shows its progress on the Lock Screen and in the Dynamic Island, then goes.",
                               keywords: "live activity sync progress history", symbol: "arrow.triangle.2.circlepath")
                ]),
                NoopSettingsSection(title: "Alerts", items: [
                    alertsLinkItem("strap-alerts", "Strap alerts", titles: ["Battery alerts", "Recharge tonight", "Off-wrist reminder", "Sync reminder"], focus: "alerts-battery")
                ]),
                NoopSettingsSection(title: "Battery", items: [
                    toggleItem(power, "strap-power-saving", "Power saving", "Syncs every 45 minutes instead of 15 once the strap is low and discharging. Never while charging.",
                               keywords: "battery low sync 45 minutes", symbol: "leaf.fill"),
                    segmentItem(power, "strap-power-at", "Power saving at", "the strap battery that starts it", choices: ["10%", "20%", "30%"],
                                keywords: "battery threshold percent", symbol: "battery.25percent"),
                    labItem(power, "strap-hourly", "Hourly sync at any charge", "Syncs once an hour whatever the battery, not only when low. Nothing is lost: the strap keeps its history until it is read.",
                            gate: "Follows Power saving — with it off, this does nothing.",
                            keywords: "battery sync hourly cadence low refresh", symbol: "clock.arrow.circlepath"),
                    toggleItem(power, "strap-pause-hrv", "Pause the HRV stream when low", "Releases the always-on stream too. Costs overnight variability detail on that night only.",
                               keywords: "battery hrv stream", symbol: "pause.circle.fill")
                ]),
                NoopSettingsSection(title: "Capture", items: [
                    labItem(capture, "strap-continuous-hrv", "Continuous HRV capture", "Holds the dense beat-to-beat stream armed so overnight variability has more to work with. Costs roughly a day of battery.",
                            keywords: "hrv beat-to-beat stream variability", symbol: "waveform.path.ecg"),
                    labItem(capture, "strap-hrv-overnight", "Overnight only", "Arms that stream inside quiet hours instead of around the clock. Most of the benefit, a fraction of the cost.",
                            gate: "Follows Continuous HRV capture — with the switch above off, this does nothing.",
                            keywords: "hrv night stream", symbol: "moon.fill"),
                    labItem(capture, "strap-broadcast", "Broadcast heart rate", "Makes the strap advertise its pulse as a standard sensor, so a bike computer or a gym machine can read it.",
                            badge: "writes to strap", keywords: "bluetooth sensor bike gym machine ant", symbol: "dot.radiowaves.left.and.right")
                ]),

                NoopSettingsSection(title: "Strap log", items: [
                    actionItem(log, "strap-log-copy", "Copy the strap log", "the connection and protocol trace, as text", symbol: "doc.on.doc.fill",
                               keywords: "log logs diagnostics trace bug report copy") { runLabAction("Copy the strap log") },
                    actionItem(log, "strap-log-share", "Share the strap log", "the same trace as a file", symbol: "square.and.arrow.up.fill",
                               keywords: "log logs diagnostics file send bug report share") { runLabAction("Share the strap log") },
                    NoopSettingsItem(id: "strap-log-daily", title: "Save one copy of the log a day",
                                     detail: "A timestamped file at 22:00, on this phone. Off by default.",
                                     keywords: "log logs daily automatic file debug diagnostics", hasIcon: true) {
                        AnyView(settingsSwitchLine("Save one copy of the log a day",
                                                   detail: "A timestamped file at 22:00, on this phone. Off by default.",
                                                   symbol: "calendar.badge.clock", tint: log) {
                            NoopA5TintToggle(isOn: dailyLogOn, tint: NoopSettingsColor.on, label: "Save one copy of the log a day") {
                                let on = !dailyLogOn
                                dailyLogOn = on
                                if on { ScheduledDebugExport.setTimeMinutes(22 * 60) }
                                ScheduledDebugExport.setEnabled(on)
                            }
                        })
                    }
                ])
            ]

        case .alerts:

            return [
                NoopSettingsSection(items: [
                    NoopSettingsItem(id: "alerts-permission", title: "Notification permission",
                                     detail: "whether iOS lets Aura’s notices through at all",
                                     keywords: "allow permission ios banners sounds denied blocked") {
                        AnyView(notificationPermissionRow(tint: tint))
                    },
                    toggleItem(Color(hex: 0x8E9BFF), "alerts-quiet", "Quiet hours", "Nothing buzzes between your anchor and your usual wake, whatever else is on.",
                               keywords: "do not disturb silence night buzz", symbol: "moon.zzz.fill")
                ]),

                NoopSettingsSection(title: "Strap", items: NoopStraps.fitbitOnly(model.deviceRegistry?.devices ?? []) ? [] : [
                    toggleItem(NoopHTMLColor.blue, "alerts-battery", "Battery alerts", "One notice at 15% and one when it finishes charging. Never twice for the same crossing.",
                               keywords: "charging low battery", symbol: "battery.25percent"),
                    toggleItem(NoopHTMLColor.blue, "alerts-recharge", "Recharge tonight", "An early notice when the strap has about a day of runtime left, at most once per charge. Follows Battery alerts.",
                               keywords: "battery estimate runtime predictive charge", symbol: "bolt.fill"),
                    toggleItem(NoopHTMLColor.blue, "alerts-off-wrist", "Off-wrist reminder", "One notice when the strap has been off your wrist for ten minutes. Not while it charges.",
                               keywords: "wear wrist", symbol: "hand.raised.slash.fill"),
                    toggleItem(NoopHTMLColor.blue, "alerts-sync", "Sync reminder", "A silent notice when the strap hasn’t synced for three hours, usually because Aura was swiped away. Every sync pushes it back.",
                               keywords: "not synced swiped away", symbol: "arrow.triangle.2.circlepath")
                ]),
                NoopSettingsSection(title: "Sleep", items: [
                    toggleItem(NoopHTMLColor.night, "alerts-night", "Your night is in", "Once last night is scored, its sleep and recovery. Not when Aura is already open.",
                               keywords: "morning sleep charge scored", symbol: "sunrise.fill"),
                    toggleItem(NoopHTMLColor.night, "alerts-bedtime", "Bedtime nudge", "Thirty minutes before the bedtime that gets you your own sleep need before your usual wake. Learned per weekday after fourteen nights.",
                               keywords: "wind down bedtime reminder", symbol: "bed.double.fill")
                ]),
                NoopSettingsSection(title: "Stacks", items: [
                    toggleItem(Color(hex: 0xF0965A), "alerts-stack-wake", "Morning stack after waking", "Your morning stack's reminder comes 15 minutes after the strap sees you up, instead of at a set time. Off by default.",
                               keywords: "supplements stack vitamins morning wake reminder", symbol: "pills.fill"),
                    toggleItem(Color(hex: 0xF0965A), "alerts-stack-followup", "Morning stack missed, 3 h after waking", "One reminder three hours after the strap sees you up, when something from your morning stack is still not ticked. Nothing when it's done. On by default.",
                               keywords: "supplements stack vitamins forgot missed afternoon reminder", symbol: "pills.fill")
                ]),
                NoopSettingsSection(title: "Nutrition", items: [
                    toggleItem(NoopIntakeTone.water, "alerts-water", "Water reminders", "Only when you fall a glass behind your pace, three a day at most and none in the two hours before bed. Log your usual glass from the notice. Only after you've logged water in the last three days.",
                               keywords: "water hydration drink glass reminder", symbol: "drop.fill"),
                    toggleItem(NoopIntakeTone.water, "alerts-water-live", "Water Live Activity", "Your glass on the Lock Screen and in the Dynamic Island through the day, with a button for your usual glass. It turns murky when you fall a glass behind. Starts when you open Aura, only after you've logged water in the last three days.",
                               keywords: "water hydration live activity lock screen dynamic island glass", symbol: "lock.iphone")
                ]),
                NoopSettingsSection(title: "Progress", items: [
                    toggleItem(Color(hex: 0xF2B45C), "alerts-effort-target", "Strain target reached", "Once a day, when today's Strain reaches the low end of the target band on your Today ring.",
                               keywords: "strain target optimal effort goal", symbol: "target"),
                    toggleItem(Color(hex: 0xF2B45C), "alerts-best", "A new best", "When last night beat three months on HRV, resting pulse or recovery. Never more than one a day.",
                               keywords: "record hrv resting personal best", symbol: "trophy.fill"),
                    toggleItem(Color(hex: 0xF2B45C), "alerts-weekly", "Weekly read", "Sunday at seven: sleep, recovery and sessions against the week before. Off by default.",
                               keywords: "week summary sunday digest", symbol: "calendar"),
                    toggleItem(Color(hex: 0xF2B45C), "alerts-body-age-week", "Body age on Sunday", "Sunday at six: how body age changed this week and the factor that moved it most.",
                               keywords: "body age week sunday recap pace", symbol: "hourglass"),

                ] + (goalsStore.streaksOn ? [
                    toggleItem(Color(hex: 0xF2B45C), "alerts-streak", "Streak reminder", "At eight in the evening when your streak would end at midnight, and in the morning when low recovery makes the day earned rest. From six, a countdown on the Lock Screen when you open Aura.",
                               keywords: "streak flame reminder rest goals countdown live activity", symbol: "flame.fill"),
                    segmentItem(Color(hex: 0xF2B45C), "alerts-streak-alarm", "Streak alarm", "A real alarm, through silent mode, only on evenings the streak would end. Gone once a session counts.",
                                choices: ["Off"] + StreakAlarm.times.map(\.noopClock),
                                keywords: "streak alarm ring wake loud", symbol: "alarm.fill")
                ] : []) + (goalsStore.goalsOn ? [
                    toggleItem(Color(hex: 0xF2B45C), "alerts-goals-week", "Monday goals", "Monday at nine: last week's goals and days kept, and the new week to set up.",
                               keywords: "goals week monday recap distance", symbol: "flag.checkered")
                ] : [])),
                NoopSettingsSection(title: "Data", items: [
                    toggleItem(Color(hex: 0x98A2A8), "alerts-backup", "Backup reminder", "Your record lives only on this phone. A quiet reminder when the last backup is a month old.",
                               keywords: "backup month", symbol: "externaldrive.fill")
                ]),
            ]

        case .svea:

            let biscuit = Color(hex: 0xF0965A)
            let companion = NoopSettingsItem(id: "ai-companion", title: "AI companion",
                                             detail: "Svea, using a model you choose. Off, nothing talks to a model.",
                                             keywords: "ai svea coach opt in off", hasIcon: true) {
                AnyView(aiSwitchRow("AI companion", detail: "Svea, using a model you choose. Off, nothing talks to a model.",
                                    isOn: companionOn, tint: tint, symbol: "bubble.left.and.bubble.right.fill") {
                    if companionOn { setCompanion(false) } else { sheet = .aiAgreement }
                })
            }
            guard companionOn else { return [NoopSettingsSection(items: [companion])] }
            let biscuitSwitch = NoopSettingsItem(id: "ai-biscuit", title: "Biscuit (beta)",
                                                 detail: "A face for Svea, living in the tab bar. Still being finished.",
                                                 keywords: "biscuit companion character beta", hasIcon: true) {
                AnyView(aiSwitchRow("Biscuit (beta)", detail: "A face for Svea, living in the tab bar. Still being finished.",
                                    isOn: biscuitOn, tint: biscuit, symbol: NoopSettingsTile.biscuitFace) {
                    biscuitOn.toggle()
                    NoopCompanionPublish.publish(trainedToday: false)
                })
            }
            return [NoopSettingsSection(items: [companion]), NoopSettingsSection(items: [
                linkItem(tint, "svea-provider", "Provider and key", "which model answers, with your own key", symbol: "key.fill",
                         keywords: "model anthropic openai api key coach ai") { navigation.push(.setup) },
                linkItem(tint, "svea-consent", "What she may read", "purpose by purpose, revocable", symbol: "checkmark.shield.fill",
                         keywords: "consent privacy permissions") { navigation.push(.consent) },
                linkItem(tint, "svea-memory", "Memory", "what she keeps between conversations", symbol: "brain",
                         keywords: "remember forget conversations") { navigation.push(.memory) },
                ghostChatsItem(tint: tint),
                linkItem(tint, "svea-talk", "How she talks", "personality, length and your own instructions",
                         symbol: "quote.bubble.fill", value: coach.persona.title.noopLocalized,
                         keywords: "personality persona tone length verbosity emoji instructions prompt style") { sheet = .sveaTalk },
                NoopSettingsItem(id: "svea-summaries", title: "Summarise finished chats",
                                 detail: "a cheap model sums up each chat you leave, with your key, so a new chat knows the days before",
                                 keywords: "summary summaries remember memory chats cheap model", hasIcon: true) {
                    AnyView(aiSwitchRow("Summarise finished chats",
                                        detail: "a cheap model sums up each chat you leave, with your key, so a new chat knows the days before",
                                        isOn: coach.autoSummarize, tint: tint, symbol: "text.append") {
                        coach.autoSummarize.toggle()
                    })
                },
                NoopSettingsItem(id: "svea-moments", title: "Tell me at these moments",
                                 detail: "her Today notes as notifications: morning, after a workout, evening",
                                 keywords: "notifications notify proactive moments today alerts", hasIcon: true) {
                    AnyView(aiSwitchRow("Tell me at these moments",
                                        detail: "her Today notes as notifications: morning, after a workout, evening",
                                        isOn: sveaMomentNotifications, tint: tint, symbol: "bell.badge") {
                        sveaMomentNotifications.toggle()
                    })
                }
            ]),
            NoopSettingsSection(title: "Biscuit", items: !biscuitOn ? [biscuitSwitch] : [
                biscuitSwitch,
                linkItem(biscuit, "biscuit-style", "Make it yours", "name, coat, outfits, temper and haptics", symbol: "paintpalette.fill",
                         keywords: "biscuit companion name colour color coat toasted outfit hat temper lively haptics customize") {
                    navigation.push(.biscuitStyle)
                }
            ])]

        case .data:

            let safe = Color(hex: 0x4FB8E8), bringIn = Color(hex: 0x30D158), out = Color(hex: 0xFF9F0A)
            let lastMs = NoopDataScreen.lastBackupMs
            let place = FolderBackup.folderLabel() ?? String(localized: "no folder chosen")
            let schedule = FolderBackup.autoEnabled && FolderBackup.hasFolder ? String(localized: "every day") : String(localized: "by hand")
            let flow = NoopDataFlow.shared
            var connections: [NoopSettingsItem] = [
                linkItem(Color(hex: 0xFF375F), "data-health", "Apple Health", "what Aura writes and reads", symbol: "heart.fill", value: healthStateValue,
                         keywords: "healthkit sync write read") { navigation.enter(.apple, from: .settingsData) },

                linkItem(Color(hex: 0x4285F4), "data-google-health", "Google Health", "your Fitbit\u{2019}s HRV and skin temperature",
                         symbol: "waveform.path.ecg.rectangle.fill", value: googleHealthStateValue,
                         keywords: "google fitbit hrv skin temperature sign in connect") { navigation.enter(.googleHealth, from: .settingsData) }
            ]
            if NoopStraps.hasFitbit || FitbitAirLink.available {
                connections.append(linkItem(Color(hex: 0x30D158), "data-fitbit", "Your Fitbit", "battery, firmware, buzz and its alarm",
                                            symbol: "applewatch", value: FitbitAirLink.battery.map { "\($0.level)%" },
                                            keywords: "fitbit air buzz vibrate battery charging firmware alarm device") { navigation.push(.fitbit) })
            }
            connections.append(linkItem(Color(hex: 0xBF5AF2), "data-siri", "Siri and Shortcuts", "the actions Aura gives Siri, and ready-made Shortcut ideas",
                                        symbol: "wand.and.stars",
                                        keywords: "voice app intents automation action button control center shortcuts ideas back tap") { navigation.push(.shortcuts) })
            return [
                NoopSettingsSection(title: "Backups", items: [

                    linkItem(safe, "data-backup", "Last backup", "\(schedule) \u{00B7} \(place)", symbol: "externaldrive.fill",
                             value: lastMs > 0 ? NoopDataFormat.age(sinceMs: lastMs) : String(localized: "None yet"),
                             keywords: "backup and export back up automatic folder icloud keep daily what goes in svea photos lab reports scale keys noopbak") {
                        navigation.enter(.backup, from: .settingsData)
                    },
                    actionItem(safe, "data-backup-now", "Back up now", FolderBackup.hasFolder ? String(localized: "a snapshot to \(place)") : String(localized: "save a backup file where you choose"),
                               symbol: "arrow.up.doc.fill", keywords: "back up now save full backup file noopbak move to a new phone") { backUpNow() },
                    actionItem(safe, "data-restore", "Restore", "from a backup file: add it to what is here, or replace everything",
                               symbol: "clock.arrow.circlepath", keywords: "restore backup file noopbak merge add replace new phone coming from noop") {
                        flow.restoreBackupAsking(hasData: !model.repo.days.isEmpty)
                    }
                ]),

                NoopSettingsSection(title: "On this phone", items: [
                    linkItem(tint, "data-storage", "Storage", "what is kept on this phone and how much space it uses", symbol: "internaldrive.fill",
                             keywords: "phone space database size clean duplicate backups") { navigation.enter(.storage, from: .settingsData) },
                    linkItem(bringIn, "data-import", "Bring your history in", "from Google, Mi Fitness, WHOOP, Apple Health, an old Noop and more", symbol: "square.and.arrow.down.fill",
                             keywords: "import history export file zip fitbit garmin oura samsung nutrition csv") { navigation.enter(.importHistory, from: .settingsData) }
                ]),
                NoopSettingsSection(title: "Export", items: [
                    actionItem(out, "data-csv", "Readable copy", flow.backupBusy ? String(localized: "Working\u{2026}") : String(localized: "four CSVs in a zip, as WHOOP lays them out"),
                               symbol: "tablecells.fill", keywords: "csv whoop export readable spreadsheet zip") { flow.exportCSV(repo: model.repo) },
                    actionItem(out, "data-doctor", "Doctor report", "a plain PDF of what your wearable measured, to take to an appointment",
                               symbol: "stethoscope", keywords: "doctor report pdf appointment summary gp physician health summary") { sheet = .doctorReport },
                    actionItem(out, "data-report", "Send a sleep report", "your strap's data for the days you choose, sealed with a password",
                               symbol: "moon.zzz.fill", keywords: "sleep report developer help improve which is closer") { sheet = .sleepReport },
                    actionItem(out, "data-raw-log", "Support file", labExportBusy ? String(localized: "Preparing the export\u{2026}") : String(localized: "the decoded sensor data and the strap log, zipped, for a bug report"),
                               symbol: "archivebox.fill", keywords: "raw sensor data export zip streams samples strap log bug report diagnostics support") {
                        runLabAction("Export raw and log together")
                    },
                    linkItem(Color(hex: 0x0A84FF), "data-shortcut-export", "Shortcuts export", "the HealthKit-free path, for a sideloaded build", symbol: "square.and.arrow.up.fill",
                             keywords: "healthkit-free sideloaded drop file") { navigation.push(.shortcutExport) }
                ]),
                NoopSettingsSection(title: "Connections", items: connections),
                NoopSettingsSection(title: "Privacy", items: [
                    linkItem(tint, "data-permissions", "What Aura records", "what the strap records, and where it lives", symbol: "lock.shield.fill",
                             keywords: "privacy recorded collected permissions servers sold advertising") { navigation.push(.data) },
                    linkItem(tint, "data-sources", "Sources", "which device each measure comes from", symbol: "arrow.up.arrow.down",
                             keywords: "source priority order device wearable fitbit whoop steps sleep hrv apple health") {
                        navigation.enter(.sources, from: .settingsData)
                    },
                    NoopSettingsItem(id: "data-delete", title: "Delete my account and data", detail: "everything Aura holds on this phone",
                                     keywords: "delete erase wipe remove everything reset") {
                        AnyView(Button { navigation.show(.destructiveConfirmation("your account and data")) } label: {
                            Text("Delete my account and data".noopLocalized)
                                .font(.body)
                                .foregroundStyle(NoopSettingsColor.destructive)
                                .frame(maxWidth: .infinity)
                                .frame(minHeight: NoopSettingsRow.minHeight)
                        }
                        .buttonStyle(NoopSettingsRowPressStyle()))
                    }
                ])
            ]

        case .look:

            return [
                NoopSettingsSection(title: "Tabs", items: [
                    fourthTabItem,
                    toggleItem(NoopHTMLColor.aqua, "look-food", "Food tracking", "Calories, meals and food rings. Off, they leave Aura and Nutrition leaves the tab bar. Water stays, and nothing you logged is deleted.",
                               keywords: "food nutrition calories meals macros diet off hide remove", symbol: "fork.knife"),
                    toggleItem(Color(hex: 0x8E9BFF), "look-tabbar", "Hide the tab bar while scrolling", "It slides away as you scroll down a page and comes back the moment you scroll up.",
                               keywords: "tab bar navigation hide scroll full screen", symbol: "dock.arrow.down.rectangle"),
                ]),
                NoopSettingsSection(title: "Units and time", items: [
                    segmentItem(Color(hex: 0xF2B45C), "look-units", "Units", "stored in SI either way", choices: ["Metric", "Imperial"],
                                keywords: "metric imperial kilograms pounds miles kilometres", symbol: "ruler.fill"),
                    segmentItem(Color(hex: 0xEF7A5A), "look-temperature", "Temperature", "independent of the rest", choices: ["°C", "°F"],
                                keywords: "celsius fahrenheit", symbol: "thermometer.medium"),
                    segmentItem(Color(hex: 0x4FB8E8), "look-clock", "Clock", "times inside Aura", choices: ["iPhone", "12-hour", "24-hour"],
                                keywords: "time 12 24 hour am pm military", symbol: "clock.fill"),
                    segmentItem(NoopHTMLColor.night, "look-day", "Day ends at", "food, water and scores follow it", choices: ["Sleep", "Midnight"],
                                keywords: "day midnight sleep night shift reset calendar", symbol: "moon.stars.fill"),
                ]),

                NoopSettingsSection(title: "Weather sky", items: [
                    toggleItem(Color(hex: 0x7FB6E0), "look-sky", "Weather sky", "The weather outside behind the top of Today, as it is now and at this time of day.",
                               keywords: "weather sky background rain sun clouds header", symbol: "cloud.sun.fill"),
                    NoopSettingsItem(id: "look-sky-land", title: "Landscape", detail: "an optional scene under the weather sky",
                                     keywords: "weather sky landscape mountains sea city forest hills scene", hasIcon: true) {
                        AnyView(NoopSkyLandRow())
                    },
                    NoopSettingsItem(id: "look-sky-place", title: "Place", detail: "where the weather sky reads the weather",
                                     keywords: "weather sky city place location town", hasIcon: true) {
                        AnyView(NoopWeatherPlaceRow())
                    },
                ]),
                NoopSettingsSection(title: "Language and looks", items: [
                    languageItem,
                    NoopSettingsItem(id: "settings-app-icon", title: "App icon", detail: selectedAppIcon.detail,
                                     keywords: "icon home screen navy aura", hasIcon: true) {
                        AnyView(settingsLine("App icon", symbol: "app.badge.fill", tint: Color(hex: 0xBF5AF2), value: selectedAppIcon.rawValue) { navigation.push(.appIcon) })
                    },
                    linkItem(Color(hex: 0x0A84FF), "look-widgets", "Widgets", String(localized: "\(widgetFamilyCountWord.noopLocalized) families, and what each one answers"), symbol: "square.grid.2x2.fill",
                             keywords: "home screen lock screen") { navigation.push(.widgets) },
                    toggleItem(Color(hex: 0x98A2A8), "look-motion", "Reduce motion in Aura", "Poses every looping graphic still without needing the system switch.",
                               keywords: "animation accessibility still", symbol: "circle.dotted.circle"),

                ].filter { $0.id != "look-language" || AppLanguage.shipped.count > 2 }),
            ]

        case .lab:

            let reading = Color(hex: 0x4FB8E8), probe = NoopHTMLColor.warm, dev = Color(hex: 0x98A2A8)

            var sections: [NoopSettingsSection] = []
            if NoopAISwitches.biscuitOn {
                sections.append(NoopSettingsSection(title: "Being built", items: [
                    linkItem(Color(hex: 0xF0965A), "lab-biscuit", "Meet Biscuit", "the companion: every mood and outfit, and a day played through", symbol: "face.smiling.inverse",
                             keywords: "biscuit companion moods outfits") { navigation.push(.companion) }
                ]))
            }
            sections.append(NoopSettingsSection(title: "Readings still being worked out",
                                                note: "These change what a number says. Once one settles, it moves to its page in Settings.", items: [
                labItem(reading, "lab-spo2", "SpO₂ strap estimate", "Shows the strap’s own unverified nightly oxygen mean where no calibrated figure exists. Display only — writes nothing.",
                        keywords: "spo2 oxygen saturation estimate", symbol: "lungs.fill"),
                toggleItem(reading, "lab-ecg-timings", "ECG beat shape", "Adds your average beat and its QRS width to each ECG reading, with how far it typically runs from a cardiologist’s mark.",
                           keywords: "ecg qrs beat shape intervals timings", symbol: "ruler.fill")
            ]))
            sections.append(NoopSettingsSection(title: "Probes that touch the strap",
                                                note: "Two of these write a flag that survives a reboot. Turning one off stops Aura sending it; it does not undo what the strap stored, so Aura offers to clear it.", items: [
                labItem(probe, "lab-r22", "R22 deep data", "Writes sixteen feature flags that unlock the denser frame set. Aura reads every one back and reports what the strap actually stored.",
                        badge: "writes to strap", gate: "Needs the full encrypted bond — close the official app and pair to Aura first.",
                        keywords: "r22 deep data frames flags", symbol: "cpu.fill"),
                labItem(probe, "lab-ecg", "ECG raw data", "Stores the raw-ECG config key on an attested MG. One tap writes it, then Aura reads it back rather than trusting the write.",
                        badge: "writes to strap", gate: "Waiting for your strap to identify itself as an MG. Only an MG has the electrodes, so Aura will not write this to anything else.",
                        keywords: "ecg raw electrodes mg", symbol: "waveform.path.ecg.rectangle.fill"),
                labItem(probe, "lab-frames", "Record protocol frames", "Captures raw frames to a file for working out what an undocumented packet means. Local, and large.",
                        keywords: "protocol frames capture record packets", symbol: "record.circle.fill")
            ]))
            #if DEBUG

            sections.append(NoopSettingsSection(title: "Experiments", note: "Developer builds only.", items: [
                actionItem(dev, "lab-phase", "Mark an experiment phase", "timestamps the local capture file — sends nothing to the strap", symbol: "clock.fill",
                           keywords: "experiment phase marker capture") { runLabAction("Mark an experiment phase") },
                actionItem(dev, "lab-test-centre", "Test Centre", "run a reading against a known input and see where it disagrees", symbol: "flask.fill",
                           keywords: "test centre known input") { runLabAction("Test Centre") }
            ]))
            #endif
            return sections

        case .updates:
            return [NoopSettingsSection(items: [
                NoopSettingsItem(id: "updates", title: "Updates", detail: "check for a new version, betas, and where downloads go",
                                 keywords: "version release new update check beta channel download folder ipa",
                                 focusable: false) { AnyView(EmptyView()) }
            ])]

        case .battery:
            return [NoopSettingsSection(items: [
                NoopSettingsItem(id: "battery", title: "Phone battery and heat", detail: "what Aura costs the phone, and easing off when it is warm",
                                 keywords: "battery heat hot warm temperature thermal low power energy drain cpu usage ease off",
                                 focusable: false) { AnyView(EmptyView()) }
            ])]

        case .later:
            return []

        case .about:
            return [
                NoopSettingsSection(title: "Aura", items: [
                    lineItem(tint, "about-whats-new", "What’s new", "every new thing, and where to find it", symbol: "sparkles", value: currentChangelogDisplayVersion,
                             keywords: "release notes changelog") { sheet = .releaseNotes },
                    lineItem(NoopHTMLColor.warm, "about-tips", "Tips", "every tip in one place, and a way to see them again", symbol: "lightbulb.max.fill",
                             keywords: "tips help how to guide learn") { sheet = .tips },
                    lineItem(tint, "about-how", "How Aura works", "how sleep is sorted, how the scores build, where the numbers come from", symbol: "gearshape.2.fill",
                             keywords: "scoring explained method") { navigation.push(.howItWorks) },
                    lineItem(tint, "about-limitations", "Strap limitations", "4.0 against 5.0 against MG: what each band can read", symbol: "applewatch",
                             keywords: "4.0 5.0 mg capabilities what works") { navigation.push(.limitations) },
                    lineItem(NoopHTMLColor.green, "about-stats", "Stats", "your Aura so far, in one line", symbol: "chart.bar.fill",
                             keywords: "stats nights pokes biscuit") { showStats = true },
                    lineItem(NoopHTMLColor.blue, "about-updates", "Updates", "check for a new version, betas, and where downloads go", symbol: "arrow.down.circle.fill",
                             keywords: "version release new update check beta channel download folder ipa") { navigation.push(.settingsUpdates) }
                ]),
                NoopSettingsSection(title: "Community", items: [
                    lineItem(Color(hex: 0x8C9EFF), "about-discord", "Noop Discord", "the community: questions, logs and ideas", symbol: "bubble.left.and.bubble.right.fill",
                             keywords: "community chat help server") { UIApplication.shared.open(NoopAuraLinks.discord) },
                    lineItem(Color(hex: 0x1DA1F2), "about-x", "@Busy__K", "what is being built next, as it happens", symbol: "at", asset: "TwitterBird",
                             keywords: "twitter x maker developer follow") { UIApplication.shared.open(NoopAuraLinks.x) },
                    NoopSettingsItem(id: "about-share", title: "Share Aura", detail: "send the download page to a friend",
                                     keywords: "share invite friend download") {
                        AnyView(ShareLink(item: NoopAuraLinks.releases) {
                            settingsLine("Share Aura", symbol: "square.and.arrow.up", tint: NoopHTMLColor.blue) {}
                                .allowsHitTesting(false)
                        })
                    },
                    lineItem(NoopHTMLColor.warm, "about-ideas", "Feature requests", "write to us; Mail opens with it addressed", symbol: "lightbulb.fill",
                             keywords: "idea request suggest email mail write feature") {
                        NoopReportMail.featureRequest {
                            UIPasteboard.general.string = NoopReportMail.address
                            actionNotice = String(localized: "No mail app opened on this phone. Our address, \(NoopReportMail.address), is copied: paste it into any mail.")
                        }
                    },
                    lineItem(NoopHTMLColor.blush, "about-bugs", "Bug reports", "on GitHub, with a strap log if you can", symbol: "ladybug.fill",
                             keywords: "bug issue broken report github") { UIApplication.shared.open(NoopAuraLinks.issues) },
                    actionItem(Color(hex: 0x8B958F), "about-phone", "This phone’s details", "model, iOS build, data protection, background refresh and certificate expiry, as a file to attach to a bug report",
                               symbol: "iphone", keywords: "environment diagnostics device ios version bug report") { runLabAction("This phone’s environment") }
                ]),
                NoopSettingsSection(title: "Legal and credits", items: [
                    lineItem(Color(hex: 0x6F8FAF), "about-terms", "Terms & Privacy", "what you agreed to, to read any time", symbol: "doc.plaintext.fill",
                             keywords: "terms privacy legal agreement") { sheet = .terms },
                    lineItem(NoopHTMLColor.green, "about-thanks", "Thanks to", "everyone whose work is in Aura", symbol: "face.smiling.inverse",
                             keywords: "thanks contributors credits people ryanbr upstream noop my-whoop goose") { sheet = .thanks }
                ])
            ]
        }
    }

    func alertsLinkItem(_ id: String, _ title: String, titles: [String], focus: String) -> NoopSettingsItem {
        let on = titles.filter(isEnabled).count
        let detail = titles.count == 1 ? (on == 1 ? String(localized: "on · in Notifications") : String(localized: "off · in Notifications")) : String(localized: "\(on) of \(titles.count) on · in Notifications")
        return NoopSettingsItem(id: id, title: title, detail: detail, keywords: "notifications alerts", focusable: true, hasIcon: true) {
            AnyView(copyRow(title, detail: detail, symbol: "bell.badge.fill", tint: NoopSettingsPage.alerts.tint) {
                navigation.settingsFocus = focus
                navigation.settingsFocusGlowed = false
                navigation.push(.settingsAlerts)
            })
        }
    }

    func notificationPermissionRow(tint: Color) -> some View {
        let status = notificationAuth
        let allowed = status == .authorized || status == .provisional || status == .ephemeral
        let denied = status == .denied
        let title = status == nil ? "Checking with iOS…" : allowed ? "Allowed on this iPhone" : denied ? "Turned off in iOS Settings" : "Not allowed yet"
        let detail = allowed ? "Banners and sounds come through for every switch that is on."
            : denied ? "Nothing below can reach you until notifications are back on for Aura."
            : "Aura asks once, at the end of setup, and never on its own later. Allow it here whenever you want the notices below."
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 13) {
                ZStack {
                    Circle().fill((allowed ? Self.green : denied ? NoopHTMLColor.red : NoopHTMLColor.faint).opacity(0.16))
                    Image(systemName: allowed ? "checkmark" : denied ? "bell.slash.fill" : "bell.fill")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(allowed ? Self.green : denied ? NoopHTMLColor.red : NoopHTMLColor.copy)
                }
                .frame(width: 30, height: 30)
                .noopAnimation(NoopMotion.reveal, value: allowed)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title.noopLocalized).font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold)).foregroundStyle(NoopHTMLColor.ink)
                    Text(detail.noopLocalized).font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(NoopSettingsColor.note).lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            if status == .notDetermined || denied {
                Button {
                    if denied {
                        if let url = URL(string: UIApplication.openNotificationSettingsURLString) { UIApplication.shared.open(url) }
                    } else {
                        Task {
                            _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
                            await readNotificationAuth()
                            await AuraNotices.refresh(repo: model.repo)
                        }
                    }
                } label: {
                    Text(denied ? "Open iOS Settings" : "Allow notifications")
                        .font(NoopHTMLFont.sans(NoopType.footnote, weight: .semibold))
                        .foregroundStyle(NoopHTMLColor.ink)
                        .frame(maxWidth: .infinity)
                        .frame(minHeight: 44)
                        .background(tint.opacity(0.2), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(tint.opacity(0.4), lineWidth: 0.5))
                }
                .buttonStyle(NoopHTMLPressStyle())
                .transition(.opacity)
            }
        }
        .padding(.vertical, 14)
        .accessibilityElement(children: .contain)
    }

    func readNotificationAuth() async {
        let status = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
        noopWithAnimation(NoopMotion.reveal) { notificationAuth = status }
    }

    var recalibrateBaselinesRow: some View {

        VStack(alignment: .leading, spacing: 0) {
            settingsLine(baselinesRestarting ? "Baselines restarting from tonight" : "Recalibrate your baselines",
                         symbol: "gauge.with.dots.needle.50percent",
                         tint: baselinesRestarting ? Self.green : Color(hex: 0xF2B45C), chevron: false) {

                if !baselinesRestarting {
                    Baselines.recalibrateRecoveryBaselines()
                    Task { await model.intelligence.analyzeRecent(); await model.repo.refresh() }
                    baselinesRestarting = true
                }
            }

            settingsGateNote(baselinesRestarting
                ? "HRV, resting pulse, respiration and skin temperature all rebuild over about four nights. Your history stays where it is."
                : "Restart the four-night build-up if a bad week — being ill, a flight — set it wrong.")
        }
    }

    var auraStatsLine: String {
        guard NoopAISwitches.biscuitOn else { return "Everything Aura knows about you lives on this phone." }
        let pokes = biscuitPokes.count
        let name = NoopBiscuitStyle.shared.cleanName
        let poked = pokes == 0 ? String(localized: "\(name) has not been poked yet. It is waiting.")
            : pokes == 1 ? String(localized: "\(name) has been poked once, and remembers it.")
            : String(localized: "\(name.noopLocalized) has been poked \(pokes) times, and remembers every one.")
        return "Everything Aura knows about you lives on this phone. " + poked
    }

    var googleHealthStateValue: String {
        switch GoogleHealthLink.shared.state {
        case .connected: "On"
        case .needsSignIn: "Sign in"
        case .signedOut: GoogleHealthLink.isConfigured ? "Off" : "Set up"
        }
    }

    var healthStateValue: String {
        switch health.auth {
        case .authorized: "On"
        case .denied: "Not allowed"
        case .entitlementMissing, .unavailable: "Unavailable"
        case .unknown: "Off"
        }
    }

    func healthStateLine(report: HealthWritebackReport?, wroteKinds: Int, relative: RelativeDateTimeFormatter) -> String {
        switch health.auth {
        case .authorized:
            return report.map { String(localized: "wrote \(wroteKinds) kinds \u{00B7} \(relative.localizedString(for: $0.completedAt, relativeTo: Date()))") } ?? String(localized: "connected")
        case .entitlementMissing: return "this install can't reach Apple Health"
        case .denied: return "not allowed in Settings › Health"
        case .unavailable: return "not available on this device"
        case .unknown: return "not connected"
        }
    }

    func connectHealth() {
        guard !connectingHealth else { return }
        connectingHealth = true
        healthNoteWarns = false
        NoopHaptics.play(.tick)
        Task {
            await health.requestAuthorization()
            connectingHealth = false
            switch health.auth {
            case .authorized:
                NoopHaptics.play(.syncDone)
                healthNote = "Connected. Aura writes to Apple Health from now on."
                _ = await health.sync()
            case .entitlementMissing:
                NoopHaptics.play(.cancel)
                healthNote = "This install was signed without Apple Health permission, so iOS won't let Aura in. Shortcuts still gets your data there: use the button above."
            case .denied:
                NoopHaptics.play(.cancel)
                healthNote = "iOS didn't allow it. Turn Aura on in Settings › Health › Data Access & Devices." + (health.lastAuthProblem.map { "\n\($0)" } ?? "")
            case .unavailable:
                NoopHaptics.play(.cancel)
                healthNote = "Apple Health isn't available on this device."
            case .unknown:
                NoopHaptics.play(.cancel)
                healthNote = "Nothing came back from iOS. Try again in a moment." + (health.lastAuthProblem.map { "\n\($0)" } ?? "")
            }
        }
    }

    var settingsIndex: [NoopSettingsHit] {

        NoopSettingsPage.allCases.filter { $0 != .later }.flatMap { page in
            settingsSections(page).flatMap { section in
                section.items.map { NoopSettingsHit(page: page, section: section.title, item: $0) }
            }
        }
    }

    var settingsSearchResults: some View {
        let hits = settingsIndex.filter {
            settingsSearchMatches([$0.item.title, $0.item.detail, $0.item.keywords, $0.page.title, $0.section ?? ""].joined(separator: " "))
        }
        let pages = NoopSettingsPage.allCases.filter { page in hits.contains { $0.page == page } }
        return VStack(alignment: .leading, spacing: 12) {
            ForEach(pages) { page in
                VStack(alignment: .leading, spacing: 8) {
                    NoopSectionLabel(page.title)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .modifier(settingsSearchMatch(page))
                        .padding(.horizontal, 2).padding(.top, 4)
                    dividedCard {
                        let rows = hits.filter { $0.page == page }
                        ForEach(Array(rows.enumerated()), id: \.element.id) { index, hit in
                            if index > 0 { Divider().overlay(NoopHTMLColor.border) }
                            settingsResultRow(hit)
                        }
                    }
                }
            }
            settingsDestinationResults(hasSettingHits: !hits.isEmpty)
        }
    }

    func settingsResultRow(_ hit: NoopSettingsHit) -> some View {
        Button {
            navigation.settingsFocus = hit.item.focusable ? hit.item.id : nil
            navigation.settingsFocusGlowed = false
            navigation.push(hit.page.route)
        } label: {
            HStack(spacing: 13) {
                settingsTile(hit.page, size: 26)
                VStack(alignment: .leading, spacing: 2) {
                    Text(hit.item.title.noopLocalized)
                        .font(NoopHTMLFont.sans(NoopType.footnote))
                        .foregroundStyle(NoopHTMLColor.ink)
                    Text(([hit.page.title] + [hit.section].compactMap { $0 }).joined(separator: " › "))
                        .font(NoopHTMLFont.sans(NoopType.caption))
                        .foregroundStyle(NoopSettingsColor.note)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                NoopChevron()
            }
            .padding(.vertical, 11)
            .frame(minHeight: 56)
            .contentShape(Rectangle())
        }
        .buttonStyle(NoopSettingsRowPressStyle())
    }

    var movedSettingsDestinations: [(title: String, home: String, aliases: String, route: NoopRoute, parent: NoopRoute)] {
        [
            (String(localized: "Biomarkers"), String(localized: "Trends"), "bloodwork blood tests lab results markers", .labs, .trends),
            (String(localized: "Import a file"), String(localized: "Your data · Bring your history in"), "nutrition calories macros csv history import", .importHistory, .settingsData),
            (String(localized: "Weekly digest"), String(localized: "Trends"), "week summary", .digest, .trends),
            (String(localized: "Trends report"), String(localized: "Trends"), "pdf export window report", .report, .trends)
        ]
    }

    func settingsSearchMatches(_ text: String) -> Bool {
        let words = navigation.settingsQuery.lowercased().split(whereSeparator: { $0.isWhitespace })
        return words.allSatisfy { text.localizedCaseInsensitiveContains(String($0)) }
    }

    func settingsDestinationResults(hasSettingHits: Bool) -> some View {
        let results = movedSettingsDestinations.filter {
            settingsSearchMatches($0.title + " " + $0.home + " " + $0.aliases)
        }
        return VStack(alignment: .leading, spacing: 8) {
            if !results.isEmpty {
                NoopSectionLabel("Elsewhere in Aura").padding(.horizontal, 2).padding(.top, 4)
                dividedCard {
                    VStack(spacing: 0) {
                        ForEach(results.indices, id: \.self) { index in
                            let result = results[index]
                            if index > 0 { Divider().overlay(NoopHTMLColor.border) }
                            copyRow(result.title, detail: result.home, tint: Self.blush) {
                                navigation.enter(result.route, from: result.parent)
                            }
                        }
                    }
                }
            } else if !hasSettingHits {
                Text("Nothing matches “\(navigation.settingsQuery.trimmingCharacters(in: .whitespaces))”. Try battery, sleep, units or backup.")
                    .font(NoopHTMLFont.sans(NoopType.caption))
                    .foregroundStyle(NoopHTMLColor.copy)
                    .padding(.vertical, 12)
                    .padding(.horizontal, 2)
            }
        }
    }

    var updateDetail: String {
        switch updates.state {
        case .idle: "one request to the release page, when you ask for it"
        case .checking: "asking the release page…"
        case .upToDate(let version): String(localized: "you have the newest, \(version)")
        case .available(let version, _, _): String(localized: "\(version) is out — tap to open the release")
        case .failed: "the release page did not answer; try again later"
        }
    }

    var currentChangelogDisplayVersion: String {
        let raw = AppChangelog.currentVersion
        let parts = raw.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count >= 3, parts.last == "0" else { return raw }
        return parts.dropLast().joined(separator: ".")
    }

    func soonRow(_ title: String, detail: String, glyph: NoopCanonicalGlyphName) -> some View {
        HStack(spacing: 13) {
            NoopCanonicalGlyph(name: glyph, size: 19, color: Color(hex: 0x4E5854))
                .frame(width: 21)
            VStack(alignment: .leading, spacing: 2) {
                Text(title.noopLocalized)
                    .font(NoopHTMLFont.sans(NoopType.footnote))
                    .foregroundStyle(Color(hex: 0x8B958F))
                Text(detail.noopLocalized)
                    .font(NoopHTMLFont.sans(NoopType.caption))
                    .foregroundStyle(Color(hex: 0x7F8A85))
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Text("Later")
                .font(NoopHTMLFont.sans(NoopType.eyebrow, weight: .semibold))
                .noopCapsTracking(0.95)
                .textCase(.uppercase)
                .foregroundStyle(Color(hex: 0x7F8A85))
                .padding(.horizontal, 7)
                .padding(.vertical, 4)
                .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Color.white.opacity(0.09), lineWidth: 0.5))
        }
        .padding(.vertical, 14)
    }

    var doubleTapValue: String {
        switch behavior.doubleTapAction {
        case .sleepMark: "Sleep mark"
        case .hapticClock: "Buzz the time"
        case .buzzBack: "Buzz back"
        case .logItem: LogCatalog.items.first { $0.id == behavior.doubleTapLogItem }?.name ?? "Log"
        case .sessionLap: "Lap"
        case .sessionToggle: "Session"
        case .stopBuzz: "Stop a buzz"
        case .runShortcut: "Shortcut"
        default: behavior.doubleTapAction.label
        }
    }

    var doubleTapScreen: some View {
        NoopScreen(topInset: 56) {
            VStack(alignment: .leading, spacing: 20) {
                act5BackHeader("Automations") { navigation.back(or: .automations) }
                doubleTapGroup("Mark", [
                    (.sleepMark, "Sleep mark", "moon.zzz.fill", Color(hex: 0x5E5CE6), "A bedtime or wake tap in your sleep record"),
                    (.markMoment, "Mark a moment", "mappin.and.ellipse", Color(hex: 0xFF375F), "Pin this instant on your timeline"),
                    (.logItem, "Log something", "plus.circle.fill", Color(hex: 0x30D158), "One item, logged with no phone")
                ])
                doubleTapGroup("Feel it", [
                    (.hapticClock, "Buzz the time", "clock.fill", Color(hex: 0xFF9F0A), "The strap taps out the hour and minutes"),
                    (.buzzBack, "Buzz back", "waveform.path", Color(hex: 0x64D2FF), "One buzz says the strap is connected"),
                    (.stopBuzz, "Stop a buzz", "bell.slash.fill", Color(hex: 0xFF453A), "Silences whatever is buzzing now")
                ])
                doubleTapGroup("Train", [
                    (.sessionLap, "Lap or next set", "flag.fill", Color(hex: 0x30D158), "Marks a lap while a session runs"),
                    (.sessionToggle, "Start or stop a session", "figure.run", Color(hex: 0xFF9F0A), "Tap twice more to stop, so a knock cannot end it")
                ])
                doubleTapGroup("More", [
                    (.runShortcut, "Run a Shortcut", "bolt.fill", Color(hex: 0xBF5AF2), "Opens your phone to run it"),
                    (.none, "Nothing", "circle.slash", Color(hex: 0x98989F), "The strap ignores it")
                ])
                VStack(alignment: .leading, spacing: 8) {
                    NoopSectionLabel("While the alarm is buzzing").padding(.horizontal, 2)
                    dividedCard {
                        HStack(spacing: 13) {
                            NoopSettingsTile(symbol: "alarm.fill", tint: Color(hex: 0xFF9F0A))
                            Text("Snooze 10 minutes").font(.body).foregroundStyle(.white)
                            Spacer(minLength: 8)
                            NoopA5TintToggle(isOn: behavior.doubleTapSnooze, tint: NoopSettingsColor.on, label: "Snooze 10 minutes") {
                                behavior.doubleTapSnooze.toggle()
                            }
                        }
                        .frame(minHeight: 50)
                    }
                }
                Text("During a Lift Log session a double tap always moves to the next set.")
                    .font(.footnote)
                    .foregroundStyle(NoopSettingsColor.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 2)
            }
        }
        .sensoryFeedback(.selection, trigger: behavior.doubleTapAction)
    }

    func doubleTapGroup(_ title: String, _ options: [(MacActionKind, String, String, Color, String)]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            NoopSectionLabel(title).padding(.horizontal, 2)
            dividedCard {
                ForEach(Array(options.enumerated()), id: \.element.0) { index, option in
                    if index > 0 { Divider().overlay(NoopHTMLColor.border).padding(.leading, NoopSettingsRow.separatorInset) }
                    Button { behavior.doubleTapAction = option.0 } label: {
                        HStack(spacing: 13) {
                            NoopSettingsTile(symbol: option.2, tint: option.3)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(option.1).font(.body).foregroundStyle(.white)
                                Text(option.4).font(.footnote).foregroundStyle(NoopSettingsColor.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer(minLength: 8)
                            if behavior.doubleTapAction == option.0 {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 16, weight: .semibold))
                                    .foregroundStyle(Color(hex: 0x0A84FF))
                            }
                        }
                        .padding(.vertical, 9)
                        .frame(minHeight: 50)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(NoopHTMLPressStyle())
                    .accessibilityAddTraits(behavior.doubleTapAction == option.0 ? .isSelected : [])
                    if behavior.doubleTapAction == option.0 { doubleTapDetail(option.0) }
                }
            }
        }
    }

    @ViewBuilder func doubleTapDetail(_ action: MacActionKind) -> some View {
        switch action {
        case .logItem:
            Button { sheet = .logItem } label: {
                HStack {
                    Text("What to log").font(.system(size: 15)).foregroundStyle(NoopSettingsColor.secondary)
                    Spacer()
                    Text(LogCatalog.items.first { $0.id == behavior.doubleTapLogItem }?.name ?? "Choose")
                        .font(.system(size: 15)).foregroundStyle(Color(hex: 0x0A84FF))
                    Image(systemName: "chevron.right")
                        .font(.system(size: 13, weight: .semibold)).foregroundStyle(NoopSettingsColor.secondary)
                }
                .padding(.leading, 42)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(NoopHTMLPressStyle())
        case .runShortcut:
            TextField("Shortcut name", text: $behavior.doubleTapShortcut)
                .font(.system(size: 15))
                .foregroundStyle(.white)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .padding(.leading, 42)
                .frame(minHeight: 44)
        default:
            EmptyView()
        }
    }

    var appIconScreen: some View {
        NoopScreen(topInset: 56) {
            VStack(alignment: .leading, spacing: 20) {
                act5BackHeader("Look and feel") { navigation.back(or: .settingsLook) }

                VStack(spacing: 12) {
                    NoopAppIconArtwork(choice: selectedAppIcon)
                        .frame(width: 124, height: 124)
                        .clipShape(RoundedRectangle(cornerRadius: 27.7, style: .continuous))
                        .shadow(color: .black.opacity(0.45), radius: 18, y: 8)
                        .id(selectedAppIcon)
                        .transition(.opacity)
                    Text(selectedAppIcon.detail.noopLocalized)
                        .font(NoopHTMLFont.sans(NoopType.footnote))
                        .foregroundStyle(NoopHTMLColor.copy)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 8)

                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 3), spacing: 12) {
                    ForEach(NoopAppIconChoice.available(owned: NoopGoalsStore.shared.owned)) { choice in
                        let selected = choice == selectedAppIcon
                        Button {
                            selectAppIcon(choice)
                        } label: {
                            VStack(spacing: 9) {
                                NoopAppIconArtwork(choice: choice)
                                    .frame(width: 72, height: 72)
                                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                                    .overlay {
                                        if selected {
                                            RoundedRectangle(cornerRadius: 20, style: .continuous)
                                                .strokeBorder(NoopHTMLColor.blue, lineWidth: 2)
                                                .padding(-4)
                                        }
                                    }
                                Text(choice.rawValue.noopLocalized)
                                    .font(NoopHTMLFont.sans(NoopType.caption, weight: selected ? .semibold : .regular))
                                    .foregroundStyle(selected ? NoopHTMLColor.ink : NoopHTMLColor.copy)
                                    .lineLimit(1)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(NoopHTMLPressStyle())
                        .accessibilityLabel("Use the \(choice.rawValue) app icon")
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }

                Text("iOS shows its own alert when the icon changes, and the new one can take a moment to appear.")
                    .font(NoopHTMLFont.sans(NoopType.caption))
                    .foregroundStyle(NoopHTMLColor.faint)
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .multilineTextAlignment(.center)
            }
        }
        .onAppear { selectedAppIcon = NoopAppIconChoice.current }
    }

    func selectAppIcon(_ choice: NoopAppIconChoice) {
        guard choice != selectedAppIcon else { return }
        guard UIApplication.shared.supportsAlternateIcons else {
            actionNotice = "This iPhone does not allow alternate app icons. The current icon remains selected."
            return
        }

        UIApplication.shared.setAlternateIconName(choice.alternateIconName) { error in
            DispatchQueue.main.async {
                if let error {
                    actionNotice = String(localized: "The icon did not change. iOS said: \(error.localizedDescription)")
                } else {
                    selectedAppIcon = choice
                    AppIconRecord.chose(choice.alternateIconName)
                    preferences["App icon"] = choice.rawValue
                }
            }
        }
    }

    func actionRow(_ title: String, detail: String, symbol: String, tint: Color, titleColor: Color? = nil, tile: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 13) {
                if tile {
                    NoopIconTile(symbol: symbol, tint: tint)
                } else {
                    Image(systemName: symbol).font(.system(size: 17, weight: .medium)).foregroundStyle(tint).frame(width: 21)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(title.noopLocalized).font(NoopHTMLFont.sans(NoopType.footnote)).foregroundStyle(titleColor ?? (tint == NoopHTMLColor.blue ? NoopHTMLColor.blueLight : tint))
                    Text(detail.noopLocalized).font(NoopHTMLFont.sans(NoopType.caption)).foregroundStyle(Color(hex: 0x7F8A85)).lineSpacing(2)
                }
                Spacer()
            }
            .padding(.vertical, 14)
        }
        .buttonStyle(NoopHTMLPressStyle())
    }

}
