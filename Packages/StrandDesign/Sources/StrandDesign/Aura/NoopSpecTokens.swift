import SwiftUI

public enum NoopSpecTokens {

    public static let subtleFill = Color.white.opacity(0.04)

    public static let controlBorder = Color.white.opacity(0.09)

    public static let controlBorderStrong = Color.white.opacity(0.10)

    public static let hairline = Color.white.opacity(0.06)

    public static let tabBarFill = Color(hex: "#171C1A").opacity(0.82)
    public static let tabBarBorder = Color.white.opacity(0.09)

    public static let tabBarBlurRadius: CGFloat = 20

    public static let textBody = Color(hex: "#C6CEC9")

    public static let onAura = Color(hex: "#04121A")

    public static let auraLight = Color(hex: "#8FD3F5")

    public static let auraPale = Color(hex: "#9FE2FB")

    public static let blush = Color(hex: "#E08A9B")
    public static let blushSoft = Color(hex: "#F6D3DA")

    public static let blushLabel = Color(hex: "#C08E98")

    public static let lavenderText = Color(hex: "#C9D0EE")

    public static let green = Color(hex: "#8FE3B4")

    public static let greenSurface = Color(red: 46/255, green: 204/255, blue: 128/255)

    public static let onGreen = Color(hex: "#04140C")

    public static let hot = Color(hex: "#F0742C")

    public enum Radius {
        public static let panel: CGFloat = 26
        public static let hero: CGFloat = 24
        public static let card: CGFloat = 22
        public static let inset: CGFloat = 20
        public static let insetAlt: CGFloat = 21
        public static let buttonPrimary: CGFloat = 17
        public static let buttonSecondary: CGFloat = 15
        public static let control: CGFloat = 14
        public static let controlSmall: CGFloat = 13
        public static let segment: CGFloat = 11
        public static let chip: CGFloat = 10
        public static let chipSmall: CGFloat = 9
        public static let bar: CGFloat = 6
        public static let barThin: CGFloat = 3
    }

    public static let hairlineWidth: CGFloat = 0.5

    public static let glyphStrokeWidth: CGFloat = 1

    public static let scrollBottomInset: CGFloat = 116

    public static let headerInsets = EdgeInsets(top: 56, leading: 18, bottom: 8, trailing: 18)

    public static let headerGap: CGFloat = 12

    public static let editorialGap: CGFloat = 15

    public static func tint(_ hue: Color, _ opacity: Double = 0.09) -> Color {
        hue.opacity(opacity)
    }

    public static func tintBorder(_ hue: Color, _ opacity: Double = 0.24) -> Color {
        hue.opacity(opacity)
    }

    public static func heat(charge: Double) -> Double {
        min(max((58 - charge) / 40, 0), 1)
    }

    private static let ramp: [(stop: Double, r: Double, g: Double, b: Double)] = [
        (0.00,  47, 178, 240),
        (0.50, 224, 138, 155),
        (0.78, 242, 180,  92),
        (1.00, 240, 116,  44),
    ]

    public static func chargeColor(charge: Double) -> Color {
        let h = heat(charge: charge)
        guard h >= 0.03 else { return NoopPalette.accent }
        guard let upper = ramp.firstIndex(where: { $0.stop >= h }), upper > 0 else {
            return Color(red: ramp[0].r/255, green: ramp[0].g/255, blue: ramp[0].b/255)
        }
        let a = ramp[upper - 1], b = ramp[upper]
        let t = (h - a.stop) / (b.stop - a.stop)
        return Color(
            red:   (a.r + (b.r - a.r) * t) / 255,
            green: (a.g + (b.g - a.g) * t) / 255,
            blue:  (a.b + (b.b - a.b) * t) / 255
        )
    }

    public static func chargeCoreStops(charge: Double) -> [Gradient.Stop] {
        let h = heat(charge: charge)
        guard h >= 0.03 else { return [] }
        guard let upper = ramp.firstIndex(where: { $0.stop >= h }), upper > 0 else { return [] }
        let a = ramp[upper - 1], b = ramp[upper]
        let t = (h - a.stop) / (b.stop - a.stop)
        let r = a.r + (b.r - a.r) * t, g = a.g + (b.g - a.g) * t, bl = a.b + (b.b - a.b) * t
        let warm = Color(red: r/255, green: g/255, blue: bl/255)
        let deep = Color(red: (r * 0.5)/255, green: (g * 0.42)/255, blue: (bl * 0.34)/255)
        return [
            .init(color: warm.opacity(0.98), location: 0),
            .init(color: warm.opacity(0.86), location: 0.55),
            .init(color: deep.opacity(0.98), location: 1),
        ]
    }

    public struct ChargeEvidence: Equatable {

        public let verdict: String?

        public let note: String?

        public let rechargeTo: Int?

        public init(verdict: String? = nil, note: String? = nil, rechargeTo: Int? = nil) {
            self.verdict = verdict
            self.note = note
            self.rechargeTo = rechargeTo
        }

        public static let none = ChargeEvidence()
    }

    public static func chargeWords(charge: Double,
                                   evidence: ChargeEvidence = .none) -> (label: String, body: String?) {
        let restated = "\(Int(charge.rounded())) left"
        return (evidence.verdict ?? restated, evidence.note)
    }

    public static func chargeSentence(wake: Int,
                                      charge: Int,
                                      evidence: ChargeEvidence = .none) -> String {
        let arithmetic = "You woke with \(wake) and you have \(charge) left."
        guard let note = evidence.note, !note.isEmpty else { return arithmetic }
        return arithmetic + " " + note
    }

    public static func showsRechargeCard(evidence: ChargeEvidence) -> Bool {
        evidence.rechargeTo != nil
    }

    public static func demoChargeEvidence() -> ChargeEvidence {
        #if DEBUG
        guard ProcessInfo.processInfo.arguments.contains("--demo-seed") else { return .none }

        return ChargeEvidence(
            verdict: "Just under half left",
            note: "A normal day of yours has less left than this by mid-afternoon.",
            rechargeTo: 86
        )
        #else
        return .none
        #endif
    }
}
