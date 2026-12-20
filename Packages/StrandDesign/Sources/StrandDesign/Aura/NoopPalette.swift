import SwiftUI

public enum NoopPalette {

    public static let canvas = srgb(10, 12, 11)

    public static let card = srgb(20, 24, 23)

    public static let cardBorder = Color.white.opacity(0.06)

    public static let controlFill = Color.white.opacity(0.07)

    public static let track = Color.white.opacity(0.13)

    public static let textPrimary = srgb(237, 241, 239)
    public static let textSecondary = srgb(147, 156, 151)
    public static let textTertiary = srgb(139, 149, 143)
    public static let textQuiet = srgb(127, 138, 133)
    public static let textFaint = srgb(108, 117, 112)

    public static let chevronDim = srgb(87, 96, 92)

    public static let onAccent = srgb(8, 18, 15)

    public static let accent = srgb(23, 162, 230)

    public static let rest = srgb(139, 153, 214)

    public static let effort = srgb(242, 180, 92)

    public static let orbStops: [Gradient.Stop] = [
        .init(color: srgb(159, 226, 251), location: 0),
        .init(color: srgb(47, 178, 240), location: 0.55),
        .init(color: srgb(10, 95, 146), location: 1),
    ]

    public static let cardRadius: CGFloat = 24
    public static let tileRadius: CGFloat = 22
    public static let pillarRadius: CGFloat = 20
    public static let controlRadius: CGFloat = 14

    public static let screenPadding: CGFloat = 20

    public static let cardGap: CGFloat = 12

    private static func srgb(_ r: Double, _ g: Double, _ b: Double) -> Color {
        Color(.sRGB, red: r / 255, green: g / 255, blue: b / 255, opacity: 1)
    }
}
