import SwiftUI
import UIKit
import PhotosUI
import PDFKit
import UniformTypeIdentifiers
import StrandImport
import StrandDesign
import WhoopStore

@MainActor
final class NoopLabReviewDraft: ObservableObject {
    enum Origin: Equatable {
        case photo
        case manual
    }

    enum ReadState: Equatable {
        case empty

        case askingConsent
        case reading
        case read
        case nothingLegible
    }

    @Published var image: UIImage?

    @Published var pages: [UIImage] = []
    @Published var filename = ""
    @Published var reportDay: String?
    @Published var state: ReadState = .empty
    @Published var candidates: [NoopOCRCandidate] = []
    @Published var origin: Origin?

    @Published var readBy: AIProvider?

    @Published var aiFellBack = false

    @Published var readingWith: AIProvider?

    @Published var consentProvider: AIProvider?
    private var pendingPages: [Data] = []

    private var pdfText: [String?] = []

    private var generation = UUID()

    var isManual: Bool { origin == .manual }

    func begin(_ photo: NoopPickedLabPhoto) -> Bool { begin([photo]) }

    @Published var startedAt: Date?

    private static var pendingFolder: URL {
        URL.applicationSupportDirectory.appending(path: "LabPending", directoryHint: .isDirectory)
    }

    private static func keepPending(_ photos: [NoopPickedLabPhoto]) {
        let fm = FileManager.default
        try? fm.removeItem(at: pendingFolder)
        try? fm.createDirectory(at: pendingFolder, withIntermediateDirectories: true)
        for (i, p) in photos.enumerated() {
            try? p.data.write(to: pendingFolder.appending(path: String(format: "%02d.jpg", i)), options: .completeFileProtection)
        }
        try? (photos.first?.filename ?? "").write(to: pendingFolder.appending(path: "name.txt"), atomically: true, encoding: .utf8)
    }

    private static func dropPending() { try? FileManager.default.removeItem(at: pendingFolder) }

    @discardableResult
    func resumePending() async -> Bool {
        guard origin == nil else { return false }
        let fm = FileManager.default
        let files = ((try? fm.contentsOfDirectory(at: Self.pendingFolder, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "jpg" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
        let datas = files.compactMap { try? Data(contentsOf: $0) }
        guard !datas.isEmpty else { return false }
        let name = (try? String(contentsOf: Self.pendingFolder.appending(path: "name.txt"), encoding: .utf8)) ?? ""
        guard begin(datas.map { NoopPickedLabPhoto(data: $0, filename: name) }) else { return false }
        await read(datas)
        return true
    }

    func begin(_ photos: [NoopPickedLabPhoto]) -> Bool {
        let images = photos.compactMap { UIImage(data: $0.data) }
        guard !images.isEmpty else { return false }
        generation = UUID()
        pages = images
        image = images[0]
        pdfText = []
        origin = .photo
        startedAt = Date()
        Self.keepPending(photos)
        let first = photos[0].filename.trimmingCharacters(in: .whitespacesAndNewlines)
        filename = images.count == 1 ? first : String(localized: "\(images.count) pages")
        reportDay = nil
        candidates = []
        state = .reading
        return true
    }

    func begin(pdf: PDFDocument, filename: String) -> [Data]? {
        var images: [UIImage] = []
        var texts: [String?] = []
        for index in 0..<min(pdf.pageCount, 20) {
            guard let page = pdf.page(at: index) else { continue }
            let box = page.bounds(for: .mediaBox)
            let scale = 2000 / max(box.width, box.height, 1)
            images.append(page.thumbnail(of: CGSize(width: box.width * scale, height: box.height * scale), for: .mediaBox))
            let text = page.string?.trimmingCharacters(in: .whitespacesAndNewlines)
            texts.append(text?.isEmpty == false ? text : nil)
        }
        let datas = images.compactMap { $0.jpegData(compressionQuality: 0.85) }
        guard !datas.isEmpty, begin(datas.map { NoopPickedLabPhoto(data: $0, filename: filename) }) else { return nil }
        self.filename = filename
        pdfText = texts
        return datas
    }

    func beginManual(at date: Date = Date()) {
        generation = UUID()
        image = nil
        origin = .manual
        pages = []
        filename = ""
        reportDay = Self.manualDayFormatter.string(from: date)
        candidates = NoopOCRCandidate.manualFields
        state = .read
    }

    func read(_ data: Data) async { await read([data]) }

    func read(_ data: [Data]) async {
        readBy = nil
        aiFellBack = false
        if !pdfText.isEmpty, pdfText.allSatisfy({ $0 != nil }), readPDFText() { return }
        if let provider = NoopLabAI.provider {
            guard NoopLabAI.hasConsent(provider) else {
                pendingPages = data
                consentProvider = provider
                state = .askingConsent
                return
            }
            await readWithAI(data, provider: provider)
            return
        }
        await readOnPhone(data)
    }

    func answerConsent(send: Bool) async {
        guard !pendingPages.isEmpty, let provider = consentProvider else { return }
        let data = pendingPages
        pendingPages = []
        consentProvider = nil
        state = .reading
        if send {
            NoopLabAI.giveConsent(provider)
            await readWithAI(data, provider: provider)
        } else {
            await readOnPhone(data)
        }
    }

    private func readWithAI(_ data: [Data], provider: AIProvider) async {
        let activeGeneration = generation
        state = .reading
        readingWith = provider
        var found: [NoopOCRCandidate] = []
        var day: String?
        for (page, pageData) in data.enumerated() {
            guard let read = await NoopLabAI.read(pageData), activeGeneration == generation else { continue }
            day = day ?? read.day
            found += LabReportReader.read(rows: read.rows).map { row in
                var candidate = NoopOCRCandidate(
                    id: "ai-\(page)-\(row.rowIndex)-\(row.markerKey)",
                    markerKey: row.markerKey,
                    category: row.category,
                    name: row.displayName,
                    value: row.valueText,
                    unit: row.unit,
                    raw: read.rows[row.rowIndex],
                    confidence: row.match == .printed ? "new marker" : "clear read",
                    lowConfidence: row.match == .printed,
                    sourceRect: nil
                )
                candidate.referenceText = row.referenceText
                candidate.page = page
                return candidate
            }
            let used = Set(LabReportReader.read(rows: read.rows).map(\.rowIndex))
            found += Self.words(rows: read.rows, used: used, page: page, prefix: "ai")
        }
        readingWith = nil
        guard activeGeneration == generation else { return }
        guard !found.isEmpty else {
            aiFellBack = true
            await readOnPhone(data)
            return
        }
        readBy = provider
        reportDay = day
        candidates = Self.firstOfEach(found)
        state = .read
    }

    private func readOnPhone(_ data: [Data]) async {
        let activeGeneration = generation
        state = .reading
        var found: [NoopOCRCandidate] = []
        var day: String?
        for (page, pageData) in data.enumerated() {
            guard let lines = try? await LabReportImageTextExtractor.observations(from: pageData) else { continue }
            guard activeGeneration == generation else { return }
            day = day ?? Self.reportDay(in: lines.map(\.text))
            found += Self.candidates(from: lines).map { candidate in
                var candidate = candidate
                candidate.page = page
                return candidate
            }
        }
        guard activeGeneration == generation else { return }
        reportDay = day
        candidates = Self.firstOfEach(found)
        state = candidates.isEmpty ? .nothingLegible : .read
    }

    private func readPDFText() -> Bool {
        var found: [NoopOCRCandidate] = []
        var day: String?
        for (page, text) in pdfText.enumerated() {
            guard let text else { continue }
            let rows = text.components(separatedBy: .newlines).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            day = day ?? Self.reportDay(in: rows)
            found += LabReportReader.read(rows: rows).map { row in
                var candidate = NoopOCRCandidate(
                    id: "pdf-\(page)-\(row.rowIndex)-\(row.markerKey)",
                    markerKey: row.markerKey,
                    category: row.category,
                    name: row.displayName,
                    value: row.valueText,
                    unit: row.unit,
                    raw: rows[row.rowIndex],
                    confidence: row.match == .name ? "clear read" : (row.match == .range ? "matched by its range" : "new marker"),
                    lowConfidence: row.match != .name,
                    sourceRect: nil
                )
                candidate.referenceText = row.referenceText
                candidate.page = page
                return candidate
            }
            let used = Set(LabReportReader.read(rows: rows).map(\.rowIndex))
            found += Self.words(rows: rows, used: used, page: page, prefix: "pdf")
        }
        guard !found.isEmpty else { return false }
        reportDay = day
        candidates = Self.firstOfEach(found)
        state = .read
        return true
    }

    private static func words(rows: [String], used: Set<Int>, page: Int, prefix: String) -> [NoopOCRCandidate] {
        LabReportReader.readWords(rows: rows, skipping: used).map { word in
            var candidate = NoopOCRCandidate(
                id: "\(prefix)-\(page)-\(word.rowIndex)-\(word.markerKey)",
                markerKey: word.markerKey,
                category: .other,
                name: word.displayName,
                value: word.word,
                unit: "",
                raw: rows[word.rowIndex],
                confidence: "result in words",
                lowConfidence: false,
                sourceRect: nil
            )
            candidate.referenceText = word.referenceText
            candidate.page = page
            candidate.isWord = true
            return candidate
        }
    }

    private static func firstOfEach(_ candidates: [NoopOCRCandidate]) -> [NoopOCRCandidate] {
        var seen = Set<String>()
        return candidates.filter { seen.insert($0.markerKey).inserted }
    }

    func scrub() {
        Self.dropPending()
        startedAt = nil
        generation = UUID()
        readBy = nil
        aiFellBack = false
        consentProvider = nil
        pendingPages = []
        pdfText = []
        image = nil
        pages = []
        origin = nil
        filename = ""
        reportDay = nil
        candidates = []
        state = .empty
    }

    var captionDate: String? {
        guard let reportDay, let date = Self.dayFormatter.date(from: reportDay) else { return nil }
        return Self.captionFormatter.string(from: date)
    }

    private static func candidates(from lines: [LabReportImageTextExtractor.RecognizedLine]) -> [NoopOCRCandidate] {
        let textLines = lines.map {
            LabTextLine(text: $0.text, minX: $0.boundingBox.minX, minY: $0.boundingBox.minY, maxY: $0.boundingBox.maxY)
        }
        let rows = LabReportReader.groupedRows(from: textLines)
        let numeric = LabReportReader.read(rows: rows.map(\.text))
        let words = Self.words(rows: rows.map(\.text), used: Set(numeric.map(\.rowIndex)), page: 0, prefix: "ocr")
        return numeric.map { found in
            let cells = rows[found.rowIndex].lines.map { lines[$0] }

            let valueCell = cells.first { $0.text.contains(found.valueText) }
            let box = valueCell?.boundingBox ?? cells.map(\.boundingBox).reduce(CGRect.null) { $0.union($1) }
            let topLeftRect = CGRect(x: box.minX, y: 1 - box.maxY, width: box.width, height: box.height)
            let unclear = cells.contains { $0.confidence < 0.75 }
            let label: String
            switch found.match {
            case .name: label = unclear ? "check this" : "clear read"
            case .range: label = "matched by its range"
            case .printed: label = "new marker"
            }
            var candidate = NoopOCRCandidate(
                id: "\(found.rowIndex)-\(found.markerKey)",
                markerKey: found.markerKey,
                category: found.category,
                name: found.displayName,
                value: found.valueText,
                unit: found.unit,
                raw: rows[found.rowIndex].text,
                confidence: label,
                lowConfidence: unclear || found.match != .name,
                sourceRect: topLeftRect
            )
            candidate.referenceText = found.referenceText
            return candidate
        } + words
    }

    private static func reportDay(in lines: [String]) -> String? {
        let text = lines.joined(separator: " ")
        let patterns = [
            "(?i)\\b[0-3]?[0-9]\\s+(?:jan(?:uary)?|feb(?:ruary)?|mar(?:ch)?|apr(?:il)?|may|jun(?:e)?|jul(?:y)?|aug(?:ust)?|sep(?:tember)?|oct(?:ober)?|nov(?:ember)?|dec(?:ember)?)\\s+(?:19|20)[0-9]{2}\\b",
            "\\b(?:19|20)[0-9]{2}-[01][0-9]-[0-3][0-9]\\b",

            "\\b[0-3]?[0-9][/.-][01]?[0-9][/.-](?:19|20)[0-9]{2}\\b"
        ]
        for pattern in patterns {
            guard let range = text.range(of: pattern, options: .regularExpression) else { continue }
            let token = String(text[range])
            if let day = numericDay(token) { return day }
            for formatter in reportDateFormatters {
                if let date = formatter.date(from: token) { return dayFormatter.string(from: date) }
            }
        }
        return nil
    }

    private static func numericDay(_ token: String) -> String? {
        let parts = token.split(whereSeparator: { "/.-".contains($0) }).compactMap { Int($0) }
        guard parts.count == 3, parts[2] >= 1900 else { return nil }
        var (day, month) = (parts[0], parts[1])
        if month > 12, day <= 12 { swap(&day, &month) }
        guard (1...12).contains(month), (1...31).contains(day) else { return nil }
        var components = DateComponents()
        components.year = parts[2]; components.month = month; components.day = day
        guard let date = Calendar(identifier: .gregorian).date(from: components),
              Calendar(identifier: .gregorian).component(.day, from: date) == day else { return nil }
        return String(format: "%04d-%02d-%02d", parts[2], month, day)
    }

    private static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.isLenient = false
        return formatter
    }()

    private static let manualDayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = .autoupdatingCurrent
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    private static let captionFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = AppClock.activeLocale
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.setLocalizedDateFormatFromTemplate("d MMMM")
        return formatter
    }()

    private static let reportDateFormatters: [DateFormatter] = ["d MMMM yyyy", "d MMM yyyy", "yyyy-MM-dd"].map { format in
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = format
        formatter.isLenient = false
        return formatter
    }
}

enum NoopLabReports {
    struct Report: Identifiable, Equatable {
        let day: String
        let pages: [URL]

        var info: Info? = nil
        var id: String { day }
    }

    struct Info: Codable, Equatable {
        var kind: String
        var title: String
        var note: String
    }

    static let kinds = ["Imaging", "ECG", "DEXA scan", "Other"]

    private static let titlesKey = "labs.reportTitles"
    static func setTitle(_ title: String, day: String) {
        var all = UserDefaults.standard.dictionary(forKey: titlesKey) as? [String: String] ?? [:]
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        all[day] = trimmed.isEmpty ? nil : trimmed
        UserDefaults.standard.set(all, forKey: titlesKey)
    }
    static func displayTitle(_ report: Report) -> String {
        (UserDefaults.standard.dictionary(forKey: titlesKey) as? [String: String])?[report.day]
            ?? report.info?.title ?? title(report.day)
    }

    static func saveInfo(_ info: Info, day: String) throws {
        let folder = root.appending(path: day, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try JSONEncoder().encode(info).write(to: folder.appending(path: "info.json"), options: [.atomic, .completeFileProtection])
    }

    static var root: URL {
        URL.applicationSupportDirectory.appending(path: "LabReports", directoryHint: .isDirectory)
    }

    static func savePage(_ image: UIImage, day: String) throws {
        guard let data = image.jpegData(compressionQuality: 0.85) else { return }
        let fm = FileManager.default
        let folder = root.appending(path: day, directoryHint: .isDirectory)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        var stamp = Int(Date().timeIntervalSince1970 * 1000)
        while fm.fileExists(atPath: folder.appending(path: "\(stamp).jpg").path(percentEncoded: false)) { stamp += 1 }
        let name = "\(stamp).jpg"
        try data.write(to: folder.appending(path: name), options: [.atomic, .completeFileProtection])
    }

    static func title(_ day: String) -> String {
        guard let date = dayKey.date(from: day) else { return day }
        return display.string(from: date)
    }

    private static let dayKey: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(secondsFromGMT: 0)
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    private static let display: DateFormatter = {
        let f = DateFormatter()
        f.locale = AppClock.activeLocale
        f.timeZone = TimeZone(secondsFromGMT: 0)
        f.setLocalizedDateFormatFromTemplate("d MMMM yyyy")
        return f
    }()

    static func rows(day: String, store: WhoopStore, deviceId: String) async throws -> [LabMarkerRow] {
        var rows: [LabMarkerRow] = []
        for category in [LabMarkerCategory.bloodPanel, .other] {

            rows += try await store.labMarkers(category: category.rawValue).filter { $0.day == day }
        }
        return rows
    }

    static func delete(day: String, store: WhoopStore, deviceId: String) async throws {
        for row in try await rows(day: day, store: store, deviceId: deviceId) {
            try await store.deleteLabMarker(id: row.id)
        }
        try? FileManager.default.removeItem(at: root.appending(path: day, directoryHint: .isDirectory))
    }

    static func move(day: String, to newDay: String, store: WhoopStore, deviceId: String) async throws {
        guard newDay != day else { return }
        let old = try await rows(day: day, store: store, deviceId: deviceId)
        let epoch = LabBookFormat.noonEpoch(newDay)
        let moved = old.map { row in
            var row = row
            row.id = "\(row.markerKey)-\(epoch)-\(UUID().uuidString.prefix(8))"
            row.day = newDay
            row.takenAt = epoch
            return row
        }
        try await store.upsertLabMarkers(moved)
        for row in old { try await store.deleteLabMarker(id: row.id) }
        let fm = FileManager.default
        let from = root.appending(path: day, directoryHint: .isDirectory)
        let to = root.appending(path: newDay, directoryHint: .isDirectory)
        try? fm.createDirectory(at: to, withIntermediateDirectories: true)
        for name in (try? fm.contentsOfDirectory(atPath: from.path(percentEncoded: false))) ?? [] {
            var dest = to.appending(path: name)
            if name == "info.json", fm.fileExists(atPath: dest.path(percentEncoded: false)) { continue }
            if fm.fileExists(atPath: dest.path(percentEncoded: false)) { dest = to.appending(path: "\(Int(Date().timeIntervalSince1970 * 1000))\(name)") }
            try? fm.moveItem(at: from.appending(path: name), to: dest)
        }
        try? fm.removeItem(at: from)
    }

    static func deletePage(_ page: URL) {
        let fm = FileManager.default
        try? fm.removeItem(at: page)
        let folder = page.deletingLastPathComponent()
        if !((try? fm.contentsOfDirectory(atPath: folder.path(percentEncoded: false))) ?? []).contains(where: { $0.hasSuffix(".jpg") }) {
            try? fm.removeItem(at: folder)
        }
    }

    private static let typedMarker = "typed"
    static func markTyped(day: String) {
        let folder = root.appending(path: day, directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: folder.appending(path: typedMarker).path(percentEncoded: false), contents: nil)
    }

    static func all() -> [Report] {
        let fm = FileManager.default
        let days = (try? fm.contentsOfDirectory(atPath: root.path(percentEncoded: false))) ?? []
        return days.sorted(by: >).compactMap { day in
            let folder = root.appending(path: day, directoryHint: .isDirectory)
            let pages = ((try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
                .filter { $0.pathExtension == "jpg" }
                .sorted { $0.lastPathComponent < $1.lastPathComponent }
            let info = (try? Data(contentsOf: folder.appending(path: "info.json"))).flatMap { try? JSONDecoder().decode(Info.self, from: $0) }
            let typed = fm.fileExists(atPath: folder.appending(path: typedMarker).path(percentEncoded: false))
            return pages.isEmpty && !typed ? nil : Report(day: day, pages: pages, info: info)
        }
    }
}

extension Notification.Name {

    static let noopLabsChanged = Notification.Name("noop.labs.changed")
}
