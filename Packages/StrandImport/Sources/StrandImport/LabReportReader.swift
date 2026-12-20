import Foundation

public struct LabTextLine: Sendable, Equatable {
    public let text: String
    public let minX: Double
    public let minY: Double
    public let maxY: Double

    public init(text: String, minX: Double, minY: Double, maxY: Double) {
        self.text = text
        self.minX = minX
        self.minY = minY
        self.maxY = maxY
    }
}

public struct LabReadCandidate: Sendable, Equatable {
    public enum Match: String, Sendable, Equatable {
        case name, range, printed
    }

    public let markerKey: String
    public let displayName: String
    public let category: LabMarkerCategory
    public let value: Double

    public let valueText: String
    public let unit: String

    public let referenceText: String?
    public let rowIndex: Int
    public let match: Match
}

public enum LabReportReader {

    public static func rows(from lines: [LabTextLine]) -> [String] {
        groupedRows(from: lines).map(\.text)
    }

    public static func groupedRows(from lines: [LabTextLine]) -> [(text: String, lines: [Int])] {
        struct Row { var midY: Double; var height: Double; var cells: [Int] }
        var rows: [Row] = []
        let order = lines.indices.sorted { (lines[$0].minY + lines[$0].maxY) > (lines[$1].minY + lines[$1].maxY) }
        for index in order {
            let line = lines[index]
            let mid = (line.minY + line.maxY) / 2
            let height = max(line.maxY - line.minY, 0.001)
            if let row = rows.firstIndex(where: { abs($0.midY - mid) <= 0.6 * max($0.height, height) }) {
                rows[row].cells.append(index)
                rows[row].midY += (mid - rows[row].midY) / Double(rows[row].cells.count)
                rows[row].height = max(rows[row].height, height)
            } else {
                rows.append(Row(midY: mid, height: height, cells: [index]))
            }
        }
        return rows
            .sorted { $0.midY > $1.midY }
            .map { row in
                let cells = row.cells.sorted { lines[$0].minX < lines[$1].minX }
                return (cells.map { lines[$0].text }.joined(separator: " | "), cells)
            }
    }

    public static func read(rows: [String]) -> [LabReadCandidate] {
        var found: [LabReadCandidate] = []
        var unnamedPercentRows: [(index: Int, parsed: Parsed, range: (low: Double, high: Double))] = []
        for (index, row) in rows.enumerated() {
            let text = row.folding(options: .diacriticInsensitive, locale: nil)

            if let short = bracketedShortName(in: text), namedMatch(in: short) == nil, !longNameIsKnown(text),
               let label = label(in: text), let parsed = valueUnitRange(in: text, after: label.end) {
                found.append(printed(label: short, parsed: parsed, row: index))
                continue
            }
            if let named = namedMatch(in: text) {
                guard let parsed = valueUnitRange(in: text, after: named.end) else { continue }
                let key = named.key ?? differentialKey(base: named.base ?? "", parsed: parsed)
                found.append(candidate(key: key, parsed: parsed, row: index, match: .name))
                continue
            }

            guard let label = label(in: text), let parsed = valueUnitRange(in: text, after: label.end),
                  let reference = parsed.reference else { continue }
            if parsed.unit.contains("%"), let range = bounds(of: reference) {
                unnamedPercentRows.append((index, parsed, range))
                continue
            }
            found.append(printed(label: label.name, parsed: parsed, row: index))
        }
        found += byRange(unnamedPercentRows, taken: Set(found.map(\.markerKey)), rows: rows)

        var seen = Set<String>()
        return found.sorted { $0.rowIndex < $1.rowIndex }.filter { seen.insert($0.markerKey).inserted }
    }

    private static let standaloneNumber = try! NSRegularExpression(
        pattern: "(?<![\\p{L}\\p{N}.,^])[+-]?[0-9]+(?:[.,][0-9]+)*")

    static func firstNumber(in text: String, from start: String.Index? = nil) -> Range<String.Index>? {
        let range = NSRange((start ?? text.startIndex)..., in: text)
        return standaloneNumber.firstMatch(in: text, range: range).flatMap { Range($0.range, in: text) }
    }

    private struct NamedMatch { let key: String?; let base: String?; let end: String.Index }

    private struct Name {
        let name: String
        let key: String?
        let base: String?
        let weak: Bool
        let regex: NSRegularExpression
        let bracketed: NSRegularExpression
    }

    private static let names: [Name] = {
        var list: [(String, String?, String?, Bool, Bool)] = []
        for (key, names) in MarkerNames.byKey {
            for name in names { list.append((name, key, nil, false, MarkerNames.weak.contains(name))) }
        }
        for (base, names) in MarkerNames.differential {
            for name in names {
                list.append((name, nil, base, MarkerNames.differentialNeedsSign.contains(name), false))
            }
        }
        return list.compactMap { name, key, base, needsSign, weak in
            let folded = name.folding(options: .diacriticInsensitive, locale: nil)
            let escaped = NSRegularExpression.escapedPattern(for: folded)

            let tail = needsSign ? "[%#]" : "(?![\\p{L}\\p{N}])"
            guard let regex = try? NSRegularExpression(
                    pattern: "(?<![\\p{L}\\p{N}])\(escaped)\(tail)", options: .caseInsensitive),
                  let bracketed = try? NSRegularExpression(
                    pattern: "\\(\\s*\(escaped)\\s*\\)", options: .caseInsensitive) else { return nil }
            return Name(name: folded, key: key, base: base, weak: weak, regex: regex, bracketed: bracketed)
        }
        .sorted { $0.name.count > $1.name.count }
    }()

    private static func namedMatch(in text: String) -> NamedMatch? {
        let whole = NSRange(text.startIndex..., in: text)
        for entry in names {
            guard let found = entry.regex.firstMatch(in: text, range: whole),
                  let range = Range(found.range, in: text) else { continue }

            let valueStart = firstNumber(in: text, from: range.upperBound)?.lowerBound ?? text.endIndex
            if let before = firstNumber(in: text), before.lowerBound < range.lowerBound { continue }
            if entry.weak {

                let label = text[text.startIndex..<valueStart]
                    .trimmingCharacters(in: .whitespaces.union(.punctuationCharacters).union(CharacterSet(charactersIn: "|")))
                let inBrackets = entry.bracketed.firstMatch(in: text, range: whole) != nil
                guard label.caseInsensitiveCompare(entry.name) == .orderedSame || inBrackets else { continue }
            }

            let signed = text[range].last.map { "%#".contains($0) } ?? false
            return NamedMatch(key: entry.key, base: entry.base,
                              end: signed ? text.index(before: range.upperBound) : range.upperBound)
        }
        return nil
    }

    private static func differentialKey(base: String, parsed: Parsed) -> String {
        if parsed.lead.contains("#") { return "\(base)_abs" }
        return parsed.lead.contains("%") || parsed.unit.contains("%") ? "\(base)_pct" : "\(base)_abs"
    }

    private struct Parsed { let value: Double; let valueText: String; let unit: String; let reference: String?; let lead: String }

    private static let number = "[<>≤≥]?\\s*[+-]?[0-9]+(?:[.,][0-9]+)*"

    private static func valueUnitRange(in text: String, after start: String.Index) -> Parsed? {
        let rest = String(text[start...])

        var searchFrom = rest.startIndex
        while let skip = rest[searchFrom...].range(of: nameNote, options: .regularExpression) {
            searchFrom = skip.upperBound
        }
        guard let valueRange = firstNumber(in: rest, from: searchFrom) else { return nil }

        let lead = String(rest[rest.startIndex..<valueRange.lowerBound])
        let token = String(rest[valueRange])
        guard let value = LabMarkerCsvImport.parseValue(token) else { return nil }
        var after = String(rest[valueRange.upperBound...])

        if after.hasPrefix("/"), after.dropFirst().first?.isNumber == true { return nil }
        if after.hasPrefix(":"), after.dropFirst().first?.isNumber == true { return nil }

        let nextNumber = firstNumber(in: after)?.lowerBound ?? after.endIndex
        let unitEnd = min(after.firstIndex { $0 == "|" || $0 == "(" } ?? after.endIndex, nextNumber)
        var unit = String(after[..<unitEnd]).trimmingCharacters(in: .whitespaces)
        unit = unit.trimmingCharacters(in: CharacterSet(charactersIn: "-–—:;,"))
        if unit.count > 16 { unit = "" }

        unit = unit.replacingOccurrences(of: "(?<=/|^)[uU]L$", with: "µL", options: .regularExpression)

        if unit.range(of: "^[xXχΧхХ×][^\\s/.]{0,2}\\.\\s*/?\\s*[mMµμuU][lL]$", options: .regularExpression) != nil {
            unit = "10^9/L"
        }
        after = String(after[unitEnd...])

        return Parsed(value: value, valueText: token, unit: unit, reference: reference(in: after), lead: lead)
    }

    private static let nameNote = "^\\s*(?:\\([^)|]*\\)|1\\s*(?:st|η)?\\s*(?:hours?|hr|ωρα)(?![\\p{L}]))"

    private static let rangeCore = "(?:\(number))\\s*[-–—]\\s*(?:\(number))|[<>≤≥]\\s*[0-9]+(?:[.,][0-9]+)*"
    private static let bandRegex = try! NSRegularExpression(pattern: ":\\s*(\(rangeCore))")
    private static let normalBand = "(?i)(?<![\\p{L}])(?:normal|sufficien|optimal|desirable|healthy|ideal|φυσιολογικ|επαρκει|ιδανικ)"
    private static let ageBand = "(?i)(?:year|yr|month|age|adult|ετ|μην|ενηλ)"

    private static func reference(in after: String) -> String? {
        var bands: [(label: String, range: String)] = []
        var previous = after.startIndex
        for match in bandRegex.matches(in: after, range: NSRange(after.startIndex..., in: after)) {
            guard let whole = Range(match.range, in: after), let range = Range(match.range(at: 1), in: after) else { continue }
            bands.append((String(after[previous..<whole.lowerBound]), String(after[range])))
            previous = range.upperBound
        }
        if bands.count >= 2 {

            if bands.contains(where: { $0.label.range(of: normalBand, options: .regularExpression) != nil }) {
                let junk = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "|·,;:()"))
                return bands.map { band in
                    let label = band.label.replacingOccurrences(of: "\\n", with: " ").trimmingCharacters(in: junk)
                    return "\(label): \(band.range.trimmingCharacters(in: .whitespaces))"
                }.joined(separator: " · ")
            }
            if bands.filter({ $0.label.range(of: ageBand, options: .regularExpression) != nil }).count >= 2 {
                return bands.last?.range.trimmingCharacters(in: .whitespaces)
            }
        }
        return after.range(of: rangeCore, options: .regularExpression).map {
            String(after[$0]).trimmingCharacters(in: .whitespaces)
        }
    }

    private static func bounds(of reference: String) -> (low: Double, high: Double)? {
        let parts = reference.components(separatedBy: CharacterSet(charactersIn: "-–—"))
            .map { $0.trimmingCharacters(in: .whitespaces) }
        guard parts.count == 2, let low = LabMarkerCsvImport.parseValue(parts[0]),
              let high = LabMarkerCsvImport.parseValue(parts[1]), high > low else { return nil }
        return (low, high)
    }

    private static func longNameIsKnown(_ text: String) -> Bool {
        let head = firstNumber(in: text).map { String(text[..<$0.lowerBound]) } ?? text
        let outside = head.replacingOccurrences(of: "\\([^)]*\\)", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces.union(.punctuationCharacters).union(CharacterSet(charactersIn: "|*")))
        return names.contains { $0.name.caseInsensitiveCompare(outside) == .orderedSame }
    }

    private static func bracketedShortName(in text: String) -> String? {
        let head = firstNumber(in: text).map { String(text[..<$0.lowerBound]) } ?? text
        guard let range = head.range(of: "\\(([A-Za-z][A-Za-z0-9-]{1,11})\\)", options: .regularExpression) else { return nil }
        let short = String(head[range]).trimmingCharacters(in: CharacterSet(charactersIn: "()"))
        return short.filter(\.isUppercase).count >= 2 ? short : nil
    }

    private static func label(in text: String) -> (name: String, end: String.Index)? {
        guard let firstNumber = firstNumber(in: text)?.lowerBound else { return nil }
        let raw = String(text[..<firstNumber])

        if let bracket = raw.range(of: "\\(([A-Za-z][A-Za-z0-9-]{1,11})\\)", options: .regularExpression) {
            let name = String(raw[bracket]).trimmingCharacters(in: CharacterSet(charactersIn: "()"))
            return (name, firstNumber)
        }
        let name = raw.components(separatedBy: "|").first?
            .trimmingCharacters(in: .whitespaces.union(CharacterSet(charactersIn: "*:•·-"))) ?? ""
        guard name.filter(\.isLetter).count >= 3, name.count <= 48 else { return nil }
        return (name, firstNumber)
    }

    private static func printed(label: String, parsed: Parsed, row: Int) -> LabReadCandidate {
        let slug = label.lowercased()
            .map { $0.isLetter || $0.isNumber ? String($0) : "_" }.joined()
            .split(separator: "_").joined(separator: "_")
        return LabReadCandidate(markerKey: "custom_\(slug)", displayName: label, category: .bloodPanel,
                                value: parsed.value, valueText: parsed.valueText, unit: parsed.unit,
                                referenceText: parsed.reference, rowIndex: row, match: .printed)
    }

    private static let differentialMiddles: [(key: String, middle: Double)] = [
        ("neutrophils_pct", 58), ("lymphocytes_pct", 32), ("monocytes_pct", 6),
        ("eosinophils_pct", 3), ("basophils_pct", 0.6),
    ]

    private static func byRange(_ rows: [(index: Int, parsed: Parsed, range: (low: Double, high: Double))],
                                taken: Set<String>, rows all: [String]) -> [LabReadCandidate] {
        guard rows.count >= 3 else {
            return rows.map { row in
                let name = label(in: all[row.index].folding(options: .diacriticInsensitive, locale: nil))?.name ?? "Marker"
                return printed(label: name, parsed: row.parsed, row: row.index)
            }
        }
        var pairs: [(row: Int, key: String, distance: Double)] = []
        for (position, row) in rows.enumerated() {
            let middle = (row.range.low + row.range.high) / 2
            for type in differentialMiddles where !taken.contains(type.key) {
                let distance = abs(middle - type.middle) / max(type.middle, 1)
                if distance <= 0.6 { pairs.append((position, type.key, distance)) }
            }
        }
        var usedRows = Set<Int>(), usedKeys = Set<String>()
        var result: [LabReadCandidate] = []
        for pair in pairs.sorted(by: { $0.distance < $1.distance })
        where !usedRows.contains(pair.row) && !usedKeys.contains(pair.key) {
            usedRows.insert(pair.row); usedKeys.insert(pair.key)
            let row = rows[pair.row]
            result.append(candidate(key: pair.key, parsed: row.parsed, row: row.index, match: .range))
        }
        return result
    }

    private static func candidate(key: String, parsed: Parsed, row: Int, match: LabReadCandidate.Match) -> LabReadCandidate {
        let definition = MarkerCatalog.definition(for: key)

        let misread = parsed.unit.unicodeScalars.contains { $0.properties.isAlphabetic && !$0.isASCII && $0 != "µ" && $0 != "μ" }
        let unit = parsed.unit.isEmpty || misread ? (definition?.canonicalUnit ?? parsed.unit) : parsed.unit
        return LabReadCandidate(markerKey: key, displayName: definition?.displayName ?? key,
                                category: definition?.category ?? .bloodPanel, value: parsed.value,
                                valueText: parsed.valueText,
                                unit: unit,
                                referenceText: parsed.reference, rowIndex: row, match: match)
    }
}

extension LabReportReader {

    public struct AIRead: Sendable, Equatable {
        public let rows: [String]

        public let day: String?
    }

    public static func aiRead(_ reply: String) -> AIRead? {
        guard let start = reply.firstIndex(of: "{"), let end = reply.lastIndex(of: "}"), start < end,
              let data = String(reply[start...end]).data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let items = root["rows"] as? [[String: Any]] else { return nil }
        func text(_ item: [String: Any], _ key: String) -> String {
            if let s = item[key] as? String { return s.trimmingCharacters(in: .whitespacesAndNewlines) }
            if let n = item[key] as? NSNumber { return n.stringValue }
            return ""
        }
        let rows = items.compactMap { item -> String? in
            let name = text(item, "name"), short = text(item, "short"), value = text(item, "value")
            guard !name.isEmpty || !short.isEmpty, firstNumber(in: value) != nil else { return nil }
            let label = short.isEmpty || name.localizedCaseInsensitiveContains(short) ? name
                : name.isEmpty ? short : "\(name) (\(short))"
            let range = text(item, "range")
            return [label, "\(value) \(text(item, "unit"))".trimmingCharacters(in: .whitespaces), range]
                .filter { !$0.isEmpty }.joined(separator: " | ")
        }
        guard !rows.isEmpty else { return nil }
        let date = (root["date"] as? String).flatMap { d in
            d.range(of: "^(19|20)[0-9]{2}-[01][0-9]-[0-3][0-9]$", options: .regularExpression) != nil ? d : nil
        }
        return AIRead(rows: rows, day: date)
    }
}
