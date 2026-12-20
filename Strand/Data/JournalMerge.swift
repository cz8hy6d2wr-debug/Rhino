import Foundation
import WhoopStore

enum JournalMerge {

    static func fold(imported: [JournalEntry],
                     native: [JournalEntry],
                     aliases: [String: String],
                     aliasOrder: [String: Int] = [:]) -> [JournalEntry] {

        guard !aliases.isEmpty else {
            return Repository.mergeJournal(imported: imported, native: native)
        }

        var best: [String: (entry: JournalEntry, rank: (Int, Int, Int))] = [:]
        for (isNative, list) in [(false, imported), (true, native)] {
            for (index, entry) in list.enumerated() {
                let key = JournalCatalogStore.norm(entry.question)
                let target = aliases[key]
                let question = target ?? entry.question

                let bucket = entry.day + "\u{1F}" + question

                let aliasRank = aliasOrder[key].map { $0 + 1 } ?? Int.max - 1
                let rank = (isNative ? 0 : 1,
                            target == nil ? 0 : aliasRank,
                            -index)
                if let existing = best[bucket], existing.rank <= rank { continue }
                let folded = target == nil ? entry : JournalEntry(day: entry.day,
                                                                  question: question,
                                                                  answeredYes: entry.answeredYes,
                                                                  notes: entry.notes,
                                                                  numericValue: entry.numericValue)
                best[bucket] = (folded, rank)
            }
        }
        return best.values.map(\.entry).sorted { ($0.day, $0.question) < ($1.day, $1.question) }
    }

    static func foldDay<V>(_ values: [String: V],
                           aliases: [String: String],
                           aliasOrder: [String: Int] = [:]) -> [String: V] {
        guard !aliases.isEmpty else { return values }
        var out: [String: V] = [:]
        var rank: [String: Int] = [:]
        for (question, value) in values.sorted(by: { $0.key < $1.key }) {
            let key = JournalCatalogStore.norm(question)
            let target = aliases[key]
            let resolved = target ?? question
            let candidate = target == nil ? 0 : aliasOrder[key].map { $0 + 1 } ?? Int.max - 1
            if let held = rank[resolved], held <= candidate { continue }
            out[resolved] = value
            rank[resolved] = candidate
        }
        return out
    }

    static func writeTarget(_ question: String, aliases: [String: String]) -> String {
        aliases[JournalCatalogStore.norm(question)] ?? question
    }

    struct Candidate: Equatable, Identifiable {
        let questions: [String]

        let suggestedTarget: String
        var id: String { questions.joined(separator: "\u{1F}") }
    }

    static func suggestedTarget(for group: [String], counts: [String: Int]) -> String {

        group.max { lhs, rhs in (counts[lhs] ?? 0, rhs) < (counts[rhs] ?? 0, lhs) } ?? group.first ?? ""
    }

    static func pairKey(_ a: String, _ b: String) -> String {
        let x = JournalCatalogStore.norm(a), y = JournalCatalogStore.norm(b)
        return x < y ? x + "\u{1F}" + y : y + "\u{1F}" + x
    }

    static func isDismissed(_ group: [String], dismissed: Set<String>) -> Bool {
        guard !dismissed.isEmpty else { return false }
        for (i, a) in group.enumerated() {
            for b in group.dropFirst(i + 1) where dismissed.contains(pairKey(a, b)) { return true }
        }
        return false
    }
}
