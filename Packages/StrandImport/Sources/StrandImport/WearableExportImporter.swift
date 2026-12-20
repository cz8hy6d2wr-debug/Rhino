import Foundation
import ZIPFoundation

public struct WearableExportImporter {

    let maxTotalBytes: Int

    public init(maxTotalBytes: Int = 1 << 30) { self.maxTotalBytes = maxTotalBytes }

    public static let maxBytes = 256 << 20

    static let maxEntryBytes = 256 << 20

    static let maxFiles = 200_000

    static let maxRows = 5_000_000

    public func `import`(from url: URL) throws -> WearableImportResult {

        if GoogleHealthExportReader.recognises(url: url) {
            return try GoogleHealthExportReader().read(from: url)
        }
        if MiFitnessExportReader.recognises(url: url) {
            return try MiFitnessExportReader().read(from: url)
        }
        if let brand = BrandExportReader.brand(of: url) {
            return try BrandExportReader().read(from: url, brand: brand)
        }
        let files = try collectFiles(from: url)
        guard !files.isEmpty else { throw ImportError.emptyExport("No readable JSON/CSV in \(url.lastPathComponent)") }

        guard let brand = Self.detectBrand(files) else {
            throw ImportError.emptyExport("Not an Oura, Fitbit or Garmin data export")
        }

        let parsed: (days: [WearableDailyRow], sleeps: [WearableSleepSession])
        switch brand {
        case .oura:   parsed = OuraExportParser.parse(files)
        case .fitbit: parsed = FitbitExportParser.parse(files)
        case .garmin: parsed = GarminExportParser.parse(files)
        case .googleHealth, .samsung, .withings, .zepp, .polar, .strava, .xiaomi:
            throw ImportError.emptyExport("Not an Oura, Fitbit or Garmin data export")
        }

        let days = Array(parsed.days.sorted { $0.day < $1.day }.prefix(Self.maxRows))
        let sleeps = Array(parsed.sleeps.sorted { $0.start < $1.start }.prefix(Self.maxRows))

        if days.isEmpty && sleeps.isEmpty {

            if brand == .oura, Self.onlyHeartRateCSV(files) {
                throw ImportError.emptyExport(
                    "That file is Oura's raw heart-rate log, which has no daily sleep or recovery values to "
                    + "import. Export your Oura data as JSON (Account → Export Data), or pick the daily/readiness "
                    + "CSV, and import that instead.")
            }
            throw ImportError.emptyExport("\(brand.displayName) export held no sleep or daily wellness data")
        }
        return WearableImportResult(brand: brand, days: days, sleeps: sleeps,
                                    summary: Self.summarize(brand: brand, days: days, sleeps: sleeps))
    }

    static func onlyHeartRateCSV(_ files: [String: Data]) -> Bool {
        guard !files.isEmpty else { return false }
        return files.keys.allSatisfy { name in
            name.hasSuffix(".csv") && (name.contains("heartrate") || name.contains("heart_rate"))
        }
    }

    public static func parse(brand: WearableBrand, files: [String: Data]) -> WearableImportResult {
        let parsed: (days: [WearableDailyRow], sleeps: [WearableSleepSession])
        switch brand {
        case .oura:   parsed = OuraExportParser.parse(files)
        case .fitbit: parsed = FitbitExportParser.parse(files)
        case .garmin: parsed = GarminExportParser.parse(files)
        case .googleHealth, .samsung, .withings, .zepp, .polar, .strava, .xiaomi: parsed = ([], [])
        }
        let days = parsed.days.sorted { $0.day < $1.day }
        let sleeps = parsed.sleeps.sorted { $0.start < $1.start }
        return WearableImportResult(brand: brand, days: days, sleeps: sleeps,
                                    summary: summarize(brand: brand, days: days, sleeps: sleeps))
    }

    static func detectBrand(_ files: [String: Data]) -> WearableBrand? {
        let names = Set(files.keys)

        if names.contains(where: { $0.contains("sleepdata") || $0.contains("di_connect") || $0.contains("userbiometric") || $0.contains("_summarizedactivities") }) {
            return .garmin
        }

        if names.contains(where: { $0.hasPrefix("sleep-") || $0.hasPrefix("resting_heart_rate-") || $0.hasPrefix("steps-") || $0.contains("fitbit") }) {
            return .fitbit
        }

        if names.contains(where: { $0.contains("oura") }) { return .oura }

        if names.contains(where: { ouraCSVFilenames.contains(where: $0.contains) }) { return .oura }

        for (name, data) in files.prefix(8) {
            if let b = brandFromJSONShape(data) { return b }
            if name.hasSuffix(".csv"), OuraExportParser.looksLikeOuraCSV(CSVTable(data: data).normalizedHeaders) {
                return .oura
            }
        }
        return nil
    }

    static let ouraCSVFilenames: [String] = ["heartrate", "heart_rate", "readiness", "sleep_periods"]

    private static func brandFromJSONShape(_ data: Data) -> WearableBrand? {
        guard let obj = try? JSONSerialization.jsonObject(with: BOM.stripUTF8(data)) else { return nil }

        if let dict = obj as? [String: Any] {
            let keys = Set(dict.keys.map { $0.lowercased() })
            if !keys.isDisjoint(with: ["sleep", "daily_readiness", "daily_activity", "readiness", "activity"]),
               OuraExportParser.looksLikeOura(dict) {
                return .oura
            }

            if dict["calendarDate"] != nil && (dict["deepSleepSeconds"] != nil || dict["restingHeartRate"] != nil) {
                return .garmin
            }
        }

        if let arr = obj as? [[String: Any]], let first = arr.first {
            if first["dateOfSleep"] != nil || (first["dateTime"] != nil && first["value"] != nil) { return .fitbit }
            if first["sleepStartTimestampGMT"] != nil || first["deepSleepSeconds"] != nil { return .garmin }
        }
        return nil
    }

    func collectFiles(from url: URL) throws -> [String: Data] {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDir) else {
            throw ImportError.fileNotFound(url.path)
        }

        if isDir.boolValue { return try loadFromFolder(url) }

        let ext = url.pathExtension.lowercased()
        if ext == "zip" { return try loadFromZip(url) }

        if let z = try? loadFromZip(url), !z.isEmpty { return z }
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        guard size <= Self.maxBytes, let data = try? Data(contentsOf: url) else {
            throw ImportError.notAZipOrFolder(url.path)
        }
        guard Self.isWellnessFile(url.lastPathComponent.lowercased(), data: data) else {
            throw ImportError.notAZipOrFolder(url.path)
        }
        return [url.lastPathComponent.lowercased(): data]
    }

    private func loadFromFolder(_ folder: URL) throws -> [String: Data] {
        let fm = FileManager.default
        var result: [String: Data] = [:]
        var total = 0
        guard let e = fm.enumerator(at: folder, includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey],
                                    options: [.skipsHiddenFiles]) else {
            throw ImportError.fileNotFound(folder.path)
        }
        let base = folder.path
        for case let u as URL in e {
            if result.count >= Self.maxFiles { break }
            let name = u.lastPathComponent.lowercased()
            guard name.hasSuffix(".json") || name.hasSuffix(".csv") else { continue }
            let size = (try? u.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            if size > Self.maxEntryBytes { continue }
            guard let data = try? Data(contentsOf: u) else { continue }
            guard Self.isWellnessFile(name, data: data) else { continue }

            let rel = u.path.hasPrefix(base) ? String(u.path.dropFirst(base.count)).lowercased() : name
            let key = rel.hasPrefix("/") ? String(rel.dropFirst()) : rel
            guard result[key] == nil else { continue }
            if total + data.count > maxTotalBytes { break }
            result[key] = data
            total += data.count
        }
        return result
    }

    private func loadFromZip(_ zipURL: URL) throws -> [String: Data] {
        let archive: Archive
        do { archive = try Archive(url: zipURL, accessMode: .read) }
        catch { throw ImportError.notAZipOrFolder(zipURL.path) }

        var result: [String: Data] = [:]
        var total = 0
        for entry in archive {
            if result.count >= Self.maxFiles { break }
            guard entry.type == .file else { continue }
            let path = entry.path.lowercased()
            let base = (entry.path as NSString).lastPathComponent.lowercased()
            guard base.hasSuffix(".json") || base.hasSuffix(".csv") else { continue }
            let declared = Int(exactly: entry.uncompressedSize) ?? Int.max
            if declared > Self.maxEntryBytes { continue }
            var buffer = Data()
            var written = 0
            do {
                _ = try archive.extract(entry) { chunk in
                    written += chunk.count
                    if written > Self.maxEntryBytes { throw CancellationError() }
                    buffer.append(chunk)
                }
            } catch { continue }
            guard !buffer.isEmpty, Self.isWellnessFile(base, data: buffer) else { continue }
            if result[path] == nil {
                if total + buffer.count > maxTotalBytes { break }
                result[path] = buffer
                total += buffer.count
            }
        }
        return result
    }

    static func isWellnessFile(_ name: String, data: Data) -> Bool {
        if name.hasSuffix(".csv") {
            return name.contains("sleep") || name.contains("heart") || name.contains("step")
                || name.contains("stress") || name.contains("activit") || name.contains("readiness")
                || name.contains("wellness") || name.contains("rhr")

                || name.contains("oura") || name.contains("daily") || name.contains("trend")
        }

        let hints = ["sleep", "heart", "rate", "step", "stress", "activit", "readiness",
                     "wellness", "rhr", "oura", "calorie", "spo2", "respiration", "temperature",
                     "biometric", "summarizedactivities", "di_connect"]
        return hints.contains(where: { name.contains($0) })
    }

    static func summarize(brand: WearableBrand, days: [WearableDailyRow], sleeps: [WearableSleepSession]) -> ImportSummary {
        var dates: [Date] = []
        for d in days { if let dt = dayDate(d.day) { dates.append(dt) } }
        dates += sleeps.map(\.start)
        return ImportSummary(
            sourceKind: brand.dataSourceKind,
            recordCount: days.count + sleeps.count,
            earliest: dates.min(),
            latest: dates.max(),
            countsByCategory: ["days": days.count, "sleepSessions": sleeps.count])
    }

    public static func summaryText(_ r: WearableImportResult) -> String {
        var parts = ["Imported \(r.brand.displayName)"]
        if !r.days.isEmpty { parts.append("\(r.days.count) days") }
        if !r.sleeps.isEmpty { parts.append("\(r.sleeps.count) sleeps") }
        if r.days.isEmpty && r.sleeps.isEmpty { parts.append("nothing usable") }
        if let first = r.days.first?.day, let last = r.days.last?.day, first != last {
            parts.append("\(first) to \(last)")
        }
        return parts.joined(separator: " · ")
    }

    static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    static func dayDate(_ s: String) -> Date? { dayFormatter.date(from: s) }

    static func dayString(_ d: Date) -> String { dayFormatter.string(from: d) }
}

enum WearableJSON {

    static func object(_ data: Data) -> [String: Any]? {
        (try? JSONSerialization.jsonObject(with: BOM.stripUTF8(data))) as? [String: Any]
    }
    static func array(_ data: Data) -> [Any]? {
        (try? JSONSerialization.jsonObject(with: BOM.stripUTF8(data))) as? [Any]
    }

    static func dbl(_ v: [String: Any], _ k: String) -> Double? {
        if let d = v[k] as? Double { return d.isFinite ? d : nil }
        if let n = v[k] as? Int { return Double(n) }
        if let n = v[k] as? NSNumber { let d = n.doubleValue; return d.isFinite ? d : nil }
        if let s = v[k] as? String, let d = Double(s) { return d.isFinite ? d : nil }
        return nil
    }

    static func int(_ v: [String: Any], _ k: String) -> Int? {
        guard let d = dbl(v, k), d >= -9e18, d <= 9e18 else { return nil }
        return Int(d)
    }

    static func str(_ v: [String: Any], _ k: String) -> String? { v[k] as? String }

    static func posInt(_ v: [String: Any], _ k: String) -> Int? {
        guard let n = int(v, k), n > 0 else { return nil }
        return n
    }
    static func posDbl(_ v: [String: Any], _ k: String) -> Double? {
        guard let d = dbl(v, k), d > 0 else { return nil }
        return d
    }
}
