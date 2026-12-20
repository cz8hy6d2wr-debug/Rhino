import SwiftUI

public extension Color {

    static func sRGBComponents(hex: String) -> (r: Double, g: Double, b: Double, a: Double) {
        let raw = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: raw).scanHexInt64(&int)
        switch raw.count {
        case 8:
            return (Double((int >> 24) & 0xFF) / 255.0, Double((int >> 16) & 0xFF) / 255.0,
                    Double((int >> 8) & 0xFF) / 255.0, Double(int & 0xFF) / 255.0)
        default:
            return (Double((int >> 16) & 0xFF) / 255.0, Double((int >> 8) & 0xFF) / 255.0,
                    Double(int & 0xFF) / 255.0, 1.0)
        }
    }

    init(hex: String) {
        let c = Color.sRGBComponents(hex: hex)
        self.init(.sRGB, red: c.r, green: c.g, blue: c.b, opacity: c.a)
    }

    init(light: String, dark: String) {

        let components = (light: Color.sRGBComponents(hex: light), dark: Color.sRGBComponents(hex: dark))
        #if os(watchOS)

        self.init(.sRGB, red: components.dark.r, green: components.dark.g,
                  blue: components.dark.b, opacity: components.dark.a)
        #elseif canImport(UIKit)
        self.init(UIColor { trait in
            let c = trait.userInterfaceStyle == .dark ? components.dark : components.light
            return UIColor(red: CGFloat(c.r), green: CGFloat(c.g), blue: CGFloat(c.b), alpha: CGFloat(c.a))
        })
        #elseif canImport(AppKit)
        self.init(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            let c = isDark ? components.dark : components.light
            return NSColor(srgbRed: CGFloat(c.r), green: CGFloat(c.g), blue: CGFloat(c.b), alpha: CGFloat(c.a))
        })
        #else
        self.init(.sRGB, red: components.dark.r, green: components.dark.g,
                  blue: components.dark.b, opacity: components.dark.a)
        #endif
    }
}

public enum StrandPalette {

    public static let surfaceBase    = NoopVisualStyle.canvas
    public static let surfaceRaised  = NoopVisualStyle.surface
    public static let surfaceOverlay = NoopVisualStyle.surfaceTop
    public static let surfaceInset   = NoopVisualStyle.inset
    public static let hairline       = NoopVisualStyle.border
    public static let hairlineStrong = NoopVisualStyle.borderHighlight

    public static let textPrimary    = NoopVisualStyle.primaryText
    public static let textSecondary  = NoopVisualStyle.secondaryText
    public static let textTertiary   = NoopVisualStyle.tertiaryText

    public static let onDarkPrimary   = Color(hex: "#F4F6F8")
    public static let onDarkSecondary = Color(hex: "#C8CFD8")
    public static let onDarkTertiary  = Color(hex: "#8A94A4")

    public static let heroFill   = Color(light: "FFFFFFD9", dark: "0D0E14CC")
    public static let heroBorder = Color(light: "0000001A", dark: "FFFFFF1C")

    public static let glowAmbient    = NoopVisualStyle.mintGlow.opacity(0.28)

    public static var accentChoice: AccentColor = .mint

    public static var customAccentHex: String = AccentColor.defaultCustomHex
    public static var accent: Color { accentChoice.accent }
    public static var accentHover: Color { accentChoice.accentHover }
    public static var accentMuted: Color { accentChoice.accentMuted }

    public static var focusRing: Color { accentChoice.focusRing }

    public static let disabledOpacity: Double = 0.45

    public static let liquidHeart = Color(light: "#D94C64", dark: "#FF6B81")

    public static var chartStyle: ChartStyle = .signature

    @inline(__always) static var isClassic: Bool { chartStyle == .classic }

    static let cRecovery000 = Color(light: "#CB3A2F", dark: "#E5483B")
    static let cRecovery030 = Color(light: "#D87328", dark: "#EE8B3C")
    static let cRecovery055 = Color(light: "#CFA528", dark: "#F2C53D")
    static let cRecovery078 = Color(light: "#74A53A", dark: "#A6D04E")
    static let cRecovery100 = Color(light: "#2E9E4F", dark: "#46B45A")
    static let cRecoveryStops: [Gradient.Stop] = [
        .init(color: cRecovery000, location: 0.00), .init(color: cRecovery030, location: 0.30),
        .init(color: cRecovery055, location: 0.55), .init(color: cRecovery078, location: 0.78),
        .init(color: cRecovery100, location: 1.00),
    ]

    static let cStrain000 = Color(light: "#5E92D6", dark: "#7FB2E8")
    static let cStrain033 = Color(light: "#3A74C4", dark: "#4A90E2")
    static let cStrain066 = Color(light: "#284F9C", dark: "#2F6FCB")
    static let cStrain100 = Color(light: "#1C3E80", dark: "#1E4FA0")
    static let cStrainStops: [Gradient.Stop] = [
        .init(color: cStrain000, location: 0.00), .init(color: cStrain033, location: 0.33),
        .init(color: cStrain066, location: 0.66), .init(color: cStrain100, location: 1.00),
    ]

    static let cSleepAwake = Color(light: "#8C95A3", dark: "#C9CCD6")
    static let cSleepLight = Color(light: "#3A80D6", dark: "#6FA8E8")
    static let cSleepDeep  = Color(light: "#203E73", dark: "#2A4C8F")
    static let cSleepREM   = Color(light: "#6A4FC0", dark: "#8E6FD6")

    static let cZone1 = Color(light: "#828D9B", dark: "#9AA7B5")
    static let cZone2 = Color(light: "#2E9E4F", dark: "#46B45A")
    static let cZone3 = Color(light: "#CFA528", dark: "#F2C53D")
    static let cZone4 = Color(light: "#D87328", dark: "#EE8B3C")
    static let cZone5 = Color(light: "#CB3A2F", dark: "#E5483B")

    static let cStressStops: [Gradient.Stop] = [
        .init(color: Color(light: "#2E9E4F", dark: "#46B45A"), location: 0.0),
        .init(color: Color(light: "#CFA528", dark: "#F2C53D"), location: 0.5),
        .init(color: Color(light: "#CB3A2F", dark: "#E5483B"), location: 1.0),
    ]

    static let hRecovery000 = Color(light: "#FF3B30", dark: "#FF453A")
    static let hRecovery030 = Color(light: "#FF9500", dark: "#FF9F0A")
    static let hRecovery055 = Color(light: "#FFCC00", dark: "#FFD60A")
    static let hRecovery078 = Color(light: "#99C92C", dark: "#97D331")
    static let hRecovery100 = Color(light: "#34C759", dark: "#30D158")
    static let hRecoveryStops: [Gradient.Stop] = [
        .init(color: hRecovery000, location: 0.00), .init(color: hRecovery030, location: 0.30),
        .init(color: hRecovery055, location: 0.55), .init(color: hRecovery078, location: 0.78),
        .init(color: hRecovery100, location: 1.00),
    ]

    static let hStrain000 = Color(light: "#007AFF", dark: "#0A84FF")
    static let hStrain033 = Color(light: "#2D74E0", dark: "#3E82F0")
    static let hStrain066 = Color(light: "#4864DB", dark: "#5270E8")
    static let hStrain100 = Color(light: "#5856D6", dark: "#5E5CE6")
    static let hStrainStops: [Gradient.Stop] = [
        .init(color: hStrain000, location: 0.00), .init(color: hStrain033, location: 0.33),
        .init(color: hStrain066, location: 0.66), .init(color: hStrain100, location: 1.00),
    ]

    static let hSleepAwake = Color(light: "#8E8E93", dark: "#8E8E93")
    static let hSleepLight = Color(light: "#30B0C7", dark: "#40C8E0")
    static let hSleepDeep  = Color(light: "#5856D6", dark: "#5E5CE6")
    static let hSleepREM   = Color(light: "#AF52DE", dark: "#BF5AF2")

    static let hZone1 = Color(light: "#8E8E93", dark: "#8E8E93")
    static let hZone2 = Color(light: "#30B0C7", dark: "#40C8E0")
    static let hZone3 = Color(light: "#FFCC00", dark: "#FFD60A")
    static let hZone4 = Color(light: "#FF9500", dark: "#FF9F0A")
    static let hZone5 = Color(light: "#FF3B30", dark: "#FF453A")

    static let hStressStops: [Gradient.Stop] = [
        .init(color: Color(light: "#34C759", dark: "#30D158"), location: 0.0),
        .init(color: Color(light: "#FFCC00", dark: "#FFD60A"), location: 0.5),
        .init(color: Color(light: "#FF2D55", dark: "#FF375F"), location: 1.0),
    ]

    static let auRecovery000 = Color(light: "#A54650", dark: "#BF616A")
    static let auRecovery030 = Color(light: "#B56A54", dark: "#D08770")
    static let auRecovery055 = Color(light: "#C9A860", dark: "#EBCB8B")
    static let auRecovery078 = Color(light: "#7E9E68", dark: "#A3BE8C")
    static let auRecovery100 = Color(light: "#6C9C9A", dark: "#8FBCBB")
    static let auRecoveryStops: [Gradient.Stop] = [
        .init(color: auRecovery000, location: 0.00), .init(color: auRecovery030, location: 0.30),
        .init(color: auRecovery055, location: 0.55), .init(color: auRecovery078, location: 0.78),
        .init(color: auRecovery100, location: 1.00),
    ]

    static let auStrain000 = Color(light: "#5F9FB2", dark: "#88C0D0")
    static let auStrain033 = Color(light: "#5C82A6", dark: "#81A1C1")
    static let auStrain066 = Color(light: "#456691", dark: "#5E81AC")
    static let auStrain100 = Color(light: "#33507A", dark: "#3E5F8A")
    static let auStrainStops: [Gradient.Stop] = [
        .init(color: auStrain000, location: 0.00), .init(color: auStrain033, location: 0.33),
        .init(color: auStrain066, location: 0.66), .init(color: auStrain100, location: 1.00),
    ]

    static let auStressStops: [Gradient.Stop] = [
        .init(color: Color(light: "#6E9460", dark: "#A3BE8C"), location: 0.0),
        .init(color: Color(light: "#C9A860", dark: "#EBCB8B"), location: 0.5),
        .init(color: Color(light: "#A54650", dark: "#BF616A"), location: 1.0),
    ]

    static let suRecovery000 = Color(light: "#6B2551", dark: "#7A2E5D")
    static let suRecovery030 = Color(light: "#A83A5C", dark: "#C34A6E")
    static let suRecovery055 = Color(light: "#E04E56", dark: "#FF6B6B")
    static let suRecovery078 = Color(light: "#E37E3C", dark: "#FF9E5E")
    static let suRecovery100 = Color(light: "#E0AE3E", dark: "#FFD166")
    static let suRecoveryStops: [Gradient.Stop] = [
        .init(color: suRecovery000, location: 0.00), .init(color: suRecovery030, location: 0.30),
        .init(color: suRecovery055, location: 0.55), .init(color: suRecovery078, location: 0.78),
        .init(color: suRecovery100, location: 1.00),
    ]

    static let suStrain000 = Color(light: "#79305A", dark: "#8E3B6B")
    static let suStrain033 = Color(light: "#AC3C4A", dark: "#C74E5B")
    static let suStrain066 = Color(light: "#E85F42", dark: "#FF7E5F")
    static let suStrain100 = Color(light: "#E38F3C", dark: "#FFB25E")
    static let suStrainStops: [Gradient.Stop] = [
        .init(color: suStrain000, location: 0.00), .init(color: suStrain033, location: 0.33),
        .init(color: suStrain066, location: 0.66), .init(color: suStrain100, location: 1.00),
    ]

    static let suStressStops: [Gradient.Stop] = [
        .init(color: Color(light: "#5F9456", dark: "#86B87A"), location: 0.0),
        .init(color: Color(light: "#E0952E", dark: "#FFB74D"), location: 0.5),
        .init(color: Color(light: "#E03656", dark: "#FF4D6D"), location: 1.0),
    ]

    static let foRecovery000 = Color(light: "#9C4330", dark: "#B5533A")
    static let foRecovery030 = Color(light: "#AC583B", dark: "#C56B4A")
    static let foRecovery055 = Color(light: "#BC8A3E", dark: "#D8A657")
    static let foRecovery078 = Color(light: "#7F9068", dark: "#A3B18A")
    static let foRecovery100 = Color(light: "#3B7345", dark: "#4E8C57")
    static let foRecoveryStops: [Gradient.Stop] = [
        .init(color: foRecovery000, location: 0.00), .init(color: foRecovery030, location: 0.30),
        .init(color: foRecovery055, location: 0.55), .init(color: foRecovery078, location: 0.78),
        .init(color: foRecovery100, location: 1.00),
    ]

    static let foStrain000 = Color(light: "#596233", dark: "#6E7A3E")
    static let foStrain033 = Color(light: "#7E7038", dark: "#9A8B45")
    static let foStrain066 = Color(light: "#AC7239", dark: "#C58A47")
    static let foStrain100 = Color(light: "#AC583B", dark: "#C56B4A")
    static let foStrainStops: [Gradient.Stop] = [
        .init(color: foStrain000, location: 0.00), .init(color: foStrain033, location: 0.33),
        .init(color: foStrain066, location: 0.66), .init(color: foStrain100, location: 1.00),
    ]

    static let foStressStops: [Gradient.Stop] = [
        .init(color: Color(light: "#437E4C", dark: "#5A9C63"), location: 0.0),
        .init(color: Color(light: "#BC8A3E", dark: "#D8A657"), location: 0.5),
        .init(color: Color(light: "#8C3324", dark: "#A6412E"), location: 1.0),
    ]

    public static let recovery000 = Color(light: "#C0392B", dark: "#E0463C")
    public static let recovery030 = Color(light: "#D9682A", dark: "#E8743C")
    public static let recovery055 = Color(light: "#C99A00", dark: "#F9DF4A")
    public static let recovery078 = Color(light: "#6FB23A", dark: "#8FD86A")
    public static let recovery100 = Color(light: "#0F9D62", dark: "#03E095")

    public static var recoveryStops: [Gradient.Stop] {
        switch chartStyle {
        case .classic: return cRecoveryStops
        case .health:  return hRecoveryStops
        case .aurora:  return auRecoveryStops
        case .sunset:  return suRecoveryStops
        case .forest:  return foRecoveryStops

        case .titanium, .signature: return [
            .init(color: recovery000, location: 0.00),
            .init(color: recovery030, location: 0.30),
            .init(color: recovery055, location: 0.55),
            .init(color: recovery078, location: 0.78),
            .init(color: recovery100, location: 1.00),
        ]
        }
    }

    public static var recoveryGradient: Gradient { Gradient(stops: recoveryStops) }

    public static let strain000 = Color(light: "#7E460E", dark: "#9C5A14")
    public static let strain033 = Color(light: "#A4621B", dark: "#C2762A")
    public static let strain066 = Color(light: "#C2792E", dark: "#D98A3D")
    public static let strain100 = Color(light: "#D89240", dark: "#F0A85A")

    public static var strainStops: [Gradient.Stop] {
        switch chartStyle {
        case .classic: return cStrainStops
        case .health:  return hStrainStops
        case .aurora:  return auStrainStops
        case .sunset:  return suStrainStops
        case .forest:  return foStrainStops
        case .titanium, .signature: return [
            .init(color: strain000, location: 0.00),
            .init(color: strain033, location: 0.33),
            .init(color: strain066, location: 0.66),
            .init(color: strain100, location: 1.00),
        ]
        }
    }

    public static var strainGradient: Gradient { Gradient(stops: strainStops) }

    public static var sleepAwake: Color {
        switch chartStyle {
        case .classic: return cSleepAwake
        case .health:  return hSleepAwake
        case .aurora:  return Color(light: "#6E7686", dark: "#CAD1DE")
        case .sunset:  return Color(light: "#7C6E86", dark: "#B0A0B8")
        case .forest:  return Color(light: "#7E7060", dark: "#A89A86")
        case .titanium, .signature: return Color(light: "#8E949E", dark: "#CAC8CB")
        }
    }
    public static var sleepLight: Color {
        switch chartStyle {
        case .classic: return cSleepLight
        case .health:  return hSleepLight
        case .aurora:  return Color(light: "#4E8FA6", dark: "#88C0D0")
        case .sunset:  return Color(light: "#9E6EB0", dark: "#C89FD6")
        case .forest:  return Color(light: "#7F9068", dark: "#A3B18A")
        case .titanium, .signature: return Color(light: "#7B78E0", dark: "#A7A4F4")
        }
    }
    public static var sleepDeep: Color {
        switch chartStyle {
        case .classic: return cSleepDeep
        case .health:  return hSleepDeep
        case .aurora:  return Color(light: "#3E608F", dark: "#5E81AC")
        case .sunset:  return Color(light: "#4A3A70", dark: "#5E4B8B")
        case .forest:  return Color(light: "#305840", dark: "#3E6B4F")
        case .titanium, .signature: return Color(light: "#C13EC1", dark: "#FD96FD")
        }
    }
    public static var sleepREM: Color {
        switch chartStyle {
        case .classic: return cSleepREM
        case .health:  return hSleepREM
        case .aurora:  return Color(light: "#8E5E88", dark: "#B48EAD")
        case .sunset:  return Color(light: "#A83C82", dark: "#C74E9B")
        case .forest:  return Color(light: "#82567C", dark: "#A0729A")
        case .titanium, .signature: return Color(light: "#8E3BD6", dark: "#AE5BEF")
        }
    }

    public static var zone1: Color {
        switch chartStyle {
        case .classic: return cZone1
        case .health:  return hZone1
        case .aurora:  return Color(light: "#5A6376", dark: "#6B7488")
        case .sunset:  return Color(light: "#5A4A6E", dark: "#6E5A82")
        case .forest:  return Color(light: "#6C7260", dark: "#8A9078")
        case .titanium, .signature: return Color(light: "#3A80D6", dark: "#4A90E2")
        }
    }
    public static var zone2: Color {
        switch chartStyle {
        case .classic: return cZone2
        case .health:  return hZone2
        case .aurora:  return Color(light: "#5E8E8C", dark: "#8FBCBB")
        case .sunset:  return Color(light: "#945685", dark: "#B06A9C")
        case .forest:  return Color(light: "#547045", dark: "#6B8E5A")
        case .titanium, .signature: return Color(light: "#2E92B4", dark: "#3FA9C9")
        }
    }
    public static var zone3: Color {
        switch chartStyle {
        case .classic: return cZone3
        case .health:  return hZone3
        case .aurora:  return Color(light: "#C9A860", dark: "#EBCB8B")
        case .sunset:  return Color(light: "#C43F64", dark: "#E5567A")
        case .forest:  return Color(light: "#BC8A3E", dark: "#D8A657")
        case .titanium, .signature: return Color(light: "#C28E26", dark: "#E8B84B")
        }
    }
    public static var zone4: Color {
        switch chartStyle {
        case .classic: return cZone4
        case .health:  return hZone4
        case .aurora:  return Color(light: "#B56A54", dark: "#D08770")
        case .sunset:  return Color(light: "#E85F42", dark: "#FF7E5F")
        case .forest:  return Color(light: "#AC583B", dark: "#C56B4A")
        case .titanium, .signature: return Color(light: "#C2792E", dark: "#D98A3D")
        }
    }
    public static var zone5: Color {
        switch chartStyle {
        case .classic: return cZone5
        case .health:  return hZone5
        case .aurora:  return Color(light: "#A54650", dark: "#BF616A")
        case .sunset:  return Color(light: "#E0384A", dark: "#FF4D5E")
        case .forest:  return Color(light: "#8C3324", dark: "#A6412E")
        case .titanium, .signature: return Color(light: "#C84E1E", dark: "#E0662F")
        }
    }

    public static var hrZones: [Color] { [zone1, zone1, zone2, zone3, zone4, zone5] }

    public static var statusPositive: Color {
        switch chartStyle {
        case .classic: return Color(light: "#2E9E4F", dark: "#46B45A")
        case .health:  return Color(light: "#34C759", dark: "#30D158")
        case .aurora:  return Color(light: "#6E9460", dark: "#A3BE8C")
        case .sunset:  return Color(light: "#5F9456", dark: "#86B87A")
        case .forest:  return Color(light: "#3B7345", dark: "#4E8C57")
        case .titanium, .signature: return Color(light: "#1F8A5B", dark: "#03E095")
        }
    }
    public static var statusWarning: Color {
        switch chartStyle {
        case .classic: return Color(light: "#CFA528", dark: "#F2C53D")
        case .health:  return Color(light: "#FFCC00", dark: "#FFD60A")
        case .aurora:  return Color(light: "#C9A860", dark: "#EBCB8B")
        case .sunset:  return Color(light: "#E0952E", dark: "#FFB74D")
        case .forest:  return Color(light: "#BC8A3E", dark: "#D8A657")
        case .titanium, .signature: return Color(light: "#C2792E", dark: "#F0A020")
        }
    }
    public static var statusCritical: Color {
        switch chartStyle {
        case .classic: return Color(light: "#CB3A2F", dark: "#E5483B")
        case .health:  return Color(light: "#FF3B30", dark: "#FF453A")
        case .aurora:  return Color(light: "#A54650", dark: "#BF616A")
        case .sunset:  return Color(light: "#E03656", dark: "#FF4D6D")
        case .forest:  return Color(light: "#9C3524", dark: "#B5432E")
        case .titanium, .signature: return Color(light: "#C84E1E", dark: "#E0662F")
        }
    }

    public static var metricCyan: Color {
        switch chartStyle {
        case .classic: return Color(light: "#2E92B4", dark: "#3FA9C9")
        case .health:  return Color(light: "#30B0C7", dark: "#40C8E0")
        case .aurora:  return Color(light: "#4E8FA6", dark: "#88C0D0")
        case .sunset:  return Color(light: "#3C9E9E", dark: "#5CC0C0")
        case .forest:  return Color(light: "#3A7E6C", dark: "#4E9A86")
        case .titanium, .signature: return Color(light: "#2E92B4", dark: "#3FA9C9")
        }
    }
    public static var metricPurple: Color {
        switch chartStyle {
        case .classic: return Color(light: "#6A4FC0", dark: "#8E6FD6")
        case .health:  return Color(light: "#5856D6", dark: "#5E5CE6")
        case .aurora:  return Color(light: "#8E5E88", dark: "#B48EAD")
        case .sunset:  return Color(light: "#8A3A82", dark: "#A64D9C")
        case .forest:  return Color(light: "#7E5474", dark: "#9A6B8E")
        case .titanium, .signature: return Color(light: "#3A80D6", dark: "#4A90E2")
        }
    }
    public static var metricAmber: Color {
        switch chartStyle {
        case .classic: return Color(light: "#CFA528", dark: "#F2C53D")
        case .health:  return Color(light: "#FF9500", dark: "#FF9F0A")
        case .aurora:  return Color(light: "#C9A860", dark: "#EBCB8B")
        case .sunset:  return Color(light: "#E0952E", dark: "#FFB74D")
        case .forest:  return Color(light: "#BC8A3E", dark: "#D8A657")
        case .titanium, .signature: return Color(light: "#C2792E", dark: "#D98A3D")
        }
    }
    public static var metricRose: Color {
        switch chartStyle {
        case .classic: return Color(light: "#CB3A2F", dark: "#E5483B")
        case .health:  return Color(light: "#FF2D55", dark: "#FF375F")
        case .aurora:  return Color(light: "#A54650", dark: "#BF616A")
        case .sunset:  return Color(light: "#E04E6E", dark: "#FF6B8A")
        case .forest:  return Color(light: "#AC583B", dark: "#C56B4A")
        case .titanium, .signature: return Color(light: "#C84E1E", dark: "#E0662F")
        }
    }

    public static var chargeColor: Color {
        switch chartStyle {
        case .classic: return Color(light: "#2E9E4F", dark: "#46B45A")
        case .health:  return Color(light: "#34C759", dark: "#30D158")
        case .aurora:  return Color(light: "#6E9460", dark: "#A3BE8C")
        case .sunset:  return Color(light: "#E0AE3E", dark: "#FFD166")
        case .forest:  return Color(light: "#437E4C", dark: "#5A9C63")
        case .signature: return Color(light: "#0C8F62", dark: "#31E39C")
        case .titanium: return Color(light: "#0F9D62", dark: "#03E095")
        }
    }
    public static var chargeDeep: Color {
        switch chartStyle {
        case .classic: return Color(light: "#207A3C", dark: "#2E9E4F")
        case .health:  return Color(light: "#238A45", dark: "#1F7A3D")
        case .aurora:  return Color(light: "#5C7E50", dark: "#7A9F6A")
        case .sunset:  return Color(light: "#BC6630", dark: "#D97E3C")
        case .forest:  return Color(light: "#305840", dark: "#3E6B4F")
        case .signature: return Color(light: "#0A6E4C", dark: "#1FB87E")
        case .titanium: return Color(light: "#0B7A4A", dark: "#0B9D62")
        }
    }
    public static var chargeBright: Color {
        switch chartStyle {
        case .classic: return Color(light: "#5FBE6E", dark: "#86D98E")
        case .health:  return Color(light: "#6FDB8E", dark: "#7BE89E")
        case .aurora:  return Color(light: "#86B074", dark: "#BBD49F")
        case .sunset:  return Color(light: "#E0B85E", dark: "#FFD98A")
        case .forest:  return Color(light: "#6BA868", dark: "#8FC88A")
        case .signature: return Color(light: "#3FB483", dark: "#6BF7C0")
        case .titanium: return Color(light: "#5FD89A", dark: "#6BF0B4")
        }
    }
    public static var chargeGlow: Color { chargeColor }

    public static var chargeGradient: Gradient { Gradient(colors: [chargeDeep, chargeBright]) }

    public static var effortColor: Color {
        switch chartStyle {
        case .classic: return Color(light: "#3A74C4", dark: "#4A90E2")
        case .health:  return Color(light: "#FF9500", dark: "#FF9F0A")
        case .aurora:  return Color(light: "#5C82A6", dark: "#81A1C1")
        case .sunset:  return Color(light: "#E04E50", dark: "#FF6B6B")
        case .forest:  return Color(light: "#AC7239", dark: "#C58A47")
        case .signature: return Color(light: "#0A63B8", dark: "#3AA0FF")
        case .titanium: return Color(light: "#2A78C8", dark: "#4090E0")
        }
    }
    public static var effortDeep: Color {
        switch chartStyle {
        case .classic: return Color(light: "#284F9C", dark: "#2F6FCB")
        case .health:  return Color(light: "#C97400", dark: "#D68200")
        case .aurora:  return Color(light: "#456691", dark: "#5E81AC")
        case .sunset:  return Color(light: "#AC3049", dark: "#C7405B")
        case .forest:  return Color(light: "#7E552D", dark: "#9A6B3A")
        case .signature: return Color(light: "#084C8E", dark: "#2A7FD0")
        case .titanium: return Color(light: "#1E5B96", dark: "#2A6FB0")
        }
    }
    public static var effortBright: Color {
        switch chartStyle {
        case .classic: return Color(light: "#5E92D6", dark: "#7FB2E8")
        case .health:  return Color(light: "#FFB454", dark: "#FFC670")
        case .aurora:  return Color(light: "#6E9FB6", dark: "#A6C6D8")
        case .sunset:  return Color(light: "#E87E68", dark: "#FF9E8A")
        case .forest:  return Color(light: "#C29A5A", dark: "#E0B478")
        case .signature: return Color(light: "#3A88D6", dark: "#6BB8FF")
        case .titanium: return Color(light: "#5AA0E0", dark: "#74B6F0")
        }
    }
    public static var effortGlow: Color { effortColor }
    public static var effortGradient: Gradient { Gradient(colors: [effortDeep, effortBright]) }

    public static var restColor: Color {
        switch chartStyle {
        case .classic: return Color(light: "#3A80D6", dark: "#6FA8E8")
        case .health:  return Color(light: "#5856D6", dark: "#5E5CE6")
        case .aurora:  return Color(light: "#3E608F", dark: "#5E81AC")
        case .sunset:  return Color(light: "#624788", dark: "#7C5EA8")
        case .forest:  return Color(light: "#3A6058", dark: "#4E7A70")
        case .signature: return Color(light: "#5546C4", dark: "#8C7BFF")
        case .titanium: return Color(light: "#5E7896", dark: "#83A0B8")
        }
    }
    public static var restDeep: Color {
        switch chartStyle {
        case .classic: return Color(light: "#203E73", dark: "#2A4C8F")
        case .health:  return Color(light: "#403DB0", dark: "#4644B8")
        case .aurora:  return Color(light: "#333A56", dark: "#434C6E")
        case .sunset:  return Color(light: "#3E2E62", dark: "#4E3A7A")
        case .forest:  return Color(light: "#253A37", dark: "#2F4A46")
        case .signature: return Color(light: "#3E3299", dark: "#6B5BE0")
        case .titanium: return Color(light: "#234F9E", dark: "#2F6FCB")
        }
    }
    public static var restBright: Color {
        switch chartStyle {
        case .classic: return Color(light: "#6A4FC0", dark: "#8E6FD6")
        case .health:  return Color(light: "#8987E8", dark: "#9492F0")
        case .aurora:  return Color(light: "#4E8FA6", dark: "#88C0D0")
        case .sunset:  return Color(light: "#8E6EB6", dark: "#B08FD6")
        case .forest:  return Color(light: "#5E9484", dark: "#7FB0A0")
        case .signature: return Color(light: "#6E5FD6", dark: "#A99CFF")
        case .titanium: return Color(light: "#5790DA", dark: "#6FA8E8")
        }
    }
    public static var restGlow: Color {
        switch chartStyle {
        case .classic: return Color(light: "#3A80D6", dark: "#6FA8E8")
        case .health:  return restColor
        case .aurora:  return Color(light: "#4E8FA6", dark: "#88C0D0")
        case .sunset:  return Color(light: "#8E6EB6", dark: "#B08FD6")
        case .forest:  return Color(light: "#5E9484", dark: "#7FB0A0")
        case .signature: return Color(light: "#5546C4", dark: "#8C7BFF")
        case .titanium: return Color(light: "#3A80D6", dark: "#4A90E2")
        }
    }

    public static var restLine: Color { isClassic ? restColor : restBright }

    public static var restGradient: Gradient { Gradient(colors: [restDeep, restBright]) }

    public static var stressColor: Color {
        switch chartStyle {
        case .classic: return Color(light: "#CFA528", dark: "#F2C53D")
        case .health:  return Color(light: "#FFCC00", dark: "#FFD60A")
        case .aurora:  return Color(light: "#C9A860", dark: "#EBCB8B")
        case .sunset:  return Color(light: "#E0952E", dark: "#FFB74D")
        case .forest:  return Color(light: "#BC8A3E", dark: "#D8A657")
        case .titanium, .signature: return Color(light: "#C7891A", dark: "#F0A020")
        }
    }
    public static var stressDeep: Color {
        switch chartStyle {
        case .classic: return Color(light: "#2E9E4F", dark: "#46B45A")
        case .health:  return Color(light: "#34C759", dark: "#30D158")
        case .aurora:  return Color(light: "#6E9460", dark: "#A3BE8C")
        case .sunset:  return Color(light: "#5F9456", dark: "#86B87A")
        case .forest:  return Color(light: "#437E4C", dark: "#5A9C63")
        case .titanium, .signature: return Color(light: "#3A80D6", dark: "#4A90E2")
        }
    }
    public static var stressBright: Color {
        switch chartStyle {
        case .classic: return Color(light: "#CB3A2F", dark: "#E5483B")
        case .health:  return Color(light: "#FF2D55", dark: "#FF375F")
        case .aurora:  return Color(light: "#A54650", dark: "#BF616A")
        case .sunset:  return Color(light: "#E03656", dark: "#FF4D6D")
        case .forest:  return Color(light: "#8C3324", dark: "#A6412E")
        case .titanium, .signature: return Color(light: "#C84E1E", dark: "#E0662F")
        }
    }
    public static var stressGlow: Color { stressColor }

    public static var stressGradient: Gradient { Gradient(colors: [stressDeep, stressColor, stressBright]) }

    public static let scenicCenter     = Color(light: "#FBF6EA", dark: "#1C2128")
    public static let scenicEdge       = Color(light: "#EDE6D6", dark: "#121518")

    public static let scenicStar       = Color(light: "#D8CDB6", dark: "#C8CFD8")

    public static let cardFillTop      = Color(light: "#FFFFFF", dark: "#15243C")
    public static let cardFillBottom   = Color(light: "#FAF7F0", dark: "#0B1424")

    public static let gold          = Color(light: "#3A78C8", dark: "#60A0E0")

    public static let goldLight     = Color(light: "#6FA8E0", dark: "#9FC8F0")

    public static let goldDeep      = Color(light: "#2A5C9E", dark: "#3A78C8")

    public static let goldDeepText  = Color(hex: "#FFFFFF")

    public static let tipCore       = Color(light: "#241B06", dark: "#FFFFFF")

    public static let signalYellow  = Color(light: "#E8A800", dark: "#FFD63D")

    public static let goldGradient  = Gradient(colors: [goldLight, gold, goldDeep])

    public static let titaniumTop   = Color(light: "#DDE1E6", dark: "#F1F3F5")
    public static let titaniumMid   = Color(light: "#BBC2C9", dark: "#C9CFD4")
    public static let titaniumLow   = Color(light: "#98A0A8", dark: "#969DA4")
    public static let titaniumDeep  = Color(hex: "#6B737B")

    public static let titaniumGradient = Gradient(colors: [titaniumTop, titaniumMid, titaniumLow, titaniumDeep])

    public static func recoveryColor(_ score: Double) -> Color {
        sample(stops: recoveryStops, at: score / 100.0)
    }

    public static func strainColor(_ strain: Double) -> Color {
        sample(stops: strainStops, at: strain / 100.0)
    }

    public static func effortTint(fraction: Double) -> Color {
        sample(stops: strainStops, at: min(max(fraction, 0), 1))
    }

    public static func recoveryState(_ score: Double) -> String {
        switch score {
        case ..<25:  return String(localized: "DEPLETED", bundle: .module)
        case ..<50:  return String(localized: "LOW", bundle: .module)
        case ..<70:  return String(localized: "MODERATE", bundle: .module)
        case ..<88:  return String(localized: "PRIMED", bundle: .module)
        default:     return String(localized: "PEAK", bundle: .module)
        }
    }

    public static func hrZoneColor(_ zone: Int) -> Color {
        let z = max(1, min(5, zone))
        return hrZones[z]
    }

    public static func sleepStageColor(_ stage: SleepStage) -> Color {
        switch stage {
        case .awake: return sleepAwake
        case .light: return sleepLight
        case .deep:  return sleepDeep
        case .rem:   return sleepREM
        }
    }

    static let oSleepAwake = Color(light: BrandSleepRamp.ouraAwake.light, dark: BrandSleepRamp.ouraAwake.dark)
    static let oSleepREM   = Color(light: BrandSleepRamp.ouraREM.light,   dark: BrandSleepRamp.ouraREM.dark)
    static let oSleepLight = Color(light: BrandSleepRamp.ouraLight.light, dark: BrandSleepRamp.ouraLight.dark)
    static let oSleepDeep  = Color(light: BrandSleepRamp.ouraDeep.light,  dark: BrandSleepRamp.ouraDeep.dark)
    static let gSleepAwake = Color(light: BrandSleepRamp.garminAwake.light, dark: BrandSleepRamp.garminAwake.dark)
    static let gSleepREM   = Color(light: BrandSleepRamp.garminREM.light,   dark: BrandSleepRamp.garminREM.dark)
    static let gSleepLight = Color(light: BrandSleepRamp.garminLight.light, dark: BrandSleepRamp.garminLight.dark)
    static let gSleepDeep  = Color(light: BrandSleepRamp.garminDeep.light,  dark: BrandSleepRamp.garminDeep.dark)

    enum BrandSleepRamp {
        static let ouraAwake   = (light: "#AD9153", dark: "#EAE3D3")
        static let ouraREM     = (light: "#1A8AC2", dark: "#90D0F0")
        static let ouraLight   = (light: "#176B8E", dark: "#40B0E0")
        static let ouraDeep    = (light: "#12374A", dark: "#206080")
        static let garminAwake = (light: "#EF52E3", dark: "#F26FE8")
        static let garminREM   = (light: "#D91EC7", dark: "#E22DD0")
        static let garminLight = (light: "#3099F0", dark: "#4AA6F2")
        static let garminDeep  = (light: "#2168C5", dark: "#2472D8")

        static let oura   = [ouraAwake, ouraREM, ouraLight, ouraDeep]

        static let garmin = [garminAwake, garminREM, garminLight, garminDeep]
    }

    public static func sleepStageColor(_ stage: SleepStage, palette: SleepStagePalette) -> Color {
        switch palette {
        case .noop: return sleepStageColor(stage)
        case .oura:
            switch stage {
            case .awake: return oSleepAwake
            case .light: return oSleepLight
            case .deep:  return oSleepDeep
            case .rem:   return oSleepREM
            }
        case .garmin:
            switch stage {
            case .awake: return gSleepAwake
            case .light: return gSleepLight
            case .deep:  return gSleepDeep
            case .rem:   return gSleepREM
            }
        }
    }

    public static func sample(stops: [Gradient.Stop], at position: Double) -> Color {
        guard let first = stops.first else { return .clear }
        guard stops.count > 1 else { return first.color }
        let t = min(max(position, 0.0), 1.0)

        var lower = stops[0]
        var upper = stops[stops.count - 1]
        for i in 0..<(stops.count - 1) {
            let a = stops[i]
            let b = stops[i + 1]
            if t >= a.location && t <= b.location {
                lower = a
                upper = b
                break
            }
        }
        let span = upper.location - lower.location
        let localT = span > 0 ? (t - lower.location) / span : 0
        return interpolate(lower.color, upper.color, localT)
    }

    static func interpolate(_ a: Color, _ b: Color, _ t: Double) -> Color {
        let ca = ColorComponentCache.components(of: a)
        let cb = ColorComponentCache.components(of: b)
        let tt = min(max(t, 0.0), 1.0)
        return Color(
            .sRGB,
            red:   ca.r + (cb.r - ca.r) * tt,
            green: ca.g + (cb.g - ca.g) * tt,
            blue:  ca.b + (cb.b - ca.b) * tt,
            opacity: ca.a + (cb.a - ca.a) * tt
        )
    }
}

enum ColorComponentCache {
    private static var store: [Key: (r: Double, g: Double, b: Double, a: Double)] = [:]
    private static let lock = NSLock()

    private struct Key: Hashable {
        let color: Color
        let appearance: Int
    }

    private static var appearanceToken: Int {
        #if os(watchOS)

        return 1
        #elseif canImport(UIKit)
        return UITraitCollection.current.userInterfaceStyle == .dark ? 1 : 0
        #elseif canImport(AppKit)
        let match = NSAppearance.currentDrawing().bestMatch(from: [.aqua, .darkAqua])
        return match == .darkAqua ? 1 : 0
        #else
        return 0
        #endif
    }

    static func components(of color: Color) -> (r: Double, g: Double, b: Double, a: Double) {
        let key = Key(color: color, appearance: appearanceToken)
        lock.lock()
        if let hit = store[key] {
            lock.unlock()
            return hit
        }
        lock.unlock()
        let resolved = color.rgbaComponents
        lock.lock()

        if store.count > 512 { store.removeAll(keepingCapacity: true) }
        store[key] = resolved
        lock.unlock()
        return resolved
    }
}

public enum SleepStage: String, CaseIterable, Sendable {
    case awake
    case light
    case deep
    case rem

    public var label: String {
        switch self {
        case .awake: return String(localized: "Awake", bundle: .module)
        case .light: return String(localized: "Light", bundle: .module)
        case .deep:  return String(localized: "Deep", bundle: .module)
        case .rem:   return "REM"
        }
    }

    public var bandRank: Int {
        switch self {
        case .awake: return 0
        case .rem:   return 1
        case .light: return 2
        case .deep:  return 3
        }
    }
}

extension Color {

    var rgbaComponents: (r: Double, g: Double, b: Double, a: Double) {
        #if canImport(AppKit)
        let ns = NSColor(self).usingColorSpace(.sRGB) ?? NSColor(self)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        ns.getRed(&r, green: &g, blue: &b, alpha: &a)
        return (Double(r), Double(g), Double(b), Double(a))
        #elseif canImport(UIKit)
        let ui = UIColor(self)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        ui.getRed(&r, green: &g, blue: &b, alpha: &a)
        return (Double(r), Double(g), Double(b), Double(a))
        #else
        return (0, 0, 0, 1)
        #endif
    }
}

#if DEBUG
#Preview("Palette") {
    ScrollView {
        VStack(alignment: .leading, spacing: 24) {
            swatchRow("Surfaces", [
                ("base", StrandPalette.surfaceBase),
                ("raised", StrandPalette.surfaceRaised),
                ("overlay", StrandPalette.surfaceOverlay),
                ("inset", StrandPalette.surfaceInset),
                ("hairline", StrandPalette.hairline),
                ("hairline.strong", StrandPalette.hairlineStrong),
            ])
            swatchRow("Text", [
                ("primary", StrandPalette.textPrimary),
                ("secondary", StrandPalette.textSecondary),
                ("tertiary", StrandPalette.textTertiary),
            ])
            swatchRow("Accent", [
                ("accent", StrandPalette.accent),
                ("hover", StrandPalette.accentHover),
                ("muted", StrandPalette.accentMuted),
            ])
            swatchRow("Gold", [
                ("gold", StrandPalette.gold),
                ("light", StrandPalette.goldLight),
                ("deep", StrandPalette.goldDeep),
                ("deepText", StrandPalette.goldDeepText),
                ("signal", StrandPalette.signalYellow),
            ])
            swatchRow("Titanium", [
                ("top", StrandPalette.titaniumTop),
                ("mid", StrandPalette.titaniumMid),
                ("low", StrandPalette.titaniumLow),
                ("deep", StrandPalette.titaniumDeep),
            ])
            VStack(alignment: .leading, spacing: 8) {
                Text("RECOVERY GRADIENT").font(.caption).foregroundStyle(StrandPalette.textTertiary)
                LinearGradient(gradient: StrandPalette.recoveryGradient, startPoint: .leading, endPoint: .trailing)
                    .frame(height: 36).clipShape(RoundedRectangle(cornerRadius: 8))
            }
            VStack(alignment: .leading, spacing: 8) {
                Text("STRAIN RAMP").font(.caption).foregroundStyle(StrandPalette.textTertiary)
                LinearGradient(gradient: StrandPalette.strainGradient, startPoint: .leading, endPoint: .trailing)
                    .frame(height: 36).clipShape(RoundedRectangle(cornerRadius: 8))
            }
            swatchRow("Sleep stages", [
                ("awake", StrandPalette.sleepAwake),
                ("light", StrandPalette.sleepLight),
                ("deep", StrandPalette.sleepDeep),
                ("REM", StrandPalette.sleepREM),
            ])
            swatchRow("HR zones", [
                ("Z1", StrandPalette.zone1), ("Z2", StrandPalette.zone2),
                ("Z3", StrandPalette.zone3), ("Z4", StrandPalette.zone4),
                ("Z5", StrandPalette.zone5),
            ])
        }
        .padding(24)
    }
    .frame(width: 520, height: 760)
    .background(StrandPalette.surfaceBase)
    .preferredColorScheme(.dark)
}

@ViewBuilder
private func swatchRow(_ title: String, _ items: [(String, Color)]) -> some View {
    VStack(alignment: .leading, spacing: 8) {
        Text(title.uppercased())
            .font(.caption)
            .foregroundStyle(StrandPalette.textTertiary)
        HStack(spacing: 10) {
            ForEach(items, id: \.0) { name, color in
                VStack(spacing: 6) {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(color)
                        .frame(width: 64, height: 48)
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(StrandPalette.hairline, lineWidth: 1))
                    Text(name).font(.system(size: 9)).foregroundStyle(StrandPalette.textSecondary)
                }
            }
        }
    }
}
#endif
