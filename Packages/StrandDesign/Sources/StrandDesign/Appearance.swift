import SwiftUI

public enum ChartStyle: String, CaseIterable, Identifiable, Sendable {
    case signature

    case titanium
    case classic
    case health

    case aurora
    case sunset
    case forest

    public var id: String { rawValue }
    public static let storageKey = "chart.style"

    public var label: String {
        switch self {
        case .signature: return String(localized: "Signature", bundle: .module)
        case .titanium: return String(localized: "Titanium", bundle: .module)
        case .classic:  return String(localized: "Classic", bundle: .module)
        case .health:   return String(localized: "Apple Health", bundle: .module)
        case .aurora:   return String(localized: "Aurora", bundle: .module)
        case .sunset:   return String(localized: "Sunset", bundle: .module)
        case .forest:   return String(localized: "Forest", bundle: .module)
        }
    }

    public static let fallback: ChartStyle = .classic

    public static func resolve(_ raw: String) -> ChartStyle { ChartStyle(rawValue: raw) ?? fallback }
}

public enum SleepChartStyle: String, CaseIterable, Identifiable, Sendable {
    case classic
    case filled
    case garminFilled
    case ribbon

    public var id: String { rawValue }
    public static let storageKey = "sleep.chart.style"

    public var label: String {
        switch self {
        case .classic:      return String(localized: "Classic", bundle: .module)
        case .filled:       return String(localized: "Fill", bundle: .module)
        case .garminFilled: return String(localized: "Garmin Fill", bundle: .module)
        case .ribbon:       return String(localized: "Ribbon", bundle: .module)
        }
    }

    public var isFilled: Bool { self == .filled || self == .garminFilled }

    public var stagePalette: SleepStagePalette {
        switch self {
        case .classic, .filled: return .noop
        case .garminFilled:     return .garmin
        case .ribbon:           return .oura
        }
    }

    public static func resolve(_ raw: String) -> SleepChartStyle { SleepChartStyle(rawValue: raw) ?? .classic }
}

public enum SleepStagePalette: String, Sendable { case noop, oura, garmin }

public extension View {
    func chartStyle(_ raw: String) -> some View {
        StrandPalette.chartStyle = ChartStyle.resolve(raw)
        return self.id("noop.chartStyle.\(raw)")
    }
}

public enum AccentColor: String, CaseIterable, Identifiable, Sendable {
    case mint
    case whoopBlue
    case custom

    public var id: String { rawValue }
    public static let storageKey = "accent.color"

    public static let customHexKey = "accent.customHex"

    public static let defaultCustomHex = "#149A78"

    public var label: String {
        switch self {
        case .mint:      return String(localized: "Mint", bundle: .module)
        case .whoopBlue: return String(localized: "WHOOP Blue", bundle: .module)
        case .custom:    return String(localized: "Custom", bundle: .module)
        }
    }

    public static func resolve(_ raw: String) -> AccentColor { AccentColor(rawValue: raw) ?? .mint }

    public var accent: Color {
        switch self {
        case .mint:      return NoopVisualStyle.mint
        case .whoopBlue: return Color(light: "#234F9E", dark: "#60A0E0")
        case .custom:    return Color(hex: StrandPalette.customAccentHex)
        }
    }

    public var accentHover: Color {
        switch self {
        case .mint:      return NoopVisualStyle.mintGlow
        case .whoopBlue: return Color(light: "#3A6FC0", dark: "#8FBEEC")
        case .custom:    return AccentColor.lighten(StrandPalette.customAccentHex)
        }
    }

    public var accentMuted: Color {
        switch self {
        case .mint:      return NoopVisualStyle.mintDeep.opacity(0.18)
        case .whoopBlue: return Color(light: "#234F9E", dark: "#60A0E0").opacity(0.18)
        case .custom:    return Color(hex: StrandPalette.customAccentHex).opacity(0.18)
        }
    }

    public var focusRing: Color { accent }

    static func lighten(_ hex: String, by amount: Double = 0.24) -> Color {
        let c = Color.sRGBComponents(hex: hex)
        func up(_ x: Double) -> Double { min(1, x + (1 - x) * amount) }
        return Color(.sRGB, red: up(c.r), green: up(c.g), blue: up(c.b), opacity: 1)
    }
}

public extension View {
    func noopAccent(_ raw: String, customHex: String) -> some View {
        StrandPalette.accentChoice = AccentColor.resolve(raw)
        StrandPalette.customAccentHex = customHex
        return self.id("noop.accent.\(raw).\(customHex)")
    }
}

public enum ThemePreset: String, CaseIterable, Identifiable, Sendable {
    case mint
    case ocean
    case classic
    case midnight
    case frosted
    case custom

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .mint:     return String(localized: "Mint", bundle: .module)
        case .ocean:    return String(localized: "Ocean", bundle: .module)
        case .classic:  return String(localized: "Classic", bundle: .module)
        case .midnight: return String(localized: "Midnight", bundle: .module)
        case .frosted:  return String(localized: "Frosted", bundle: .module)
        case .custom:   return String(localized: "Custom", bundle: .module)
        }
    }

    public struct Recipe: Sendable {
        public let accent: AccentColor
        public let chart: ChartStyle
        public let backdrop: Bool
        public let cardOpacity: Int
    }

    public var recipe: Recipe? {
        switch self {
        case .mint:     return Recipe(accent: .mint,      chart: .titanium, backdrop: true,  cardOpacity: 100)
        case .ocean:    return Recipe(accent: .whoopBlue, chart: .titanium, backdrop: true,  cardOpacity: 100)
        case .classic:  return Recipe(accent: .whoopBlue, chart: .classic,  backdrop: true,  cardOpacity: 100)
        case .midnight: return Recipe(accent: .mint,      chart: .titanium, backdrop: false, cardOpacity: 100)
        case .frosted:  return Recipe(accent: .mint,      chart: .titanium, backdrop: true,  cardOpacity: 85)
        case .custom:   return nil
        }
    }

    public static var selectable: [ThemePreset] { allCases.filter { $0 != .custom } }

    public static func resolve(_ raw: String) -> ThemePreset { ThemePreset(rawValue: raw) ?? .mint }

    public static func matching(accent: AccentColor, chart: ChartStyle,
                                backdrop: Bool, cardOpacity: Int) -> ThemePreset {
        for p in selectable {
            if let r = p.recipe, r.accent == accent, r.chart == chart,
               r.backdrop == backdrop, r.cardOpacity == cardOpacity {
                return p
            }
        }
        return .custom
    }
}

public enum AppearanceMode: String, CaseIterable, Identifiable, Sendable {
    case system
    case light
    case dark

    public var id: String { rawValue }

    public static let storageKey = "theme.appearance"

    public var label: String {
        switch self {
        case .system: return String(localized: "System", bundle: .module)
        case .light:  return String(localized: "appearance.light", defaultValue: "Light", bundle: .module)
        case .dark:   return String(localized: "Dark", bundle: .module)
        }
    }

    public var symbol: String {
        switch self {
        case .system: return "circle.lefthalf.filled"
        case .light:  return "sun.max"
        case .dark:   return "moon.stars"
        }
    }

    public var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light:  return .light
        case .dark:   return .dark
        }
    }

    public static func resolve(_ raw: String) -> AppearanceMode {
        AppearanceMode(rawValue: raw) ?? .system
    }
}

public enum SceneBackgroundPrefs {

    public static let enabledKey = "noop.showDayCycleBackground"
}

public enum CardAppearancePrefs {
    public static let opacityKey = "noop.cardOpacityPercent"
    public static let defaultPercent = 100
}

public enum SkyBehindCardsPrefs {
    public static let enabledKey = "noop.skyBehindCards"
}

public enum CoachTilePrefs {
    public static let breathingKey = "noop.coachTileBreathing"
}

public enum BackgroundImagePrefs {

    public static let enabledKey = "noop.backgroundImageEnabled"

    public static let fillModeKey = "noop.backgroundFillMode"

    public static let presentKey = "noop.backgroundImagePresent"

    public static let recentsKey = "noop.backgroundRecents"
}

public enum BackgroundFillMode: String, CaseIterable, Identifiable, Sendable {
    case fill, fit, stretch, tile

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .fill:    return String(localized: "Fill", bundle: .module)
        case .fit:     return String(localized: "Fit", bundle: .module)
        case .stretch: return String(localized: "Stretch", bundle: .module)
        case .tile:    return String(localized: "Tile", bundle: .module)
        }
    }

    public static func resolve(_ raw: String) -> BackgroundFillMode { BackgroundFillMode(rawValue: raw) ?? .fill }
}

private struct AdditiveBloom: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    func body(content: Content) -> some View {

        if scheme == .dark { content.blendMode(.plusLighter).opacity(0.55) }
        else { content.opacity(0) }
    }
}

private struct NoopElevation: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    var hovering: Bool
    func body(content: Content) -> some View {
        let lightShadow = Color(hex: "#1A2230")
        return content.shadow(
            color: scheme == .light ? lightShadow.opacity(hovering ? 0.16 : 0.09)
                                    : Color.black.opacity(hovering ? 0.45 : 0.0),
            radius: scheme == .light ? (hovering ? 14 : 10) : (hovering ? 18 : 0),
            x: 0, y: scheme == .light ? (hovering ? 5 : 3) : (hovering ? 8 : 0)
        )
    }
}

public extension View {

    func additiveBloom() -> some View { modifier(AdditiveBloom()) }

    func noopElevation(hovering: Bool = false) -> some View { modifier(NoopElevation(hovering: hovering)) }
}
