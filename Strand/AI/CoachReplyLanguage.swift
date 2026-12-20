import Foundation

struct CoachReplyLanguage: Equatable, Sendable {
    let identifier: String
    let englishName: String

    static let english = CoachReplyLanguage(identifier: "en", englishName: "English")

    static var current: CoachReplyLanguage {
        resolve(preferredLocalizations: Bundle.main.preferredLocalizations)
    }

    static func resolve(preferredLocalizations: [String]) -> CoachReplyLanguage {
        guard let raw = preferredLocalizations.first else { return .english }
        let tag = raw.replacingOccurrences(of: "_", with: "-")
        let parts = tag.split(separator: "-").map { String($0).lowercased() }
        guard let language = parts.first else { return .english }

        switch language {
        case "en": return .english
        case "de": return CoachReplyLanguage(identifier: "de", englishName: "German")
        case "es": return CoachReplyLanguage(identifier: "es", englishName: "Spanish")
        case "fr": return CoachReplyLanguage(identifier: "fr", englishName: "French")
        case "it": return CoachReplyLanguage(identifier: "it", englishName: "Italian")
        case "ru": return CoachReplyLanguage(identifier: "ru", englishName: "Russian")
        case "pt":
            return parts.dropFirst().first == "pt"
                ? CoachReplyLanguage(identifier: "pt-PT", englishName: "Portuguese (Portugal)")
                : .english
        case "zh":
            let subtags = Set(parts.dropFirst())
            if subtags.contains("hant") || !subtags.isDisjoint(with: ["tw", "hk", "mo"]) {
                return CoachReplyLanguage(identifier: "zh-Hant", englishName: "Chinese (Traditional)")
            }
            if subtags.contains("hans") || subtags.isEmpty
                || !subtags.isDisjoint(with: ["cn", "sg"]) {
                return CoachReplyLanguage(identifier: "zh-Hans", englishName: "Chinese (Simplified)")
            }
            return .english
        default:
            return .english
        }
    }

    var promptClause: String {
        """
        Always reply in \(englishName) (\(identifier)), the app's active UI language. Do not switch \
        languages because the user writes in another language or because earlier messages use another \
        language. If the user explicitly requests a translation or quotation, only that requested \
        passage may use the requested language; keep the explanation in \(englishName).
        """
    }
}
