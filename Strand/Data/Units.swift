import Foundation
import StrandAnalytics

enum UnitSystem: String, CaseIterable, Identifiable {
    case metric
    case imperial
    var id: String { rawValue }

    var temperatureMatching: TemperatureUnit { self == .imperial ? .fahrenheit : .celsius }
}

enum TemperatureUnit: String, CaseIterable, Identifiable {
    case celsius
    case fahrenheit
    var id: String { rawValue }
}

enum EffortScale: String, CaseIterable, Identifiable {

    case hundred

    case whoop
    var id: String { rawValue }
}

enum HrvWindow: String, CaseIterable, Identifiable {

    case whole

    case deep
    var id: String { rawValue }

    var label: String { self == .deep ? "Deep sleep" : "Whole night" }
}

enum UnitPrefs {

    static let systemKey = "units.system"

    static var massSystem: UnitSystem { UnitSystem(rawValue: UserDefaults.standard.string(forKey: systemKey) ?? "") ?? .metric }

    static let distanceSystemKey = "units.distance"

    static let temperatureKey = "units.temperature"

    static let skinTempDisplayKey = "units.skinTempDisplay"

    static let effortScaleKey = "effort.scale"

    static let trendChartStyleKey = "trend.chart.style"

    static let hrvWindowKey = "hrv.window"

    static func currentEffortDisplayFactor() -> Double {
        let raw = UserDefaults.standard.string(forKey: effortScaleKey) ?? ""
        return raw == EffortScale.whoop.rawValue ? 0.21 : 1.0
    }

    static let liveActivityKey = "liveActivity.enabled"
    static func liveActivityEnabled() -> Bool {
        UserDefaults.standard.object(forKey: liveActivityKey) == nil
            ? true : UserDefaults.standard.bool(forKey: liveActivityKey)
    }

    static let syncLiveActivityKey = "liveActivity.sync.enabled"
    static func syncLiveActivityEnabled() -> Bool {
        UserDefaults.standard.object(forKey: syncLiveActivityKey) == nil
            ? true : UserDefaults.standard.bool(forKey: syncLiveActivityKey)
    }

    static let liftLiveActivityKey = "liveActivity.lift.enabled"
    static func liftLiveActivityEnabled() -> Bool {
        UserDefaults.standard.object(forKey: liftLiveActivityKey) == nil
            ? true : UserDefaults.standard.bool(forKey: liftLiveActivityKey)
    }

    static func resolveTemperature(system: UnitSystem, override raw: String) -> TemperatureUnit {
        if let explicit = TemperatureUnit(rawValue: raw) { return explicit }
        return system.temperatureMatching
    }

    static func resolveDistance(system: UnitSystem, override raw: String) -> UnitSystem {
        UnitSystem(rawValue: raw) ?? system
    }

    static func resolveEffortScale(_ raw: String) -> EffortScale {
        EffortScale(rawValue: raw) ?? .hundred
    }
}

enum UnitFormatter {

    static let milesPerKilometer = 0.621371

    static let poundsPerKilogram = 2.20462

    static let centimetersPerInch = 2.54

    static func kmToMiles(_ km: Double) -> Double { km * milesPerKilometer }

    static func distanceFromMeters(_ meters: Double, system: UnitSystem) -> String {
        switch system {
        case .metric:
            let km = meters / 1000.0
            return km >= 1 ? String(localized: "\(oneDecimal(km)) km") : String(localized: "\(Int(meters.rounded())) m")
        case .imperial:
            let miles = kmToMiles(meters / 1000.0)
            if miles >= 0.1 { return String(localized: "\(oneDecimal(miles)) mi") }

            let yards = meters * 1.09361
            return String(localized: "\(Int(yards.rounded())) yd")
        }
    }

    static func paceFromSecPerKm(_ secPerKm: Double?, system: UnitSystem) -> String {
        guard let secPerKm, secPerKm > 0 else { return "—" }
        let (secs, label): (Double, String) = system == .imperial
            ? (secPerKm / milesPerKilometer, "/mi")
            : (secPerKm, "/km")
        let s = Int(secs.rounded())
        return "\(s / 60):\(String(format: "%02d", s % 60)) \(label)"
    }

    static func distanceFromKilometers(_ km: Double, system: UnitSystem) -> String {
        switch system {
        case .metric:   return String(localized: "\(oneDecimal(km)) km")
        case .imperial: return String(localized: "\(oneDecimal(kmToMiles(km))) mi")
        }
    }

    static func distanceUnit(_ system: UnitSystem) -> String {
        system == .imperial ? String(localized: "mi", comment: "Miles, unit label") : String(localized: "km", comment: "Kilometres, unit label")
    }

    static func speedFromKilometersPerHour(_ kmh: Double?, system: UnitSystem) -> String? {
        guard let kmh, kmh.isFinite, kmh >= 0 else { return nil }
        switch system {
        case .metric:   return String(localized: "\(oneDecimal(kmh)) km/h")
        case .imperial: return String(localized: "\(oneDecimal(kmToMiles(kmh))) mph")
        }
    }

    static func kgToPounds(_ kg: Double) -> Double { kg * poundsPerKilogram }

    static func massFromKilograms(_ kg: Double, system: UnitSystem) -> String {
        switch system {
        case .metric:   return String(localized: "\(oneDecimal(kg)) kg")
        case .imperial: return String(localized: "\(oneDecimal(kgToPounds(kg))) lb")
        }
    }

    static func massUnit(_ system: UnitSystem) -> String {
        system == .imperial ? String(localized: "lb", comment: "Pounds, unit label") : String(localized: "kg", comment: "Kilograms, unit label")
    }

    static func cmToInches(_ cm: Double) -> Double { cm / centimetersPerInch }

    static func cmToFeetInches(_ cm: Double) -> (feet: Int, inches: Int) {
        let totalInches = Int(cmToInches(cm).rounded())
        var feet = totalInches / 12
        var inches = totalInches % 12
        if inches == 12 { feet += 1; inches = 0 }
        return (feet, inches)
    }

    static func heightFromCentimeters(_ cm: Double, system: UnitSystem) -> String {
        switch system {
        case .metric:
            return String(localized: "\(Int(cm.rounded())) cm")
        case .imperial:
            let (ft, inch) = cmToFeetInches(cm)

            return "\(ft)′ \(inch)″"
        }
    }

    static func celsiusToFahrenheit(_ c: Double) -> Double { c * 9.0 / 5.0 + 32.0 }

    static func temperatureFromCelsius(_ c: Double, unit: TemperatureUnit, decimals: Int = 1) -> String {
        switch unit {
        case .celsius:    return decimalString(c, decimals) + " °C"
        case .fahrenheit: return decimalString(celsiusToFahrenheit(c), decimals) + " °F"
        }
    }

    static func celsiusDeltaToFahrenheit(_ dc: Double) -> Double { dc * 9.0 / 5.0 }

    static func temperatureDeltaFromCelsius(_ dc: Double, unit: TemperatureUnit, decimals: Int = 1) -> String {
        switch unit {
        case .celsius:    return decimalString(dc, decimals) + " °C"
        case .fahrenheit: return decimalString(celsiusDeltaToFahrenheit(dc), decimals) + " °F"
        }
    }

    static func skinTempSignalPhrase(_ value: Double, fahrenheit: Bool, locale: Locale?) -> String {
        let kind = SkinTempDisplay.kind(of: value)
        let shown: Double
        if fahrenheit {
            shown = kind == .absolute ? celsiusToFahrenheit(value) : celsiusDeltaToFahrenheit(value)
        } else {
            shown = value
        }
        let number = String(format: kind == .absolute ? "%.1f" : "%+.1f", locale: locale, shown)
        return number + " " + SkinTempDisplay.unitSymbol(kind: kind, fahrenheit: fahrenheit)
    }

    static func temperatureUnit(_ unit: TemperatureUnit) -> String {
        unit == .fahrenheit ? "°F" : "°C"
    }

    static let effortScaleFactor = 21.0 / 100.0

    static func effortValue(_ value: Double, scale: EffortScale) -> Double {
        scale == .whoop ? value * effortScaleFactor : value
    }

    static func effortDisplay(_ value: Double, scale: EffortScale) -> String {
        oneDecimal(effortValue(value, scale: scale))
    }

    static func effortScaleMax(_ scale: EffortScale) -> String {
        scale == .whoop ? "21" : "100"
    }

    private static func oneDecimal(_ v: Double) -> String { String(format: "%.1f", locale: AppLanguage.activeLocale, v) }

    private static func decimalString(_ v: Double, _ decimals: Int) -> String {
        decimals == 0 ? "\(Int(v.rounded()))" : String(format: "%.\(decimals)f", locale: AppLanguage.activeLocale, v)
    }
}
