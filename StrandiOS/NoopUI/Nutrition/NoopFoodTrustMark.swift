import SwiftUI

struct NoopFoodTrustMark: View {
    let source: String

    var body: some View {
        switch FoodTrust.of(source: source) {
        case .verified: mark("checkmark.seal.fill", NoopHTMLColor.blueLight, "Verified")
        case .label: mark("doc.text.fill", NoopHTMLColor.inkSoft, "From the label")
        case .ai: mark("sparkle", NoopHTMLColor.warm, "AI estimate")
        case .own: EmptyView()
        }
    }

    private func mark(_ symbol: String, _ tint: Color, _ label: String) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(tint)
            .accessibilityLabel(label.noopLocalized)
    }
}

enum NoopFoodWords {

    static func portion(_ label: String) -> String {
        var p = (label.components(separatedBy: " · ").first ?? label)
        p = (p.components(separatedBy: ",").first ?? p).trimmingCharacters(in: .whitespaces)
        p = p.replacingOccurrences(of: "NLEA ", with: "")

        p = p.replacingOccurrences(of: " yields", with: "")

        if let r = p.range(of: #"\s*\([^)]*\)"#, options: .regularExpression) { p.removeSubrange(r) }

        if let r = p.range(of: #"\s+[\d.]+\s+servings?\s+per\b.*$"#, options: .regularExpression) { p.removeSubrange(r) }
        let fractions = ["0.5 ": "½ ", "0.25 ": "¼ ", "0.75 ": "¾ ", "0.33 ": "⅓ "]

        if let r = p.range(of: #"^([\d.,½¼¾⅓]+) × 1 "#, options: .regularExpression) {
            let n = p[r].components(separatedBy: " ").first ?? ""
            p = n + " " + p[r.upperBound...]
        }
        for (a, b) in fractions where p.hasPrefix(a) { p = b + p.dropFirst(a.count) }
        return p
    }

    static func isDrink(name: String, portions: [String]) -> Bool { MealReader.isDrink(name: name, portions: portions) }

    static func amount(serving: String, grams: Double?) -> String {
        let portion = portion(serving)
        guard let grams, grams > 0, !portion.hasSuffix(" g"), !portion.hasSuffix(" ml") else { return portion }
        return "\(portion) · \(Int(grams.rounded())) g"
    }
}
