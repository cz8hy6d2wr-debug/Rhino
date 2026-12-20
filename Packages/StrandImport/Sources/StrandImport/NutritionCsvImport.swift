import Foundation

public struct NutritionDayRow: Sendable, Equatable {
    public var day: String
    public var caloriesIn: Double?
    public var proteinG: Double?
    public var carbsG: Double?
    public var fatG: Double?

    public var weight: Double?

    public init(
        day: String,
        caloriesIn: Double? = nil,
        proteinG: Double? = nil,
        carbsG: Double? = nil,
        fatG: Double? = nil,
        weight: Double? = nil
    ) {
        self.day = day
        self.caloriesIn = caloriesIn
        self.proteinG = proteinG
        self.carbsG = carbsG
        self.fatG = fatG
        self.weight = weight
    }

    public var hasAnyValue: Bool {
        caloriesIn != nil || proteinG != nil || carbsG != nil || fatG != nil || weight != nil
    }
}

public struct NutritionMetricPoint: Sendable, Equatable {
    public let day: String
    public let key: String
    public let value: Double
    public init(day: String, key: String, value: Double) {
        self.day = day; self.key = key; self.value = value
    }
}

public struct NutritionImportResult: Sendable, Equatable {

    public var rows: [NutritionDayRow]

    public var skippedRows: Int
    public var earliestDay: String?
    public var latestDay: String?

    public init(rows: [NutritionDayRow], skippedRows: Int, earliestDay: String?, latestDay: String?) {
        self.rows = rows
        self.skippedRows = skippedRows
        self.earliestDay = earliestDay
        self.latestDay = latestDay
    }

    public var importedDays: Int { rows.count }

    public var metricPoints: [NutritionMetricPoint] {
        var pts: [NutritionMetricPoint] = []
        pts.reserveCapacity(rows.count * 5)
        for r in rows {
            if let v = r.caloriesIn { pts.append(.init(day: r.day, key: NutritionCsvImporter.Keys.caloriesIn, value: v)) }
            if let v = r.proteinG { pts.append(.init(day: r.day, key: NutritionCsvImporter.Keys.proteinG, value: v)) }
            if let v = r.carbsG { pts.append(.init(day: r.day, key: NutritionCsvImporter.Keys.carbsG, value: v)) }
            if let v = r.fatG { pts.append(.init(day: r.day, key: NutritionCsvImporter.Keys.fatG, value: v)) }
            if let v = r.weight { pts.append(.init(day: r.day, key: NutritionCsvImporter.Keys.weight, value: v)) }
        }
        return pts
    }
}

public enum NutritionCsvImporter {

    public static let sourceId = "nutrition-csv"

    public enum Keys {
        public static let caloriesIn = "calories_in"
        public static let proteinG = "protein_g"
        public static let carbsG = "carbs_g"
        public static let fatG = "fat_g"
        public static let weight = "weight"
    }

    public static func parse(data: Data) -> NutritionImportResult {
        parseTable(CSVTable(data: data))
    }

    public static func parse(text: String) -> NutritionImportResult {
        parseTable(CSVTable(text: text))
    }

    private static func parseTable(_ table: CSVTable) -> NutritionImportResult {
        let headers = table.normalizedHeaders

        let dateCol = resolve(headers, exact: ["day", "date"], contains: ["date"])
        let energyCol = resolve(headers,
                                exact: ["energy_kcal", "calories", "energy", "kcal", "calories_kcal"],
                                contains: ["energy", "calorie", "kcal"],
                                excluding: ["burn"])
        let proteinCol = resolve(headers, exact: ["protein_g", "protein"], contains: ["protein"])
        let carbsCol = resolve(headers,
                               exact: ["carbs_g", "carbs", "carbohydrates_g", "carbohydrates"],
                               contains: ["carb"])
        let fatCol = resolve(headers,
                             exact: ["fat_g", "fat"],
                             contains: ["fat"],
                             excluding: ["saturated", "trans", "mono", "poly"])
        let weightCol = resolve(headers, exact: ["weight_kg", "weight"], contains: ["weight"])

        var byDay: [String: NutritionDayRow] = [:]
        var skipped = 0

        for row in table.rows {
            guard let dateCol,
                  let rawDay = row.cell(dateCol),
                  let day = canonicalDay(rawDay)
            else { skipped += 1; continue }

            var parsed = NutritionDayRow(day: day)
            if let c = energyCol { parsed.caloriesIn = row.double(c) }
            if let c = proteinCol { parsed.proteinG = row.double(c) }
            if let c = carbsCol { parsed.carbsG = row.double(c) }
            if let c = fatCol { parsed.fatG = row.double(c) }
            if let c = weightCol { parsed.weight = row.double(c) }

            guard parsed.hasAnyValue else { skipped += 1; continue }

            if var existing = byDay[day] {
                if let v = parsed.caloriesIn { existing.caloriesIn = v }
                if let v = parsed.proteinG { existing.proteinG = v }
                if let v = parsed.carbsG { existing.carbsG = v }
                if let v = parsed.fatG { existing.fatG = v }
                if let v = parsed.weight { existing.weight = v }
                byDay[day] = existing
            } else {
                byDay[day] = parsed
            }
        }

        let days = byDay.keys.sorted()
        return NutritionImportResult(
            rows: days.compactMap { byDay[$0] },
            skippedRows: skipped,
            earliestDay: days.first,
            latestDay: days.last
        )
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

    static func canonicalDay(_ raw: String) -> String? {
        let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard t.count >= 10 else { return nil }
        let candidate = String(t.prefix(10))

        if t.count > 10 {
            let sep = t[t.index(t.startIndex, offsetBy: 10)]
            guard sep == " " || sep == "T" else { return nil }
        }

        let chars = Array(candidate)
        for (i, ch) in chars.enumerated() {
            if i == 4 || i == 7 {
                guard ch == "-" else { return nil }
            } else {
                guard ch.isASCII, ch.isNumber else { return nil }
            }
        }

        guard dayFormatter.date(from: candidate) != nil else { return nil }
        return candidate
    }

    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Calendar(identifier: .gregorian)
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyy-MM-dd"
        f.isLenient = false
        return f
    }()
}
