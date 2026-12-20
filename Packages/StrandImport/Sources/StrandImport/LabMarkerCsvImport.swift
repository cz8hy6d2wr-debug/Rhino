import Foundation

public struct LabMarkerCsvRow: Sendable, Equatable {

    public var markerKey: String

    public var category: LabMarkerCategory

    public var day: String

    public var value: Double

    public var unit: String

    public var isCustomMarker: Bool

    public var note: String?

    public init(markerKey: String, category: LabMarkerCategory, day: String,
                value: Double, unit: String, isCustomMarker: Bool, note: String? = nil) {
        self.markerKey = markerKey
        self.category = category
        self.day = day
        self.value = value
        self.unit = unit
        self.isCustomMarker = isCustomMarker
        self.note = note
    }
}

public struct LabMarkerCsvResult: Sendable, Equatable {

    public var rows: [LabMarkerCsvRow]

    public var skippedRows: Int

    public var customMarkerKeys: [String]
    public var earliestDay: String?
    public var latestDay: String?

    public var truncated: Bool

    public var fileTooLarge: Bool

    public var notMeasured: Int

    public init(rows: [LabMarkerCsvRow], skippedRows: Int, customMarkerKeys: [String],
                earliestDay: String?, latestDay: String?, truncated: Bool, fileTooLarge: Bool,
                notMeasured: Int = 0) {
        self.rows = rows
        self.skippedRows = skippedRows
        self.customMarkerKeys = customMarkerKeys
        self.earliestDay = earliestDay
        self.latestDay = latestDay
        self.truncated = truncated
        self.fileTooLarge = fileTooLarge
        self.notMeasured = notMeasured
    }

    public var importedReadings: Int { rows.count }

    public var distinctMarkers: Int { Set(rows.map(\.markerKey)).count }
}

public enum LabMarkerCsvImport {

    public static let sourceId = "lab-csv"

    public static let maxBytes = 32 << 20

    public static let maxRows = 50_000

    public static func parse(data: Data) -> LabMarkerCsvResult {
        guard data.count <= maxBytes else {
            return LabMarkerCsvResult(rows: [], skippedRows: 0, customMarkerKeys: [],
                                      earliestDay: nil, latestDay: nil,
                                      truncated: false, fileTooLarge: true)
        }
        return parseTable(CSVTable(data: data), maxRows: maxRows)
    }

    public static func parse(text: String) -> LabMarkerCsvResult {
        parseTable(CSVTable(text: text), maxRows: maxRows)
    }

    static func parseTable(_ table: CSVTable, maxRows: Int) -> LabMarkerCsvResult {
        let headers = table.normalizedHeaders

        let dateCol = resolve(headers,
                              exact: ["date", "day", "taken", "taken_at", "test_date",
                                      "date_taken", "collected", "collection_date"],
                              contains: ["date"])
        let markerCol = resolve(headers,
                                exact: ["marker", "marker_name", "name", "test", "test_name",
                                        "analyte", "biomarker", "measurement"],
                                contains: ["marker", "test", "analyte"],
                                excluding: ["date", "value", "result", "unit"])
        let valueCol = resolve(headers,
                               exact: ["value", "result", "reading", "amount"],
                               contains: ["value", "result"],
                               excluding: ["unit", "text", "date"])
        let unitCol = resolve(headers,
                              exact: ["unit", "units", "uom"],
                              contains: ["unit"])

        var byCell: [String: LabMarkerCsvRow] = [:]
        var skipped = 0
        var truncated = false
        var customKeys: Set<String> = []

        for (index, row) in table.rows.enumerated() {
            if index >= maxRows {

                skipped += table.rows.count - maxRows
                truncated = true
                break
            }
            guard let dateCol, let markerCol, let valueCol,
                  let rawDay = row.cell(dateCol),
                  let day = canonicalDay(rawDay),
                  let rawName = row.cell(markerCol)
            else { skipped += 1; continue }

            let rawValue = row.cell(valueCol) ?? ""
            let rawUnit = unitCol.flatMap { row.cell($0) }

            let resolved = resolveMarker(rawName)
            if resolved.isBloodPressureFamily, let pair = bloodPressurePair(rawValue) {
                let unit = rawUnit ?? "mmHg"
                store(&byCell, LabMarkerCsvRow(markerKey: bpSystolicKey, category: .bloodPressure,
                                               day: day, value: pair.systolic, unit: unit,
                                               isCustomMarker: false))
                store(&byCell, LabMarkerCsvRow(markerKey: bpDiastolicKey, category: .bloodPressure,
                                               day: day, value: pair.diastolic, unit: unit,
                                               isCustomMarker: false))
                continue
            }

            guard let key = resolved.key else { skipped += 1; continue }
            guard let value = parseValue(rawValue) else { skipped += 1; continue }

            let category: LabMarkerCategory
            let unit: String
            if let def = MarkerCatalog.definition(for: key) {
                category = def.category

                unit = rawUnit ?? def.canonicalUnit
            } else {
                category = .other
                unit = rawUnit ?? ""
                customKeys.insert(key)
            }
            store(&byCell, LabMarkerCsvRow(markerKey: key, category: category, day: day,
                                           value: value, unit: unit,
                                           isCustomMarker: MarkerCatalog.definition(for: key) == nil))
        }

        let rows = byCell.values.sorted {
            $0.day == $1.day ? $0.markerKey < $1.markerKey : $0.day < $1.day
        }
        let days = rows.map(\.day)
        return LabMarkerCsvResult(
            rows: rows,
            skippedRows: skipped,
            customMarkerKeys: customKeys.sorted(),
            earliestDay: days.min(),
            latestDay: days.max(),
            truncated: truncated,
            fileTooLarge: false
        )
    }

    private static func store(_ byCell: inout [String: LabMarkerCsvRow], _ row: LabMarkerCsvRow) {
        byCell[row.markerKey + "\u{1}" + row.day] = row
    }

    private static func resolve(
        _ headers: [String],
        exact: [String],
        contains: [String],
        excluding: [String] = []
    ) -> String? {
        for e in exact where headers.contains(e) { return e }
        for h in headers {
            if excluding.contains(where: { h.contains($0) }) { continue }
            if contains.contains(where: { h.contains($0) }) { return h }
        }
        return nil
    }

    static let bpSystolicKey = "bp_systolic"
    static let bpDiastolicKey = "bp_diastolic"

    private static let bpCombined = "\u{1}bp_combined"

    struct ResolvedMarker {

        let key: String?

        let isBloodPressureFamily: Bool
    }

    static func resolveMarker(_ rawName: String) -> ResolvedMarker {
        let norm = matchNorm(rawName)
        if norm.isEmpty { return ResolvedMarker(key: nil, isBloodPressureFamily: false) }
        if let mapped = aliasTable[norm] {
            if mapped == bpCombined { return ResolvedMarker(key: nil, isBloodPressureFamily: true) }
            return ResolvedMarker(key: mapped,
                                  isBloodPressureFamily: mapped == bpSystolicKey || mapped == bpDiastolicKey)
        }
        let key = customKey(rawName)
        guard !key.isEmpty else { return ResolvedMarker(key: nil, isBloodPressureFamily: false) }
        return ResolvedMarker(key: key, isBloodPressureFamily: false)
    }

    private static let aliasTable: [String: String] = {
        var t: [String: String] = [:]

        for def in MarkerCatalog.builtIn where !def.key.hasSuffix("_pct") && !def.key.hasSuffix("_abs") {
            t[matchNorm(def.key)] = def.key
            t[matchNorm(def.displayName)] = def.key
        }

        let extras: [String: String] = [
            "cholesterol": "total_cholesterol",
            "cholesterol_total": "total_cholesterol",
            "ldl_c": "ldl", "ldl_cholesterol": "ldl",
            "hdl_c": "hdl", "hdl_cholesterol": "hdl",
            "triglyceride": "triglycerides",
            "glucose": "fasting_glucose", "blood_glucose": "fasting_glucose",
            "glucose_fasting": "fasting_glucose",
            "a1c": "hba1c", "hb_a1c": "hba1c",
            "vit_d": "vitamin_d", "vitamin_d3": "vitamin_d", "25_oh_vitamin_d": "vitamin_d",
            "b12": "vitamin_b12", "vit_b12": "vitamin_b12",
            "folic_acid": "folate",
            "serum_iron": "iron",
            "tsat": "transferrin_saturation",
            "hemoglobin": "haemoglobin", "hb": "haemoglobin",
            "c_reactive_protein": "crp", "hs_crp": "crp",
            "ft4": "free_t4", "t4_free": "free_t4",
            "sgpt": "alt", "sgot": "ast", "gamma_gt": "ggt",
            "systolic": "bp_systolic", "sbp": "bp_systolic",
            "systolic_blood_pressure": "bp_systolic", "blood_pressure_systolic": "bp_systolic",
            "diastolic": "bp_diastolic", "dbp": "bp_diastolic",
            "diastolic_blood_pressure": "bp_diastolic", "blood_pressure_diastolic": "bp_diastolic",
            "blood_pressure": bpCombined, "bp": bpCombined,
            "pulse": "resting_pulse", "resting_heart_rate": "resting_pulse",
            "body_weight": "weight", "bodyweight": "weight",
            "body_fat_pct": "body_fat", "body_fat_percentage": "body_fat",
            "waist_circumference": "waist",
        ]
        for (k, v) in extras { t[k] = v }
        return t
    }()

    static func matchNorm(_ s: String) -> String {
        let folded = s.folding(options: .diacriticInsensitive, locale: Locale(identifier: "en_US_POSIX"))
            .lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        var out = ""
        out.reserveCapacity(folded.count)
        var lastWasUnderscore = false
        for ch in folded {
            if ch.isLetter || ch.isNumber, ch.isASCII {
                out.append(ch)
                lastWasUnderscore = false
            } else if !lastWasUnderscore {
                out.append("_")
                lastWasUnderscore = true
            }
        }
        while out.hasPrefix("_") { out.removeFirst() }
        while out.hasSuffix("_") { out.removeLast() }
        return out
    }

    public static func customKey(_ name: String) -> String {
        let lowered = Array(name.precomposedStringWithCanonicalMapping
            .trimmingCharacters(in: .whitespaces).lowercased())

        func isWordChar(_ ch: Character) -> Bool { ch.isLetter || ch.isNumber }
        var mapped = ""
        for (i, ch) in lowered.enumerated() {
            if ch == "%" {
                if i > 0, isWordChar(lowered[i - 1]) { mapped += "_" }
                mapped += "pct"
                if i + 1 < lowered.count, isWordChar(lowered[i + 1]) { mapped += "_" }
            } else {
                mapped.append(isWordChar(ch) ? ch : "_")
            }
        }
        let collapsed = mapped.replacingOccurrences(of: "__", with: "_")
        let trimmed = collapsed.trimmingCharacters(in: CharacterSet(charactersIn: "_"))
        guard !trimmed.isEmpty else { return "" }
        return "custom_" + trimmed
    }

    static func parseValue(_ raw: String) -> Double? {
        let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return nil }
        if let d = numberToken(t) { return d }

        let scalars = Array(t)
        var i = 0
        while i < scalars.count, "0123456789+-.,".contains(scalars[i]) { i += 1 }
        guard i > 0, i < scalars.count, scalars[i] == " " else { return nil }
        let token = String(scalars[0..<i])
        return numberToken(token)
    }

    private static func finiteDouble(_ s: String) -> Double? {
        guard let d = Double(s), d.isFinite else { return nil }
        return d
    }

    static func numberToken(_ t: String) -> Double? {
        if let d = finiteDouble(t) { return d }

        if matches(t, pattern: "^[+-]?[0-9]+,[0-9]+$") {
            let intPart = t.split(separator: ",")[0]
            let afterComma = t.split(separator: ",")[1].count

            let intIsZeroLed = intPart.hasPrefix("0") || intPart.hasPrefix("+0") || intPart.hasPrefix("-0")
            if afterComma == 3 && !intIsZeroLed {
                return finiteDouble(t.replacingOccurrences(of: ",", with: ""))
            }
            return finiteDouble(t.replacingOccurrences(of: ",", with: "."))
        }

        if matches(t, pattern: "^[+-]?[0-9]{1,3}(,[0-9]{3})+(\\.[0-9]+)?$") {
            return finiteDouble(t.replacingOccurrences(of: ",", with: ""))
        }
        return nil
    }

    static func bloodPressurePair(_ raw: String) -> (systolic: Double, diastolic: Double)? {
        let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = t.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count == 2 else { return nil }
        let sysText = parts[0].trimmingCharacters(in: .whitespaces)
        let diaText = parts[1].trimmingCharacters(in: .whitespaces)
        guard matches(sysText, pattern: "^[0-9]+([.,][0-9]+)?$"),
              matches(diaText, pattern: "^[0-9]+([.,][0-9]+)?$"),
              let sys = Double(sysText.replacingOccurrences(of: ",", with: ".")),
              let dia = Double(diaText.replacingOccurrences(of: ",", with: "."))
        else { return nil }
        return (sys, dia)
    }

    private static func matches(_ s: String, pattern: String) -> Bool {
        s.range(of: pattern, options: .regularExpression) != nil
    }

    static func canonicalDay(_ raw: String) -> String? {
        let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return nil }

        if let m = firstMatch(t, pattern: "^([0-9]{4})[-/]([0-9]{1,2})[-/]([0-9]{1,2})(?![0-9])") {
            return validDay(year: m[0], month: m[1], day: m[2])
        }
        if let m = firstMatch(t, pattern: "^([0-9]{1,2})[./-]([0-9]{1,2})[./-]([0-9]{4})(?![0-9])") {
            let a = m[0], b = m[1], y = m[2]

            let (month, day) = a > 12 ? (b, a) : (a, b)
            return validDay(year: y, month: month, day: day)
        }
        return nil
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

    static func validDay(year: Int, month: Int, day: Int) -> String? {
        guard (1...12).contains(month), day >= 1, day <= daysInMonth(year, month) else { return nil }
        return String(format: "%04d-%02d-%02d", year, month, day)
    }

    private static func daysInMonth(_ y: Int, _ m: Int) -> Int {
        switch m {
        case 1, 3, 5, 7, 8, 10, 12: return 31
        case 4, 6, 9, 11:           return 30
        case 2: return ((y % 4 == 0 && y % 100 != 0) || y % 400 == 0) ? 29 : 28
        default: return 0
        }
    }
}
