import Foundation
import StrandAnalytics

enum AppClock {

    static var preference: ClockFormatPreference {
        ClockFormatPreference.from(stored: UserDefaults.standard.string(forKey: ClockFormatPreference.defaultsKey))
    }

    static var systemUses24Hour: Bool {

        _ = localeObserver
        cacheLock.lock(); defer { cacheLock.unlock() }
        if let cachedSystem24 { return cachedSystem24 }
        let template = DateFormatter.dateFormat(fromTemplate: "j", options: 0,
                                                locale: Locale.autoupdatingCurrent) ?? "H"
        let v = !template.contains("a")
        cachedSystem24 = v
        return v
    }

    static var uses24Hour: Bool {
        ClockFormat.uses24Hour(preference: preference, systemUses24Hour: systemUses24Hour)
    }

    static var activeLocale: Locale {
        cacheLock.lock(); defer { cacheLock.unlock() }
        if let cachedActiveLocale { return cachedActiveLocale }
        let l = AppLanguage.activeLocale
        cachedActiveLocale = l
        return l
    }

    static var formattingLocale: Locale {
        let id = ClockFormat.hourCycleLocaleIdentifier(base: activeLocale.identifier,
                                                       uses24Hour: uses24Hour)
        cacheLock.lock(); defer { cacheLock.unlock() }
        if let cachedFormattingLocale, cachedFormattingLocaleID == id { return cachedFormattingLocale }
        let l = Locale(identifier: id)
        cachedFormattingLocale = l
        cachedFormattingLocaleID = id
        return l
    }

    private static var cached: (template: String, locale: String, formatter: DateFormatter)?
    private static var cachedSystem24: Bool?
    private static var cachedActiveLocale: Locale?
    private static var cachedFormattingLocale: Locale?
    private static var cachedFormattingLocaleID: String?

    private static let cacheLock = NSLock()

    static func invalidate() {
        cacheLock.lock()
        cached = nil
        cachedSystem24 = nil
        cachedActiveLocale = nil
        cachedFormattingLocale = nil
        cachedFormattingLocaleID = nil
        cacheLock.unlock()
    }

    private static let localeObserver: NSObjectProtocol = NotificationCenter.default.addObserver(
        forName: NSLocale.currentLocaleDidChangeNotification, object: nil, queue: nil
    ) { _ in AppClock.invalidate() }

    static func hourMinuteFormatter() -> DateFormatter {
        let template = ClockFormat.hourMinuteTemplate(uses24Hour: uses24Hour)
        let locale = activeLocale
        cacheLock.lock(); defer { cacheLock.unlock() }
        if let cached, cached.template == template, cached.locale == locale.identifier {
            return cached.formatter
        }
        let f = DateFormatter()
        f.locale = locale
        f.setLocalizedDateFormatFromTemplate(template)
        cached = (template, locale.identifier, f)
        return f
    }

    static func hourMinute(_ date: Date) -> String { hourMinuteFormatter().string(from: date) }

    static func hourMinute(unix ts: Int) -> String {
        hourMinute(Date(timeIntervalSince1970: TimeInterval(ts)))
    }
}
