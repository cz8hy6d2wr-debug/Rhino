import Foundation

enum TermsDocument {

    struct Section: Identifiable, Equatable {

        let number: Int?

        let heading: String

        let body: String

        var id: String { "\(number.map(String.init) ?? "x")-\(heading)" }
    }

    struct Document: Equatable {
        let title: String

        let version: String?

        let preamble: String
        let sections: [Section]

        let closing: String
    }

    static let bundled: Document? = load()

    static func load(from bundle: Bundle = .main) -> Document? {
        guard let url = bundle.url(forResource: "TERMS", withExtension: "md"),
              let text = try? String(contentsOf: url, encoding: .utf8)
        else { return nil }
        return parse(text)
    }

    static func parse(_ markdown: String) -> Document {
        let lines = markdown.components(separatedBy: .newlines)

        var title = ""
        var version: String?
        var preambleLines: [String] = []
        var sections: [Section] = []
        var currentHeading: String?
        var currentNumber: Int?
        var currentBody: [String] = []

        func closeSection() {
            guard let heading = currentHeading else { return }
            sections.append(Section(number: currentNumber,
                                    heading: heading,
                                    body: trimmed(currentBody.joined(separator: "\n"))))
            currentHeading = nil
            currentNumber = nil
            currentBody = []
        }

        for line in lines {
            if line.hasPrefix("# ") && title.isEmpty && currentHeading == nil {
                title = String(line.dropFirst(2)).trimmingCharacters(in: .whitespaces)
                continue
            }
            if line.hasPrefix("## ") {
                closeSection()
                let raw = String(line.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                (currentNumber, currentHeading) = splitLeadingNumber(raw)
                continue
            }
            if currentHeading == nil {
                if version == nil, let found = declaredVersion(in: line) { version = found; continue }
                preambleLines.append(line)
            } else {
                currentBody.append(line)
            }
        }
        closeSection()

        var closing = ""
        if let last = sections.last, let split = splitOffClosing(last.body) {
            sections[sections.count - 1] = Section(number: last.number, heading: last.heading, body: split.body)
            closing = split.closing
        }

        return Document(title: title,
                        version: version,
                        preamble: stripTrailingRule(trimmed(preambleLines.joined(separator: "\n"))),
                        sections: sections,
                        closing: closing)
    }

    private static func declaredVersion(in line: String) -> String? {
        let cleaned = line.replacingOccurrences(of: "*", with: "")
            .trimmingCharacters(in: .whitespaces)
        guard cleaned.lowercased().hasPrefix("version ") else { return nil }
        let value = cleaned.dropFirst("version ".count).trimmingCharacters(in: .whitespaces)
        return value.isEmpty ? nil : value
    }

    private static func splitLeadingNumber(_ heading: String) -> (Int?, String) {
        guard let dot = heading.firstIndex(of: "."),
              let number = Int(heading[heading.startIndex..<dot]) else { return (nil, heading) }
        let rest = heading[heading.index(after: dot)...].trimmingCharacters(in: .whitespaces)
        return (number, rest.isEmpty ? heading : rest)
    }

    private static func splitOffClosing(_ body: String) -> (body: String, closing: String)? {
        let lines = body.components(separatedBy: .newlines)
        guard let ruleIndex = lines.lastIndex(where: { isRule($0) }) else { return nil }
        let after = trimmed(lines[(ruleIndex + 1)...].joined(separator: "\n"))
        guard !after.isEmpty else { return nil }
        return (trimmed(lines[..<ruleIndex].joined(separator: "\n")), after)
    }

    private static func stripTrailingRule(_ text: String) -> String {
        var lines = text.components(separatedBy: .newlines)
        while let last = lines.last, isRule(last) || last.trimmingCharacters(in: .whitespaces).isEmpty {
            lines.removeLast()
        }
        return trimmed(lines.joined(separator: "\n"))
    }

    private static func isRule(_ line: String) -> Bool {
        let t = line.trimmingCharacters(in: .whitespaces)
        return t == "---" || t == "***" || t == "___"
    }

    private static func trimmed(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
