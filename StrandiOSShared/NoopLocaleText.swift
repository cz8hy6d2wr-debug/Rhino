import Foundation

enum NoopDurationText {

    static func short(minutes: Int, padMinutes: Bool = false, showZeroHours: Bool = false) -> String {
        let h = minutes / 60, m = minutes % 60
        guard h > 0 || showZeroHours else { return String(localized: "\(m)m", comment: "Duration under an hour, e.g. 45m") }
        let mm = padMinutes ? String(format: "%02d", m) : String(m)
        return String(localized: "\(h)h \(mm)m", comment: "Duration of an hour or more, e.g. 6h 49m")
    }
}

extension String {

    var noopCaps: String {
        guard String.noopHasCaps else { return self }
        return uppercased(with: Locale(identifier: Bundle.main.preferredLocalizations.first ?? "en"))
    }

    static var noopHasCaps: Bool {
        !(Bundle.main.preferredLocalizations.first ?? "en").hasPrefix("ka")
    }
}

extension Int {

    func noopSpelled(_ words: [String]) -> String {
        (Bundle.main.preferredLocalizations.first ?? "en").hasPrefix("en") && self >= 0 && self < words.count
            ? words[self] : "\(self)"
    }
}

extension String {

    var noopLocalized: String {
        Bundle.main.localizedString(forKey: self, value: self, table: nil)
    }
}

enum NoopSharedLanguage {
    static let key = "noop.appLanguage"

    static func publish(_ code: String?) {
        guard let group = UserDefaults(suiteName: WidgetSnapshot.suiteName) else { return }
        if let code { group.set(code, forKey: key) } else { group.removeObject(forKey: key) }
    }

    static func adopt() {
        let code = UserDefaults(suiteName: WidgetSnapshot.suiteName)?.string(forKey: key)
        if let code { UserDefaults.standard.set([code], forKey: "AppleLanguages") }
        else { UserDefaults.standard.removeObject(forKey: "AppleLanguages") }
    }
}
