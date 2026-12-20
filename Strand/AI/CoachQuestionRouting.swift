import Foundation
import NaturalLanguage

struct CoachQuestionRouting: Equatable {

    var historyDays: Int?
    var wantsWorkoutHistory: Bool
    var wantsDataCatalog: Bool
    var wantsPersonalLogs: Bool

    static let none = CoachQuestionRouting(historyDays: nil, wantsWorkoutHistory: false,
                                           wantsDataCatalog: false, wantsPersonalLogs: false)

    static func lexicon(for question: String, knownJournalQuestions: [String]) -> CoachQuestionRouting {
        CoachQuestionRouting(
            historyDays: CoachLocalQueryRouter.explicitHistoryDays(for: question),
            wantsWorkoutHistory: CoachLocalQueryRouter.requestsWorkoutHistory(for: question),
            wantsDataCatalog: CoachLocalQueryRouter.requestsDataCatalog(for: question),
            wantsPersonalLogs: CoachLocalQueryRouter.requestsPersonalLogs(
                for: question, knownQuestions: knownJournalQuestions))
    }
}

enum CoachQuestionLanguage {

    static let lexiconLanguages: Set<String> = ["en", "de"]

    static let minimumCharacters = 12

    static func dominantCode(of question: String) -> String? {
        let trimmed = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= minimumCharacters else { return nil }
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(trimmed)
        guard let language = recognizer.dominantLanguage else { return nil }
        return language.rawValue
    }

    static func lexiconCovers(_ question: String) -> Bool {
        guard let code = dominantCode(of: question) else { return true }
        return lexiconLanguages.contains(code)
    }
}
