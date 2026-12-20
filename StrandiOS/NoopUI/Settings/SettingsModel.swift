import Foundation
import SwiftUI
import UIKit
import UserNotifications
import PhotosUI
import AVFoundation
import StrandAnalytics
import StrandDesign
import WhoopStore

enum NoopSettingsPage: String, CaseIterable, Identifiable {
    case today, sleep, fitness, scores, you, strap, alerts, svea, data, look, updates, battery, lab, later, about

    var id: String { rawValue }

    enum Block: String, CaseIterable {
        case pages = "Your pages"
        case noop = "Noop"
        case more = "More"
    }

    var block: Block? {
        switch self {
        case .today, .sleep, .fitness, .scores, .you: .pages
        case .alerts, .svea, .data, .look, .battery: .noop
        case .lab, .about: .more

        case .strap, .updates, .later: nil
        }
    }

    var route: NoopRoute {
        switch self {
        case .today: .settingsToday
        case .sleep: .settingsSleep
        case .fitness: .settingsFitness
        case .scores: .settingsScores
        case .you: .settingsYou
        case .strap: .settingsStrap
        case .alerts: .settingsAlerts
        case .svea: .settingsSvea
        case .data: .settingsData
        case .look: .settingsLook
        case .battery: .settingsBattery
        case .updates: .settingsUpdates
        case .lab: .lab
        case .later: .settingsLater
        case .about: .settingsAbout
        }
    }

    init?(route: NoopRoute) {
        guard let page = Self.allCases.first(where: { $0.route == route }) else { return nil }
        self = page
    }

    var title: String {
        switch self {
        case .today: "Today"
        case .sleep: "Sleep"
        case .fitness: "Fitness"
        case .scores: "Trends and scores"
        case .you: "You"
        case .strap: "Strap"
        case .alerts: "Notifications"
        case .svea: "AI"
        case .data: "Your data"
        case .look: "Look and feel"
        case .battery: "Phone battery and heat"
        case .updates: "Updates"
        case .lab: "The Lab"
        case .later: "Roadmap"
        case .about: "About"
        }
    }

    var symbol: String {
        switch self {
        case .today: "sun.max.fill"
        case .sleep: "moon.fill"
        case .fitness: "figure.run"
        case .scores: "chart.line.uptrend.xyaxis"
        case .you: "person.fill"
        case .strap: "applewatch"
        case .alerts: "bell.badge.fill"
        case .svea: "sparkles"
        case .data: "externaldrive.fill"
        case .look: "paintbrush.fill"
        case .battery: "battery.75percent"
        case .updates: "arrow.down.circle.fill"
        case .lab: "flask.fill"
        case .later: "hourglass"
        case .about: "info.circle.fill"
        }
    }

    var tint: Color {
        switch self {
        case .today: Color(hex: 0xFF9F0A)
        case .sleep: Color(hex: 0x5E5CE6)
        case .fitness: Color(hex: 0x30D158)
        case .scores: Color(hex: 0x0A84FF)
        case .you: Color(hex: 0xFF375F)
        case .strap: Color(hex: 0x0A84FF)
        case .alerts: Color(hex: 0xFF453A)
        case .svea: Color(hex: 0xBF5AF2)
        case .data: Color(hex: 0x00C7BE)
        case .look: Color(hex: 0x64D2FF)
        case .battery: Color(hex: 0x34C759)
        case .updates: Color(hex: 0x0A84FF)
        case .lab: Color(hex: 0x5E5CE6)
        case .later: Color(hex: 0x8B958F)
        case .about: Color(hex: 0x32ADE6)
        }
    }
}

struct NoopSettingsItem: Identifiable {
    let id: String
    let title: String
    let detail: String
    let keywords: String

    let focusable: Bool

    let hasIcon: Bool
    let row: () -> AnyView

    init(id: String, title: String, detail: String, keywords: String = "", focusable: Bool = true,
         hasIcon: Bool = false, row: @escaping () -> AnyView) {
        self.id = id
        self.hasIcon = hasIcon
        self.title = title
        self.detail = detail
        self.keywords = keywords
        self.focusable = focusable
        self.row = row
    }
}

struct NoopSettingsSection: Identifiable {
    var title: String? = nil
    var note: String? = nil
    let items: [NoopSettingsItem]

    var id: String { title ?? items.first?.id ?? "" }
}

struct NoopSettingsHit: Identifiable {
    let page: NoopSettingsPage
    let section: String?
    let item: NoopSettingsItem

    var id: String { item.id }
}

struct NoopPendingOption: Identifiable {
    enum Status {

        case later

        case deciding

        var label: String { self == .later ? "Later" : "Deciding" }
    }

    let id: String
    let page: NoopSettingsPage
    let status: Status
    let title: String
    let symbol: String
    let does: String
    let why: String

    static let all: [NoopPendingOption] = [

        .init(id: "pending-key-metric-grid", page: .today, status: .deciding, title: "Key-metric grid", symbol: "square.grid.3x2",
              does: "Choose how many columns the classic key-metric tiles use, and how many days each tile averages.",
              why: "Aura lays Today out by editing the page instead of by a grid of tiles. Whether a grid comes back is still open."),
        .init(id: "pending-liquid-today", page: .today, status: .deciding, title: "Liquid Today", symbol: "drop",
              does: "The classic prototype Today, with the three scores drawn as living liquid under a time-of-day sky.",
              why: "Aura’s Today replaced it. It may return as a look for Today, or stay retired."),

        .init(id: "pending-sleep-chart", page: .sleep, status: .later, title: "Sleep chart", symbol: "chart.bar.xaxis",
              does: "The hypnogram drawn as rows or as a ribbon instead.",
              why: "Designed, not built yet."),

        .init(id: "pending-session-haptics", page: .fitness, status: .later, title: "Session buzzes", symbol: "hand.tap",
              does: "Turn off the strap’s buzzes during a workout, a breathing session or the interval timer, each on its own.",
              why: "Each Aura session screen buzzes through its own path, and the switches need wiring into every one."),
        .init(id: "pending-live-sessions", page: .fitness, status: .deciding, title: "Live Sessions", symbol: "shield.lefthalf.filled",
              does: "A one-tap guarded workout: the strap watches your heart rate against a band set by today’s recovery and only buzzes to correct course.",
              why: "Aura’s session screens already cover most of it. Whether the guard returns as its own mode is open."),

        .init(id: "pending-chart-colours", page: .scores, status: .later, title: "Chart colours", symbol: "paintpalette",
              does: "A second palette for the data, leaving the rest of the app alone.",
              why: "Designed, not built yet."),
        .init(id: "pending-trend-style", page: .scores, status: .later, title: "Trend chart style", symbol: "chart.bar",
              does: "Draw trend charts as lines or as bars.",
              why: "Aura’s trend charts are drawn one way for now. The second style comes with the chart pass."),

        .init(id: "pending-wrist-shortcuts", page: .strap, status: .later, title: "Shortcuts on and off the wrist", symbol: "arrow.triangle.branch",
              does: "Run a Shortcut when the strap comes off (set a Focus, pause media) and another when it goes back on.",
              why: "It works in the classic app. Aura still needs a way to pick the Shortcut."),
        .init(id: "pending-sync-awake", page: .strap, status: .later, title: "Keep the screen on while syncing", symbol: "iphone",
              does: "Holds the iPhone awake while the strap sends a long history, so the sync is not cut off.",
              why: "Needs testing against Aura’s background sync first."),
        .init(id: "pending-oura-hr", page: .strap, status: .later, title: "Oura ring all-day heart rate", symbol: "circle.circle",
              does: "Oura ring only. Keeps the ring measuring heart rate through the day, standing it down only for your night.",
              why: "Oura works in the classic app. Aura’s strap pages are WHOOP-first for now."),

        .init(id: "pending-session-offer", page: .alerts, status: .later, title: "Session offer", symbol: "figure.run",
              does: "One notification a day, in the morning, with today’s recommendation.",
              why: "Aura does not recommend a session yet. The notice comes with the recommendation."),

        .init(id: "pending-distance-units", page: .look, status: .later, title: "Distance apart from units", symbol: "ruler",
              does: "Set exercise distance and pace apart from body measurements: kilograms with miles, say.",
              why: "Aura’s units are one switch today. The split comes with the workout pages."),
        .init(id: "pending-skin-temp", page: .look, status: .later, title: "Skin temperature as a change", symbol: "thermometer.medium",
              does: "Show skin temperature as degrees, or as the change from your own normal.",
              why: "Every page that shows it needs to follow the same choice."),
        .init(id: "pending-appearance", page: .look, status: .later, title: "Appearance", symbol: "circle.lefthalf.filled",
              does: "Light, dark, or follow the iPhone.",
              why: "Dark only in this build. Light is drawn but not coloured yet."),
        .init(id: "pending-card-surface", page: .look, status: .deciding, title: "Card surface", symbol: "square.on.square",
              does: "Frosted or clear cards, so the backdrop shows through.",
              why: "Clear cards trade legibility for the look. Whether that is worth it is open."),
        .init(id: "pending-accent", page: .look, status: .deciding, title: "Accent colour", symbol: "paintbrush.pointed",
              does: "One colour of your choice for the app’s controls.",
              why: "Aura’s colours mean something page by page. A single accent may fight that."),
        .init(id: "pending-background", page: .look, status: .deciding, title: "Your own background", symbol: "photo",
              does: "A photo of your own behind the pages.",
              why: "It would sit under Aura’s own canvas. Open whether the two can share a page."),
        .init(id: "pending-apple-colours", page: .look, status: .deciding, title: "Apple Health colours", symbol: "heart.circle",
              does: "Swap Aura’s palette for the colours Apple Health uses.",
              why: "Aura has its own palette. Open whether a second one is worth keeping in step."),

        .init(id: "pending-beat-rhythm", page: .lab, status: .later, title: String(localized: "Beat Rhythm"), symbol: "waveform.path",
              does: "An experimental view of beat-to-beat regularity. It needs reading and ticking a page first: no alarms, no red, no condition names.",
              why: "The consent page and the view need Aura’s design before it can be offered."),
        .init(id: "pending-ppg-interpolation", page: .lab, status: .later, title: "Finer heart rate from the optical signal", symbol: "point.topleft.down.to.point.bottomright.curvepath",
              does: "Removes a step of up to about 8 bpm when Aura fills seconds the strap never reported. It never replaces a stored reading.",
              why: "A research variant. It comes with the Lab’s readouts."),
        .init(id: "pending-polar-log", page: .lab, status: .later, title: "Polar debug log", symbol: "doc.text",
              does: "Writes a detailed log of a Polar sensor’s connection for a bug report.",
              why: "Polar works in the classic app. It comes with Aura’s support for other sensors."),

    ]
}

enum NoopStraps {

    static func fitbitOnly(_ devices: [PairedDevice]) -> Bool {
        #if DEBUG

        if CommandLine.arguments.contains("--noop-fitbit-only") { return true }
        #endif
        return paired(devices).isEmpty && hasFitbit
    }

    static var hasFitbit: Bool {
        let d = UserDefaults.standard
        return d.string(forKey: OnboardingDevice.key) == OnboardingDevice.fitbit.rawValue
            || GoogleHealthLink.carriesFitbit || d.string(forKey: Repository.fitbitModelKey) != nil
    }

    static func paired(_ devices: [PairedDevice]) -> [PairedDevice] {
        let everConnected = UserDefaults.standard.string(forKey: BLEManager.lastConnectedPeripheralKey) != nil
        return devices.filter { device in
            guard device.status != .archived, device.sourceKind == .liveBLE else { return false }
            return device.id != "my-whoop" || device.peripheralId != nil || everConnected
        }
    }
}
