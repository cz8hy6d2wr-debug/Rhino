import Foundation

public struct AuraReleaseNotes: Equatable, Sendable {

    public struct Highlight: Equatable, Sendable, Decodable {
        public let symbol: String

        public let tint: String
        public let title: String
        public let detail: String
        public let star: Bool

        public init(symbol: String, tint: String, title: String, detail: String, star: Bool = false) {
            self.symbol = symbol
            self.tint = tint
            self.title = title
            self.detail = detail
            self.star = star
        }

        private enum CodingKeys: String, CodingKey { case symbol, tint, title, detail, star }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            symbol = try c.decodeIfPresent(String.self, forKey: .symbol) ?? "sparkles"
            tint = try c.decodeIfPresent(String.self, forKey: .tint) ?? "4FB3F6"
            title = try c.decode(String.self, forKey: .title)
            detail = try c.decodeIfPresent(String.self, forKey: .detail) ?? ""
            star = try c.decodeIfPresent(Bool.self, forKey: .star) ?? false
        }
    }

    public struct Group: Equatable, Sendable {
        public let title: String
        public let lines: [String]
    }

    public var highlights: [Highlight]

    public var groups: [Group]
    public var new: [String]
    public var fixed: [String]

    private static let housekeeping = ["thanks", "installing", "install", "important limits", "limits", "downloads", "credits"]

    public init(body: String) {
        let parsed = Self.sections(Self.withoutComments(body))
        highlights = Self.authoredHighlights(body) ?? parsed.compactMap(Self.highlight)
        groups = Self.block("aura-notes", in: body).map { Self.sections($0).map { Group(title: $0.heading, lines: $0.lines) } } ?? []
        new = []
        fixed = []
        for section in parsed {
            let heading = section.heading.lowercased()
            if Self.housekeeping.contains(heading) { continue }
            if heading.contains("fix") { fixed += section.lines } else { new += section.lines }
        }
    }

    private struct Section {
        let heading: String
        let lines: [String]
    }

    private static func authoredHighlights(_ body: String) -> [Highlight]? {
        guard let data = block("aura-highlights", in: body)?.data(using: .utf8),
              let list = try? JSONDecoder().decode([Highlight].self, from: data),
              !list.isEmpty else { return nil }
        return list
    }

    private static func block(_ name: String, in body: String) -> String? {
        guard let open = body.range(of: "<!-- \(name)"),
              let close = body.range(of: "-->", range: open.upperBound..<body.endIndex) else { return nil }
        return String(body[open.upperBound..<close.lowerBound])
    }

    public static func withoutComments(_ body: String) -> String {
        var text = body
        while let open = text.range(of: "<!--"),
              let close = text.range(of: "-->", range: open.upperBound..<text.endIndex) {
            text.removeSubrange(open.lowerBound..<close.upperBound)
        }
        return text
    }

    private static func sections(_ body: String) -> [Section] {
        var out: [Section] = []
        var heading: String?
        var lines: [String] = []
        var bullet: String?
        func flushBullet() {
            if let b = bullet { lines.append(plain(b)) }
            bullet = nil
        }
        func flushSection() {
            flushBullet()
            if let h = heading, !lines.isEmpty { out.append(Section(heading: h, lines: lines)) }
            lines = []
        }
        for raw in body.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("## ") {
                flushSection()
                heading = plain(String(line.dropFirst(3)))
            } else if line.hasPrefix("# ") {
                flushSection()
                heading = nil
            } else if line.hasPrefix("- ") || line.hasPrefix("* ") {
                flushBullet()
                bullet = String(line.dropFirst(2))
            } else if line.isEmpty || line.hasPrefix("**") && bullet == nil {
                flushBullet()
            } else if bullet != nil {
                bullet! += " " + line
            }
        }
        flushSection()
        return out
    }

    private static func highlight(_ section: Section) -> Highlight? {
        let heading = section.heading.lowercased()
        if housekeeping.contains(heading) { return nil }
        guard let first = section.lines.first else { return nil }
        var title = section.heading
        if title.lowercased().hasPrefix("new: ") { title = String(title.dropFirst(5)) }
        let look = look(heading)
        return Highlight(symbol: look.symbol, tint: look.tint, title: title, detail: sentence(first))
    }

    private static func sentence(_ line: String) -> String {
        guard line.count > 110 else { return line }
        if let stop = line.range(of: ". "), line.distance(from: line.startIndex, to: stop.lowerBound) >= 20,
           line.distance(from: line.startIndex, to: stop.lowerBound) <= 110 {
            return String(line[..<stop.upperBound]).trimmingCharacters(in: .whitespaces)
        }
        return String(line.prefix(107)).trimmingCharacters(in: .whitespaces) + "…"
    }

    private static func look(_ heading: String) -> (symbol: String, tint: String) {
        let table: [(String, String, String)] = [
            ("fit", "figure.run", "8BC34A"), ("lift", "dumbbell.fill", "5BBF6A"), ("sleep", "moon.fill", "8C7BF0"),
            ("log", "list.bullet", "F08A3C"), ("goal", "flame.fill", "F08A3C"), ("biscuit", "face.smiling.inverse", "2FB8A6"),
            ("svea", "bubble.left.fill", "2FB8A6"), ("share", "square.and.arrow.up.fill", "5A8DEE"),
            ("shortcut", "bolt.fill", "E7B73C"), ("widget", "square.grid.2x2.fill", "5A8DEE"),
            ("today", "sun.max.fill", "4FB3F6"), ("trend", "chart.xyaxis.line", "4FB3F6"), ("chart", "chart.xyaxis.line", "4FB3F6"),
            ("score", "heart.fill", "F0627A"), ("heart", "heart.fill", "F0627A"), ("backup", "externaldrive.fill", "7A8FA6"),
            ("data", "externaldrive.fill", "7A8FA6"), ("app", "link", "FC6A3D"), ("connect", "link", "FC6A3D"),
            ("faster", "hare.fill", "E7B73C"), ("fix", "wrench.and.screwdriver.fill", "7A8FA6"),
            ("page", "rectangle.3.group.fill", "5A8DEE"), ("look", "paintpalette.fill", "D77BD0"),
            ("setting", "gearshape.fill", "7A8FA6")
        ]
        for (key, symbol, tint) in table where heading.contains(key) { return (symbol, tint) }
        return ("sparkles", "4FB3F6")
    }

    private static func plain(_ text: String) -> String {
        var s = text.replacingOccurrences(of: "**", with: "").replacingOccurrences(of: "`", with: "")

        while let open = s.range(of: "["), let mid = s.range(of: "](", range: open.upperBound..<s.endIndex),
              let close = s.range(of: ")", range: mid.upperBound..<s.endIndex) {
            let label = String(s[open.upperBound..<mid.lowerBound])
            s.replaceSubrange(open.lowerBound..<close.upperBound, with: label)
        }
        return s.trimmingCharacters(in: .whitespaces)
    }
}
