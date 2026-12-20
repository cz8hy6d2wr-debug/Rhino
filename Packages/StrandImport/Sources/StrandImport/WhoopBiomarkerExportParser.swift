import Foundation

public enum WhoopBiomarkerExportParser {

    public static let sourceId = "whoop-biomarkers"

    private static let nameCol = "biomarker_name"
    private static let valueCol = "value"
    private static let statusCol = "status"
    private static let dateCol = "recorded_on_date"

    static func matches(_ table: CSVTable) -> Bool {
        let h = Set(table.normalizedHeaders)
        return h.contains(nameCol) && h.contains(valueCol) && h.contains(statusCol) && h.contains(dateCol)
    }

    public static func matches(text: String) -> Bool { matches(CSVTable(text: text)) }

    public static func matches(data: Data) -> Bool {
        data.count <= LabMarkerCsvImport.maxBytes && matches(CSVTable(data: data))
    }

    public static func parse(data: Data) -> LabMarkerCsvResult {
        guard data.count <= LabMarkerCsvImport.maxBytes else {
            return LabMarkerCsvResult(rows: [], skippedRows: 0, customMarkerKeys: [],
                                      earliestDay: nil, latestDay: nil, truncated: false,
                                      fileTooLarge: true, notMeasured: 0)
        }
        return parseTable(CSVTable(data: data), maxRows: LabMarkerCsvImport.maxRows)
    }

    public static func parse(text: String) -> LabMarkerCsvResult {
        parseTable(CSVTable(text: text), maxRows: LabMarkerCsvImport.maxRows)
    }

    static func parseTable(_ table: CSVTable, maxRows: Int) -> LabMarkerCsvResult {
        var byCell: [String: LabMarkerCsvRow] = [:]
        var skipped = 0
        var notMeasured = 0
        var truncated = false
        var customKeys: Set<String> = []

        func store(_ row: LabMarkerCsvRow) {
            byCell[row.markerKey + "\u{1}" + row.day] = row
        }

        for (index, row) in table.rows.enumerated() {
            if index >= maxRows {
                skipped += table.rows.count - maxRows
                truncated = true
                break
            }
            let rawValue = row.cell(valueCol) ?? ""
            let rawDate = row.cell(dateCol) ?? ""
            let rawName = row.cell(nameCol)
            let rawStatus = row.cell(statusCol)

            if isNoData(rawValue) || isNoData(rawDate) { notMeasured += 1; continue }

            guard let rawName else { skipped += 1; continue }
            guard let day = whoopDay(rawDate) else { skipped += 1; continue }
            guard let split = splitValueUnit(rawValue) else { skipped += 1; continue }
            let (value, packedUnit) = split

            let resolved = LabMarkerCsvImport.resolveMarker(rawName)
            guard let key = resolved.key else { skipped += 1; continue }

            let category: LabMarkerCategory
            let unit: String
            if let def = MarkerCatalog.definition(for: key) {
                category = def.category
                unit = packedUnit.isEmpty ? def.canonicalUnit : packedUnit
            } else {
                category = .other
                unit = packedUnit
                customKeys.insert(key)
            }

            let note: String? = {
                guard let s = rawStatus?.trimmingCharacters(in: .whitespacesAndNewlines),
                      !s.isEmpty, !isNoData(s) else { return nil }
                return "WHOOP: " + s
            }()
            store(LabMarkerCsvRow(markerKey: key, category: category, day: day, value: value,
                                  unit: unit, isCustomMarker: MarkerCatalog.definition(for: key) == nil,
                                  note: note))
        }

        let rows = byCell.values.sorted {
            $0.day == $1.day ? $0.markerKey < $1.markerKey : $0.day < $1.day
        }
        let days = rows.map(\.day)
        return LabMarkerCsvResult(rows: rows, skippedRows: skipped, customMarkerKeys: customKeys.sorted(),
                                  earliestDay: days.min(), latestDay: days.max(),
                                  truncated: truncated, fileTooLarge: false, notMeasured: notMeasured)
    }

    static func isNoData(_ s: String) -> Bool {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        if t == "--" { return true }
        return LabMarkerCsvImport.matchNorm(t) == "no_data_available"
    }

    static func splitValueUnit(_ raw: String) -> (Double, String)? {
        let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return nil }
        if let d = LabMarkerCsvImport.numberToken(t) { return (d, "") }
        let scalars = Array(t)
        var i = 0
        while i < scalars.count, "0123456789+-.,".contains(scalars[i]) { i += 1 }
        guard i > 0, i < scalars.count, scalars[i] == " " else { return nil }
        guard let value = LabMarkerCsvImport.numberToken(String(scalars[0..<i])) else { return nil }
        let unit = String(scalars[(i + 1)...]).trimmingCharacters(in: .whitespaces)
        return (value, unit)
    }

    static func whoopDay(_ raw: String) -> String? {
        let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let iso = LabMarkerCsvImport.canonicalDay(t) { return iso }
        guard let m = firstMatch(t, pattern: "^([0-9]{1,2})[./-]([0-9]{1,2})[./-]([0-9]{2})(?![0-9])")
        else { return nil }
        let year = 2000 + m[2]
        return LabMarkerCsvImport.validDay(year: year, month: m[0], day: m[1])
    }

    private static func firstMatch(_ s: String, pattern: String) -> [Int]? {
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: s, range: NSRange(s.startIndex..., in: s))
        else { return nil }
        var out: [Int] = []
        for i in 1..<match.numberOfRanges {
            guard let r = Range(match.range(at: i), in: s), let v = Int(s[r]) else { return nil }
            out.append(v)
        }
        return out
    }
}
