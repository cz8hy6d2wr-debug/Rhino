import Foundation

enum LiftFormat {

    static func kilograms(fromDisplay value: Double, system: UnitSystem) -> Double {
        system == .imperial ? value / UnitFormatter.poundsPerKilogram : value
    }

    static func display(fromKilograms kg: Double, system: UnitSystem) -> Double {
        system == .imperial ? kg * UnitFormatter.poundsPerKilogram : kg
    }

    static func weight(_ kg: Double?, system: UnitSystem) -> String {
        guard let kg else { return "—" }
        return "\(trim(display(fromKilograms: kg, system: system))) \(UnitFormatter.massUnit(system))"
    }

    static func weightUnit(_ system: UnitSystem) -> String { UnitFormatter.massUnit(system) }

    static func shown(_ value: Double) -> String {
        ((value * 100).rounded() / 100).formatted(.number.precision(.fractionLength(0...2)).grouping(.never)
            .locale(AppLanguage.activeLocale))
    }

    static func trim(_ value: Double) -> String {
        let rounded = (value * 100).rounded() / 100
        if rounded == rounded.rounded() && abs(rounded) < 1e9 {
            return String(Int(rounded.rounded()))
        }
        var text = String(format: "%.2f", rounded)
        while text.hasSuffix("0") { text.removeLast() }
        if text.hasSuffix(".") { text.removeLast() }
        return text
    }

    static func number(_ text: String) -> Double? {
        let cleaned = text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
        guard !cleaned.isEmpty else { return nil }
        return Double(cleaned)
    }

    static func duration(_ seconds: Int) -> String {
        guard seconds >= 60 else { return "\(seconds)s" }
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }
}
