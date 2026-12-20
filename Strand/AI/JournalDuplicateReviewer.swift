import Foundation

extension AICoachEngine {

    func journalDuplicateReply(for list: [String]) async -> String? {
        guard CoachFeaturePrefs.isEnabled, isConfigured, list.count > 1 else { return nil }
        return await cheapComplete(system: Self.journalDuplicateSystem,
                                   user: Self.journalDuplicatePrompt(list),
                                   role: .summary)
    }

    nonisolated static func journalQuestionList(_ questions: [String]) -> [String] {
        var seen = Set<String>()
        var out: [String] = []
        for q in questions.map({ $0.trimmingCharacters(in: .whitespacesAndNewlines) }) where !q.isEmpty {
            if seen.insert(JournalCatalogStore.norm(q)).inserted { out.append(q) }
        }
        return out.sorted { JournalCatalogStore.norm($0) < JournalCatalogStore.norm($1) }
    }

    nonisolated static let journalDuplicateSystem = """
    You are given a numbered list of journal questions from one person's habit tracker. Some of them \
    are the SAME habit entered twice — a re-wording, or the same question in another language. Find \
    only those.

    Output EXACTLY this format and nothing else:
    GROUP <comma-separated numbers from the list>
    KEEP <one number from that same group>
    (repeat the pair of lines for each group)

    Output nothing at all when no two questions are the same habit. Never write prose, never invent a \
    number that is not in the list, never put one number in two groups.

    Two questions belong in a group ONLY if answering one would always answer the other. Questions \
    that merely look alike must stay apart — in particular:
    - different supplements or nutrients are different questions (magnesium / zinc / melatonin / \
    multivitamin; fat / carbohydrates / protein);
    - opposite or merely different feelings are different questions (irritable / motivated; \
    recovered / sick; anxious / calm);
    - different substances, foods or activities are different questions (meat / caffeine / alcohol; \
    reading in bed / screen in bed).
    A shared sentence frame ("Did you take …?", "Hast du dich … gefühlt?") is NOT a reason to group.

    KEEP names the clearest and most complete wording in the group.
    """

    nonisolated static func journalDuplicatePrompt(_ list: [String]) -> String {
        let lines = list.enumerated().map { "\($0.offset + 1). \($0.element)" }
        return "Journal questions:\n" + lines.joined(separator: "\n")
    }

    enum JournalDuplicateReviewResult: Equatable {
        case candidates([JournalMerge.Candidate])
        case noDuplicates
        case invalid
    }

    nonisolated static func journalDuplicateReview(from raw: String,
                                                   questions: [String],
                                                   counts: [String: Int],
                                                   dismissed: Set<String> = []) -> JournalDuplicateReviewResult {
        guard !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return .noDuplicates
        }

        var claimed = Set<Int>()
        var out: [JournalMerge.Candidate] = []
        var foundValidGroup = false

        for group in parseJournalDuplicateGroups(raw) {
            var indices: [Int] = []
            for index in group.indices where (1...questions.count).contains(index) {

                if claimed.contains(index) || indices.contains(index) { continue }
                indices.append(index)
            }
            guard indices.count > 1 else { continue }
            foundValidGroup = true
            indices.forEach { claimed.insert($0) }

            let members = indices.map { questions[$0 - 1] }
            guard !JournalMerge.isDismissed(members, dismissed: dismissed) else { continue }

            let keep = group.keep.flatMap { indices.contains($0) ? questions[$0 - 1] : nil }
            out.append(JournalMerge.Candidate(
                questions: members,
                suggestedTarget: keep ?? JournalMerge.suggestedTarget(for: members, counts: counts)))
        }

        guard foundValidGroup else { return .invalid }

        return .candidates(out.sorted { lhs, rhs in
            let l = lhs.questions.reduce(0) { $0 + (counts[$1] ?? 0) }
            let r = rhs.questions.reduce(0) { $0 + (counts[$1] ?? 0) }
            return (l, rhs.id) > (r, lhs.id)
        })
    }

    nonisolated static func journalDuplicateCandidates(from raw: String,
                                                       questions: [String],
                                                       counts: [String: Int],
                                                       dismissed: Set<String> = []) -> [JournalMerge.Candidate] {
        guard case let .candidates(candidates) = journalDuplicateReview(
            from: raw, questions: questions, counts: counts, dismissed: dismissed
        ) else { return [] }
        return candidates
    }

    nonisolated static func parseJournalDuplicateGroups(_ raw: String) -> [(indices: [Int], keep: Int?)] {
        var out: [(indices: [Int], keep: Int?)] = []
        for line in raw.split(whereSeparator: \.isNewline) {
            let t = line.trimmingCharacters(in: .whitespaces)
            if let r = t.range(of: "GROUP", options: .caseInsensitive), r.lowerBound == t.startIndex {
                let numbers = integers(in: t[r.upperBound...])
                if !numbers.isEmpty { out.append((indices: numbers, keep: nil)) }
            } else if let r = t.range(of: "KEEP", options: .caseInsensitive), r.lowerBound == t.startIndex {
                guard !out.isEmpty, let keep = integers(in: t[r.upperBound...]).first else { continue }
                out[out.count - 1].keep = keep
            }
        }
        return out
    }

    private nonisolated static func integers(in fragment: Substring) -> [Int] {
        fragment.split { !$0.isNumber }.compactMap { Int($0) }
    }

    nonisolated static func journalCatalogFingerprint(_ questions: [String]) -> String {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for question in journalQuestionList(questions).map({ JournalCatalogStore.norm($0) }) {
            for unit in question.utf16 {
                hash ^= UInt64(unit)
                hash = hash &* 0x100_0000_01b3
            }

            hash ^= 0x1F
            hash = hash &* 0x100_0000_01b3
        }
        return String(hash, radix: 16)
    }
}
