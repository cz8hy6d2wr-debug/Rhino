import Foundation

enum AppLanguage: String, CaseIterable, Identifiable {
    case system
    case english = "en"
    case german = "de"
    case spanish = "es"
    case french = "fr"
    case italian = "it"
    case portuguese = "pt-PT"
    case polish = "pl"
    case chinese = "zh"
    case georgian = "ka"
    case russian = "ru"

    static let shipped: [AppLanguage] = [.system, .english, .georgian, .german, .russian]

    static let atLaunch = resolve(UserDefaults.standard.string(forKey: storageKey) ?? "")

    static let storageKey = "noop.appLanguage"

    var id: String { rawValue }

    var autonym: String {
        switch self {
        case .system:     return ""

        case .english:    return "English\u{2060}"
        case .german:     return "Deutsch"
        case .spanish:    return "Español"
        case .french:     return "Français"
        case .italian:    return "Italiano"
        case .portuguese: return "Português"
        case .polish:     return "Polski"
        case .chinese:    return "中文"
        case .georgian:   return "ქართული"
        case .russian:    return "Русский"
        }
    }

    static func resolve(_ raw: String) -> AppLanguage {
        AppLanguage(rawValue: raw) ?? .system
    }

    static func apply(_ raw: String, defaults: UserDefaults = .standard) {
        let language = resolve(raw)
        if language == .system {
            defaults.removeObject(forKey: "AppleLanguages")
        } else {
            defaults.set([language.rawValue], forKey: "AppleLanguages")
        }
        if defaults === UserDefaults.standard {
            NoopSharedLanguage.publish(language == .system ? nil : language.rawValue)
        }
    }

    static var activeLocale: Locale {
        let bundleLanguage = Bundle.main.preferredLocalizations.first ?? "en"
        let language = bundleLanguage.split(separator: "-").first.map(String.init) ?? bundleLanguage

        if let region = Locale.autoupdatingCurrent.region?.identifier {
            return Locale(identifier: "\(language)_\(region)")
        }
        return Locale(identifier: language)
    }
}
