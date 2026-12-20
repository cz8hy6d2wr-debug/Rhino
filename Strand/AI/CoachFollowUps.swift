import Foundation

enum CoachFollowUps {
    static let marker = "FOLLOW-UPS:"

    private static let pattern = "FOLLOWS?[-_ ]?UPS?:"

    private static func markerRanges(_ text: String) -> [Range<String.Index>] {
        var out: [Range<String.Index>] = []
        var from = text.startIndex
        while from < text.endIndex,
              let r = text.range(of: pattern, options: [.regularExpression, .caseInsensitive], range: from..<text.endIndex) {
            out.append(r)
            from = r.upperBound
        }
        return out
    }

    static func split(_ text: String) -> (body: String, questions: [String]) {
        guard let range = markerRanges(text).last else {
            return (visible(text), [])
        }
        let body = withoutMarkerLines(String(text[..<range.lowerBound]))
        let questions = text[range.upperBound...]
            .split(separator: "|")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "\"*-•"))) }
            .filter { !$0.isEmpty && $0.count <= 80 }
        return (body, Array(questions.prefix(3)))
    }

    static func visible(_ text: String) -> String {
        if !markerRanges(text).isEmpty { return withoutMarkerLines(text) }
        guard let lineStart = text.lastIndex(of: "\n") else { return text }
        let last = text[text.index(after: lineStart)...].trimmingCharacters(in: .whitespaces)
        guard !last.isEmpty, marker.lowercased().hasPrefix(last.lowercased()) else { return text }
        return String(text[..<lineStart]).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func withoutMarkerLines(_ text: String) -> String {
        var s = text
        while let r = markerRanges(s).first {
            s.removeSubrange(r.lowerBound..<(s[r.upperBound...].firstIndex(of: "\n") ?? s.endIndex))
        }
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
